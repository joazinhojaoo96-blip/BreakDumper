//
//  RuntimeScanner.swift
//  BreakDumper
//
//  Two-tier scanning:
//   - scanSummaries(): cheap pass over every class (name, image, method
//     counts). Small memory, fast, safe to run at launch.
//   - detail(for:): full dump of ONE class, built on demand.
//
//  This avoids building the entire full model in RAM on launch, which is
//  what gets the process killed (jetsam) on a real device.
//

import Foundation
import ObjectiveC
import MachO

enum RuntimeScanner {

    private static let systemImageDirs = [
        "/usr/lib/",
        "/System/Library/",
        "/System/iOSSupport/"
    ]

    // MARK: - Summary scan (launch-safe)

    static func scanSummaries(includeSystem: Bool) -> [ClassSummary] {
        let count = objc_getClassList(nil, 0)
        guard count > 0 else { return [] }

        let buffer = UnsafeMutablePointer<AnyClass>.allocate(capacity: Int(count))
        defer { buffer.deallocate() }
        let real = objc_getClassList(AutoreleasingUnsafeMutablePointer<AnyClass>(buffer), count)

        var out: [ClassSummary] = []
        out.reserveCapacity(Int(real))

        for i in 0..<Int(real) {
            autoreleasepool {
                let cls: AnyClass = buffer[i]
                let image = imagePath(for: cls)
                let system = isSystem(image)
                if !includeSystem && system { return }

                let superName = class_getSuperclass(cls).map { NSStringFromClass($0) }
                out.append(ClassSummary(
                    name: NSStringFromClass(cls),
                    superclassName: superName,
                    imagePath: image,
                    bundleName: displayName(for: image),
                    isSystem: system,
                    instanceMethodCount: countMethods(cls, classMethods: false),
                    classMethodCount: countMethods(cls, classMethods: true)
                ))
            }
        }
        return out.sorted { $0.name < $1.name }
    }

    static func groupSummaries(_ classes: [ClassSummary]) -> [FrameworkSummary] {
        var buckets: [String: [ClassSummary]] = [:]
        var systemByPath: [String: Bool] = [:]
        for c in classes {
            buckets[c.imagePath, default: []].append(c)
            systemByPath[c.imagePath] = c.isSystem
        }
        return buckets.map { path, list in
            FrameworkSummary(
                imagePath: path,
                displayName: displayName(for: path),
                isSystem: systemByPath[path] ?? false,
                classes: list
            )
        }
        .sorted { $0.displayName.lowercased() < $1.displayName.lowercased() }
    }

    // MARK: - Full detail (on demand, one class)

    static func detail(for name: String) -> ClassDump? {
        guard let cls = NSClassFromString(name) else { return nil }
        return autoreleasepool { () -> ClassDump in
            let image = imagePath(for: cls)
            return dumpClass(cls, image: image, isSystem: isSystem(image))
        }
    }

    // MARK: - Image helpers

    static func imagePath(for cls: AnyClass) -> String {
        if let cstr = class_getImageName(cls) {
            return String(cString: cstr)
        }
        return "unknown"
    }

    static func isSystem(_ path: String) -> Bool {
        systemImageDirs.contains { path.hasPrefix($0) }
    }

    static func displayName(for path: String) -> String {
        guard path != "unknown" else { return "Unknown" }
        let url = URL(fileURLWithPath: path)
        let last = url.lastPathComponent
        if last.isEmpty { return url.deletingLastPathComponent().lastPathComponent }
        return last
    }

    // MARK: - Method counting (cheap, no strings)

    private static func countMethods(_ cls: AnyClass, classMethods: Bool) -> Int {
        let target: AnyClass? = classMethods ? object_getClass(cls) : cls
        guard let t = target else { return 0 }
        var c: UInt32 = 0
        guard let list = class_copyMethodList(t, &c) else { return 0 }
        free(list)
        return Int(c)
    }

    // MARK: - Per-class dump (full)

    private static func dumpClass(_ cls: AnyClass, image: String, isSystem: Bool) -> ClassDump {
        let superName = class_getSuperclass(cls).map { NSStringFromClass($0) }
        return ClassDump(
            name: NSStringFromClass(cls),
            superclassName: superName,
            imagePath: image,
            bundleName: displayName(for: image),
            isSystem: isSystem,
            instanceSize: Int(class_getInstanceSize(cls)),
            protocols: protocols(of: cls),
            ivars: ivars(of: cls),
            properties: properties(of: cls),
            instanceMethods: methods(of: cls, classMethods: false),
            classMethods: methods(of: cls, classMethods: true)
        )
    }

    private static func protocols(of cls: AnyClass) -> [ProtocolDump] {
        var count: UInt32 = 0
        guard let list = class_copyProtocolList(cls, &count) else { return [] }
        defer { free(unsafeBitCast(list, to: UnsafeMutableRawPointer.self)) }
        var out: [ProtocolDump] = []
        for i in 0..<Int(count) {
            let p = list[i]
            var inherited: [String] = []
            var pc: UInt32 = 0
            if let parents = protocol_copyProtocolList(p, &pc) {
                for j in 0..<Int(pc) {
                    inherited.append(String(cString: protocol_getName(parents[j])))
                }
                free(unsafeBitCast(parents, to: UnsafeMutableRawPointer.self))
            }
            out.append(ProtocolDump(name: String(cString: protocol_getName(p)),
                                    inherited: inherited))
        }
        return out
    }

    private static func ivars(of cls: AnyClass) -> [IvarDump] {
        var count: UInt32 = 0
        guard let list = class_copyIvarList(cls, &count) else { return [] }
        defer { free(list) }
        var out: [IvarDump] = []
        for i in 0..<Int(count) {
            let iv = list[i]
            guard let n = ivar_getName(iv), let t = ivar_getTypeEncoding(iv) else { continue }
            let enc = String(cString: t)
            out.append(IvarDump(
                name: String(cString: n),
                typeEncoding: enc,
                cType: ObjCTypeParser.cType(from: enc),
                offset: ivar_getOffset(iv)
            ))
        }
        return out
    }

    private static func properties(of cls: AnyClass) -> [PropertyDump] {
        var count: UInt32 = 0
        guard let list = class_copyPropertyList(cls, &count) else { return [] }
        defer { free(list) }
        var out: [PropertyDump] = []
        for i in 0..<Int(count) {
            let p = list[i]
            let namePtr = property_getName(p)
            guard let attrPtr = property_getAttributes(p) else { continue }
            let name = String(cString: namePtr)
            let attrs = String(cString: attrPtr)
            out.append(PropertyDump(name: name, attributes: attrs,
                                    cType: ObjCTypeParser.propertyDeclaration(attributes: attrs, name: name)))
        }
        return out
    }

    private static func methods(of cls: AnyClass, classMethods: Bool) -> [MethodDump] {
        let target: AnyClass? = classMethods ? object_getClass(cls) : cls
        guard let t = target else { return [] }

        var count: UInt32 = 0
        guard let list = class_copyMethodList(t, &count) else { return [] }
        defer { free(list) }

        var out: [MethodDump] = []
        for i in 0..<Int(count) {
            let m = list[i]
            let sel = NSStringFromSelector(method_getName(m))
            let enc = method_getTypeEncoding(m).map { String(cString: $0) } ?? ""
            let impBits = unsafeBitCast(method_getImplementation(m), to: UInt.self)
            let imp = String(format: "0x%016lx", impBits)
            out.append(MethodDump(
                selector: sel,
                typeEncoding: enc,
                signature: ObjCTypeParser.methodSignature(encoding: enc, selector: sel),
                isClassMethod: classMethods,
                imp: imp
            ))
        }
        return out.sorted { $0.selector < $1.selector }
    }

    // MARK: - Deep search (streaming, memory-flat)

    /// Search selectors, ivars, properties and protocols across all classes.
    /// Builds one class at a time under autoreleasepool; caps matches to keep
    /// memory bounded. Progress reports every 25 classes.
    static func searchMembers(query: String,
                              summaries: [ClassSummary],
                              cap: Int = 5000,
                              onProgress: @escaping (Int, Int) -> Void) -> [MemberMatch] {
        let q = query.lowercased()
        guard !q.isEmpty else { return [] }

        var matches: [MemberMatch] = []
        let total = summaries.count

        for (i, s) in summaries.enumerated() {
            if matches.count >= cap { break }
            autoreleasepool {
                guard let d = detail(for: s.name) else { return }

                for m in d.instanceMethods where m.selector.lowercased().contains(q) {
                    matches.append(MemberMatch(className: d.name, kind: "method",
                                               name: m.selector, detail: m.signature))
                    if matches.count >= cap { return }
                }
                for m in d.classMethods where m.selector.lowercased().contains(q) {
                    matches.append(MemberMatch(className: d.name, kind: "class-method",
                                               name: m.selector, detail: m.signature))
                    if matches.count >= cap { return }
                }
                for iv in d.ivars where iv.name.lowercased().contains(q) {
                    matches.append(MemberMatch(className: d.name, kind: "ivar",
                                               name: iv.name, detail: iv.cType))
                }
                for p in d.properties where p.name.lowercased().contains(q) {
                    matches.append(MemberMatch(className: d.name, kind: "property",
                                               name: p.name, detail: p.cType))
                }
                for pr in d.protocols where pr.name.lowercased().contains(q) {
                    matches.append(MemberMatch(className: d.name, kind: "protocol",
                                               name: pr.name, detail: pr.inherited.joined(separator: ", ")))
                }
            }
            let done = i + 1
            if done % 25 == 0 || done == total {
                onProgress(done, total)
            }
        }
        return matches
    }
}

// MARK: - Live bridge for superclass walks

enum RuntimeBridge {
    static func superclassChain(of name: String) -> [String] {
        guard let cls = NSClassFromString(name) else { return [name] }
        var chain: [String] = []
        var current: AnyClass? = cls
        while let c = current {
            chain.append(NSStringFromClass(c))
            current = class_getSuperclass(c)
        }
        return chain.reversed()
    }
}

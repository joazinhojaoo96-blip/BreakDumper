//
//  RuntimeScanner.swift
//  BreakDumper
//
//  Two-tier scanning:
//   - scanSummaries(): cheap pass over every class (name, image, method
//     counts). Small memory, fast, safe to run at launch.
//   - detail(for:): full dump of ONE class, built on demand.
//
//  Every stage is logged to BootLogger. A bad class pointer or an unexpected
//  runtime response produces a log line and a skip, not a process kill.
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

    private static let maxClasses = 60_000
    static let maxChainDepth = 64

    // MARK: - Summary scan (launch-safe)

    static func scanSummaries(includeSystem: Bool) -> [ClassSummary] {
        BootLogger.log("SCAN begin | includeSystem=\(includeSystem)")

        var capacity = objc_getClassList(nil, 0)
        BootLogger.log("SCAN objc_getClassList count=\(capacity)")
        guard capacity > 0 else {
            BootLogger.log("SCAN abort | runtime reports zero classes")
            return []
        }
        if capacity > maxClasses {
            BootLogger.log("SCAN clamp \(capacity) -> \(maxClasses)")
            capacity = Int32(maxClasses)
        }

        // Retry with a bigger buffer if the runtime grew between calls.
        var buffer: UnsafeMutablePointer<AnyClass>?
        var real: Int32 = 0
        for attempt in 0..<3 {
            buffer?.deallocate()
            buffer = UnsafeMutablePointer<AnyClass>.allocate(capacity: Int(capacity))
            real = objc_getClassList(
                AutoreleasingUnsafeMutablePointer<AnyClass>(buffer!), capacity
            )
            if real <= capacity { break }
            BootLogger.log("SCAN retry \(attempt) | \(real) > \(capacity)")
            capacity = real + 64
        }
        guard let buf = buffer else { return [] }
        defer { buf.deallocate() }
        BootLogger.log("SCAN enumerated \(real) objects")

        var out: [ClassSummary] = []
        out.reserveCapacity(Int(real))
        var skipped = 0

        for i in 0..<Int(real) {
            let cls: AnyClass = buf[i]
            let rawName = NSStringFromClass(cls)
            let className = rawName.isEmpty ? "<anonymous>" : rawName
            if i % 1000 == 0 {
                BootLogger.log("SCAN progress \(i)/\(real) | \(className)")
            }
            autoreleasepool {
                if rawName.isEmpty { skipped += 1; return }

                let image = imagePath(for: cls)
                let system = isSystem(image)
                if !includeSystem && system { return }

                let superName = class_getSuperclass(cls).flatMap { safeName($0) }

                out.append(ClassSummary(
                    name: className,
                    superclassName: superName,
                    imagePath: image,
                    bundleName: displayName(for: image),
                    isSystem: system,
                    instanceMethodCount: countMethods(cls, classMethods: false),
                    classMethodCount: countMethods(cls, classMethods: true)
                ))
            }
        }

        let sorted = out.sorted { $0.name < $1.name }
        BootLogger.log("SCAN done | \(sorted.count) summaries | skipped \(skipped) anonymous")
        return sorted
    }

    static func groupSummaries(_ classes: [ClassSummary]) -> [FrameworkSummary] {
        var buckets: [String: [ClassSummary]] = [:]
        var systemByPath: [String: Bool] = [:]
        for c in classes {
            buckets[c.imagePath, default: []].append(c)
            systemByPath[c.imagePath] = c.isSystem
        }
        let grouped = buckets.map { path, list in
            FrameworkSummary(
                imagePath: path,
                displayName: displayName(for: path),
                isSystem: systemByPath[path] ?? false,
                classes: list
            )
        }
        .sorted { $0.displayName.lowercased() < $1.displayName.lowercased() }
        BootLogger.log("SCAN grouped | \(grouped.count) images")
        return grouped
    }

    // MARK: - Full detail (on demand, one class)

    static func detail(for name: String) -> ClassDump? {
        BootLogger.log("DETAIL \(name)")
        var cls = NSClassFromString(name)

        // NSClassFromString misses dynamically registered and module-prefixed
        // classes. Fall back to a direct runtime walk and match by name.
        if cls == nil {
            cls = classPointer(for: name)
            if cls == nil {
                BootLogger.log("DETAIL nil class | \(name)")
                return nil
            }
            BootLogger.log("DETAIL resolved by pointer | \(name)")
        }

        guard let resolved = cls else { return nil }
        return autoreleasepool { () -> ClassDump in
            let image = imagePath(for: resolved)
            return dumpClass(resolved, image: image, isSystem: isSystem(image))
        }
    }

    private static func classPointer(for name: String) -> AnyClass? {
        let count = objc_getClassList(nil, 0)
        guard count > 0 else { return nil }
        let buffer = UnsafeMutablePointer<AnyClass>.allocate(capacity: Int(count))
        defer { buffer.deallocate() }
        let real = objc_getClassList(
            AutoreleasingUnsafeMutablePointer<AnyClass>(buffer), count
        )
        for i in 0..<Int(real) {
            let cls = buffer[i]
            if NSStringFromClass(cls) == name { return cls }
        }
        return nil
    }

    // MARK: - Safe name resolution

    private static func safeName(_ cls: AnyClass) -> String {
        let name = NSStringFromClass(cls)
        return name.isEmpty ? "<anonymous>" : name
    }

    // MARK: - Image helpers

    static func imagePath(for cls: AnyClass) -> String {
        if let cstr = class_getImageName(cls) {
            let value = String(cString: cstr)
            return value.isEmpty ? "unknown" : value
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
        let superName = class_getSuperclass(cls).flatMap { safeName($0) }
        return ClassDump(
            name: safeName(cls),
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
        defer { free(UnsafeMutableRawPointer(list)) }
        var out: [ProtocolDump] = []
        for i in 0..<Int(count) {
            let p = list[i]
            let namePtr = protocol_getName(p)
            var inherited: [String] = []
            var pc: UInt32 = 0
            if let parents = protocol_copyProtocolList(p, &pc) {
                defer { free(UnsafeMutableRawPointer(parents)) }
                for j in 0..<Int(pc) {
                    let parentName = protocol_getName(parents[j])
                    inherited.append(String(cString: parentName))
                }
            }
            out.append(ProtocolDump(name: String(cString: namePtr), inherited: inherited))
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
            out.append(PropertyDump(
                name: name,
                attributes: attrs,
                cType: ObjCTypeParser.propertyDeclaration(attributes: attrs, name: name)
            ))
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

    static func searchMembers(query: String,
                              summaries: [ClassSummary],
                              cap: Int = 5000,
                              onProgress: @escaping (Int, Int) -> Void) -> [MemberMatch] {
        let q = query.lowercased()
        guard !q.isEmpty else { return [] }
        BootLogger.log("SEARCH begin | q=\(q) | classes=\(summaries.count)")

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
                                               name: pr.name,
                                               detail: pr.inherited.joined(separator: ", ")))
                }
            }
            let done = i + 1
            if done % 25 == 0 || done == total {
                onProgress(done, total)
            }
        }
        BootLogger.log("SEARCH done | \(matches.count) matches")
        return matches
    }
}

// MARK: - Live bridge for superclass walks

enum RuntimeBridge {
    static func superclassChain(of name: String) -> [String] {
        guard let cls = NSClassFromString(name) else { return [name] }
        var chain: [String] = []
        var current: AnyClass? = cls
        var depth = 0
        while let c = current, depth < RuntimeScanner.maxChainDepth {
            chain.append(NSStringFromClass(c))
            current = class_getSuperclass(c)
            depth += 1
        }
        if depth >= RuntimeScanner.maxChainDepth {
            BootLogger.log("CHAIN depth cap hit | \(name)")
        }
        return chain.reversed()
    }
}

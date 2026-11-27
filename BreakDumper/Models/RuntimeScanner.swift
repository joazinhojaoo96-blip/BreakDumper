//
//  RuntimeScanner.swift
//  BreakDumper
//
//  Enumerates every Objective-C class live in the current process via the
//  runtime C API and flattens each into a ClassDump value. Groups results
//  by the Mach-O image (framework/dylib) each class lives in.
//

import Foundation
import ObjectiveC
import MachO

enum RuntimeScanner {

    private static let systemPathPrefixes = [
        "/System/Library/",
        "/usr/lib/",
        "/System/iOSSupport/",
        "/private/preboot/"
    ]

    private static let systemImageDirs = [
        "/usr/lib/",
        "/System/Library/",
        "/System/iOSSupport/"
    ]

    // MARK: - Public

    /// Full scan. `includeSystem == false` drops classes that live in system images.
    static func scan(includeSystem: Bool) -> [ClassDump] {
        let count = objc_getClassList(nil, 0)
        guard count > 0 else { return [] }

        let buffer = UnsafeMutablePointer<AnyClass>.allocate(capacity: Int(count))
        defer { buffer.deallocate() }
        let autoreleasing = AutoreleasingUnsafeMutablePointer<AnyClass>(buffer)
        let real = objc_getClassList(autoreleasing, count)

        var classes: [ClassDump] = []
        classes.reserveCapacity(Int(real))

        for i in 0..<Int(real) {
            let cls: AnyClass = buffer[i]
            let image = imagePath(for: cls)
            let system = isSystem(image)
            if !includeSystem && system { continue }
            classes.append(dump(cls, image: image, isSystem: system))
        }
        return classes.sorted { $0.name < $1.name }
    }

    /// Group a flat class list into framework buckets, sorted by name.
    static func group(_ classes: [ClassDump]) -> [FrameworkDump] {
        var buckets: [String: [ClassDump]] = [:]
        var systemByPath: [String: Bool] = [:]
        for c in classes {
            buckets[c.imagePath, default: []].append(c)
            systemByPath[c.imagePath] = c.isSystem
        }
        return buckets.map { path, list in
            FrameworkDump(
                imagePath: path,
                displayName: displayName(for: path),
                isSystem: systemByPath[path] ?? false,
                classes: list.sorted { $0.name < $1.name }
            )
        }
        .sorted { $0.displayName.lowercased() < $1.displayName.lowercased() }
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

    // MARK: - Per-class dump

    private static func dump(_ cls: AnyClass, image: String, isSystem: Bool) -> ClassDump {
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
            guard let namePtr = property_getName(p),
                  let attrPtr = property_getAttributes(p) else { continue }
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
}

// MARK: - Live bridge for superclass walks

enum RuntimeBridge {
    /// Walk the live superclass chain for a class name, root-first.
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

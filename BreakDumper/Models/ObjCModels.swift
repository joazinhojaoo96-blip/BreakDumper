//
//  ObjCModels.swift
//  BreakDumper
//
//  Data model. Two tiers:
//   - ClassSummary: cheap list entry (name, image, method counts). Safe to
//     build for thousands of classes at launch with tiny memory.
//   - ClassDump: full detail (ivars, properties, methods, protocols) built
//     lazily for a single class on demand, or streamed during export.
//

import Foundation

// MARK: - Leaf nodes (full detail)

struct IvarDump: Codable, Hashable, Identifiable {
    var id: String { name }
    let name: String
    let typeEncoding: String
    let cType: String
    let offset: Int
}

struct PropertyDump: Codable, Hashable, Identifiable {
    var id: String { name }
    let name: String
    let attributes: String
    let cType: String
}

struct MethodDump: Codable, Hashable, Identifiable {
    var id: String { "\(isClassMethod ? "+" : "-")\(selector)" }
    let selector: String
    let typeEncoding: String
    let signature: String
    let isClassMethod: Bool
    let imp: String
}

struct ProtocolDump: Codable, Hashable, Identifiable {
    var id: String { name }
    let name: String
    let inherited: [String]
}

// MARK: - Cheap summary (list entry)

struct ClassSummary: Codable, Hashable, Identifiable {
    var id: String { name }
    let name: String
    let superclassName: String?
    let imagePath: String
    let bundleName: String
    let isSystem: Bool
    let instanceMethodCount: Int
    let classMethodCount: Int

    var methodCount: Int { instanceMethodCount + classMethodCount }
}

struct FrameworkSummary: Codable, Identifiable {
    var id: String { imagePath }
    let imagePath: String
    let displayName: String
    let isSystem: Bool
    let classes: [ClassSummary]
}

// MARK: - Full detail (one class)

struct ClassDump: Codable, Hashable, Identifiable {
    var id: String { name }
    let name: String
    let superclassName: String?
    let imagePath: String
    let bundleName: String
    let isSystem: Bool
    let instanceSize: Int
    let protocols: [ProtocolDump]
    let ivars: [IvarDump]
    let properties: [PropertyDump]
    let instanceMethods: [MethodDump]
    let classMethods: [MethodDump]

    var methodCount: Int { instanceMethods.count + classMethods.count }
    var superclassChain: [String] { RuntimeBridge.superclassChain(of: name) }
}

// MARK: - Export metadata

struct DumpMeta: Codable {
    let generatedAt: Date
    let deviceModel: String
    let osVersion: String
    let includeSystem: Bool
    let totalClasses: Int
}

// MARK: - Deep search match

struct MemberMatch: Identifiable, Hashable {
    var id: String { "\(className)|\(kind)|\(name)" }
    let className: String
    let kind: String
    let name: String
    let detail: String
}

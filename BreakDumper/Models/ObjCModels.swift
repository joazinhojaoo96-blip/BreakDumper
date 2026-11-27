//
//  ObjCModels.swift
//  BreakDumper
//
//  Codable data model for a full runtime snapshot. Everything the runtime
//  scanners produce is plain value types so it can be encoded to JSON,
//  filtered, sorted, and diffed without touching live ObjC objects.
//

import Foundation

// MARK: - Leaf nodes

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

// MARK: - Class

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
    var isEmpty: Bool { ivars.isEmpty && properties.isEmpty && methodCount == 0 }

    /// Walks the live superclass chain and returns names root-first.
    var superclassChain: [String] { RuntimeBridge.superclassChain(of: name) }
}

// MARK: - Framework grouping

struct FrameworkDump: Codable, Identifiable {
    var id: String { imagePath }
    let imagePath: String
    let displayName: String
    let isSystem: Bool
    let classes: [ClassDump]
}

// MARK: - Snapshot

struct DumpSnapshot: Codable {
    let generatedAt: Date
    let deviceModel: String
    let osVersion: String
    let includeSystem: Bool
    let totalClasses: Int
    let totalMethods: Int
    let frameworks: [FrameworkDump]
}

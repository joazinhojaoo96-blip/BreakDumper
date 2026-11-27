//
//  Exporter.swift
//  BreakDumper
//
//  Encodes snapshots to JSON on disk and builds temp files for the share sheet.
//

import Foundation
import Darwin

enum Exporter {

    static func snapshot(from classes: [ClassDump],
                         frameworks: [FrameworkDump],
                         includeSystem: Bool) -> DumpSnapshot {
        let totalMethods = classes.reduce(0) { $0 + $1.methodCount }
        return DumpSnapshot(
            generatedAt: Date(),
            deviceModel: deviceModel(),
            osVersion: deviceOS(),
            includeSystem: includeSystem,
            totalClasses: classes.count,
            totalMethods: totalMethods,
            frameworks: frameworks
        )
    }

    static func jsonURL(for snapshot: DumpSnapshot) throws -> URL {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("BreakDumper-\(Int(Date().timeIntervalSince1970)).json")
        try data.write(to: url, options: .atomic)
        return url
    }

    // MARK: - Device info

    static func deviceModel() -> String {
        var systemInfo = utsname()
        uname(&systemInfo)
        return withUnsafePointer(to: &systemInfo.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) {
                String(cString: $0)
            }
        }
    }

    static func deviceOS() -> String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }
}

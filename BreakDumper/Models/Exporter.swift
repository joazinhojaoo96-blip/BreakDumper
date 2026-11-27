//
//  Exporter.swift
//  BreakDumper
//
//  Streaming export. Writes JSON Lines: one metadata object, then one full
//  ClassDump per line. Builds a single class at a time under autoreleasepool,
//  so memory stays flat no matter how many classes are dumped.
//

import Foundation
import Darwin

enum Exporter {

    static func writeJSONL(summaries: [ClassSummary],
                           includeSystem: Bool,
                           outputURL: URL? = nil) throws -> URL {
        let url = outputURL ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("BreakDumper-\(Int(Date().timeIntervalSince1970)).jsonl")

        FileManager.default.createFile(atPath: url.path, contents: nil)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }

        let meta = DumpMeta(
            generatedAt: Date(),
            deviceModel: deviceModel(),
            osVersion: deviceOS(),
            includeSystem: includeSystem,
            totalClasses: summaries.count
        )
        let metaEncoder = JSONEncoder()
        metaEncoder.dateEncodingStrategy = .iso8601
        metaEncoder.outputFormatting = [.withoutEscapingSlashes]
        var head = try metaEncoder.encode(meta)
        head.append(0x0A)
        handle.write(head)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]

        for summary in summaries {
            autoreleasepool {
                guard let dump = RuntimeScanner.detail(for: summary.name) else { return }
                if let data = try? encoder.encode(dump) {
                    var line = data
                    line.append(0x0A)
                    handle.write(line)
                }
            }
        }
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

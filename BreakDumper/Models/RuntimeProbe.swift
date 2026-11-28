//
//  RuntimeProbe.swift
//  BreakDumper
//
//  Independent check of the Objective-C runtime. Reads objc_getClassList
//  directly, with no filters, no grouping and no model building. If this
//  returns zero while the app shows zero classes, the problem is the process
//  (not jailbroken / wrong install). If it returns thousands, the problem is
//  the summary pipeline.
//

import Foundation
import ObjectiveC

struct RuntimeProbeResult: Equatable {
    let rawCount: Int
    let returnedCount: Int
    let names: [String]
    let withImage: Int
}

enum RuntimeProbe {
    static func run(limit: Int = 40) -> RuntimeProbeResult {
        let raw = Int(objc_getClassList(nil, 0))
        BootLogger.log("PROBE objc_getClassList(nil,0) = \(raw)")
        guard raw > 0 else {
            return RuntimeProbeResult(rawCount: 0, returnedCount: 0,
                                      names: [], withImage: 0)
        }

        let buffer = UnsafeMutablePointer<AnyClass>.allocate(capacity: raw)
        defer { buffer.deallocate() }
        let real = Int(objc_getClassList(
            AutoreleasingUnsafeMutablePointer<AnyClass>(buffer), Int32(raw)
        ))
        BootLogger.log("PROBE returned \(real) classes")

        var names: [String] = []
        var withImage = 0
        for i in 0..<real {
            let cls = buffer[i]
            let name = NSStringFromClass(cls)
            if class_getImageName(cls) != nil { withImage += 1 }
            if i < limit { names.append(name.isEmpty ? "<anonymous>" : name) }
        }
        BootLogger.log("PROBE first: \(names.prefix(8).joined(separator: ", "))")
        return RuntimeProbeResult(rawCount: raw, returnedCount: real,
                                  names: names, withImage: withImage)
    }
}

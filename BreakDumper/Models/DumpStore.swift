//
//  DumpStore.swift
//  BreakDumper
//
//  Observable state for the app: scan results, framework groups, filtering.
//  Scanning runs off the main thread; results are published back on main.
//

import Foundation
import SwiftUI

@MainActor
final class DumpStore: ObservableObject {

    @Published private(set) var classes: [ClassDump] = []
    @Published private(set) var frameworks: [FrameworkDump] = []
    @Published private(set) var isScanning = false
    @Published private(set) var lastScan: Date?
    @Published var includeSystem = true
    @Published var errorText: String?

    var totalMethods: Int {
        classes.reduce(0) { $0 + $1.methodCount }
    }

    var systemCount: Int { classes.filter { $0.isSystem }.count }
    var userCount: Int { classes.filter { !$0.isSystem }.count }

    func rescan() {
        guard !isScanning else { return }
        isScanning = true
        let includeSystem = self.includeSystem

        Task.detached(priority: .userInitiated) {
            let scanned = RuntimeScanner.scan(includeSystem: includeSystem)
            let grouped = RuntimeScanner.group(scanned)
            await MainActor.run {
                self.classes = scanned
                self.frameworks = grouped
                self.isScanning = false
                self.lastScan = Date()
            }
        }
    }

    func applySystemFilter() {
        rescan()
    }

    func classByID(_ name: String) -> ClassDump? {
        classes.first { $0.name == name }
    }

    func jsonFile() -> URL? {
        do {
            let snap = Exporter.snapshot(from: classes, frameworks: frameworks, includeSystem: includeSystem)
            return try Exporter.jsonURL(for: snap)
        } catch {
            errorText = error.localizedDescription
            return nil
        }
    }

    func headersFolder() -> URL? {
        do {
            return try HeaderGenerator.writeAll(classes)
        } catch {
            errorText = error.localizedDescription
            return nil
        }
    }
}

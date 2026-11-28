//
//  DumpStore.swift
//  BreakDumper
//
//  Holds lightweight class summaries for the UI, and loads full per-class
//  detail on demand (with a small cache). Scanning is off the main thread.
//
//  Auto-scan at launch can be disabled from Settings without a rebuild:
//  Defaults key `bd.autoScan`. If the app ever dies again, boot.log in
//  Documents holds the exact stage that failed.
//

import Foundation
import SwiftUI

@MainActor
final class DumpStore: ObservableObject {

    @Published private(set) var summaries: [ClassSummary] = []
    @Published private(set) var frameworks: [FrameworkSummary] = []
    @Published private(set) var isScanning = false
    @Published private(set) var lastScan: Date?
    @Published private(set) var isExporting = false
    @Published private(set) var memberResults: [MemberMatch] = []
    @Published private(set) var isDeepSearching = false
    @Published private(set) var deepProgress: Double = 0
    @Published var includeSystem = true
    @Published var errorText: String?

    @Published var autoScanEnabled: Bool = DumpStore.storedAutoScan {
        didSet { UserDefaults.standard.set(autoScanEnabled, forKey: "bd.autoScan") }
    }

    private static var storedAutoScan: Bool {
        let defaults = UserDefaults.standard
        let version = defaults.string(forKey: "bd.autoScanVersion") ?? ""
        if version != "2" {
            defaults.set(true, forKey: "bd.autoScan")
            defaults.set("2", forKey: "bd.autoScanVersion")
            BootLogger.log("AUTOSCAN reset to ON for schema v2")
            return true
        }
        return defaults.object(forKey: "bd.autoScan") as? Bool ?? true
    }

    private var detailCache: [String: ClassDump] = [:]

    var totalClasses: Int { summaries.count }
    var totalMethods: Int { summaries.reduce(0) { $0 + $1.methodCount } }
    var systemCount: Int { summaries.filter { $0.isSystem }.count }
    var userCount: Int { summaries.filter { !$0.isSystem }.count }

    init() {
        BootLogger.log("STORE init | autoScan=\(autoScanEnabled)")
    }

    // MARK: - Launch scan

    func scanOnLaunchIfNeeded() {
        BootLogger.log("LAUNCH task fired | summaries=\(summaries.count)")
        guard autoScanEnabled else {
            BootLogger.log("LAUNCH auto-scan disabled by user")
            return
        }
        guard summaries.isEmpty else {
            BootLogger.log("LAUNCH summaries already present, skip")
            return
        }
        // Yield one runloop turn so the first frame paints before the scan.
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            self?.rescan()
        }
    }

    // MARK: - Scan

    func rescan() {
        guard !isScanning else {
            BootLogger.log("SCAN skipped | already scanning")
            return
        }
        isScanning = true
        errorText = nil
        let includeSystem = self.includeSystem
        BootLogger.log("SCAN dispatched")

        let store = self
        Task.detached(priority: .userInitiated) {
            let scanned = RuntimeScanner.scanSummaries(includeSystem: includeSystem)
            let grouped = RuntimeScanner.groupSummaries(scanned)
            await MainActor.run {
                store.summaries = scanned
                store.frameworks = grouped
                store.detailCache.removeAll(keepingCapacity: true)
                store.isScanning = false
                store.lastScan = Date()
                BootLogger.log("SCAN published | \(scanned.count) classes")
            }
        }
    }

    /// Force a fresh scan even if a previous scan was interrupted or the
    /// auto-scan preference was turned off in an earlier build.
    func forceRescan() {
        BootLogger.log("SCAN forced by user")
        isScanning = false
        summaries = []
        frameworks = []
        detailCache.removeAll(keepingCapacity: true)
        rescan()
    }

    // MARK: - Detail (lazy)

    func cachedDetail(for name: String) -> ClassDump? {
        detailCache[name]
    }

    func loadDetail(for name: String) async -> ClassDump? {
        if let cached = detailCache[name] { return cached }
        let dump = await Task.detached(priority: .userInitiated) {
            RuntimeScanner.detail(for: name)
        }.value
        if let dump { detailCache[name] = dump }
        return dump
    }

    // MARK: - Deep member search

    func deepSearch(query: String) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !isDeepSearching else { return }
        isDeepSearching = true
        deepProgress = 0
        memberResults = []
        let summaries = self.summaries

        let store = self
        Task.detached(priority: .userInitiated) {
            let results = RuntimeScanner.searchMembers(query: q, summaries: summaries) { done, total in
                Task { @MainActor in
                    store.deepProgress = total > 0 ? Double(done) / Double(total) : 0
                }
            }
            await MainActor.run {
                store.memberResults = results
                store.deepProgress = 1
                store.isDeepSearching = false
            }
        }
    }

    // MARK: - Export

    func exportJSONL() -> URL? {
        do {
            return try Exporter.writeJSONL(
                summaries: summaries,
                includeSystem: includeSystem
            )
        } catch {
            BootLogger.log("EXPORT jsonl failed | \(error.localizedDescription)")
            errorText = error.localizedDescription
            return nil
        }
    }

    func headersFolder() -> URL? {
        do {
            return try HeaderGenerator.writeAll(names: summaries.map(\.name))
        } catch {
            BootLogger.log("EXPORT headers failed | \(error.localizedDescription)")
            errorText = error.localizedDescription
            return nil
        }
    }
}

//
//  DumpStore.swift
//  BreakDumper
//
//  Holds lightweight class summaries for the UI, and loads full per-class
//  detail on demand (with a small cache). Scanning is off the main thread.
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

    private var detailCache: [String: ClassDump] = [:]

    var totalClasses: Int { summaries.count }
    var totalMethods: Int {
        summaries.reduce(0) { $0 + $1.methodCount }
    }
    var systemCount: Int { summaries.filter { $0.isSystem }.count }
    var userCount: Int { summaries.filter { !$0.isSystem }.count }

    // MARK: - Scan

    func rescan() {
        guard !isScanning else { return }
        isScanning = true
        let includeSystem = self.includeSystem

        Task.detached(priority: .userInitiated) {
            let scanned = RuntimeScanner.scanSummaries(includeSystem: includeSystem)
            let grouped = RuntimeScanner.groupSummaries(scanned)
            await MainActor.run {
                self.summaries = scanned
                self.frameworks = grouped
                self.detailCache.removeAll(keepingCapacity: true)
                self.isScanning = false
                self.lastScan = Date()
            }
        }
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

    // MARK: - Export

    func deepSearch(query: String) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !isDeepSearching else { return }
        isDeepSearching = true
        deepProgress = 0
        memberResults = []
        let summaries = self.summaries

        Task.detached(priority: .userInitiated) {
            let results = RuntimeScanner.searchMembers(query: q, summaries: summaries) { done, total in
                Task { @MainActor [weak self] in
                    self?.deepProgress = total > 0 ? Double(done) / Double(total) : 0
                }
            }
            await MainActor.run {
                self.memberResults = results
                self.deepProgress = 1
                self.isDeepSearching = false
            }
        }
    }

    func exportJSONL() -> URL? {
        do {
            return try Exporter.writeJSONL(
                summaries: summaries,
                includeSystem: includeSystem
            )
        } catch {
            errorText = error.localizedDescription
            return nil
        }
    }

    func headersFolder() -> URL? {
        do {
            return try HeaderGenerator.writeAll(names: summaries.map(\.name))
        } catch {
            errorText = error.localizedDescription
            return nil
        }
    }
}

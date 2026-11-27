//
//  StatsView.swift
//  BreakDumper
//
//  Snapshot stats, filter control, and streaming export (JSONL + headers).
//  Exports run off the main thread with flat memory (one class at a time).
//

import SwiftUI

struct StatsView: View {
    @EnvironmentObject private var store: DumpStore

    @State private var shareItems: [Any] = []
    @State private var showShare = false
    @State private var busy = false

    var body: some View {
        NavigationStack {
            List {
                Section("Runtime") {
                    metric("Classes", "\(store.totalClasses)")
                    metric("Methods", "\(store.totalMethods)")
                    metric("Frameworks", "\(store.frameworks.count)")
                    metric("System classes", "\(store.systemCount)")
                    metric("User classes", "\(store.userCount)")
                }

                Section("Device") {
                    metric("Model", Exporter.deviceModel())
                    metric("iOS", Exporter.deviceOS())
                    if let last = store.lastScan {
                        metric("Last scan", last.formatted(date: .omitted, time: .standard))
                    }
                }

                Section("Filter") {
                    Toggle("Include system classes", isOn: $store.includeSystem)
                        .onChange(of: store.includeSystem) { _ in store.rescan() }
                    Toggle("Scan on launch", isOn: $store.autoScanEnabled)
                    Button {
                        store.rescan()
                    } label: {
                        Label("Rescan runtime", systemImage: "arrow.clockwise")
                    }
                    .disabled(store.isScanning)
                }

                Section("Diagnostics") {
                    NavigationLink {
                        DiagnosticsView()
                    } label: {
                        Label("Diagnostic log", systemImage: "doc.text.magnifyingglass")
                    }
                    Text("boot.log in Documents survives a crash. Share it if the app closes again.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Section("Export") {
                    Button {
                        exportJSONL()
                    } label: {
                        Label("Export full dump (JSONL)", systemImage: "curlybraces")
                    }
                    .disabled(busy || store.summaries.isEmpty)

                    Button {
                        exportHeaders()
                    } label: {
                        Label("Export headers (.h bundle)", systemImage: "doc.text")
                    }
                    .disabled(busy || store.summaries.isEmpty)
                }

                if let err = store.errorText {
                    Section("Error") {
                        Text(err).foregroundStyle(.red).font(.caption)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Stats")
            .overlay {
                if busy {
                    ProgressView("Exporting…")
                        .padding()
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .sheet(isPresented: $showShare) {
                ActivityView(items: shareItems)
            }
        }
    }

    private func metric(_ label: String, _ value: String) -> some View {
        LabeledContent(label) {
            Text(value).font(.system(.subheadline, design: .monospaced))
        }
    }

    private func exportJSONL() {
        busy = true
        let summaries = store.summaries
        let includeSystem = store.includeSystem
        Task {
            let url = await Task.detached(priority: .userInitiated) {
                try? Exporter.writeJSONL(summaries: summaries, includeSystem: includeSystem)
            }.value
            busy = false
            if let url {
                shareItems = [url]
                showShare = true
            }
        }
    }

    private func exportHeaders() {
        busy = true
        let names = store.summaries.map(\.name)
        Task {
            let dir = await Task.detached(priority: .userInitiated) {
                try? HeaderGenerator.writeAll(names: names)
            }.value
            busy = false
            if let dir {
                shareItems = [dir]
                showShare = true
            }
        }
    }
}

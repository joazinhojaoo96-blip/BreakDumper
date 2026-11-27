//
//  StatsView.swift
//  BreakDumper
//
//  Snapshot stats, filter control, and export (JSON + headers folder).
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
                    metric("Classes", "\(store.classes.count)")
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
                    Button {
                        store.rescan()
                    } label: {
                        Label("Rescan runtime", systemImage: "arrow.clockwise")
                    }
                    .disabled(store.isScanning)
                }

                Section("Export") {
                    Button {
                        exportJSON()
                    } label: {
                        Label("Export full dump (JSON)", systemImage: "curlybraces")
                    }
                    .disabled(busy || store.classes.isEmpty)

                    Button {
                        exportHeaders()
                    } label: {
                        Label("Export headers (.h bundle)", systemImage: "doc.text")
                    }
                    .disabled(busy || store.classes.isEmpty)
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

    private func exportJSON() {
        busy = true
        let store = self.store
        Task { @MainActor in
            if let url = store.jsonFile() {
                shareItems = [url]
                showShare = true
            }
            busy = false
        }
    }

    private func exportHeaders() {
        busy = true
        let store = self.store
        Task { @MainActor in
            if let dir = store.headersFolder() {
                shareItems = [dir]
                showShare = true
            }
            busy = false
        }
    }
}

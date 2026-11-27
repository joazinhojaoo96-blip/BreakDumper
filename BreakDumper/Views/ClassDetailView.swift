//
//  ClassDetailView.swift
//  BreakDumper
//
//  Detail for one class. The row summary is shown instantly; the heavy
//  fields (ivars/properties/methods/protocols) load lazily on demand.
//

import SwiftUI

struct ClassDetailView: View {
    let summary: ClassSummary

    @EnvironmentObject private var store: DumpStore
    @State private var detail: ClassDump?
    @State private var isLoading = true
    @State private var segment: Segment = .info
    @State private var showHeader = false

    enum Segment: String, CaseIterable, Identifiable {
        case info = "Info"
        case ivars = "Ivars"
        case methods = "Methods"
        case props = "Props"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Section", selection: $segment) {
                ForEach(Segment.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 8)

            List {
                switch segment {
                case .info: infoSection
                case .ivars: ivarsSection
                case .methods: methodsSection
                case .props: propsSection
                }
            }
            .listStyle(.insetGrouped)
        }
        .navigationTitle(summary.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { showHeader = true } label: {
                    Image(systemName: "chevron.left.forwardslash.chevron.right")
                }
                .disabled(detail == nil)
            }
        }
        .sheet(isPresented: $showHeader) {
            if let detail {
                NavigationStack {
                    HeaderView(cls: detail)
                }
                .presentationDetents([.large])
            }
        }
        .task(id: summary.name) {
            isLoading = true
            detail = await store.loadDetail(for: summary.name)
            isLoading = false
        }
    }

    // MARK: Sections

    @ViewBuilder private var infoSection: some View {
        Section("Overview") {
            LabeledContent("Class", value: summary.name)
            LabeledContent("Superclass", value: summary.superclassName ?? "root")
            LabeledContent("Image", value: summary.bundleName)
            LabeledContent("Methods", value: "\(summary.methodCount)")
            LabeledContent("Source", value: summary.isSystem ? "System" : "User")
            if let detail {
                LabeledContent("Instance size", value: "\(detail.instanceSize) bytes")
            }
        }

        Section("Superclass chain") {
            ForEach(Array(chain.enumerated()), id: \.offset) { idx, name in
                HStack {
                    Text(String(repeating: "  ", count: idx))
                    Image(systemName: "arrow.turn.down.right")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(name)
                        .font(.system(.subheadline, design: .monospaced))
                        .foregroundStyle(name == summary.name ? Color.cyan : Color.primary)
                }
            }
        }

        if let detail, !detail.protocols.isEmpty {
            Section("Protocols") {
                ForEach(detail.protocols) { p in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.name).font(.system(.subheadline, design: .monospaced))
                        if !p.inherited.isEmpty {
                            Text(p.inherited.joined(separator: ", "))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }

        Section("Image path") {
            Text(summary.imagePath)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }

        if isLoading {
            Section {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Loading detail…").foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder private var ivarsSection: some View {
        if let detail {
            if detail.ivars.isEmpty {
                Section { Text("No instance variables.").foregroundStyle(.secondary) }
            } else {
                Section("Instance variables (\(detail.ivars.count))") {
                    ForEach(detail.ivars) { iv in
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(iv.cType) \(iv.name)")
                                .font(.system(.subheadline, design: .monospaced))
                            Text("offset \(iv.offset) · \(iv.typeEncoding)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                }
            }
        } else {
            loadingSection
        }
    }

    @ViewBuilder private var methodsSection: some View {
        if let detail {
            if !detail.instanceMethods.isEmpty {
                Section("Instance methods (\(detail.instanceMethods.count))") {
                    ForEach(detail.instanceMethods) { m in
                        MethodRow(m: m)
                    }
                }
            }
            if !detail.classMethods.isEmpty {
                Section("Class methods (\(detail.classMethods.count))") {
                    ForEach(detail.classMethods) { m in
                        MethodRow(m: m)
                    }
                }
            }
            if detail.methodCount == 0 {
                Section { Text("No methods.").foregroundStyle(.secondary) }
            }
        } else {
            loadingSection
        }
    }

    @ViewBuilder private var propsSection: some View {
        if let detail {
            if detail.properties.isEmpty {
                Section { Text("No properties.").foregroundStyle(.secondary) }
            } else {
                Section("Properties (\(detail.properties.count))") {
                    ForEach(detail.properties) { p in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(p.cType)
                                .font(.system(.subheadline, design: .monospaced))
                            Text(p.attributes)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                }
            }
        } else {
            loadingSection
        }
    }

    @ViewBuilder private var loadingSection: some View {
        Section {
            HStack(spacing: 10) {
                ProgressView()
                Text("Loading…").foregroundStyle(.secondary)
            }
        }
    }

    private var runtimeChain: [String] {
        RuntimeBridge.superclassChain(of: summary.name)
    }

    private var chain: [String] {
        detail?.superclassChain ?? runtimeChain
    }
}

private struct MethodRow: View {
    let m: MethodDump

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("\(m.isClassMethod ? "+" : "-") \(m.selector)")
                .font(.system(.subheadline, design: .monospaced))
            Text(m.signature)
                .font(.caption2)
                .foregroundStyle(.cyan.opacity(0.9))
                .textSelection(.enabled)
            Text(m.imp)
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .padding(.vertical, 1)
    }
}

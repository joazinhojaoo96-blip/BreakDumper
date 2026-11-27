//
//  ClassDetailView.swift
//  BreakDumper
//
//  Full detail for a single class: metadata, superclass chain, protocols,
//  ivars, properties, and both method lists. Header export lives here.
//

import SwiftUI

struct ClassDetailView: View {
    let cls: ClassDump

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
        .navigationTitle(cls.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { showHeader = true } label: {
                    Image(systemName: "chevron.left.forwardslash.chevron.right")
                }
            }
        }
        .sheet(isPresented: $showHeader) {
            NavigationStack {
                HeaderView(cls: cls)
            }
            .presentationDetents([.large])
        }
    }

    // MARK: Sections

    @ViewBuilder private var infoSection: some View {
        Section("Overview") {
            LabeledContent("Class", value: cls.name)
            LabeledContent("Superclass", value: cls.superclassName ?? "root")
            LabeledContent("Image", value: cls.bundleName)
            LabeledContent("Instance size", value: "\(cls.instanceSize) bytes")
            LabeledContent("Methods", value: "\(cls.methodCount)")
            LabeledContent("Source", value: cls.isSystem ? "System" : "User")
        }

        Section("Superclass chain") {
            ForEach(Array(cls.superclassChain.enumerated()), id: \.offset) { idx, name in
                HStack {
                    Text(String(repeating: "  ", count: idx))
                    Image(systemName: "arrow.turn.down.right")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(name)
                        .font(.system(.subheadline, design: .monospaced))
                        .foregroundStyle(name == cls.name ? Color.cyan : Color.primary)
                }
            }
        }

        if !cls.protocols.isEmpty {
            Section("Protocols") {
                ForEach(cls.protocols) { p in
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
            Text(cls.imagePath)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
    }

    @ViewBuilder private var ivarsSection: some View {
        if cls.ivars.isEmpty {
            Section { Text("No instance variables.").foregroundStyle(.secondary) }
        } else {
            Section("Instance variables (\(cls.ivars.count))") {
                ForEach(cls.ivars) { iv in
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
    }

    @ViewBuilder private var methodsSection: some View {
        if !cls.instanceMethods.isEmpty {
            Section("Instance methods (\(cls.instanceMethods.count))") {
                ForEach(cls.instanceMethods) { m in
                    MethodRow(m: m)
                }
            }
        }
        if !cls.classMethods.isEmpty {
            Section("Class methods (\(cls.classMethods.count))") {
                ForEach(cls.classMethods) { m in
                    MethodRow(m: m)
                }
            }
        }
        if cls.methodCount == 0 {
            Section { Text("No methods.").foregroundStyle(.secondary) }
        }
    }

    @ViewBuilder private var propsSection: some View {
        if cls.properties.isEmpty {
            Section { Text("No properties.").foregroundStyle(.secondary) }
        } else {
            Section("Properties (\(cls.properties.count))") {
                ForEach(cls.properties) { p in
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

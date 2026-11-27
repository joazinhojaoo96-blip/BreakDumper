//
//  ContentView.swift
//  BreakDumper
//
//  Root tab shell. Operates on lightweight ClassSummary rows; full detail is
//  loaded lazily in ClassDetailView.
//

import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: DumpStore

    var body: some View {
        TabView {
            FrameworksView()
                .tabItem { Label("Frameworks", systemImage: "square.stack.3d.up") }

            AllClassesView()
                .tabItem { Label("Classes", systemImage: "list.bullet.rectangle") }

            MemberSearchView()
                .tabItem { Label("Members", systemImage: "magnifyingglass") }

            StatsView()
                .tabItem { Label("Stats", systemImage: "chart.bar.xaxis") }
        }
        .tint(.cyan)
        .task {
            if store.summaries.isEmpty {
                store.rescan()
            }
        }
    }
}

// MARK: - Frameworks

struct FrameworksView: View {
    @EnvironmentObject private var store: DumpStore
    @State private var query = ""

    private var filtered: [FrameworkSummary] {
        guard !query.isEmpty else { return store.frameworks }
        let q = query.lowercased()
        return store.frameworks.filter { $0.displayName.lowercased().contains(q) }
    }

    var body: some View {
        NavigationStack {
            List(filtered) { fw in
                NavigationLink {
                    ClassListView(title: fw.displayName, classes: fw.classes)
                } label: {
                    FrameworkRow(fw: fw)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Frameworks")
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always))
            .overlay { scanningOverlay }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { store.rescan() } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(store.isScanning)
                }
            }
        }
    }

    @ViewBuilder private var scanningOverlay: some View {
        if store.isScanning {
            ProgressView("Scanning runtime…")
                .padding()
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
        }
    }
}

private struct FrameworkRow: View {
    let fw: FrameworkSummary

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: fw.isSystem ? "shippingbox.fill" : "app.badge.fill")
                .font(.title3)
                .foregroundStyle(fw.isSystem ? Color.cyan : Color.green)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(fw.displayName)
                    .font(.headline)
                Text(fw.imagePath)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Text("\(fw.classes.count)")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - All classes (search)

struct AllClassesView: View {
    @EnvironmentObject private var store: DumpStore
    @State private var query = ""

    private var results: [ClassSummary] {
        guard !query.isEmpty else { return store.summaries }
        let q = query.lowercased()
        return store.summaries.filter { $0.name.lowercased().contains(q) }
    }

    var body: some View {
        NavigationStack {
            List(results) { cls in
                NavigationLink {
                    ClassDetailView(summary: cls)
                } label: {
                    ClassRow(cls: cls)
                }
            }
            .listStyle(.plain)
            .navigationTitle("Classes")
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always))
            .overlay {
                if store.isScanning {
                    ProgressView().padding()
                } else if results.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "eye.slash")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("No classes").font(.headline)
                        Text("Adjust your search or rescan.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

struct ClassRow: View {
    let cls: ClassSummary

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: cls.isSystem ? "lock.shield" : "lock.open")
                .foregroundStyle(cls.isSystem ? Color.secondary : Color.green)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(cls.name)
                    .font(.system(.subheadline, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(cls.bundleName)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(cls.methodCount)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 1)
    }
}

// MARK: - Per-framework class list

struct ClassListView: View {
    let title: String
    let classes: [ClassSummary]
    @State private var query = ""

    private var results: [ClassSummary] {
        guard !query.isEmpty else { return classes }
        let q = query.lowercased()
        return classes.filter { $0.name.lowercased().contains(q) }
    }

    var body: some View {
        List(results) { cls in
            NavigationLink {
                ClassDetailView(summary: cls)
            } label: {
                ClassRow(cls: cls)
            }
        }
        .listStyle(.plain)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query)
    }
}

#Preview {
    ContentView().environmentObject(DumpStore())
}

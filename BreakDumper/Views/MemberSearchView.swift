//
//  MemberSearchView.swift
//  BreakDumper
//
//  Deep search across every class's members (selectors, ivars, properties,
//  protocols). Runs streaming with progress; memory stays flat.
//

import SwiftUI

struct MemberSearchView: View {
    @EnvironmentObject private var store: DumpStore
    @State private var query = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    TextField("selector, ivar, property…", text: $query)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .onSubmit(run)
                    Button("Search", action: run)
                        .buttonStyle(.borderedProminent)
                        .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty || store.isDeepSearching)
                }
                .padding(.horizontal)
                .padding(.vertical, 8)

                if store.isDeepSearching {
                    ProgressView(value: store.deepProgress)
                        .padding(.horizontal)
                    Text("Scanning runtime…")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 4)
                }

                List(store.memberResults) { m in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(m.kind)
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.cyan.opacity(0.2), in: Capsule())
                            Text(m.className)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Text(m.name)
                            .font(.system(.subheadline, design: .monospaced))
                        if !m.detail.isEmpty {
                            Text(m.detail)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .listStyle(.plain)
                .overlay {
                    if store.memberResults.isEmpty && !store.isDeepSearching {
                        VStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .font(.largeTitle)
                                .foregroundStyle(.secondary)
                            Text("Deep member search").font(.headline)
                            Text("Type a selector or ivar and hit Search.\nScans every class, streams matches.")
                                .font(.caption)
                                .multilineTextAlignment(.center)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Members")
        }
    }

    private func run() {
        store.deepSearch(query: query)
    }
}

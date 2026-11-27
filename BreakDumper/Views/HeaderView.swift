//
//  HeaderView.swift
//  BreakDumper
//
//  Renders and shares the generated @interface header for one class.
//

import SwiftUI

struct HeaderView: View {
    let cls: ClassDump
    @Environment(\.dismiss) private var dismiss

    private var headerText: String { HeaderGenerator.header(for: cls) }
    @State private var showShare = false

    var body: some View {
        ScrollView {
            Text(headerText)
                .font(.system(.caption, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .textSelection(.enabled)
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .navigationTitle("\(cls.name).h")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button("Done") { dismiss() }
            }
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button {
                    UIPasteboard.general.string = headerText
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                Button {
                    showShare = true
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
        .sheet(isPresented: $showShare) {
            ActivityView(items: [headerText])
        }
    }
}

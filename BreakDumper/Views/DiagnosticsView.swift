//
//  DiagnosticsView.swift
//  BreakDumper
//
//  Reads Documents/boot.log straight off the device. No Xcode required.
//  If the app dies again, the last line before the crash names the stage.
//

import SwiftUI
import UIKit

struct DiagnosticsView: View {
    @EnvironmentObject private var store: DumpStore
    @State private var logText = BootLogger.read()
    @State private var shareItems: [Any] = []

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button {
                    logText = BootLogger.read()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)

                Button {
                    shareItems = [BootLogger.logURL]
                    showShare = true
                } label: {
                    Label("Share log", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.bordered)

                Button(role: .destructive) {
                    BootLogger.clear()
                    logText = BootLogger.read()
                } label: {
                    Label("Clear", systemImage: "trash")
                }
                .buttonStyle(.bordered)
            }
            .padding(.horizontal)
            .padding(.vertical, 8)

            ScrollView {
                Text(logText)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding()
            }
        }
        .navigationTitle("Diagnostic log")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showShare) {
            ActivityView(items: shareItems)
        }
    }

    @State private var showShare = false
}

#Preview {
    NavigationStack { DiagnosticsView().environmentObject(DumpStore()) }
}

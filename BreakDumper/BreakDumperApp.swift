//
//  BreakDumperApp.swift
//  BreakDumper
//
//  Entry point. Installs crash logging before anything else runs, then boots
//  the runtime scanner store and presents the main UI.
//

import SwiftUI

@main
struct BreakDumperApp: App {
    @StateObject private var store = DumpStore()

    init() {
        BootLogger.install()
        BootLogger.log("APP init")
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .onAppear { BootLogger.log("WINDOW appeared") }
        }
    }
}

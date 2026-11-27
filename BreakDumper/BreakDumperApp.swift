//
//  BreakDumperApp.swift
//  BreakDumper
//
//  Entry point. Boots the runtime scanner store and presents the main UI.
//

import SwiftUI

@main
struct BreakDumperApp: App {
    @StateObject private var store = DumpStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
        }
    }
}

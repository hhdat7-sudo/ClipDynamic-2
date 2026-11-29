// ClipDynamicApp.swift
// ClipDynamic — App entry point
// iOS 18.0

import SwiftUI
import SwiftData

@main
struct ClipDynamicApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(for: ClipboardItem.self)
    }
}

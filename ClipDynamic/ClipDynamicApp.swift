// ClipDynamicApp.swift
// Entry point — bỏ SwiftData cho nhẹ và tránh migration lỗi.

import SwiftUI

@main
struct ClipDynamicApp: App {

    @StateObject private var store = ClipStorage.shared
    @StateObject private var island = IslandManager.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(island)
                .overlay(alignment: .top) {
                    BannerHost()
                }
        }
    }
}

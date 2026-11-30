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
                // Bản 1.11: thông báo trạng thái chuyển xuống ĐÁY màn hình
                .overlay(alignment: .bottom) {
                    BannerHost()
                }
        }
    }
}

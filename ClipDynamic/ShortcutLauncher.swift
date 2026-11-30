// ShortcutLauncher.swift
// Ô lối tắt: gán ứng dụng bất kỳ vào từng ô vuông trên màn hình chính.
//
// Mỗi ô lưu: tên hiển thị, URL scheme, emoji, màu.
// Bấm ô -> mở thẳng ứng dụng đó.

import Foundation
import SwiftUI
import UIKit

// MARK: - Model

struct ShortcutTarget: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var slot: Int
    var title: String
    var urlString: String
    var emoji: String
    var tintHex: String
}

struct AppPreset: Identifiable, Hashable {
    /// Dùng chính scheme làm id cho chắc chắn không trùng.
    var id: String { scheme }
    let title: String
    let scheme: String
    let emoji: String
    let tintHex: String
}

// MARK: - Danh sách ứng dụng có sẵn

enum AppCatalog {

    static let presets: [AppPreset] = [
        AppPreset(title: "Zalo",       scheme: "zalo://",             emoji: "💬", tintHex: "0068FF"),
        AppPreset(title: "Messenger",  scheme: "fb-messenger://",     emoji: "💬", tintHex: "0084FF"),
        AppPreset(title: "Facebook",   scheme: "fb://",               emoji: "📘", tintHex: "1877F2"),
        AppPreset(title: "Instagram",  scheme: "instagram://",        emoji: "📸", tintHex: "E1306C"),
        AppPreset(title: "TikTok",     scheme: "snssdk1128://",       emoji: "🎵", tintHex: "FF0050"),
        AppPreset(title: "Telegram",   scheme: "tg://",               emoji: "✈️", tintHex: "229ED9"),
        AppPreset(title: "YouTube",    scheme: "youtube://",          emoji: "▶️", tintHex: "FF0000"),
        AppPreset(title: "Gmail",      scheme: "googlegmail://",      emoji: "✉️", tintHex: "EA4335"),
        AppPreset(title: "Chrome",     scheme: "googlechrome://",     emoji: "🌐", tintHex: "4285F4"),
        AppPreset(title: "Ảnh",        scheme: "photos-redirect://",  emoji: "🖼️", tintHex: "FF9500"),
        AppPreset(title: "Ghi chú",    scheme: "mobilenotes://",      emoji: "📝", tintHex: "FFC800"),
        AppPreset(title: "Tệp",        scheme: "shareddocuments://",  emoji: "📂", tintHex: "0A84FF"),
        AppPreset(title: "Spotify",    scheme: "spotify://",          emoji: "🎧", tintHex: "1DB954"),
        AppPreset(title: "Nhạc",       scheme: "music://",            emoji: "🎼", tintHex: "FA243C"),
        AppPreset(title: "Bản đồ",     scheme: "maps://",             emoji: "🗺️", tintHex: "34C759"),
        AppPreset(title: "Google Maps", scheme: "comgooglemaps://",   emoji: "📍", tintHex: "4285F4"),
        AppPreset(title: "WhatsApp",   scheme: "whatsapp://",         emoji: "💚", tintHex: "25D366"),
        AppPreset(title: "Viber",      scheme: "viber://",            emoji: "📞", tintHex: "7360F2"),
        AppPreset(title: "LINE",       scheme: "line://",             emoji: "💠", tintHex: "06C755"),
        AppPreset(title: "WeChat",     scheme: "weixin://",           emoji: "🟩", tintHex: "07C160"),
        AppPreset(title: "Shopee",     scheme: "shopeevn://",         emoji: "🛍️", tintHex: "EE4D2D"),
        AppPreset(title: "Lazada",     scheme: "lazada://",           emoji: "🛒", tintHex: "0F156D"),
        AppPreset(title: "Grab",       scheme: "grab://",             emoji: "🚗", tintHex: "00B14F"),
        AppPreset(title: "Discord",    scheme: "discord://",          emoji: "🎮", tintHex: "5865F2"),
        AppPreset(title: "X",          scheme: "twitter://",          emoji: "🐦", tintHex: "2F3336"),
        AppPreset(title: "Threads",    scheme: "barcelona://",        emoji: "🧵", tintHex: "3A3A3C"),
        AppPreset(title: "LinkedIn",   scheme: "linkedin://",         emoji: "💼", tintHex: "0A66C2"),
        AppPreset(title: "Netflix",    scheme: "nflx://",             emoji: "🎬", tintHex: "E50914"),
        AppPreset(title: "Drive",      scheme: "googledrive://",      emoji: "📁", tintHex: "0F9D58"),
        AppPreset(title: "Outlook",    scheme: "ms-outlook://",       emoji: "📧", tintHex: "0078D4"),
        AppPreset(title: "Phím tắt",   scheme: "shortcuts://",        emoji: "⚡", tintHex: "8E44AD"),
        AppPreset(title: "Tin nhắn",   scheme: "sms://",              emoji: "💌", tintHex: "34C759"),
        AppPreset(title: "Trình duyệt", scheme: "https://",           emoji: "🧭", tintHex: "0A84FF")
    ]
}

// MARK: - Store

@MainActor
final class ShortcutStore: ObservableObject {

    static let shared = ShortcutStore()

    @Published private(set) var targets: [ShortcutTarget] = []

    private let defaultsKey = "shortcutTargets.v2"

    private init() {
        load()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let list = try? JSONDecoder().decode([ShortcutTarget].self, from: data) else { return }
        targets = list
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(targets) else { return }
        UserDefaults.standard.set(data, forKey: defaultsKey)
    }

    func target(slot: Int) -> ShortcutTarget? {
        targets.first { $0.slot == slot }
    }

    func assign(_ target: ShortcutTarget) {
        targets.removeAll { $0.slot == target.slot }
        targets.append(target)
        targets.sort { $0.slot < $1.slot }
        persist()
    }

    func clear(slot: Int) {
        targets.removeAll { $0.slot == slot }
        persist()
    }

    func clearAll() {
        targets.removeAll()
        persist()
    }

    /// Trả về false khi iOS không mở được URL (app chưa cài / scheme sai).
    func open(_ target: ShortcutTarget, completion: @escaping (Bool) -> Void) {
        let raw = target.urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, let url = URL(string: raw) else {
            completion(false)
            return
        }
        UIApplication.shared.open(url, options: [:]) { ok in
            DispatchQueue.main.async { completion(ok) }
        }
    }

    func isInstalled(_ schemeURL: String) -> Bool {
        let raw = schemeURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, let url = URL(string: raw) else { return false }
        return UIApplication.shared.canOpenURL(url)
    }
}

// MARK: - Helpers

extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }

    init(hexString: String, fallback: UInt32 = 0x3A3A3C) {
        let cleaned = hexString.replacingOccurrences(of: "#", with: "").trimmed
        let value = UInt32(cleaned, radix: 16) ?? fallback
        self.init(hex: value)
    }
}

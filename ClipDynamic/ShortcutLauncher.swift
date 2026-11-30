// ShortcutLauncher.swift
// Ô lối tắt: gán ứng dụng bất kỳ vào từng ô vuông trên màn hình chính.
//
// BẢN 1.11:
//   • Danh mục mở rộng lên hơn 120 ứng dụng (thêm MoMo, ZaloPay, Be, Xanh SM,
//     ShopeeFood, Tiki, Sendo, Baemin, MyTV, FPT Play, VieON, Zing MP3, NCT,
//     ngân hàng Việt Nam, CapCut, Canva, Notion, Teams, Zoom…).
//   • Có ô tìm kiếm + tab "Trên máy" (chỉ hiện app thật sự cài trên máy).
//   • Vẫn giữ 2 đường dự phòng: tự nhập URL scheme, hoặc gán một Phím tắt.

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
    /// Nhóm để gom trong danh sách chọn.
    var group: String = "Khác"

    /// Scheme trần để hỏi iOS "app này có cài không" (bỏ :// và phần sau).
    var probeScheme: String {
        var s = scheme
        if let r = s.range(of: "://") { s = String(s[s.startIndex..<r.lowerBound]) }
        return s.lowercased()
    }
}

// MARK: - Danh mục ứng dụng

enum AppCatalog {

    static let presets: [AppPreset] = vn + social + tools + media + work + life

    // Nhóm 1 — ứng dụng Việt Nam / Đông Nam Á
    static let vn: [AppPreset] = [
        AppPreset(title: "Zalo",        scheme: "zalo://",        emoji: "💬", tintHex: "0068FF", group: "Việt Nam"),
        AppPreset(title: "ZaloPay",     scheme: "zalopay://",     emoji: "💳", tintHex: "0068FF", group: "Việt Nam"),
        AppPreset(title: "MoMo",        scheme: "momo://",        emoji: "👛", tintHex: "A50064", group: "Việt Nam"),
        AppPreset(title: "VNPAY",       scheme: "vnpay://",       emoji: "🏦", tintHex: "005BAA", group: "Việt Nam"),
        AppPreset(title: "Be",          scheme: "be://",          emoji: "🚕", tintHex: "1B9E4B", group: "Việt Nam"),
        AppPreset(title: "Xanh SM",     scheme: "xanhsm://",      emoji: "🚙", tintHex: "00C3A5", group: "Việt Nam"),
        AppPreset(title: "Grab",        scheme: "grab://",        emoji: "🚗", tintHex: "00B14F", group: "Việt Nam"),
        AppPreset(title: "Shopee",      scheme: "shopeevn://",    emoji: "🛍️", tintHex: "EE4D2D", group: "Việt Nam"),
        AppPreset(title: "ShopeeFood",  scheme: "shopeefood://",  emoji: "🍜", tintHex: "EE4D2D", group: "Việt Nam"),
        AppPreset(title: "Lazada",      scheme: "lazada://",      emoji: "🛒", tintHex: "0F156D", group: "Việt Nam"),
        AppPreset(title: "Tiki",        scheme: "tiki://",        emoji: "📦", tintHex: "1A94FF", group: "Việt Nam"),
        AppPreset(title: "Sendo",       scheme: "sendo://",       emoji: "🧺", tintHex: "F5222D", group: "Việt Nam"),
        AppPreset(title: "Baemin",      scheme: "baemin://",      emoji: "🍱", tintHex: "2AC1BC", group: "Việt Nam"),
        AppPreset(title: "MyTV",        scheme: "mytv://",        emoji: "📺", tintHex: "0066CC", group: "Việt Nam"),
        AppPreset(title: "FPT Play",    scheme: "fptplay://",     emoji: "📺", tintHex: "F26522", group: "Việt Nam"),
        AppPreset(title: "VieON",       scheme: "vieon://",       emoji: "🎬", tintHex: "0E4B8E", group: "Việt Nam"),
        AppPreset(title: "Galaxy Play", scheme: "galaxyplay://",  emoji: "🎥", tintHex: "0B3D91", group: "Việt Nam"),
        AppPreset(title: "Zing MP3",    scheme: "zingmp3://",     emoji: "🎵", tintHex: "0084FF", group: "Việt Nam"),
        AppPreset(title: "NhacCuaTui",  scheme: "nhaccuatui://",  emoji: "🎧", tintHex: "F15A24", group: "Việt Nam"),
        AppPreset(title: "Vietcombank", scheme: "vcbmb://",       emoji: "🏦", tintHex: "00703C", group: "Ngân hàng"),
        AppPreset(title: "Techcombank", scheme: "techcombank://", emoji: "🏦", tintHex: "E4002B", group: "Ngân hàng"),
        AppPreset(title: "BIDV",        scheme: "bidv://",        emoji: "🏦", tintHex: "0B5CAB", group: "Ngân hàng"),
        AppPreset(title: "MB Bank",     scheme: "mbmobile://",    emoji: "🏦", tintHex: "1B3A6B", group: "Ngân hàng"),
        AppPreset(title: "TPBank",      scheme: "tpbank://",      emoji: "🏦", tintHex: "8B1E3F", group: "Ngân hàng"),
        AppPreset(title: "VPBank",      scheme: "vpbank://",      emoji: "🏦", tintHex: "00A651", group: "Ngân hàng"),
        AppPreset(title: "ACB",         scheme: "acb://",         emoji: "🏦", tintHex: "00539F", group: "Ngân hàng"),
        AppPreset(title: "Sacombank",   scheme: "sacombank://",   emoji: "🏦", tintHex: "0055A5", group: "Ngân hàng"),
        AppPreset(title: "HDBank",      scheme: "hdbank://",      emoji: "🏦", tintHex: "0060A9", group: "Ngân hàng"),
        AppPreset(title: "VIB",         scheme: "vib://",         emoji: "🏦", tintHex: "0A2C6B", group: "Ngân hàng"),
        AppPreset(title: "Cake",        scheme: "cake://",        emoji: "🍰", tintHex: "F5A623", group: "Ngân hàng")
    ]

    // Nhóm 2 — mạng xã hội & chat
    static let social: [AppPreset] = [
        AppPreset(title: "Messenger",  scheme: "fb-messenger://", emoji: "💬", tintHex: "0084FF", group: "Mạng xã hội"),
        AppPreset(title: "Facebook",   scheme: "fb://",           emoji: "📘", tintHex: "1877F2", group: "Mạng xã hội"),
        AppPreset(title: "Instagram",  scheme: "instagram://",    emoji: "📸", tintHex: "E1306C", group: "Mạng xã hội"),
        AppPreset(title: "TikTok",     scheme: "snssdk1128://",   emoji: "🎵", tintHex: "FF0050", group: "Mạng xã hội"),
        AppPreset(title: "Threads",    scheme: "barcelona://",    emoji: "🧵", tintHex: "3A3A3C", group: "Mạng xã hội"),
        AppPreset(title: "X",          scheme: "twitter://",      emoji: "🐦", tintHex: "2F3336", group: "Mạng xã hội"),
        AppPreset(title: "Telegram",   scheme: "tg://",           emoji: "✈️", tintHex: "229ED9", group: "Mạng xã hội"),
        AppPreset(title: "WhatsApp",   scheme: "whatsapp://",     emoji: "💚", tintHex: "25D366", group: "Mạng xã hội"),
        AppPreset(title: "Viber",      scheme: "viber://",        emoji: "📞", tintHex: "7360F2", group: "Mạng xã hội"),
        AppPreset(title: "LINE",       scheme: "line://",         emoji: "💠", tintHex: "06C755", group: "Mạng xã hội"),
        AppPreset(title: "WeChat",     scheme: "weixin://",       emoji: "🟩", tintHex: "07C160", group: "Mạng xã hội"),
        AppPreset(title: "Discord",    scheme: "discord://",      emoji: "🎮", tintHex: "5865F2", group: "Mạng xã hội"),
        AppPreset(title: "Reddit",     scheme: "reddit://",       emoji: "👽", tintHex: "FF4500", group: "Mạng xã hội"),
        AppPreset(title: "Snapchat",   scheme: "snapchat://",     emoji: "👻", tintHex: "FFFC00", group: "Mạng xã hội"),
        AppPreset(title: "Pinterest",  scheme: "pinterest://",    emoji: "📌", tintHex: "E60023", group: "Mạng xã hội"),
        AppPreset(title: "LinkedIn",   scheme: "linkedin://",     emoji: "💼", tintHex: "0A66C2", group: "Mạng xã hội"),
        AppPreset(title: "Tumblr",     scheme: "tumblr://",       emoji: "🌀", tintHex: "36465D", group: "Mạng xã hội"),
        AppPreset(title: "Twitch",     scheme: "tv.twitch://",    emoji: "🟣", tintHex: "9146FF", group: "Mạng xã hội"),
        AppPreset(title: "Skype",      scheme: "skype://",        emoji: "☎️", tintHex: "00AFF0", group: "Mạng xã hội"),
        AppPreset(title: "Signal",     scheme: "sgnl://",         emoji: "🔒", tintHex: "3A76F0", group: "Mạng xã hội"),
        AppPreset(title: "KakaoTalk",  scheme: "kakaotalk://",    emoji: "🟡", tintHex: "FEE500", group: "Mạng xã hội"),
        AppPreset(title: "Slack",      scheme: "slack://",        emoji: "💬", tintHex: "4A154B", group: "Mạng xã hội"),
        AppPreset(title: "Teams",      scheme: "msteams://",      emoji: "👥", tintHex: "6264A7", group: "Mạng xã hội"),
        AppPreset(title: "Zoom",       scheme: "zoomus://",       emoji: "📹", tintHex: "2D8CFF", group: "Mạng xã hội")
    ]

    // Nhóm 3 — hệ thống & tiện ích
    static let tools: [AppPreset] = [
        AppPreset(title: "Ảnh",        scheme: "photos-redirect://", emoji: "🖼️", tintHex: "FF9500", group: "Tiện ích"),
        AppPreset(title: "Camera",     scheme: "camera://",          emoji: "📷", tintHex: "8E8E93", group: "Tiện ích"),
        AppPreset(title: "Ghi chú",    scheme: "mobilenotes://",     emoji: "📝", tintHex: "FFC800", group: "Tiện ích"),
        AppPreset(title: "Tệp",        scheme: "shareddocuments://", emoji: "📂", tintHex: "0A84FF", group: "Tiện ích"),
        AppPreset(title: "Phím tắt",   scheme: "shortcuts://",       emoji: "⚡", tintHex: "8E44AD", group: "Tiện ích"),
        AppPreset(title: "Tin nhắn",   scheme: "sms://",             emoji: "💌", tintHex: "34C759", group: "Tiện ích"),
        AppPreset(title: "Điện thoại", scheme: "tel://",             emoji: "📞", tintHex: "34C759", group: "Tiện ích"),
        AppPreset(title: "Mail",       scheme: "message://",         emoji: "✉️", tintHex: "1C7FF2", group: "Tiện ích"),
        AppPreset(title: "Lịch",       scheme: "calshow://",         emoji: "📅", tintHex: "FF3B30", group: "Tiện ích"),
        AppPreset(title: "Sức khoẻ",   scheme: "x-apple-health://",  emoji: "❤️", tintHex: "FF2D55", group: "Tiện ích"),
        AppPreset(title: "Cài đặt",    scheme: "App-prefs://",       emoji: "⚙️", tintHex: "636366", group: "Tiện ích"),
        AppPreset(title: "App Store",  scheme: "itms-apps://",       emoji: "🛍️", tintHex: "0A84FF", group: "Tiện ích"),
        AppPreset(title: "Safari",     scheme: "https://",           emoji: "🧭", tintHex: "0A84FF", group: "Tiện ích"),
        AppPreset(title: "Chrome",     scheme: "googlechrome://",    emoji: "🌐", tintHex: "4285F4", group: "Tiện ích"),
        AppPreset(title: "Firefox",    scheme: "firefox://",         emoji: "🦊", tintHex: "FF7139", group: "Tiện ích"),
        AppPreset(title: "Edge",       scheme: "microsoft-edge://",  emoji: "🌊", tintHex: "0078D7", group: "Tiện ích"),
        AppPreset(title: "Cốc Cốc",    scheme: "cococ://",           emoji: "🐱", tintHex: "00B1CC", group: "Tiện ích"),
        AppPreset(title: "Bản đồ",     scheme: "maps://",            emoji: "🗺️", tintHex: "34C759", group: "Tiện ích"),
        AppPreset(title: "Google Maps", scheme: "comgooglemaps://",  emoji: "📍", tintHex: "4285F4", group: "Tiện ích"),
        AppPreset(title: "Waze",       scheme: "waze://",            emoji: "🚙", tintHex: "33CCFF", group: "Tiện ích"),
        AppPreset(title: "Đồng hồ",    scheme: "clock-alarm://",     emoji: "⏰", tintHex: "FF9500", group: "Tiện ích"),
        AppPreset(title: "Ghi âm",     scheme: "audionotes://",      emoji: "🎙️", tintHex: "FF3B30", group: "Tiện ích")
    ]

    // Nhóm 4 — giải trí & ảnh
    static let media: [AppPreset] = [
        AppPreset(title: "YouTube",    scheme: "youtube://",      emoji: "▶️", tintHex: "FF0000", group: "Giải trí"),
        AppPreset(title: "YouTube Music", scheme: "youtubemusic://", emoji: "🎵", tintHex: "FF0000", group: "Giải trí"),
        AppPreset(title: "Spotify",    scheme: "spotify://",      emoji: "🎧", tintHex: "1DB954", group: "Giải trí"),
        AppPreset(title: "Nhạc",       scheme: "music://",        emoji: "🎼", tintHex: "FA243C", group: "Giải trí"),
        AppPreset(title: "Netflix",    scheme: "nflx://",         emoji: "🎬", tintHex: "E50914", group: "Giải trí"),
        AppPreset(title: "Apple TV",   scheme: "videos://",       emoji: "📺", tintHex: "1C1C1E", group: "Giải trí"),
        AppPreset(title: "Podcasts",   scheme: "podcasts://",     emoji: "🎙️", tintHex: "9B4FF7", group: "Giải trí"),
        AppPreset(title: "Sách",       scheme: "ibooks://",       emoji: "📚", tintHex: "FF9500", group: "Giải trí"),
        AppPreset(title: "CapCut",     scheme: "capcut://",       emoji: "✂️", tintHex: "000000", group: "Giải trí"),
        AppPreset(title: "Canva",      scheme: "canva://",        emoji: "🎨", tintHex: "00C4CC", group: "Giải trí"),
        AppPreset(title: "PicsArt",    scheme: "picsart://",      emoji: "🖌️", tintHex: "C209C1", group: "Giải trí"),
        AppPreset(title: "Lightroom",  scheme: "lightroom://",    emoji: "🌅", tintHex: "31A8FF", group: "Giải trí"),
        AppPreset(title: "Snapseed",   scheme: "snapseed://",     emoji: "📷", tintHex: "34A853", group: "Giải trí"),
        AppPreset(title: "VSCO",       scheme: "vsco://",         emoji: "🖤", tintHex: "000000", group: "Giải trí"),
        AppPreset(title: "Google Photos", scheme: "googlephotos://", emoji: "🌈", tintHex: "4285F4", group: "Giải trí"),
        AppPreset(title: "Steam",      scheme: "steam://",        emoji: "🎮", tintHex: "171A21", group: "Giải trí"),
        AppPreset(title: "Roblox",     scheme: "roblox://",       emoji: "🧱", tintHex: "E2231A", group: "Giải trí")
    ]

    // Nhóm 5 — công việc
    static let work: [AppPreset] = [
        AppPreset(title: "Gmail",      scheme: "googlegmail://",  emoji: "✉️", tintHex: "EA4335", group: "Công việc"),
        AppPreset(title: "Outlook",    scheme: "ms-outlook://",   emoji: "📧", tintHex: "0078D4", group: "Công việc"),
        AppPreset(title: "Spark",      scheme: "readdle-spark://", emoji: "📨", tintHex: "E8574A", group: "Công việc"),
        AppPreset(title: "Drive",      scheme: "googledrive://",  emoji: "📁", tintHex: "0F9D58", group: "Công việc"),
        AppPreset(title: "Dropbox",    scheme: "dbapi-2://",      emoji: "🗂️", tintHex: "0061FF", group: "Công việc"),
        AppPreset(title: "Docs",       scheme: "googledocs://",   emoji: "📄", tintHex: "4285F4", group: "Công việc"),
        AppPreset(title: "Sheets",     scheme: "googlesheets://", emoji: "📊", tintHex: "0F9D58", group: "Công việc"),
        AppPreset(title: "Notion",     scheme: "notion://",       emoji: "🗒️", tintHex: "2F3437", group: "Công việc"),
        AppPreset(title: "Google Keep", scheme: "keep://",        emoji: "💡", tintHex: "FFBB00", group: "Công việc"),
        AppPreset(title: "Evernote",   scheme: "evernote://",     emoji: "🐘", tintHex: "2DBE60", group: "Công việc"),
        AppPreset(title: "Trello",     scheme: "trello://",       emoji: "📋", tintHex: "0079BF", group: "Công việc"),
        AppPreset(title: "Todoist",    scheme: "todoist://",      emoji: "✅", tintHex: "E44332", group: "Công việc"),
        AppPreset(title: "Pages",      scheme: "pages://",        emoji: "📃", tintHex: "FF9500", group: "Công việc"),
        AppPreset(title: "Numbers",    scheme: "numbers://",      emoji: "📈", tintHex: "34C759", group: "Công việc"),
        AppPreset(title: "Keynote",    scheme: "keynote://",      emoji: "📽️", tintHex: "0A84FF", group: "Công việc"),
        AppPreset(title: "Word",       scheme: "ms-word://",      emoji: "📝", tintHex: "2B579A", group: "Công việc"),
        AppPreset(title: "Excel",      scheme: "ms-excel://",     emoji: "📗", tintHex: "217346", group: "Công việc"),
        AppPreset(title: "PowerPoint", scheme: "ms-powerpoint://", emoji: "📙", tintHex: "D24726", group: "Công việc"),
        AppPreset(title: "OneNote",    scheme: "onenote://",      emoji: "🗓️", tintHex: "7719AA", group: "Công việc"),
        AppPreset(title: "Google Meet", scheme: "gmeet://",       emoji: "🎥", tintHex: "00897B", group: "Công việc")
    ]

    // Nhóm 6 — mua sắm & du lịch & đời sống
    static let life: [AppPreset] = [
        AppPreset(title: "Amazon",     scheme: "com.amazon.mobile.shopping://", emoji: "📦", tintHex: "FF9900", group: "Đời sống"),
        AppPreset(title: "AliExpress", scheme: "aliexpress://",   emoji: "🛒", tintHex: "E62E04", group: "Đời sống"),
        AppPreset(title: "eBay",       scheme: "ebay://",         emoji: "🏷️", tintHex: "E53238", group: "Đời sống"),
        AppPreset(title: "Shein",      scheme: "shein://",        emoji: "👗", tintHex: "000000", group: "Đời sống"),
        AppPreset(title: "Temu",       scheme: "temu://",         emoji: "🧧", tintHex: "FB7701", group: "Đời sống"),
        AppPreset(title: "Booking",    scheme: "booking://",      emoji: "🛎️", tintHex: "003580", group: "Đời sống"),
        AppPreset(title: "Agoda",      scheme: "agoda://",        emoji: "🏨", tintHex: "5392F9", group: "Đời sống"),
        AppPreset(title: "Traveloka",  scheme: "traveloka://",    emoji: "✈️", tintHex: "017EFF", group: "Đời sống"),
        AppPreset(title: "Airbnb",     scheme: "airbnb://",       emoji: "🏠", tintHex: "FF5A5F", group: "Đời sống"),
        AppPreset(title: "Gojek",      scheme: "gojek://",        emoji: "🏍️", tintHex: "00AA13", group: "Đời sống"),
        AppPreset(title: "KFC",        scheme: "kfc://",          emoji: "🍗", tintHex: "C8102E", group: "Đời sống")
    ]

    /// Có sẵn trong Info.plist › LSApplicationQueriesSchemes hay không.
    /// iOS chỉ cho phép hỏi canOpenURL với tối đa 50 scheme đã khai báo,
    /// nên tab "Trên máy" chỉ dò được những app nằm trong danh sách này.
    static let probeWhitelist: Set<String> = [
        "zalo", "zalopay", "momo", "vnpay", "be", "xanhsm", "grab", "shopeevn",
        "shopeefood", "lazada", "tiki", "sendo", "baemin", "mytv", "fptplay",
        "vieon", "zingmp3", "nhaccuatui",
        "fb", "fb-messenger", "instagram", "snssdk1128", "barcelona", "twitter",
        "tg", "whatsapp", "viber", "line", "weixin", "discord",
        "photos-redirect", "mobilenotes", "shareddocuments", "shortcuts", "sms",
        "googlechrome", "maps", "comgooglemaps",
        "youtube", "spotify", "music", "nflx", "capcut", "canva",
        "googlegmail", "ms-outlook", "googledrive", "notion", "msteams"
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

    /// Dò nhanh danh mục: app nào thật sự cài trên máy.
    /// Chỉ dò được scheme đã khai báo trong LSApplicationQueriesSchemes (tối đa 50).
    func detectInstalled() -> Set<String> {
        var found: Set<String> = []
        for preset in AppCatalog.presets {
            guard AppCatalog.probeWhitelist.contains(preset.probeScheme) else { continue }
            if isInstalled(preset.scheme) { found.insert(preset.id) }
        }
        return found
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

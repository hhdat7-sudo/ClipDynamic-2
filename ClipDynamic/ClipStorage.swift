// ClipStorage.swift
// Lưu clipboard — JSON + file ảnh, KHÔNG dùng CoreData/SwiftData cho nhẹ.

import Foundation
import UIKit
import Combine
import CryptoKit

struct ClipEntry: Codable, Identifiable, Hashable {
    var id: String
    var kind: String        // "text" | "image"
    var text: String?
    var fileName: String?   // ảnh: Documents/img/<fileName>
    var sha: String
    var createdAt: Date

    var isImage: Bool { kind == "image" }

    /// Chữ hiển thị ngắn gọn trên Dynamic Island
    var preview: String {
        if isImage { return "Ảnh" }
        let t = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let one = t.replacingOccurrences(of: "\n", with: " ")
        return one.count > 90 ? String(one.prefix(90)) + "…" : one
    }
}

@MainActor
final class ClipStorage: ObservableObject {

    static let shared = ClipStorage()

    /// Mới nhất ở index 0
    @Published private(set) var items: [ClipEntry] = []

    private let fm = FileManager.default

    private var root: URL {
        fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    private var imgDir: URL { root.appendingPathComponent("img", isDirectory: true) }
    private var fileURL: URL { root.appendingPathComponent("clips.json") }

    private init() {
        try? fm.createDirectory(at: imgDir, withIntermediateDirectories: true)
        load()
    }

    // MARK: - Load / Save

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let list = try? JSONDecoder().decode([ClipEntry].self, from: data) else { return }
        items = list
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    // MARK: - Đọc clipboard

    /// Đọc clipboard hiện tại. Trả về true nếu CÓ item mới được thêm.
    @discardableResult
    func captureFromPasteboard() -> Bool {
        let pb = UIPasteboard.general

        // hasStrings / hasImages KHÔNG làm iOS hiện bảng "Cho phép dán".
        // Chỉ khi thật sự có nội dung mới thì mới đọc -> hạn chế làm phiền.
        guard pb.hasStrings || pb.hasImages || pb.hasURLs else { return false }

        if pb.hasImages, let image = pb.image {
            return insertImage(image)
        }
        if pb.hasStrings, let s = pb.string, !s.isEmpty {
            return insertText(s)
        }
        if pb.hasURLs, let u = pb.url?.absoluteString {
            return insertText(u)
        }
        return false
    }

    @discardableResult
    private func insertText(_ text: String) -> Bool {
        let sha = Self.sha256(Data(text.utf8))
        if items.first?.sha == sha { return false }   // copy lại đúng cái vừa copy -> bỏ

        let entry = ClipEntry(
            id: UUID().uuidString,
            kind: "text",
            text: text,
            fileName: nil,
            sha: sha,
            createdAt: Date()
        )
        items.insert(entry, at: 0)
        persist()
        return true
    }

    @discardableResult
    private func insertImage(_ image: UIImage) -> Bool {
        guard let small = Self.downscale(image),
              let data = small.jpegData(compressionQuality: 0.72) else { return false }

        let sha = Self.sha256(data)
        if items.first?.sha == sha { return false }

        let id = UUID().uuidString
        let name = "\(id).jpg"
        let url = imgDir.appendingPathComponent(name)
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            return false
        }

        let entry = ClipEntry(
            id: id,
            kind: "image",
            text: nil,
            fileName: name,
            sha: sha,
            createdAt: Date()
        )
        items.insert(entry, at: 0)
        persist()
        return true
    }

    // MARK: - Xoá theo thời gian

    /// retentionDays: 1 = 24 giờ, 7 = 7 ngày, 0 = giữ mãi
    func purgeExpired(retentionDays: Int) {
        guard retentionDays > 0 else { return }
        let cutoff = Date().addingTimeInterval(-Double(retentionDays) * 86_400)

        let expired = items.filter { $0.createdAt < cutoff }
        guard !expired.isEmpty else { return }

        for e in expired { removeImageFile(e) }
        items.removeAll { $0.createdAt < cutoff }
        persist()
    }

    // MARK: - Xoá thủ công

    func delete(_ entry: ClipEntry) {
        removeImageFile(entry)
        items.removeAll { $0.id == entry.id }
        persist()
    }

    func clearAll() {
        for e in items { removeImageFile(e) }
        items.removeAll()
        persist()
    }

    private func removeImageFile(_ e: ClipEntry) {
        guard let name = e.fileName else { return }
        try? fm.removeItem(at: imgDir.appendingPathComponent(name))
    }

    // MARK: - Copy ngược lại vào clipboard

    func copyToPasteboard(_ entry: ClipEntry) {
        if entry.isImage,
           let name = entry.fileName,
           let img = UIImage(contentsOfFile: imgDir.appendingPathComponent(name).path) {
            UIPasteboard.general.image = img
        } else if let t = entry.text {
            UIPasteboard.general.string = t
        }
        // Bỏ qua thay đổi do chính app gây ra
        PasteboardWatcher.shared.syncChangeCount()
    }

    func image(for entry: ClipEntry) -> UIImage? {
        guard let name = entry.fileName else { return nil }
        return UIImage(contentsOfFile: imgDir.appendingPathComponent(name).path)
    }

    // MARK: - Helpers

    private static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func downscale(_ image: UIImage, maxSide: CGFloat = 1600) -> UIImage? {
        let w = image.size.width, h = image.size.height
        let longest = max(w, h)
        guard longest > 0 else { return image }
        guard longest > maxSide else { return image }

        let scale = maxSide / longest
        let size = CGSize(width: (w * scale).rounded(), height: (h * scale).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

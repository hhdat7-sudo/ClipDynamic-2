// ClipStorage.swift
// Lưu clipboard — JSON + file ảnh, KHÔNG dùng CoreData/SwiftData cho nhẹ.
//
// Bản 3 sửa mấy điểm so với bản 2:
//  - Đọc được ảnh từ nhiều nguồn (pb.image có thể nil -> pb.images.first)
//  - Copy lại nội dung cũ -> đưa lên đầu thay vì tạo mục trùng
//  - Trả về kết quả rõ ràng để watcher biết có nên cập nhật mốc changeCount

import Foundation
import UIKit
import Combine
import CryptoKit

/// Kết quả một lần đọc clipboard
enum CaptureOutcome {
    case added        // có nội dung mới -> đã lưu
    case duplicate    // trùng cái vừa lưu
    case empty        // clipboard trống thật
    case unreadable   // có nội dung nhưng iOS chưa cho đọc (chưa bấm "Cho phép dán")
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

    /// Đọc clipboard hiện tại.
    /// `hasStrings` / `hasImages` KHÔNG làm iOS hiện bảng "Cho phép dán";
    /// chỉ khi thật sự có nội dung mới thì mới đọc nội dung.
    @discardableResult
    func captureFromPasteboard(force: Bool = false) -> CaptureOutcome {
        let pb = UIPasteboard.general

        guard pb.hasStrings || pb.hasImages || pb.hasURLs else { return .empty }

        // 1. Ảnh (copy từ Photos / Safari / Zalo...)
        if pb.hasImages {
            if let image = pb.image ?? pb.images?.first {
                return insertImage(image) ? .added : .duplicate
            }
        }

        // 2. Chữ
        if pb.hasStrings {
            if let s = pb.string, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return insertText(s) ? .added : .duplicate
            }
            if let s = pb.strings?.first, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return insertText(s) ? .added : .duplicate
            }
        }

        // 3. Link
        if pb.hasURLs, let u = pb.url?.absoluteString, !u.isEmpty {
            return insertText(u) ? .added : .duplicate
        }

        // Có nội dung nhưng chưa đọc ra được -> để watcher thử lại, KHÔNG đóng dấu mốc
        return .unreadable
    }

    @discardableResult
    private func insertText(_ text: String) -> Bool {
        let sha = Self.sha256(Data(text.utf8))

        // Đã có nội dung này rồi -> đưa lên đầu, không tạo mục trùng
        if let idx = items.firstIndex(where: { $0.sha == sha }) {
            guard idx != 0 else { return false }
            var existing = items.remove(at: idx)
            existing.createdAt = Date()
            items.insert(existing, at: 0)
            persist()
            return true
        }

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

        if let idx = items.firstIndex(where: { $0.sha == sha }) {
            guard idx != 0 else { return false }
            var existing = items.remove(at: idx)
            existing.createdAt = Date()
            items.insert(existing, at: 0)
            persist()
            return true
        }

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

    /// Trả về false nếu mục hỏng (ảnh mất file / không có nội dung).
    @discardableResult
    func copyToPasteboard(_ entry: ClipEntry) -> Bool {
        var ok = false

        if entry.isImage,
           let name = entry.fileName,
           let img = UIImage(contentsOfFile: imgDir.appendingPathComponent(name).path) {
            UIPasteboard.general.image = img
            ok = true
        } else if let t = entry.text, !t.isEmpty {
            UIPasteboard.general.string = t
            ok = true
        }

        // Bỏ qua thay đổi do chính app gây ra
        if ok {
            PasteboardWatcher.shared.syncChangeCount()
        }
        return ok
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

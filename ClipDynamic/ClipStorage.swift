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

/// Một mục đã bị xoá khỏi bảng tạm — nằm trong Thùng rác, khôi phục lại được.
/// File ảnh KHÔNG bị xoá khi chuyển vào đây; chỉ xoá khi xoá vĩnh viễn / dọn thùng rác.
struct TrashEntry: Codable, Identifiable, Hashable {
    var id: String
    var kind: String
    var text: String?
    var fileName: String?
    var sha: String
    var createdAt: Date
    var deletedAt: Date

    var isImage: Bool { kind == "image" }

    var preview: String {
        if isImage { return "Ảnh" }
        let t = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let one = t.replacingOccurrences(of: "\n", with: " ")
        return one.count > 64 ? String(one.prefix(64)) + "…" : one
    }

    var asEntry: ClipEntry {
        ClipEntry(id: id, kind: kind, text: text, fileName: fileName, sha: sha, createdAt: createdAt)
    }
}

@MainActor
final class ClipStorage: ObservableObject {

    static let shared = ClipStorage()

    /// Mới nhất ở index 0
    @Published private(set) var items: [ClipEntry] = []

    /// Thùng rác — mục đã xoá, khôi phục được (mới nhất ở index 0)
    @Published private(set) var trash: [TrashEntry] = []

    private let fm = FileManager.default

    private var root: URL {
        fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    private var imgDir: URL { root.appendingPathComponent("img", isDirectory: true) }
    private var fileURL: URL { root.appendingPathComponent("clips.json") }
    private var trashURL: URL { root.appendingPathComponent("trash.json") }

    private init() {
        try? fm.createDirectory(at: imgDir, withIntermediateDirectories: true)
        load()
    }

    // MARK: - Load / Save

    private func load() {
        if let data = try? Data(contentsOf: fileURL),
           let list = try? JSONDecoder().decode([ClipEntry].self, from: data) {
            items = list
        }
        if let data = try? Data(contentsOf: trashURL),
           let list = try? JSONDecoder().decode([TrashEntry].self, from: data) {
            trash = list
        }
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    private func persistTrash() {
        guard let data = try? JSONEncoder().encode(trash) else { return }
        try? data.write(to: trashURL, options: .atomic)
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

    // MARK: - Xoá thủ công -> Thùng rác

    /// Xoá khỏi bảng tạm nhưng GIỮ LẠI trong thùng rác (file ảnh vẫn còn nguyên).
    func moveToTrash(_ entry: ClipEntry) {
        guard items.contains(where: { $0.id == entry.id }) else { return }

        items.removeAll { $0.id == entry.id }
        trash.removeAll { $0.id == entry.id }
        trash.insert(
            TrashEntry(
                id: entry.id,
                kind: entry.kind,
                text: entry.text,
                fileName: entry.fileName,
                sha: entry.sha,
                createdAt: entry.createdAt,
                deletedAt: Date()
            ),
            at: 0
        )
        persist()
        persistTrash()
    }

    /// Tên cũ — nay hiểu là "chuyển vào thùng rác", không mất dữ liệu.
    func delete(_ entry: ClipEntry) {
        moveToTrash(entry)
    }

    /// Khôi phục 1 mục từ thùng rác lên ĐẦU bảng tạm.
    @discardableResult
    func restore(_ t: TrashEntry) -> Bool {
        guard trash.contains(where: { $0.id == t.id }) else { return false }

        trash.removeAll { $0.id == t.id }

        var kept = t.asEntry
        kept.createdAt = Date()

        var rebuilt: [ClipEntry] = [kept]
        for e in items where e.id != kept.id {
            if e.sha == kept.sha {
                // Đã có bản trùng trong bảng tạm -> bỏ bản cũ cho khỏi lặp
                if e.fileName != kept.fileName { removeImageFile(e) }
            } else {
                rebuilt.append(e)
            }
        }
        items = rebuilt

        persist()
        persistTrash()
        return true
    }

    /// Xoá vĩnh viễn 1 mục trong thùng rác (xoá luôn file ảnh).
    func deletePermanently(_ t: TrashEntry) {
        if let name = t.fileName {
            try? fm.removeItem(at: imgDir.appendingPathComponent(name))
        }
        trash.removeAll { $0.id == t.id }
        persistTrash()
    }

    /// Dọn sạch thùng rác (xoá luôn file ảnh).
    func emptyTrash() {
        for t in trash {
            if let name = t.fileName {
                try? fm.removeItem(at: imgDir.appendingPathComponent(name))
            }
        }
        trash.removeAll()
        persistTrash()
    }

    /// "Xoá hết" — đưa toàn bộ vào thùng rác, vẫn khôi phục được.
    func clearAll() {
        guard !items.isEmpty else { return }

        let now = Date()
        let moved = items.map {
            TrashEntry(
                id: $0.id,
                kind: $0.kind,
                text: $0.text,
                fileName: $0.fileName,
                sha: $0.sha,
                createdAt: $0.createdAt,
                deletedAt: now
            )
        }
        let movedIDs = Set(moved.map { $0.id })
        trash = moved + trash.filter { !movedIDs.contains($0.id) }
        items.removeAll()

        persist()
        persistTrash()
    }

    /// Đưa 1 mục lên ĐẦU danh sách (dùng khi người dùng sao chép lại mục cũ).
    /// Bỏ mọi bản trùng sha để danh sách không bị lặp.
    private func promote(_ entry: ClipEntry) {
        guard let idx = items.firstIndex(where: { $0.id == entry.id }) else { return }

        var kept = items[idx]
        kept.createdAt = Date()

        var rebuilt: [ClipEntry] = [kept]
        for e in items where e.id != kept.id {
            if e.sha == kept.sha {
                if e.fileName != kept.fileName { removeImageFile(e) }
            } else {
                rebuilt.append(e)
            }
        }

        items = rebuilt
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
            // Sao chép lại một mục cũ -> mục đó nhảy lên ĐẦU danh sách,
            // vị trí cũ bị bỏ (không để hai dòng trùng nội dung).
            promote(entry)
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

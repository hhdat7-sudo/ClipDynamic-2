// ClipDynamicAttributes.swift
// SHARED — file này BẮT BUỘC có trong CẢ 2 TARGET:
//   1. ClipDynamic            (app chính)
//   2. ClipDynamicLiveActivity (extension)
// Thiếu 1 target -> "cannot find type 'ClipDynamicAttributes' in scope" -> build fail.

import Foundation
import ActivityKit

/// Một dòng hiển thị trong Dynamic Island.
/// Cố ý rất nhỏ: chỉ giữ chữ xem trước, KHÔNG nhét ảnh vào state
/// (ContentState của Live Activity bị giới hạn ~4KB).
struct ClipRow: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var kind: String        // "text" | "image"
    var preview: String

    var isImage: Bool { kind == "image" }
}

struct ClipDynamicAttributes: ActivityAttributes, Sendable {

    struct ContentState: Codable, Hashable, Sendable {
        var rows: [ClipRow] = []      // tối đa 3 cái mới nhất
        var total: Int = 0            // tổng số item đang lưu
        var lastCopiedID: String? = nil   // row vừa được sao chép từ đảo (để hiện ✓)
    }
}

extension Notification.Name {
    /// Bắn ra khi nút sao chép trên đảo động vừa ghi vào clipboard.
    /// Khai báo ở file shared nên cả app và extension đều dùng được.
    static let clipDynamicDidCopy = Notification.Name("ClipDynamicDidCopy")
}

/// Một mục trong bảng tạm.
/// Đặt ở file shared để cả extension cũng đọc được clips.json khi cần.
struct ClipEntry: Codable, Identifiable, Hashable, Sendable {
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
        return one.count > 64 ? String(one.prefix(64)) + "…" : one
    }
}

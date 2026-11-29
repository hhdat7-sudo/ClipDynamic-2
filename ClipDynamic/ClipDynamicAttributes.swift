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
        var rows: [ClipRow]     // tối đa 4 cái mới nhất
        var total: Int          // tổng số item đang lưu
    }
}

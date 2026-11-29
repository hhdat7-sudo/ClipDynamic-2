// ClipDynamicAttributes.swift
// ClipDynamic — ActivityAttributes dùng chung (SHARED)
//
// ⚠️ File này BẮT BUỘC phải được add vào CẢ 2 target:
//   1. ClipDynamic               (app chính — ContentView dùng Activity<ClipDynamicAttributes>)
//   2. ClipDynamicLiveActivity   (extension — widget đọc ContentState)
//
// Nếu chỉ add vào 1 target sẽ ra lỗi:
//   "cannot find type 'ClipDynamicAttributes' in scope"
//   -> emit module fail -> Archive fail -> exit code 65

import Foundation
import ActivityKit

struct ClipDynamicAttributes: ActivityAttributes, Sendable {

    public struct ContentState: Codable, Hashable, Sendable {
        var previewText: String
        var itemCount: Int
    }
}

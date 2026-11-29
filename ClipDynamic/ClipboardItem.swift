// ClipboardItem.swift
// ClipDynamic — Data model
// iOS 18.0, SwiftData

import Foundation
import SwiftData

@Model
final class ClipboardItem {
    var id: UUID
    var text: String?
    var imageData: Data?
    var createdAt: Date
    var type: String // "text" | "image"

    init(text: String) {
        self.id = UUID()
        self.text = text
        self.imageData = nil
        self.createdAt = Date()
        self.type = "text"
    }

    init(imageData: Data) {
        self.id = UUID()
        self.text = nil
        self.imageData = imageData
        self.createdAt = Date()
        self.type = "image"
    }
}
// ClipboardManager.swift
// ClipDynamic — Clipboard read + auto-delete logic
// iOS 18.0

import UIKit
import SwiftData

@MainActor
final class ClipboardManager: ObservableObject {
    static let shared = ClipboardManager()
    private var lastChangeCount: Int = UIPasteboard.general.changeCount

    // Đọc clipboard hiện tại, lưu nếu có nội dung mới
    func checkAndSave(context: ModelContext, retentionDays: Int) {
        let current = UIPasteboard.general.changeCount
        guard current != lastChangeCount else { return }
        lastChangeCount = current

        if let text = UIPasteboard.general.string, !text.isEmpty {
            let item = ClipboardItem(text: text)
            context.insert(item)
        } else if let image = UIPasteboard.general.image,
                  let data = image.jpegData(compressionQuality: 0.8) {
            let item = ClipboardItem(imageData: data)
            context.insert(item)
        }

        purgeExpired(context: context, retentionDays: retentionDays)
        try? context.save()
    }

    // Xoá item quá hạn
    func purgeExpired(context: ModelContext, retentionDays: Int) {
        guard retentionDays > 0 else { return } // 0 = giữ mãi
        let cutoff = Date().addingTimeInterval(-Double(retentionDays) * 86400)
        let descriptor = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.createdAt < cutoff }
        )
        if let expired = try? context.fetch(descriptor) {
            expired.forEach { context.delete($0) }
        }
    }

    // Copy item vào clipboard
    func copyToClipboard(_ item: ClipboardItem) {
        if let text = item.text {
            UIPasteboard.general.string = text
        } else if let data = item.imageData,
                  let image = UIImage(data: data) {
            UIPasteboard.general.image = image
        }
        lastChangeCount = UIPasteboard.general.changeCount
    }
}
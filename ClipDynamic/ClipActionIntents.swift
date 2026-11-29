// ClipActionIntents.swift
// SHARED — file này cũng phải nằm trong CẢ 2 TARGET.
//
// Vì sao: nút bấm trong Dynamic Island do extension vẽ, nhưng hành động
// do app thực hiện. `LiveActivityIntent` chạy trong process của APP
// -> đọc được clips.json và ghi được vào UIPasteboard.
// (Widget extension thì không được ghi vào pasteboard.)

import Foundation
import UIKit
import AppIntents
import ActivityKit

enum ClipActionBridge {

    /// Thư mục Documents của app (khi chạy trong process của app)
    static var documentsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static var imgDir: URL { documentsURL.appendingPathComponent("img", isDirectory: true) }
    static var jsonURL: URL { documentsURL.appendingPathComponent("clips.json") }

    static func allEntries() -> [ClipEntry] {
        guard let data = try? Data(contentsOf: jsonURL),
              let list = try? JSONDecoder().decode([ClipEntry].self, from: data) else { return [] }
        return list
    }

    static func entry(id: String) -> ClipEntry? {
        allEntries().first { $0.id == id }
    }

    /// Ghi nội dung vào clipboard. Trả về false nếu không tìm thấy mục.
    @MainActor
    @discardableResult
    static func copyToPasteboard(id: String) -> Bool {
        guard let e = entry(id: id) else { return false }

        if e.isImage, let name = e.fileName {
            let url = imgDir.appendingPathComponent(name)
            guard let img = UIImage(contentsOfFile: url.path) else { return false }
            UIPasteboard.general.image = img
        } else if let t = e.text, !t.isEmpty {
            UIPasteboard.general.string = t
        } else {
            return false
        }

        // Bỏ qua thay đổi do chính app gây ra -> không lưu lại thành mục mới
        UserDefaults.standard.set(UIPasteboard.general.changeCount, forKey: "lastChangeCount")
        UserDefaults.standard.set(true, forKey: "hasChangeBaseline")

        // Báo cho app biết để hiện thông báo + đổi thẻ trong cửa sổ PiP.
        // NotificationCenter có ở cả 2 target nên dòng này an toàn.
        NotificationCenter.default.post(
            name: .clipDynamicDidCopy,
            object: nil,
            userInfo: ["preview": e.isImage ? "Ảnh" : e.preview]
        )

        return true
    }

    /// Đánh dấu mục vừa copy để đảo hiện dấu ✓
    @MainActor
    static func markCopied(_ id: String) {
        for activity in Activity<ClipDynamicAttributes>.activities {
            var state = activity.content.state
            state.lastCopiedID = id
            Task {
                await activity.update(
                    ActivityContent(state: state, staleDate: nil)
                )
            }
        }
    }
}

/// Nút "sao chép" trên Dynamic Island / màn hình khoá.
struct CopyClipIntent: AppIntent, LiveActivityIntent {

    static var title: LocalizedStringResource = "Sao chép mục này"

    /// false = không mở app, chỉ copy ngầm.
    static var openAppWhenRun: Bool = false

    @Parameter(title: "ID")
    var itemID: String

    init() {}

    init(itemID: String) {
        self.itemID = itemID
    }

    func perform() async throws -> some IntentResult {
        let id = itemID
        await MainActor.run {
            if ClipActionBridge.copyToPasteboard(id: id) {
                ClipActionBridge.markCopied(id)
            }
        }
        return .result()
    }
}

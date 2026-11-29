// PasteboardWatcher.swift
// Theo dõi clipboard khi app đang mở.
//
// LỖI CỦA BẢN 2 (đây là lý do "ấn sao chép mà không lưu được"):
//   start() gọi syncChangeCount() -> mỗi lần app quay lại foreground là mốc
//   changeCount bị ghi đè bằng giá trị HIỆN TẠI, nên nội dung vừa copy ở app
//   khác bị nuốt mất, pollNow() sau đó thấy "không đổi" -> không lưu gì.
//
// BẢN 3:
//   - KHÔNG bao giờ ghi đè mốc khi start()
//   - Mốc changeCount lưu vào UserDefaults -> tắt app mở lại vẫn biết cái nào mới
//   - Chỉ cập nhật mốc khi đọc thành công (tránh mất nội dung khi iOS chặn dán)
//   - Có pollNow(force:) để nút "Dán ngay" đọc lại lập tức

import Foundation
import UIKit
import Combine

@MainActor
final class PasteboardWatcher: ObservableObject {

    static let shared = PasteboardWatcher()

    /// Gọi mỗi khi phát hiện clipboard có nội dung mới
    var onNewItem: ((Int) -> Void)?

    @Published private(set) var isRunning = false

    private var ticker: Task<Void, Never>?

    private let countKey = "lastChangeCount"
    private let baselineKey = "hasChangeBaseline"

    /// Đếm số lần đọc hụt (iOS chưa cho dán) để không hỏi lại mãi
    private var failCount = 0
    private var failAtChangeCount = -1

    private var hasBaseline: Bool { UserDefaults.standard.bool(forKey: baselineKey) }
    private var storedCount: Int { UserDefaults.standard.integer(forKey: countKey) }

    private init() {}

    // MARK: - Start / Stop

    func start(interval: TimeInterval = 0.5) {
        guard ticker == nil else { return }
        isRunning = true

        ticker = Task { @MainActor [weak self] in
            let nanos = UInt64(interval * 1_000_000_000)
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: nanos)
                guard !Task.isCancelled, let self else { return }
                self.pollNow()
            }
        }

        pollNow()
    }

    func stop() {
        ticker?.cancel()
        ticker = nil
        isRunning = false
    }

    /// Ghi nhớ mốc hiện tại — CHỈ dùng khi chính app vừa ghi vào clipboard.
    func syncChangeCount() {
        UserDefaults.standard.set(UIPasteboard.general.changeCount, forKey: countKey)
        UserDefaults.standard.set(true, forKey: baselineKey)
    }

    // MARK: - Poll

    func pollNow(force: Bool = false) {
        let current = UIPasteboard.general.changeCount

        if !force, hasBaseline, current == storedCount { return }

        let outcome = ClipStorage.shared.captureFromPasteboard(force: force)

        switch outcome {
        case .added:
            failCount = 0
            syncChangeCount()
            onNewItem?(ClipStorage.shared.items.count)

        case .duplicate, .empty:
            // Đọc xong rồi thì đóng dấu, khỏi quét lại liên tục
            failCount = 0
            syncChangeCount()

        case .unreadable:
            // iOS chưa cho đọc nội dung.
            //  - Ở nền (app bị treo / chưa cấp quyền dán): KHÔNG đóng dấu mốc,
            //    để khi quay lại app còn đọc được đúng nội dung đó.
            //  - Ở foreground: thử lại vài nhịp rồi mới bỏ qua, tránh hỏi "Cho phép dán" mãi.
            if UIApplication.shared.applicationState == .background {
                return
            }
            if failAtChangeCount != current {
                failAtChangeCount = current
                failCount = 0
            }
            failCount += 1
            if failCount >= 3 {
                failCount = 0
                syncChangeCount()
            }
        }
    }
}

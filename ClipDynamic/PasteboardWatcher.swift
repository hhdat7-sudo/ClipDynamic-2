// PasteboardWatcher.swift
// Theo dõi clipboard khi app đang mở.
//
// VÌ SAO PHẢI CÓ FILE NÀY:
// Bản cũ chỉ đọc clipboard đúng 1 lần trong .onAppear -> copy xong app không thấy gì.
// Ở đây chạy vòng lặp 0.4s + quét lại ngay khi app quay về foreground.

import Foundation
import UIKit
import Combine

@MainActor
final class PasteboardWatcher: ObservableObject {

    static let shared = PasteboardWatcher()

    /// Gọi mỗi khi phát hiện clipboard có nội dung mới
    var onNewItem: (() -> Void)?

    @Published private(set) var isRunning = false

    private var ticker: Task<Void, Never>?
    private var lastChangeCount = UIPasteboard.general.changeCount

    private init() {}

    // MARK: - Start / Stop

    func start(interval: TimeInterval = 0.4) {
        guard ticker == nil else { return }
        isRunning = true
        syncChangeCount()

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

    /// Đồng bộ mốc changeCount (dùng sau khi app tự ghi vào clipboard)
    func syncChangeCount() {
        lastChangeCount = UIPasteboard.general.changeCount
    }

    // MARK: - Poll

    func pollNow() {
        let current = UIPasteboard.general.changeCount
        guard current != lastChangeCount else { return }
        lastChangeCount = current

        if ClipStorage.shared.captureFromPasteboard() {
            onNewItem?()
        }
    }
}

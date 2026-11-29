// PasteboardWatcher.swift
// Theo dõi clipboard — bản 8.
//
// Vì sao bản 7 "copy mà không thấy thông báo, cũng không lưu":
//   1. Ở nền, iOS KHÔNG cho đọc nội dung bộ nhớ tạm (pb.string trả nil) nếu app
//      chưa được cấp quyền "Dán từ ứng dụng khác". Bản 7 gặp lỗi này thì im lặng
//      thử 3 nhịp rồi ĐÓNG DẤU mốc changeCount -> nội dung bị nuốt, không báo gì.
//   2. Không có thông báo nào được bắn ra khi việc đọc thất bại, nên người dùng
//      chỉ thấy "im ru".
//
// BẢN 8:
//   - Đóng dấu mốc CHỈ khi đã xử lý xong (thêm / trùng / rỗng). Đọc hụt thì
//     KHÔNG đóng dấu -> nội dung còn nguyên để lần sau đọc lại.
//   - Đọc hụt -> báo ngay cho ClipCoordinator (onUnreadable) để bắn thông báo
//     "Có nội dung mới" tức thì, đúng 1 lần cho mỗi lần copy.
//   - Có `pendingCount` + `needsPastePermission` để giao diện hiện trạng thái
//     và nút "Lưu nội dung đang chờ".
//   - Quay lại app / bấm thông báo -> capturePendingNow() đọc lại ngay.

import Foundation
import UIKit
import Combine

@MainActor
final class PasteboardWatcher: ObservableObject {

    static let shared = PasteboardWatcher()

    /// Có mục mới được lưu: (tổng số mục, mục mới nhất)
    var onNewItem: ((Int, ClipEntry?) -> Void)?

    /// Phát hiện nội dung mới nhưng iOS chưa cho đọc (chưa cấp quyền dán)
    var onUnreadable: ((Int) -> Void)?

    @Published private(set) var isRunning = false

    /// changeCount đang chờ đọc (0 = không có gì chờ)
    @Published private(set) var pendingCount = 0

    /// true = iOS đang chặn đọc -> cần bật "Dán từ ứng dụng khác"
    @Published private(set) var needsPastePermission = false

    @Published private(set) var lastCaptureAt: Date?

    private var ticker: Task<Void, Never>?

    private let countKey = "lastChangeCount"
    private let baselineKey = "hasChangeBaseline"

    /// changeCount đã bắn thông báo "có nội dung mới" rồi (tránh bắn lặp)
    private var notifiedCount = -1

    /// Lần đọc lại kế tiếp khi đang bị chặn (giãn nhịp cho đỡ tốn pin)
    private var nextReadAt = Date.distantPast

    /// changeCount đã thấy clipboard rỗng 1 lần (chờ xác nhận lần 2)
    private var emptyCount = -1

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
        pendingCount = 0
        needsPastePermission = false
        notifiedCount = -1
    }

    // MARK: - Poll

    /// Đọc lại ngay (mở app, bấm thông báo, bấm "Dán ngay").
    func capturePendingNow() {
        pollNow(force: true)
    }

    func pollNow(force: Bool = false) {
        let current = UIPasteboard.general.changeCount

        // Không có gì đổi và không có mục nào đang chờ -> thôi
        if !force, hasBaseline, current == storedCount, pendingCount == 0 { return }

        // Đang chờ quyền dán: chỉ thử lại mỗi 2 giây, khỏi quay vòng liên tục
        if !force, pendingCount != 0, Date() < nextReadAt { return }

        let outcome = ClipStorage.shared.captureFromPasteboard(force: force)

        switch outcome {

        case .added:
            pendingCount = 0
            needsPastePermission = false
            notifiedCount = -1
            lastCaptureAt = Date()
            emptyCount = -1
            syncChangeCount()
            onNewItem?(ClipStorage.shared.items.count, ClipStorage.shared.items.first)

        case .duplicate:
            // Đã xử lý xong nội dung này -> đóng dấu, khỏi quét lại
            pendingCount = 0
            needsPastePermission = false
            notifiedCount = -1
            syncChangeCount()

        case .empty:
            // Có thể bộ nhớ tạm vừa đổi mà nội dung chưa sẵn sàng -> xác nhận
            // lần thứ hai rồi mới bỏ, tránh nuốt mất lần copy.
            if emptyCount == current {
                pendingCount = 0
                needsPastePermission = false
                syncChangeCount()
            } else {
                emptyCount = current
                pendingCount = current
            }

        case .unreadable:
            // iOS chưa cho đọc. KHÔNG đóng dấu mốc.
            pendingCount = current
            needsPastePermission = true

            // Báo đúng 1 lần cho mỗi lần copy, để người dùng biết ngay
            nextReadAt = Date().addingTimeInterval(2)

            if current != notifiedCount {
                notifiedCount = current
                onUnreadable?(current)
            }
        }
    }
}

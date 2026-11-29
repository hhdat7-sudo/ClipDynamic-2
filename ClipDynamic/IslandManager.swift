// IslandManager.swift
// Quản lý Live Activity (Dynamic Island).
//
// Sửa so với bản 2:
//  - Nhận lại activity đang chạy sau khi app bị kill (bản 2 tạo mới -> đảo bị nhân đôi)
//  - Tự tạo lại activity khi activity cũ đã kết thúc (Live Activity tự hết hạn sau ~8h)
//  - Không update nếu state không đổi (đỡ hao pin)

import Foundation
import ActivityKit
import Combine
import UIKit

@MainActor
final class IslandManager: ObservableObject {

    static let shared = IslandManager()

    @Published private(set) var isLive = false
    @Published private(set) var lastError: String?

    private var activity: Activity<ClipDynamicAttributes>?
    private var lastState: ClipDynamicAttributes.ContentState?

    var isSupported: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    private init() {
        // Bắt lại activity còn sống (app vừa bị kill rồi mở lại)
        if let running = Activity<ClipDynamicAttributes>.activities.first {
            activity = running
            lastState = running.content.state
            isLive = running.activityState == .active
        }
    }

    // MARK: - Sync

    /// Gọi mỗi khi dữ liệu clipboard thay đổi
    func sync(items: [ClipEntry]) {
        guard isSupported else {
            lastError = "Bật Live Activities trong Cài đặt > ClipDynamic trước."
            return
        }

        let rows = items.prefix(3).map {
            ClipRow(id: $0.id, kind: $0.kind, preview: $0.preview)
        }

        var state = ClipDynamicAttributes.ContentState(rows: rows, total: items.count)
        // Giữ nguyên dấu ✓ vừa bấm nếu danh sách chưa đổi
        // (bản 5 bị lỗi: sync ngay sau khi copy làm dấu ✓ biến mất).
        if let previous = lastState, previous.rows == rows {
            state.lastCopiedID = previous.lastCopiedID
        }

        if let live = activity, live.activityState == .active {
            guard state != lastState else {
                isLive = true
                return
            }
            lastState = state
            Task { await live.update(.init(state: state, staleDate: nil)) }
            isLive = true
            lastError = nil
            return
        }

        // Activity cũ đã kết thúc / chưa có -> tạo mới
        if let old = activity {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
            activity = nil
        }

        // iOS không cho TẠO Live Activity mới khi app đang ở nền.
        // Đang ở nền thì giữ nguyên trạng thái, đợi quay lại app sẽ tạo.
        if UIApplication.shared.applicationState == .background {
            isLive = false
            return
        }

        do {
            let created = try Activity.request(
                attributes: ClipDynamicAttributes(),
                content: .init(state: state, staleDate: nil),
                pushType: nil
            )
            activity = created
            lastState = state
            isLive = true
            lastError = nil
        } catch {
            isLive = false
            lastError = "Không bật được đảo động. Kiểm tra Live Activities trong Cài đặt."
        }
    }

    // MARK: - End

    func end() {
        guard let a = activity else { return }
        Task { await a.end(nil, dismissalPolicy: .immediate) }
        activity = nil
        lastState = nil
        isLive = false
    }
}

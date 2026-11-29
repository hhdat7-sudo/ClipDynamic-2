// IslandManager.swift
// Quản lý Live Activity (Dynamic Island).
//
// Sửa so với bản cũ:
//  - Tự tạo lại activity khi activity cũ đã kết thúc (bản cũ giữ activity == nil mãi -> chết)
//  - Không update liên tục nếu state không đổi (đỡ hao pin)
//  - Báo lỗi ra UI thay vì im lặng

import Foundation
import ActivityKit
import Combine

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

    // MARK: - Sync

    /// Gọi mỗi khi dữ liệu clipboard thay đổi
    func sync(items: [ClipEntry]) {
        guard isSupported else {
            lastError = "Bật Live Activities trong Cài đặt > ClipDynamic trước."
            return
        }

        let rows = items.prefix(4).map {
            ClipRow(id: $0.id, kind: $0.kind, preview: $0.preview)
        }
        let state = ClipDynamicAttributes.ContentState(rows: Array(rows), total: items.count)

        if let live = activity, live.activityState == .active {
            guard state != lastState else { return }
            lastState = state
            Task {
                await live.update(.init(state: state, staleDate: nil))
            }
            isLive = true
            return
        }

        // Activity cũ đã kết thúc / chưa có -> tạo mới
        if let old = activity {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
            activity = nil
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

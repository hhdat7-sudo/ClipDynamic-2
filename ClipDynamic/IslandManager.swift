// IslandManager.swift
// Quản lý Live Activity (Dynamic Island).
//
// BẢN 9:
//  - Thêm cờ `isEnabled`: công tắc "Bật ClipDynamic" tắt là đảo động tắt theo.
//  - `markCopied(id:)` đánh dấu ✓ ngay trong state đang giữ (không bị sync ghi đè).
//  - `end()` kết thúc TẤT CẢ activity còn sót, không chỉ cái đang giữ.

import Foundation
import ActivityKit
import Combine
import UIKit

@MainActor
final class IslandManager: ObservableObject {

    static let shared = IslandManager()

    @Published private(set) var isLive = false
    @Published private(set) var lastError: String?

    /// Công tắc tổng. false = không tạo, không cập nhật, đảo động tắt hẳn.
    @Published private(set) var isEnabled = true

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

    // MARK: - Bật / tắt

    func setEnabled(_ on: Bool) {
        isEnabled = on
        if on {
            sync(items: ClipStorage.shared.items)
        } else {
            end()
            lastError = nil
        }
    }

    // MARK: - Sync

    /// Gọi mỗi khi dữ liệu clipboard thay đổi
    func sync(items: [ClipEntry]) {
        guard isEnabled else { return }

        guard isSupported else {
            lastError = "Bật Live Activities trong Cài đặt > ClipDynamic trước."
            return
        }

        let rows = items.prefix(3).map {
            ClipRow(id: $0.id, kind: $0.kind, preview: $0.preview)
        }

        var state = ClipDynamicAttributes.ContentState(rows: rows, total: items.count)
        // Giữ dấu ✓ nếu mục vừa copy vẫn còn trên đảo (bản 5 mất dấu vì sync ghi đè).
        if let previousID = lastState?.lastCopiedID,
           rows.contains(where: { $0.id == previousID }) {
            state.lastCopiedID = previousID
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

    /// Đánh dấu mục vừa copy để đảo hiện dấu ✓ ngay.
    func markCopied(_ id: String) {
        guard isEnabled else { return }
        guard var state = lastState else { return }
        guard state.lastCopiedID != id else { return }
        state.lastCopiedID = id
        lastState = state
        guard let live = activity, live.activityState == .active else { return }
        Task { await live.update(.init(state: state, staleDate: nil)) }
    }

    // MARK: - End

    func end() {
        for a in Activity<ClipDynamicAttributes>.activities {
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
        activity = nil
        lastState = nil
        isLive = false
    }
}

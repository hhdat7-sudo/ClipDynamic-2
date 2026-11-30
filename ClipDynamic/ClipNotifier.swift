// ClipNotifier.swift
// Thông báo + bộ điều phối chung — bản 8.
//
// Có 2 kiểu thông báo, tự chọn theo tình huống:
//   1. App đang mở  -> banner trượt từ trên xuống (không cần quyền gì).
//   2. App ở nền    -> notification hệ thống (cần quyền thông báo).
//
// BẢN 8 thêm:
//   - `detectedButBlocked()`: iOS chặn đọc bộ nhớ tạm ở nền -> vẫn bắn notification
//     NGAY khi phát hiện vừa copy ("Có nội dung mới — chạm để lưu").
//   - Notification có âm thanh + mở app qua clipdynamic://capture khi chạm.
//   - Theo dõi trạng thái quyền thông báo để giao diện hiện đúng và mở Cài đặt.

import Foundation
import SwiftUI
import UIKit
import UserNotifications
import Combine

// MARK: - Nội dung 1 banner

struct ClipBanner: Identifiable {
    let id = UUID()
    var icon: String
    var title: String
    var detail: String
    var tint: Color = .green
}

// MARK: - Notifier

@MainActor
final class Notifier: ObservableObject {

    static let shared = Notifier()

    @Published private(set) var banner: ClipBanner?

    /// Trạng thái quyền thông báo hệ thống
    @Published private(set) var authorization: UNAuthorizationStatus = .notDetermined

    var notificationsEnabled: Bool {
        authorization == .authorized || authorization == .provisional || authorization == .ephemeral
    }

    private var hideTask: Task<Void, Never>?
    private var askedForPermission = false

    private init() {}

    // MARK: - Quyền

    /// Hỏi quyền thông báo (1 lần / lần chạy app)
    func requestPermission() {
        refreshAuthorization()

        guard !askedForPermission else { return }
        askedForPermission = true

        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { [weak self] _, _ in
            Task { @MainActor in self?.refreshAuthorization() }
        }
    }

    func refreshAuthorization() {
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            let status = settings.authorizationStatus
            Task { @MainActor in
                self?.authorization = status
            }
        }
    }

    func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    /// Dọn thông báo của app (dùng khi tắt công tắc tổng).
    func clearPendingNotifications() {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }

    // MARK: - Sự kiện

    /// Vừa lưu được 1 mục mới
    func saved(detail: String, count: Int) {
        let text = detail.isEmpty ? "Nội dung mới đã nằm trong bảng tạm." : detail
        show(icon: "checkmark.circle.fill", title: "Đã lưu vào ClipDynamic", detail: text)
        postLocal(title: "Đã lưu vào ClipDynamic", body: text, sound: .default)
        _ = count
    }

    /// Vừa sao chép 1 mục
    func copied(detail: String) {
        let text = detail.isEmpty ? "Sẵn sàng dán ở app khác." : detail
        show(icon: "doc.on.doc.fill", title: "Đã sao chép", detail: text, tint: .teal)
    }

    /// Phát hiện vừa copy nhưng iOS chưa cho đọc nội dung
    func detectedButBlocked() {
        if UIApplication.shared.applicationState == .active {
            show(
                icon: "hand.raised.fill",
                title: "iOS đang chặn đọc bộ nhớ tạm",
                detail: "Chọn “Cho phép dán” khi iOS hỏi, hoặc bật Cài đặt › ClipDynamic › Dán từ ứng dụng khác.",
                tint: .orange
            )
        }
        postLocal(
            title: "Có nội dung mới trong bảng tạm",
            body: "Chạm để lưu ngay vào ClipDynamic",
            sound: .default
        )
    }

    /// Thông báo thường
    func info(_ text: String) {
        show(icon: "info.circle.fill", title: "ClipDynamic", detail: text, tint: .blue)
    }

    // MARK: private

    private func show(icon: String, title: String, detail: String, tint: Color = .green) {
        hideTask?.cancel()

        withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
            banner = ClipBanner(icon: icon, title: title, detail: detail, tint: tint)
        }

        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_200_000_000)
            guard !Task.isCancelled, let self else { return }
            withAnimation(.easeIn(duration: 0.20)) {
                self.banner = nil
            }
        }
    }

    /// Chỉ bắn notification khi app không ở foreground (foreground đã có banner).
    private func postLocal(title: String, body: String, sound: UNNotificationSound? = nil) {
        guard UIApplication.shared.applicationState != .active else { return }

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = sound
        content.userInfo = ["deepLink": "clipdynamic://capture"]
        content.threadIdentifier = "clipdynamic.capture"

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }
}

// MARK: - Banner view

struct BannerHost: View {

    @ObservedObject private var notifier = Notifier.shared

    var body: some View {
        VStack(spacing: 0) {
            if let banner = notifier.banner {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: banner.icon)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(banner.tint)
                        .padding(.top, 1)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(banner.title)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.primary)

                        if !banner.detail.isEmpty {
                            Text(banner.detail)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(3)
                        }
                    }

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
                .padding(.horizontal, 14)
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            Spacer(minLength: 0)
        }
        .padding(.top, 4)
        .allowsHitTesting(false)
    }
}

// MARK: - Coordinator

@MainActor
final class ClipCoordinator {

    static let shared = ClipCoordinator()

    private var started = false
    private var copyObserver: NSObjectProtocol?

    /// Công tắc tổng — false là dừng hết (đảo động, PiP, theo dõi bộ nhớ tạm).
    private(set) var isEnabled: Bool =
        UserDefaults.standard.object(forKey: "masterEnabled") as? Bool ?? true

    private var pipPref: Bool {
        UserDefaults.standard.object(forKey: "pipKeepAlive") as? Bool ?? true
    }

    private init() {}

    func start() {
        guard !started else { return }
        started = true

        PasteboardWatcher.shared.onNewItem = { [weak self] count, entry in
            self?.didCaptureNewItem(count: count, entry: entry)
        }

        // iOS chặn đọc ở nền -> vẫn phải báo ngay cho người dùng biết
        PasteboardWatcher.shared.onUnreadable = { [weak self] _ in
            guard let self, self.isEnabled else { return }
            Notifier.shared.detectedButBlocked()
            self.refreshIsland()
        }

        copyObserver = NotificationCenter.default.addObserver(
            forName: .clipDynamicDidCopy,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let preview = (note.userInfo?["preview"] as? String) ?? ""
            Task { @MainActor in
                self?.didCopyFromIsland(preview: preview)
            }
        }

        if isEnabled {
            resume()
        } else {
            suspend()
            Notifier.shared.refreshAuthorization()
        }
    }

    // MARK: - Công tắc tổng

    /// Tắt: dừng theo dõi + PiP + kết thúc đảo động. Bật: chạy lại như cũ.
    func setEnabled(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: "masterEnabled")
        isEnabled = on
        if on {
            resume()
        } else {
            suspend()
        }
    }

    private func resume() {
        Notifier.shared.requestPermission()
        IslandManager.shared.setEnabled(true)
        PasteboardWatcher.shared.start()
        if pipPref {
            PiPKeepAlive.shared.start()
        }
        let items = ClipStorage.shared.items
        IslandManager.shared.sync(items: items)
        PiPKeepAlive.shared.present(items: items, justSaved: nil)
        PasteboardWatcher.shared.capturePendingNow()
    }

    private func suspend() {
        PasteboardWatcher.shared.stop()
        PiPKeepAlive.shared.stop()
        IslandManager.shared.setEnabled(false)
        Notifier.shared.clearPendingNotifications()
    }

    /// App quay lại màn hình chính
    func appBecameActive(retentionDays: Int) {
        ClipStorage.shared.purgeExpired(retentionDays: retentionDays)

        Notifier.shared.refreshAuthorization()

        guard isEnabled else { return }

        if pipPref {
            PiPKeepAlive.shared.start()
        }

        PasteboardWatcher.shared.start()

        // Đọc lại ngay: nếu đang có nội dung chờ (copy lúc ở nền) thì lưu luôn.
        PasteboardWatcher.shared.capturePendingNow()

        let items = ClipStorage.shared.items
        IslandManager.shared.sync(items: items)
        PiPKeepAlive.shared.present(items: items, justSaved: nil)
    }

    /// App vừa bị đẩy xuống nền
    func appBecameBackground(retentionDays: Int) {
        ClipStorage.shared.purgeExpired(retentionDays: retentionDays)

        guard isEnabled else { return }

        if pipPref {
            // Giữ app sống: PiP + phiên âm thanh nền
            PiPKeepAlive.shared.start()
        }

        let items = ClipStorage.shared.items
        IslandManager.shared.sync(items: items)
        PiPKeepAlive.shared.present(items: items, justSaved: nil)
    }

    // MARK: - Sự kiện

    private func didCaptureNewItem(count: Int, entry: ClipEntry?) {
        guard isEnabled else { return }

        // 1. Dynamic Island
        refreshIsland()

        // 2. Cửa sổ PiP: hiện thẻ "Đã lưu ✓"
        PiPKeepAlive.shared.present(items: ClipStorage.shared.items, justSaved: entry)

        // 3. Thông báo
        let detail: String
        if let entry {
            detail = entry.isImage ? "Ảnh mới đã được lưu." : entry.preview
        } else {
            detail = "Nội dung mới đã được lưu."
        }
        Notifier.shared.saved(detail: detail, count: count)
    }

    private func didCopyFromIsland(preview: String) {
        // KHÔNG sync lại đảo động ở đây: dữ liệu không đổi, sync sẽ ghi đè state
        // và xoá mất dấu ✓ vừa hiện (lỗi của bản 5).
        PiPKeepAlive.shared.flashCopied(preview: preview)
        Notifier.shared.copied(detail: preview)
    }

    private func refreshIsland() {
        IslandManager.shared.sync(items: ClipStorage.shared.items)
    }
}

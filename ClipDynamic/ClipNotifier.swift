// ClipNotifier.swift
// Thông báo "đã lưu" + bộ điều phối chung.
//
// Có 2 kiểu thông báo, tự chọn theo tình huống:
//   1. App đang mở  -> banner trượt từ trên xuống (không cần quyền gì).
//   2. App ở nền    -> notification hệ thống (cần quyền thông báo, hỏi 1 lần).
//
// ClipCoordinator là chỗ duy nhất nối các mảnh lại với nhau:
//   clipboard mới -> lưu -> cập nhật Dynamic Island -> cập nhật cửa sổ PiP
//   -> hiện thông báo.
// Nhờ vậy Dynamic Island và PiP chạy SONG SONG, không cái nào tắt cái kia.

import Foundation
import SwiftUI
import UIKit
import UserNotifications
import Combine

// MARK: - Nội dung 1 banner

struct ClipBanner: Identifiable, Equatable {
    let id = UUID()
    var icon: String
    var title: String
    var detail: String
}

// MARK: - Notifier

@MainActor
final class Notifier: ObservableObject {

    static let shared = Notifier()

    @Published private(set) var banner: ClipBanner?

    private var hideTask: Task<Void, Never>?
    private var askedForPermission = false

    private init() {}

    /// Hỏi quyền thông báo (chỉ 1 lần / lần chạy app)
    func requestPermission() {
        guard !askedForPermission else { return }
        askedForPermission = true

        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Vừa lưu được 1 mục mới
    func saved(detail: String, count: Int) {
        let text = detail.isEmpty ? "Nội dung mới đã nằm trong bảng tạm." : detail
        show(icon: "checkmark.circle.fill", title: "Đã lưu vào ClipDynamic", detail: text)
        postLocal(title: "Đã lưu vào ClipDynamic", body: text)
        _ = count
    }

    /// Vừa sao chép 1 mục
    func copied(detail: String) {
        let text = detail.isEmpty ? "Sẵn sàng dán ở app khác." : detail
        show(icon: "doc.on.doc.fill", title: "Đã sao chép", detail: text)
    }

    /// Thông báo thường
    func info(_ text: String) {
        show(icon: "info.circle.fill", title: "ClipDynamic", detail: text)
    }

    // MARK: private

    private func show(icon: String, title: String, detail: String) {
        hideTask?.cancel()

        withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
            banner = ClipBanner(icon: icon, title: title, detail: detail)
        }

        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled, let self else { return }
            withAnimation(.easeIn(duration: 0.20)) {
                self.banner = nil
            }
        }
    }

    private func postLocal(title: String, body: String) {
        // App đang mở thì banner là đủ, không bắn thêm notification
        guard UIApplication.shared.applicationState != .active else { return }

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = nil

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
                        .foregroundStyle(.green)
                        .padding(.top, 1)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(banner.title)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.primary)

                        if !banner.detail.isEmpty {
                            Text(banner.detail)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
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

    private init() {}

    func start() {
        guard !started else { return }
        started = true

        PasteboardWatcher.shared.onNewItem = { [weak self] count in
            // Closure này được tạo trong ngữ cảnh MainActor nên gọi trực tiếp an toàn
            self?.didCaptureNewItem(count: count)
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

        Notifier.shared.requestPermission()
        PasteboardWatcher.shared.start()

        let items = ClipStorage.shared.items
        IslandManager.shared.sync(items: items)
        PiPKeepAlive.shared.present(items: items, justSaved: nil)
    }

    /// App quay lại màn hình chính
    func appBecameActive(retentionDays: Int) {
        ClipStorage.shared.purgeExpired(retentionDays: retentionDays)

        if UserDefaults.standard.object(forKey: "pipKeepAlive") as? Bool ?? true {
            PiPKeepAlive.shared.start()
        }

        PasteboardWatcher.shared.start()
        PasteboardWatcher.shared.pollNow()

        let items = ClipStorage.shared.items
        IslandManager.shared.sync(items: items)
        PiPKeepAlive.shared.present(items: items, justSaved: nil)
    }

    /// App vừa bị đẩy xuống nền
    func appBecameBackground(retentionDays: Int) {
        ClipStorage.shared.purgeExpired(retentionDays: retentionDays)

        if UserDefaults.standard.object(forKey: "pipKeepAlive") as? Bool ?? true {
            PiPKeepAlive.shared.start()
        } else {
            PasteboardWatcher.shared.stop()
        }

        let items = ClipStorage.shared.items
        IslandManager.shared.sync(items: items)
        PiPKeepAlive.shared.present(items: items, justSaved: nil)
    }

    // MARK: - Sự kiện

    private func didCaptureNewItem(count: Int) {
        let items = ClipStorage.shared.items

        // 1. Dynamic Island
        IslandManager.shared.sync(items: items)

        // 2. Cửa sổ PiP: hiện thẻ "Đã lưu ✓"
        PiPKeepAlive.shared.present(items: items, justSaved: items.first)

        // 3. Thông báo
        let detail = items.first?.isImage == true ? "Ảnh mới đã được lưu." : (items.first?.preview ?? "")
        Notifier.shared.saved(detail: detail, count: count)
    }

    private func didCopyFromIsland(preview: String) {
        // KHÔNG sync lại đảo động ở đây: dữ liệu không đổi, sync sẽ ghi đè state
        // và xoá mất dấu ✓ vừa hiện (lỗi của bản 5).
        PiPKeepAlive.shared.flashCopied(preview: preview)
        Notifier.shared.copied(detail: preview)
    }
}

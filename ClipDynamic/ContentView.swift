// ContentView.swift
// UI chính — cố ý tối giản: 1 màn hình, không tab, không đồ hoạ nặng.

import SwiftUI
import UIKit

struct ContentView: View {

    @EnvironmentObject private var store: ClipStorage
    @EnvironmentObject private var island: IslandManager
    @Environment(\.scenePhase) private var scenePhase

    @ObservedObject private var watcher = PasteboardWatcher.shared
    @ObservedObject private var keepAlive = PiPKeepAlive.shared
    @ObservedObject private var notifier = Notifier.shared

    @AppStorage("retentionDays") private var retentionDays: Int = 1
    @AppStorage("pipKeepAlive") private var keepAliveEnabled: Bool = true

    /// Công tắc tổng: tắt là đảo động + PiP + theo dõi bộ nhớ tạm dừng hết.
    @AppStorage("masterEnabled") private var masterEnabled: Bool = true

    @State private var showSheet = false

    var body: some View {
        NavigationStack {
            List {
                masterSection
                statusSection
                    .disabled(!masterEnabled)
                permissionSection
                    .disabled(!masterEnabled)
                pasteSection
                    .disabled(!masterEnabled)
                backgroundSection
                    .disabled(!masterEnabled)
                retentionSection
                listSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("ClipDynamic")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSheet = true
                    } label: {
                        Image(systemName: "list.bullet.rectangle")
                    }
                }
            }
        }
        .sheet(isPresented: $showSheet) {
            ClipListSheet(
                onCopied: { msg in
                    say(msg)
                    island.sync(items: store.items)
                },
                onClose: { showSheet = false }
            )
            .presentationDetents([.fraction(0.28), .medium])
            .presentationDragIndicator(.visible)
            .environmentObject(store)
            .environmentObject(island)
        }
        .onOpenURL { url in
            if url.host == "copy" {
                // Bấm nút sao chép trên đảo động / màn hình khoá
                copyFromURL(url)
                return
            }
            if url.host == "capture" {
                // Bấm vào thông báo "Có nội dung mới" -> đọc và lưu ngay
                PasteboardWatcher.shared.capturePendingNow()
                island.sync(items: store.items)
                return
            }
            if url.host == "sheet" || url.absoluteString.contains("sheet") {
                pasteNow()
                showSheet = true
            }
        }
        .onAppear {
            // Coordinator nối clipboard -> Dynamic Island -> cửa sổ PiP -> thông báo
            ClipCoordinator.shared.start()
            Notifier.shared.refreshAuthorization()

            if masterEnabled {
                island.setEnabled(true)
                island.sync(items: store.items)
            } else {
                ClipCoordinator.shared.setEnabled(false)
            }
        }
        .onChange(of: masterEnabled) { _, on in
            ClipCoordinator.shared.setEnabled(on)
        }
        .onChange(of: keepAliveEnabled) { _, on in
            guard masterEnabled else { return }
            if on {
                keepAlive.start()
                PasteboardWatcher.shared.start()
            } else {
                keepAlive.stop()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                ClipCoordinator.shared.appBecameActive(retentionDays: retentionDays)
            case .background, .inactive:
                // Có PiP giữ nền thì KHÔNG dừng vòng quét nữa
                ClipCoordinator.shared.appBecameBackground(retentionDays: retentionDays)
            @unknown default:
                break
            }
        }
        .onChange(of: retentionDays) { _, newValue in
            store.purgeExpired(retentionDays: newValue)
            island.sync(items: store.items)
        }
    }

    // MARK: - Sections

    private var masterSection: some View {
        Section {
            Toggle(isOn: $masterEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(masterEnabled ? "ClipDynamic đang bật" : "ClipDynamic đã tắt")
                        .font(.subheadline.weight(.semibold))
                    Text(masterEnabled
                         ? "Đảo động, PiP và theo dõi bộ nhớ tạm cùng chạy."
                         : "Đã dừng hết: không theo dõi, không PiP, đảo động tắt.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
            }
            .tint(.green)
        } footer: {
            Text("Tắt công tắc này là mọi thứ dừng lại, kể cả đảo động. Bật lại là chạy y như cũ.")
                .font(.caption2)
        }
    }

    private var statusSection: some View {
        Section {
            HStack(spacing: 12) {
                Circle()
                    .fill(island.isLive ? Color.green : Color.orange)
                    .frame(width: 9, height: 9)

                VStack(alignment: .leading, spacing: 2) {
                    Text(island.isLive ? "Đảo động đang bật" : "Đảo động chưa bật")
                        .font(.subheadline.weight(.semibold))
                    Text(island.lastError ?? "Nhấn giữ đảo để xem 3 mục mới nhất + nút sao chép.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                Spacer(minLength: 0)

                Button {
                    pasteNow()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.body.weight(.semibold))
                }
                .buttonStyle(.borderless)
            }
            .padding(.vertical, 2)

            HStack(spacing: 12) {
                Circle()
                    .fill(keepAlive.isPiPActive ? Color.green : (keepAlive.isRunning ? Color.cyan : Color.secondary))
                    .frame(width: 9, height: 9)

                VStack(alignment: .leading, spacing: 2) {
                    Text(keepAlive.isPiPActive ? "Cửa sổ PiP đang chạy" : (keepAlive.isRunning ? "PiP đã sẵn sàng" : "PiP đang tắt"))
                        .font(.subheadline.weight(.semibold))
                    Text(keepAlive.lastError ?? "Khung vuông nhỏ ở góc màn hình, hiện luôn nội dung vừa copy.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                Spacer(minLength: 0)

                Text(keepAlive.engine == .content ? "nội dung" : "giữ nền")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)
        }
    }

    private var permissionSection: some View {
        Section {
            HStack(spacing: 12) {
                Circle()
                    .fill(notifier.notificationsEnabled ? Color.green : Color.orange)
                    .frame(width: 9, height: 9)

                VStack(alignment: .leading, spacing: 2) {
                    Text(notifier.notificationsEnabled ? "Thông báo đã bật" : "Thông báo chưa bật")
                        .font(.subheadline.weight(.semibold))
                    Text(notifier.notificationsEnabled
                         ? "Copy ở app khác là có thông báo ngay, kể cả khi ClipDynamic đang ở nền."
                         : "Chưa có quyền thông báo thì iOS không hiện popup khi bạn copy.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }

                Spacer(minLength: 0)
            }
            .padding(.vertical, 2)

            if !notifier.notificationsEnabled {
                Button {
                    Notifier.shared.openSystemSettings()
                } label: {
                    Label("Mở Cài đặt để bật thông báo", systemImage: "bell.badge")
                        .font(.subheadline.weight(.semibold))
                }
            }

            HStack(spacing: 12) {
                Circle()
                    .fill(watcher.needsPastePermission ? Color.orange : Color.green)
                    .frame(width: 9, height: 9)

                VStack(alignment: .leading, spacing: 2) {
                    Text(watcher.needsPastePermission ? "iOS đang chặn đọc bộ nhớ tạm" : "Quyền dán đang ổn")
                        .font(.subheadline.weight(.semibold))
                    Text(watcher.needsPastePermission
                         ? "Cài đặt › ClipDynamic › Dán từ ứng dụng khác › Cho phép. Xong là nội dung tự lưu ở nền."
                         : "Đã đọc được nội dung bạn copy.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }

                Spacer(minLength: 0)
            }
            .padding(.vertical, 2)

            if watcher.needsPastePermission {
                Button {
                    Notifier.shared.openSystemSettings()
                } label: {
                    Label("Mở Cài đặt › Dán từ ứng dụng khác", systemImage: "hand.raised.slash")
                        .font(.subheadline.weight(.semibold))
                }

                Button {
                    PasteboardWatcher.shared.capturePendingNow()
                } label: {
                    Label("Lưu nội dung đang chờ", systemImage: "arrow.down.doc")
                        .font(.subheadline.weight(.semibold))
                }
            }
        } header: {
            Text("Thông báo & quyền")
        } footer: {
            Text("iOS chỉ cho app đọc bộ nhớ tạm khi bạn đồng ý. Bật “Dán từ ứng dụng khác = Cho phép” thì copy ở app khác là ClipDynamic tự lưu và báo ngay, không hỏi lại.")
                .font(.caption2)
        }
    }

    private var pasteSection: some View {
        Section {
            Button {
                pasteNow()
            } label: {
                Label("Dán nội dung vừa copy", systemImage: "doc.on.clipboard")
                    .font(.subheadline.weight(.semibold))
            }

            HStack(spacing: 8) {
                Image(systemName: watcher.isRunning ? "dot.radiowaves.left.and.right" : "pause.circle")
                    .font(.caption)
                    .foregroundStyle(watcher.isRunning ? .green : .secondary)
                Text(watcher.isRunning
                     ? (keepAlive.isRunning
                        ? "Đang theo dõi cả khi ở app khác (PiP + âm thanh nền)"
                        : "Đang theo dõi bộ nhớ tạm (app đang mở)")
                     : "Đang tạm dừng theo dõi")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Dán từ ứng dụng khác")
        } footer: {
            Text("Copy ở app khác rồi quay lại đây là tự lưu. Nếu iOS hỏi “Cho phép dán?” thì chọn Cho phép — đổi lại ở Cài đặt › ClipDynamic › Dán từ ứng dụng khác.")
                .font(.caption2)
        }
    }

    private var backgroundSection: some View {
        Section {
            Toggle(isOn: $keepAliveEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Giữ chạy nền bằng PiP")
                        .font(.subheadline.weight(.semibold))
                    Text(keepAlive.isPiPActive
                         ? "Đang chạy: khung PiP hiện nội dung vừa copy, app không bị treo."
                         : "Vuốt app ra vẫn quét clipboard — khung PiP nhỏ ở góc màn hình.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
            }
        } footer: {
            Text("Khung PiP là hình vuông và hiện luôn nội dung vừa lưu. Muốn nhỏ như icon app thì kéo 2 ngón vào khung — iOS sẽ nhớ kích thước cho lần sau. Cửa sổ này chạy song song với Đảo động. Đừng bấm tắt (X) trên khung PiP, tắt là iOS treo app; muốn dừng hẳn thì gạt công tắc này.")
                .font(.caption2)
        }
    }

    private var retentionSection: some View {
        Section("Tự xoá sau") {
            Picker("Tự xoá", selection: $retentionDays) {
                Text("24 giờ").tag(1)
                Text("7 ngày").tag(7)
                Text("Không xoá").tag(0)
            }
            .pickerStyle(.segmented)
        }
    }

    private var listSection: some View {
        Section {
            if store.items.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Chưa có gì trong bảng tạm.")
                        .font(.subheadline.weight(.medium))
                    Text("Copy 1 đoạn chữ hoặc 1 ảnh rồi quay lại app này — nội dung sẽ tự được lưu.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
            } else {
                ForEach(store.items) { item in
                    ClipRowView(entry: item) {
                        say(store.copyToPasteboard(item) ? "Đã copy lại" : "Mục này không còn đọc được")
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        say(store.copyToPasteboard(item) ? "Đã copy lại" : "Mục này không còn đọc được")
                    }
                }
                .onDelete { offsets in
                    offsets.map { store.items[$0] }.forEach { store.delete($0) }
                    island.sync(items: store.items)
                }
            }
        } header: {
            HStack {
                Text("Bảng tạm (\(store.items.count))")
                Spacer()
                if !store.items.isEmpty {
                    Button("Xoá hết") {
                        store.clearAll()
                        island.sync(items: store.items)
                        say("Đã xoá hết")
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.borderless)
                }
            }
        }
    }

    // MARK: - Actions

    /// Nút sao chép trên đảo động mở app bằng clipdynamic://copy?id=…&p=…
    /// Copy chạy trong process của app nên chắc chắn ghi được vào bộ nhớ tạm.
    private func copyFromURL(_ url: URL) {
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let id = query.first(where: { $0.name == "id" })?.value
        let preview = query.first(where: { $0.name == "p" })?.value

        var entry: ClipEntry?
        if let id, !id.isEmpty {
            entry = store.items.first { $0.id == id }
        }
        // State trên đảo có thể cũ hơn clips.json -> tìm theo phần xem trước
        if entry == nil, let preview, !preview.isEmpty {
            entry = store.items.first { $0.preview == preview }
        }

        guard let entry else {
            say("Mục này không còn trong bảng tạm — mở danh sách để chọn mục khác")
            island.sync(items: store.items)
            return
        }

        if store.copyToPasteboard(entry) {
            island.markCopied(entry.id)
            keepAlive.flashCopied(preview: entry.isImage ? "Ảnh" : entry.preview)
            Notifier.shared.copied(detail: entry.isImage ? "Ảnh" : entry.preview)
        } else {
            say("Không đọc được mục này (file ảnh có thể đã bị xoá)")
        }
    }

    private func pasteNow() {
        let before = store.items.count
        PasteboardWatcher.shared.capturePendingNow()
        island.sync(items: store.items)

        if store.items.count > before {
            say("Đã lưu nội dung vừa copy")
        } else if PasteboardWatcher.shared.needsPastePermission {
            say("iOS chưa cho đọc — chọn “Cho phép dán”, hoặc bật Dán từ ứng dụng khác trong Cài đặt")
        } else {
            say("Bộ nhớ tạm không có gì mới")
        }
    }

    // MARK: - Toast (giờ do Notifier vẽ banner trên cùng)

    private func say(_ text: String) {
        Notifier.shared.info(text)
    }
}

// MARK: - Row

struct ClipRowView: View {
    let entry: ClipEntry
    var onCopy: () -> Void = {}

    var body: some View {
        HStack(spacing: 12) {
            if entry.isImage {
                Image(systemName: "photo")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.blue)
                    .frame(width: 26, height: 26)
            } else {
                Image(systemName: "text.alignleft")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.teal)
                    .frame(width: 26, height: 26)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.preview)
                    .font(.subheadline)
                    .lineLimit(2)
                Text(entry.createdAt.formatted(.relative(presentation: .named)))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            Button(action: onCopy) {
                Image(systemName: "doc.on.doc")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.teal)
                    .frame(width: 30, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Sheet 1/4 màn hình

struct ClipListSheet: View {
    @EnvironmentObject private var store: ClipStorage
    @EnvironmentObject private var island: IslandManager

    var onCopied: (String) -> Void
    var onClose: () -> Void

    var body: some View {
        NavigationStack {
            List {
                if store.items.isEmpty {
                    Text("Chưa có gì. Copy trước đã.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.items) { item in
                        ClipRowView(entry: item) {
                            onCopied(store.copyToPasteboard(item) ? "Đã copy lại" : "Mục này không còn đọc được")
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            onCopied(store.copyToPasteboard(item) ? "Đã copy lại" : "Mục này không còn đọc được")
                        }
                    }
                    .onDelete { offsets in
                        offsets.map { store.items[$0] }.forEach { store.delete($0) }
                        island.sync(items: store.items)
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle("Bảng tạm")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Xong", action: onClose)
                        .font(.footnote.weight(.semibold))
                }
            }
        }
    }
}

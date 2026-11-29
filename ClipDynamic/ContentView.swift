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

    @AppStorage("retentionDays") private var retentionDays: Int = 1
    @AppStorage("pipKeepAlive") private var keepAliveEnabled: Bool = true

    @State private var showSheet = false
    @State private var toast: String?
    @State private var toastTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            List {
                statusSection
                pasteSection
                backgroundSection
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
        .overlay(alignment: .bottom) {
            if let toast {
                Text(toast)
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.bottom, 28)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .onOpenURL { url in
            if url.host == "sheet" || url.absoluteString.contains("sheet") {
                pasteNow()
                showSheet = true
            }
        }
        .onAppear {
            PasteboardWatcher.shared.onNewItem = { _ in
                island.sync(items: store.items)
                say("Đã lưu vào bảng tạm")
            }
            PasteboardWatcher.shared.start()
            island.sync(items: store.items)
            if keepAliveEnabled { keepAlive.start() }
        }
        .onChange(of: keepAliveEnabled) { _, on in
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
                store.purgeExpired(retentionDays: retentionDays)
                PasteboardWatcher.shared.start()
                PasteboardWatcher.shared.pollNow()
                island.sync(items: store.items)
            case .background, .inactive:
                // Có PiP giữ nền thì KHÔNG dừng vòng quét nữa
                if keepAliveEnabled, keepAlive.isRunning {
                    PasteboardWatcher.shared.start()
                    store.purgeExpired(retentionDays: retentionDays)
                } else {
                    PasteboardWatcher.shared.stop()
                }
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
                        ? "Đang theo dõi cả khi ở app khác (nhờ PiP)"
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
                         ? "Đang chạy: có cửa sổ PiP nhỏ, app không bị treo."
                         : "Vuốt app ra vẫn quét clipboard — có cửa sổ PiP nhỏ ở góc màn hình.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
            }
        } footer: {
            Text("iOS chỉ cho app chạy nền khi đang phát video/audio. Bật mục này thì app phát 1 video đen 16×16 trong cửa sổ PiP — đừng tắt cửa sổ PiP đó, tắt là iOS treo app. Muốn dừng hẳn thì gạt công tắc này.")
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
                        store.copyToPasteboard(item)
                        say("Đã copy lại")
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        store.copyToPasteboard(item)
                        say("Đã copy lại")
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

    private func pasteNow() {
        let before = store.items.count
        PasteboardWatcher.shared.pollNow(force: true)
        island.sync(items: store.items)

        if store.items.count > before {
            say("Đã lưu nội dung vừa copy")
        } else {
            say("Bộ nhớ tạm không có gì mới")
        }
    }

    // MARK: - Toast

    private func say(_ text: String) {
        toastTask?.cancel()
        withAnimation(.easeOut(duration: 0.18)) { toast = text }
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.18)) { toast = nil }
        }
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
                            store.copyToPasteboard(item)
                            onCopied("Đã copy lại")
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            store.copyToPasteboard(item)
                            onCopied("Đã copy lại")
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

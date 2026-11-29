// ContentView.swift
// UI chính — cố ý tối giản: 1 màn hình, không tab, không đồ hoạ nặng.

import SwiftUI
import UIKit

struct ContentView: View {

    @EnvironmentObject private var store: ClipStorage
    @EnvironmentObject private var island: IslandManager
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage("retentionDays") private var retentionDays: Int = 1

    @State private var showSheet = false
    @State private var toast: String?
    @State private var toastTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            List {
                statusSection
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
                showSheet = true
            }
        }
        .onAppear {
            PasteboardWatcher.shared.onNewItem = {
                island.sync(items: store.items)
                say("Đã lưu vào bảng tạm")
            }
            PasteboardWatcher.shared.start()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                store.purgeExpired(retentionDays: retentionDays)
                PasteboardWatcher.shared.start()
                PasteboardWatcher.shared.pollNow()
                island.sync(items: store.items)
            case .background, .inactive:
                PasteboardWatcher.shared.stop()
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
                    Text(island.lastError ?? "Copy nội dung là đảo tự hiện dạng thu gọn.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                Spacer(minLength: 0)

                Button {
                    PasteboardWatcher.shared.pollNow()
                    island.sync(items: store.items)
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.body.weight(.semibold))
                }
                .buttonStyle(.borderless)
            }
            .padding(.vertical, 2)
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
                    ClipRowView(entry: item)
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
                        ClipRowView(entry: item)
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

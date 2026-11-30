// ContentView.swift
// Màn hình chính — bản 1.11
//
//  ┌──────────────────────────────────────┐
//  │ [⚙️]        ClipDynamic        [⚡]   │  ← cài đặt ở góc trên TRÁI
//  ├──────────────────────────────────────┤
//  │  [＋] [＋] [＋] [＋]                  │  ← ô lối tắt mở ứng dụng tuỳ thích
//  │  Bảng tạm (7)              Xoá hết   │  ← lịch sử bộ nhớ tạm
//  │  [ảnh] nội dung…  (chạm ảnh = xem to)
//  └──────────────────────────────────────┘
//
// BẢN 1.11:
//   • Bỏ PiP hoàn toàn, chỉ còn phiên âm thanh im lặng giữ đảo động.
//   • Ảnh trong bảng tạm hiện ảnh thu nhỏ; chạm vào ảnh -> mở to đúng tỉ lệ,
//     có nút (x) và (copy), chạm ra ngoài ảnh là quay lại danh sách.
//   • Chạm vào một dòng để sao chép -> cả dòng loé xanh + banner "Sao chép thành công".
//   • Thông báo trạng thái bật/tắt app đã chuyển xuống đáy màn hình.

import SwiftUI
import UIKit

struct ContentView: View {

    @EnvironmentObject private var store: ClipStorage
    @EnvironmentObject private var island: IslandManager
    @Environment(\.scenePhase) private var scenePhase

    @ObservedObject private var watcher = PasteboardWatcher.shared
    @ObservedObject private var keepAlive = AudioKeepAlive.shared
    @ObservedObject private var notifier = Notifier.shared
    @ObservedObject private var shortcuts = ShortcutStore.shared

    @AppStorage("retentionDays") private var retentionDays: Int = 1
    @AppStorage("pipKeepAlive") private var keepAliveEnabled: Bool = true

    /// Công tắc tổng: tắt là đảo động + âm thanh nền + theo dõi bộ nhớ tạm dừng hết.
    @AppStorage("masterEnabled") private var masterEnabled: Bool = true

    /// Số ô lối tắt hiển thị (4 hoặc 8).
    @AppStorage("shortcutCount") private var shortcutCount: Int = 4

    @Environment(\.horizontalSizeClass) private var hSizeClass

    @State private var showSettings = false
    @State private var pickerSlot: SlotRef?
    @State private var confirmClearAll = false
    @State private var scrollToHistory = false

    /// Dòng vừa sao chép (để loé xanh)
    @State private var flashID: String?
    /// Ảnh đang xem to
    @State private var viewer: ViewerItem?

    private let bg = Color(hex: 0x0A0A0B)
    private let accent = Color(hex: 0x4FC3F7)

    var body: some View {
        ZStack {
            bg.ignoresSafeArea()

            VStack(spacing: 0) {
                header

                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 18) {
                            if !masterEnabled { masterCard }

                            shortcutsCard

                            historyCard
                                .id("history")
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 2)
                        .padding(.bottom, 44)
                    }
                    .onChange(of: scrollToHistory) { _, go in
                        guard go else { return }
                        withAnimation(.easeOut(duration: 0.28)) {
                            proxy.scrollTo("history", anchor: .top)
                        }
                        scrollToHistory = false
                    }
                }
            }

            // Xem ảnh toàn màn hình — nằm trên cùng, dưới banner thông báo
            if let viewer {
                ImageViewerOverlay(
                    item: viewer,
                    onCopy: { copyImageInViewer(viewer) },
                    onClose: { self.viewer = nil }
                )
                .transition(.opacity)
                .zIndex(10)
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(store)
                .environmentObject(island)
        }
        .sheet(item: $pickerSlot) { ref in
            ShortcutPickerView(slot: ref.id)
        }
        .confirmationDialog("Xoá toàn bộ bảng tạm?", isPresented: $confirmClearAll, titleVisibility: .visible) {
            Button("Xoá hết", role: .destructive) {
                store.clearAll()
                island.sync(items: store.items)
                say("Đã xoá hết bảng tạm")
            }
            Button("Huỷ", role: .cancel) { }
        } message: {
            Text("Toàn bộ nội dung đã lưu sẽ bị xoá, kể cả ảnh.")
        }
        .onOpenURL { url in
            if url.host == "copy" {
                copyFromURL(url)
                return
            }
            if url.host == "capture" {
                PasteboardWatcher.shared.capturePendingNow()
                island.sync(items: store.items)
                scrollToHistory = true
                return
            }
            if url.host == "sheet" || url.absoluteString.contains("sheet") {
                PasteboardWatcher.shared.capturePendingNow()
                island.sync(items: store.items)
                scrollToHistory = true
            }
        }
        .onAppear {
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
                // Có âm thanh nền giữ app sống thì KHÔNG dừng vòng quét nữa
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

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 10) {
            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.white.opacity(0.08)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cài đặt")

            Spacer(minLength: 0)

            Text("ClipDynamic")
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)

            Spacer(minLength: 0)

            Button {
                toggleMaster()
            } label: {
                Image(systemName: masterEnabled ? "bolt.fill" : "bolt.slash.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(masterEnabled ? Color(hex: 0x34C759) : Color.white.opacity(0.45))
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.white.opacity(0.08)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(masterEnabled ? "Tắt ClipDynamic" : "Bật ClipDynamic")
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 12)
    }

    // MARK: - Thẻ cảnh báo khi đang tắt

    private var masterCard: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("ClipDynamic đã tắt")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                Text("Đã dừng hết: không theo dõi, không chạy nền, đảo động tắt.")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.55))
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)

            Toggle("", isOn: Binding(
                get: { masterEnabled },
                set: { _ in toggleMaster() }
            ))
            .labelsHidden()
            .tint(.green)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.white.opacity(0.06))
        )
    }

    // MARK: - Ô lối tắt

    private var shortcutsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("Lối tắt")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))

                Spacer(minLength: 0)

                Text("chạm ＋ để gán · nhấn giữ để đổi")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.3))
            }

            LazyVGrid(columns: shortcutColumns, spacing: 14) {
                ForEach(0..<slotCount, id: \.self) { slot in
                    shortcutTile(slot: slot)
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.white.opacity(0.045))
        )
    }

    private var slotCount: Int {
        shortcutCount >= 8 ? 8 : 4
    }

    private var shortcutColumns: [GridItem] {
        // iPhone: 4 cột cố định; iPad (regular width): adaptive để tận dụng màn rộng
        if hSizeClass == .regular {
            return Array(repeating: GridItem(.adaptive(minimum: 72, maximum: 100), spacing: 14), count: 4)
        }
        return Array(repeating: GridItem(.flexible(), spacing: 14), count: 4)
    }

    @ViewBuilder
    private func shortcutTile(slot: Int) -> some View {
        if let target = shortcuts.target(slot: slot) {
            let tint = Color(hexString: target.tintHex)

            Button {
                openShortcut(target)
            } label: {
                VStack(spacing: 6) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [tint.opacity(0.95), tint.opacity(0.5)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
                        Text(target.emoji)
                            .font(.system(size: hSizeClass == .regular ? 30 : 25))
                    }
                    .aspectRatio(1, contentMode: .fit)

                    Text(target.title)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button {
                    pickerSlot = SlotRef(id: slot)
                } label: {
                    Label("Đổi ứng dụng", systemImage: "arrow.triangle.2.circlepath")
                }
                Button(role: .destructive) {
                    shortcuts.clear(slot: slot)
                } label: {
                    Label("Bỏ gán ô này", systemImage: "trash")
                }
            }
        } else {
            Button {
                pickerSlot = SlotRef(id: slot)
            } label: {
                VStack(spacing: 6) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color.white.opacity(0.05))
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(
                                Color.white.opacity(0.22),
                                style: StrokeStyle(lineWidth: 1.6, dash: [6, 5])
                            )
                        Image(systemName: "plus")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(.white.opacity(0.8))
                    }
                    .aspectRatio(1, contentMode: .fit)

                    Text("Trống")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.28))
                }
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Bảng tạm

    private var historyCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Bảng tạm (\(store.items.count))")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)

                Spacer(minLength: 0)

                if !store.items.isEmpty {
                    Button {
                        confirmClearAll = true
                    } label: {
                        Text("Xoá hết")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(accent)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 10)

            VStack(spacing: 0) {
                if store.items.isEmpty {
                    emptyHistory
                } else {
                    let visible = Array(store.items.prefix(60))
                    ForEach(Array(visible.indices), id: \.self) { index in
                        historyRow(visible[index])

                        if index < visible.count - 1 {
                            Rectangle()
                                .fill(Color.white.opacity(0.06))
                                .frame(height: 1)
                                .padding(.leading, 60)
                        }
                    }

                    if store.items.count > visible.count {
                        Text("Còn \(store.items.count - visible.count) mục nữa")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.35))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color.white.opacity(0.05))
            )
        }
    }

    private var emptyHistory: some View {
        VStack(spacing: 8) {
            Image(systemName: "doc.on.clipboard")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(.white.opacity(0.25))
            Text("Chưa có gì trong bảng tạm")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))
            Text("Copy một đoạn chữ hoặc một ảnh ở ứng dụng khác rồi quay lại đây.")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.38))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }

    private func historyRow(_ item: ClipEntry) -> some View {
        let flashing = flashID == item.id

        return HStack(spacing: 12) {
            thumbnail(item, entry: item)
                .frame(width: 42, height: 42)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .highPriorityGesture(
                    TapGesture().onEnded { tapThumbnail(item) }
                )
                .accessibilityLabel(item.isImage ? "Xem ảnh to" : "Sao chép nội dung")

            VStack(alignment: .leading, spacing: 3) {
                Text(item.isImage ? "Ảnh — chạm ảnh để xem to" : item.preview)
                    .font(.system(size: 14))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Text(item.createdAt.formatted(.relative(presentation: .named)))
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.4))
            }

            Spacer(minLength: 8)

            Button {
                copyItem(item)
            } label: {
                Image(systemName: flashing ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(flashing ? Color.green : accent)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.green.opacity(flashing ? 0.18 : 0))
        )
        .contentShape(Rectangle())
        .onTapGesture {
            copyItem(item)
        }
        .contextMenu {
            if item.isImage {
                Button {
                    tapThumbnail(item)
                } label: {
                    Label("Xem ảnh to", systemImage: "arrow.up.left.and.arrow.down.right")
                }
            }
            Button {
                copyItem(item)
            } label: {
                Label("Sao chép lại", systemImage: "doc.on.doc")
            }
            Button(role: .destructive) {
                store.delete(item)
                island.sync(items: store.items)
            } label: {
                Label("Xoá mục này", systemImage: "trash")
            }
        }
    }

    @ViewBuilder
    private func thumbnail(_ item: ClipEntry, entry: ClipEntry) -> some View {
        if item.isImage, let image = store.image(for: item) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                )
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(3)
                        .background(Circle().fill(Color.black.opacity(0.55)))
                        .padding(3)
                }
        } else if item.isImage {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(hex: 0x1F6FEB).opacity(0.22))
                Image(systemName: "photo")
                    .font(.system(size: 15))
                    .foregroundStyle(accent)
            }
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(hex: 0x2AA198).opacity(0.18))
                Image(systemName: "text.alignleft")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color(hex: 0x4FD1C5))
            }
        }
    }

    // MARK: - Actions

    private func toggleMaster() {
        let next = !masterEnabled
        masterEnabled = next
        ClipCoordinator.shared.setEnabled(next)

        if next {
            island.setEnabled(true)
            island.sync(items: store.items)
            say("Đã bật ClipDynamic")
        } else {
            say("Đã tắt ClipDynamic")
        }
    }

    private func openShortcut(_ target: ShortcutTarget) {
        ShortcutStore.shared.open(target) { ok in
            if !ok {
                say("Không mở được \(target.title) — nhấn giữ ô để đổi ứng dụng")
            }
        }
    }

    /// Chạm vào ảnh thu nhỏ: mở to; chạm vào chữ/dòng: sao chép.
    private func tapThumbnail(_ item: ClipEntry) {
        if item.isImage, let image = store.image(for: item) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation(.easeOut(duration: 0.18)) {
                viewer = ViewerItem(id: item.id, image: image)
            }
        } else {
            copyItem(item)   // ảnh đã mất file, hoặc là mục chữ
        }
    }

    private func copyImageInViewer(_ item: ViewerItem) {
        guard let entry = store.items.first(where: { $0.id == item.id }) else {
            say("Mục này không còn trong bảng tạm")
            return
        }
        if store.copyToPasteboard(entry) {
            island.markCopied(entry.id)
            flash(entry.id)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            Notifier.shared.copied(detail: "Ảnh")
        } else {
            say("Không đọc được ảnh này")
        }
    }

    private func copyItem(_ item: ClipEntry) {
        if store.copyToPasteboard(item) {
            island.markCopied(item.id)
            flash(item.id)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            Notifier.shared.copied(detail: item.isImage ? "Ảnh" : item.preview)
        } else {
            say("Mục này không còn đọc được")
        }
    }

    /// Loé xanh cả dòng trong ~0,9 giây rồi trả lại bình thường
    private func flash(_ id: String) {
        withAnimation(.easeOut(duration: 0.16)) { flashID = id }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
            guard flashID == id else { return }
            withAnimation(.easeIn(duration: 0.25)) { flashID = nil }
        }
    }

    /// Nút sao chép trên đảo động mở app bằng clipdynamic://copy?id=…&p=…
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
            say("Mục này không còn trong bảng tạm — chọn mục khác trong danh sách")
            island.sync(items: store.items)
            return
        }

        if store.copyToPasteboard(entry) {
            island.markCopied(entry.id)
            flash(entry.id)
            Notifier.shared.copied(detail: entry.isImage ? "Ảnh" : entry.preview)
        } else {
            say("Không đọc được mục này (file ảnh có thể đã bị xoá)")
        }
    }

    private func say(_ text: String) {
        Notifier.shared.info(text)
    }
}

// MARK: - Ref cho sheet

private struct SlotRef: Identifiable {
    let id: Int
}

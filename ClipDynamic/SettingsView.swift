// SettingsView.swift
// Cài đặt — gom hết các tuỳ chọn vào một chỗ, mở từ nút bánh răng góc trên trái.
// Kèm màn hình gán ứng dụng cho từng ô lối tắt.

import SwiftUI
import UIKit

// MARK: - Cài đặt

struct SettingsView: View {

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: ClipStorage
    @EnvironmentObject private var island: IslandManager

    @ObservedObject private var watcher = PasteboardWatcher.shared
    @ObservedObject private var keepAlive = AudioKeepAlive.shared
    @ObservedObject private var notifier = Notifier.shared
    @ObservedObject private var shortcuts = ShortcutStore.shared

    @AppStorage("retentionDays") private var retentionDays: Int = 1
    @AppStorage("pipKeepAlive") private var keepAliveEnabled: Bool = true
    @AppStorage("masterEnabled") private var masterEnabled: Bool = true
    @AppStorage("shortcutCount") private var shortcutCount: Int = 4

    @State private var confirmClearClips = false
    @State private var confirmClearSlots = false

    var body: some View {
        NavigationStack {
            List {
                generalSection
                statusSection
                permissionSection
                backgroundSection
                clipboardSection
                shortcutSection
                aboutSection
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color(hex: 0x0A0A0B).ignoresSafeArea())
            .navigationTitle("Cài đặt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Xong") { dismiss() }
                        .font(.system(size: 15, weight: .semibold))
                }
            }
            .confirmationDialog("Xoá toàn bộ bảng tạm?", isPresented: $confirmClearClips, titleVisibility: .visible) {
                Button("Xoá hết \(store.items.count) mục", role: .destructive) {
                    store.clearAll()
                    island.sync(items: store.items)
                    say("Đã chuyển vào thùng rác")
                }
                Button("Huỷ", role: .cancel) { }
            } message: {
                Text("Các mục sẽ được chuyển vào Thùng rác — vẫn khôi phục được.")
            }
            .confirmationDialog("Bỏ gán tất cả ô lối tắt?", isPresented: $confirmClearSlots, titleVisibility: .visible) {
                Button("Bỏ gán hết", role: .destructive) {
                    shortcuts.clearAll()
                }
                Button("Huỷ", role: .cancel) { }
            }
        }
        .preferredColorScheme(.dark)
        .onChange(of: masterEnabled) { _, on in
            ClipCoordinator.shared.setEnabled(on)
            if on {
                island.setEnabled(true)
                island.sync(items: store.items)
            }
        }
        .onChange(of: retentionDays) { _, newValue in
            store.purgeExpired(retentionDays: newValue)
            island.sync(items: store.items)
        }
    }

    // MARK: - Công tắc tổng

    private var generalSection: some View {
        Section {
            Toggle(isOn: $masterEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(masterEnabled ? "ClipDynamic đang bật" : "ClipDynamic đã tắt")
                        .font(.subheadline.weight(.semibold))
                    Text(masterEnabled
                         ? "Đảo động, âm thanh nền và theo dõi bộ nhớ tạm cùng chạy."
                         : "Đã dừng hết: không theo dõi, không chạy nền, đảo động tắt.")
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

    // MARK: - Trạng thái

    private var statusSection: some View {
        Section {
            statusRow(
                color: island.isLive ? .green : .orange,
                title: island.isLive ? "Đảo động đang bật" : "Đảo động chưa bật",
                detail: island.lastError ?? "Nhấn giữ đảo để xem 3 mục mới nhất + nút sao chép."
            )

            statusRow(
                color: keepAlive.isRunning ? .green : (keepAliveEnabled ? .orange : .secondary),
                title: keepAlive.isRunning
                    ? "Đang chạy nền bằng âm thanh"
                    : (keepAliveEnabled ? "Chưa giữ được nền" : "Chạy nền đang tắt"),
                detail: keepAlive.lastError ?? "Chỉ một phiên âm thanh im lặng, không nghe thấy gì, không có khung nào trên màn hình."
            )

            statusRow(
                color: notifier.notificationsEnabled ? .green : .orange,
                title: notifier.notificationsEnabled ? "Thông báo đã bật" : "Thông báo chưa bật",
                detail: notifier.notificationsEnabled
                    ? "Copy ở app khác là có thông báo ngay, kể cả khi ClipDynamic đang ở nền."
                    : "Chưa có quyền thông báo thì iOS không hiện popup khi bạn copy."
            )

            statusRow(
                color: watcher.needsPastePermission ? .orange : .green,
                title: watcher.needsPastePermission ? "iOS đang chặn đọc bộ nhớ tạm" : "Quyền dán đang ổn",
                detail: watcher.needsPastePermission
                    ? "Cài đặt › ClipDynamic › Dán từ ứng dụng khác › Cho phép."
                    : "Đã đọc được nội dung bạn copy."
            )
        } header: {
            Text("Trạng thái")
        }
    }

    // MARK: - Quyền

    private var permissionSection: some View {
        Section {
            Button {
                Notifier.shared.openSystemSettings()
            } label: {
                Label("Mở Cài đặt hệ thống của ClipDynamic", systemImage: "gearshape.2")
                    .font(.subheadline.weight(.semibold))
            }

            if !notifier.notificationsEnabled {
                Button {
                    Notifier.shared.requestPermission()
                } label: {
                    Label("Xin quyền thông báo", systemImage: "bell.badge")
                        .font(.subheadline.weight(.semibold))
                }
            }

            if watcher.needsPastePermission {
                Button {
                    PasteboardWatcher.shared.capturePendingNow()
                } label: {
                    Label("Lưu nội dung đang chờ", systemImage: "arrow.down.doc")
                        .font(.subheadline.weight(.semibold))
                }
            }
        } header: {
            Text("Quyền")
        } footer: {
            Text("Để iOS không hỏi “Cho phép dán?” mỗi lần: Cài đặt › ClipDynamic › Dán từ ứng dụng khác › Cho phép.")
                .font(.caption2)
        }
    }

    // MARK: - Chạy nền

    private var backgroundSection: some View {
        Section {
            Toggle(isOn: $keepAliveEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Giữ chạy nền bằng âm thanh")
                        .font(.subheadline.weight(.semibold))
                    Text(keepAlive.isRunning
                         ? "Đang chạy: một đoạn âm thanh im lặng giữ app sống, đảo động vẫn cập nhật."
                         : "Bật lên thì vuốt app ra vẫn theo dõi được bộ nhớ tạm. Không hiện khung nào trên màn hình.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
            }
        } header: {
            Text("Chạy nền")
        } footer: {
            Text("Bản 1.11 đã bỏ hoàn toàn cửa sổ PiP. Cách giữ nền bây giờ là phát một file im lặng lặp lại — bạn không nghe thấy gì và không thấy khung nào trên màn hình. Đổi lại pin hao hơn một chút khi app ở nền; nếu thấy tốn pin thì gạt công tắc này tắt đi, đổi lại app có thể bị iOS tạm dừng khi ở nền.")
                .font(.caption2)
        }
    }

    // MARK: - Bộ nhớ tạm

    private var clipboardSection: some View {
        Section {
            HStack {
                Text("Số mục đang lưu")
                Spacer()
                Text("\(store.items.count)")
                    .foregroundStyle(.secondary)
            }

            Picker("Tự xoá sau", selection: $retentionDays) {
                Text("24 giờ").tag(1)
                Text("7 ngày").tag(7)
                Text("Không xoá").tag(0)
            }
            .pickerStyle(.segmented)

            Button {
                let before = store.items.count
                PasteboardWatcher.shared.capturePendingNow()
                island.sync(items: store.items)
                if store.items.count > before {
                    say("Đã lưu nội dung vừa copy")
                } else if PasteboardWatcher.shared.needsPastePermission {
                    say("iOS chưa cho đọc — chọn “Cho phép dán” trong Cài đặt")
                } else {
                    say("Bộ nhớ tạm không có gì mới")
                }
            } label: {
                Label("Dán nội dung vừa copy", systemImage: "doc.on.clipboard")
                    .font(.subheadline.weight(.semibold))
            }

            if !store.items.isEmpty {
                Button(role: .destructive) {
                    confirmClearClips = true
                } label: {
                    Label("Xoá toàn bộ bảng tạm", systemImage: "trash")
                        .font(.subheadline.weight(.semibold))
                }
            }
        } header: {
            Text("Bộ nhớ tạm")
        }
    }

    // MARK: - Lối tắt

    private var shortcutSection: some View {
        Section {
            Picker("Số ô lối tắt", selection: $shortcutCount) {
                Text("4 ô").tag(4)
                Text("8 ô").tag(8)
            }
            .pickerStyle(.segmented)

            HStack {
                Text("Đã gán")
                Spacer()
                Text("\(shortcuts.targets.count) ô")
                    .foregroundStyle(.secondary)
            }

            if !shortcuts.targets.isEmpty {
                Button(role: .destructive) {
                    confirmClearSlots = true
                } label: {
                    Label("Bỏ gán tất cả ô", systemImage: "rectangle.badge.minus")
                        .font(.subheadline.weight(.semibold))
                }
            }
        } header: {
            Text("Ô lối tắt")
        } footer: {
            Text("Gán ở màn hình chính: chạm ô có dấu ＋ để chọn ứng dụng. Nhấn giữ ô đã gán để đổi hoặc bỏ gán.")
                .font(.caption2)
        }
    }

    // MARK: - Giới thiệu

    private var aboutSection: some View {
        Section {
            HStack {
                Text("Phiên bản")
                Spacer()
                Text(Self.appVersion)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Text("Đảo động")
                Spacer()
                Text(island.isSupported ? "Hỗ trợ" : "Máy không hỗ trợ")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Về ClipDynamic")
        } footer: {
            Text("Chữ và ảnh được lưu ngay trên máy bạn. Không có máy chủ, không có tài khoản.")
                .font(.caption2)
        }
    }

    // MARK: - Helpers

    private func statusRow(color: Color, title: String, detail: String) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(color)
                .frame(width: 9, height: 9)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }

    private func say(_ text: String) {
        Notifier.shared.info(text)
    }

    private static var appVersion: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.11"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "11"
        return "\(short) (\(build))"
    }
}

// MARK: - Gán ứng dụng cho một ô
// BẢN 1.11: chọn được mọi ứng dụng — có ô tìm kiếm, tab "Trên máy",
// danh mục nhóm theo chủ đề, và 2 đường dự phòng (URL tự nhập / Phím tắt).

struct ShortcutPickerView: View {

    let slot: Int

    @ObservedObject private var shortcuts = ShortcutStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var showInstalledOnly = false
    @State private var installed: Set<String>? = nil
    @State private var detecting = false

    @State private var customName = ""
    @State private var customURL = ""
    @State private var shortcutName = ""

    private let columns = [GridItem(.adaptive(minimum: 76), spacing: 14)]

    var body: some View {
        NavigationStack {
            List {
                currentSection
                pickerSection
                customSection
                shortcutSection
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color(hex: 0x0A0A0B).ignoresSafeArea())
            .navigationTitle("Ô lối tắt \(slot + 1)")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "Tìm ứng dụng (Zalo, MoMo, TikTok…)")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Huỷ") { dismiss() }
                }
            }
            .onAppear(perform: detectIfNeeded)
        }
        .preferredColorScheme(.dark)
    }

    // MARK: Ô đang gán

    @ViewBuilder
    private var currentSection: some View {
        if let current = shortcuts.target(slot: slot) {
            Section {
                HStack(spacing: 12) {
                    Text(current.emoji)
                        .font(.system(size: 26))
                        .frame(width: 44, height: 44)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color(hexString: current.tintHex).opacity(0.35))
                        )

                    VStack(alignment: .leading, spacing: 3) {
                        Text(current.title)
                            .font(.subheadline.weight(.semibold))
                        Text(current.urlString)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Button(role: .destructive) {
                    shortcuts.clear(slot: slot)
                    dismiss()
                } label: {
                    Label("Bỏ gán ô này", systemImage: "trash")
                        .font(.subheadline.weight(.semibold))
                }
            } header: {
                Text("Ô số \(slot + 1) đang gán")
            }
        }
    }

    // MARK: Danh mục ứng dụng

    private var pickerSection: some View {
        Section {
            Picker("", selection: $showInstalledOnly) {
                Text("Tất cả").tag(false)
                Text("Trên máy").tag(true)
            }
            .pickerStyle(.segmented)
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))

            if showInstalledOnly && installed == nil {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Đang dò ứng dụng trên máy…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
            }

            ForEach(visibleGroups, id: \.name) { group in
                if !group.items.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(group.name)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .textCase(.uppercase)

                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(group.items) { preset in
                                appButton(preset)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        } header: {
            Text("Chọn ứng dụng")
        } footer: {
            Text(showInstalledOnly
                 ? "iOS không cho app đọc danh sách ứng dụng đã cài, nên chỉ dò được những app có scheme khai báo sẵn (khoảng 50 app phổ biến). App khác cứ chọn ở tab “Tất cả” — vẫn mở bình thường."
                 : "Chạm một ứng dụng để gán vào ô số \(slot + 1). Danh mục hơn 120 app, gõ tên để lọc nhanh.")
                .font(.caption2)
        }
    }

    private func appButton(_ preset: AppPreset) -> some View {
        Button {
            assign(preset)
        } label: {
            VStack(spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(hexString: preset.tintHex),
                                    Color(hexString: preset.tintHex).opacity(0.55)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 58, height: 58)
                        .overlay(
                            Text(preset.emoji)
                                .font(.system(size: 24))
                        )

                    if installed?.contains(preset.id) == true {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white, Color.green)
                            .padding(2)
                    }
                }

                Text(preset.title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    private struct CatalogGroup: Identifiable {
        var id: String { name }
        let name: String
        let items: [AppPreset]
    }

    private var visibleGroups: [CatalogGroup] {
        let q = query.trimmed.lowercased()

        var base = AppCatalog.presets
        if let installed, showInstalledOnly {
            base = base.filter { installed.contains($0.id) }
        }
        if !q.isEmpty {
            base = base.filter { $0.title.lowercased().contains(q) || $0.scheme.lowercased().contains(q) }
        }

        let order = ["Việt Nam", "Ngân hàng", "Mạng xã hội", "Tiện ích", "Giải trí", "Công việc", "Đời sống", "Khác"]
        var groups: [CatalogGroup] = []

        for name in order {
            let items = base.filter { $0.group == name }
            if !items.isEmpty { groups.append(CatalogGroup(name: name, items: items)) }
        }

        return groups
    }

    // MARK: URL tự nhập

    private var customSection: some View {
        Section {
            TextField("Tên hiển thị", text: $customName)
            TextField("URL scheme (ví dụ momo://)", text: $customURL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)

            Button {
                assignCustom()
            } label: {
                Label("Gán URL này", systemImage: "link")
                    .font(.subheadline.weight(.semibold))
            }
            .disabled(customURL.trimmed.isEmpty)
        } header: {
            Text("URL tuỳ chỉnh")
        } footer: {
            Text("Cho ứng dụng không có trong danh mục. Nếu biết app mở bằng scheme gì (ví dụ momo://, be://, vcbmb://) thì điền vào đây.")
                .font(.caption2)
        }
    }

    // MARK: Phím tắt

    private var shortcutSection: some View {
        Section {
            TextField("Tên phím tắt", text: $shortcutName)
            Button {
                assignShortcut()
            } label: {
                Label("Gán phím tắt", systemImage: "bolt.fill")
                    .font(.subheadline.weight(.semibold))
            }
            .disabled(shortcutName.trimmed.isEmpty)
        } header: {
            Text("Chạy một Phím tắt")
        } footer: {
            Text("Cách chắc ăn cho MỌI ứng dụng: mở app Phím tắt, tạo phím tắt có hành động “Mở ứng dụng”, đặt tên, rồi gán đúng tên đó ở đây.")
                .font(.caption2)
        }
    }

    // MARK: - Actions

    private func detectIfNeeded() {
        guard installed == nil, !detecting else { return }
        detecting = true
        let found = ShortcutStore.shared.detectInstalled()
        installed = found
        detecting = false
    }

    private func assign(_ preset: AppPreset) {
        ShortcutStore.shared.assign(
            ShortcutTarget(
                slot: slot,
                title: preset.title,
                urlString: preset.scheme,
                emoji: preset.emoji,
                tintHex: preset.tintHex
            )
        )
        dismiss()
    }

    private func assignCustom() {
        let url = customURL.trimmed
        guard !url.isEmpty else { return }

        let name = customName.trimmed
        let title = name.isEmpty ? (URL(string: url)?.scheme ?? "Ứng dụng") : name
        let emoji = name.isEmpty ? "🔗" : String(name.prefix(1)).uppercased()

        ShortcutStore.shared.assign(
            ShortcutTarget(
                slot: slot,
                title: String(title.prefix(14)),
                urlString: url,
                emoji: emoji,
                tintHex: "4A4A4F"
            )
        )
        dismiss()
    }

    private func assignShortcut() {
        let name = shortcutName.trimmed
        guard !name.isEmpty else { return }

        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#")
        let encoded = name.addingPercentEncoding(withAllowedCharacters: allowed) ?? name
        let url = "shortcuts://run-shortcut?name=\(encoded)"

        ShortcutStore.shared.assign(
            ShortcutTarget(
                slot: slot,
                title: String(name.prefix(14)),
                urlString: url,
                emoji: "⚡",
                tintHex: "8E44AD"
            )
        )
        dismiss()
    }
}

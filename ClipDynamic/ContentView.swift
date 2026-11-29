// ContentView.swift
// ClipDynamic — Main UI + Live Activity control
// iOS 18.0, SwiftUI

import SwiftUI
import SwiftData
import ActivityKit
import UIKit

@MainActor
struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ClipboardItem.createdAt, order: .reverse)
    private var items: [ClipboardItem]

    @AppStorage("retentionDays") private var retentionDays: Int = 1 // 1=24h, 7=7 ngày, 0=mãi mãi
    @State private var activity: Activity<ClipDynamicAttributes>?

    var body: some View {
        NavigationStack {
            List {
                // Retention picker
                Section("Tự xoá sau") {
                    Picker("", selection: $retentionDays) {
                        Text("24 giờ").tag(1)
                        Text("7 ngày").tag(7)
                        Text("Không xoá").tag(0)
                    }
                    .pickerStyle(.segmented)
                }

                // Clipboard history
                Section("Lịch sử (\(items.count))") {
                    if items.isEmpty {
                        Text("Chưa có gì. Copy một đoạn text rồi mở lại app.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(items) { item in
                        ClipItemRow(item: item)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                ClipboardManager.shared.copyToClipboard(item)
                                updateActivity()
                            }
                    }
                    .onDelete(perform: deleteItems)
                }
            }
            .navigationTitle("ClipDynamic")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                checkClipboard()
                startActivityIfNeeded()
            }
        }
    }

    private func checkClipboard() {
        ClipboardManager.shared.checkAndSave(
            context: modelContext,
            retentionDays: retentionDays
        )
        updateActivity()
    }

    private func startActivityIfNeeded() {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        guard activity == nil else { return }

        let preview = items.first?.text ?? items.first?.type ?? "Trống"
        let state = ClipDynamicAttributes.ContentState(
            previewText: preview,
            itemCount: items.count
        )
        let attr = ClipDynamicAttributes()

        activity = try? Activity.request(
            attributes: attr,
            content: .init(state: state, staleDate: nil),
            pushType: nil
        )
    }

    private func updateActivity() {
        let preview = items.first?.text ?? items.first?.type ?? "Trống"
        let state = ClipDynamicAttributes.ContentState(
            previewText: preview,
            itemCount: items.count
        )
        Task {
            await activity?.update(.init(state: state, staleDate: nil))
        }
    }

    private func deleteItems(at offsets: IndexSet) {
        offsets.map { items[$0] }.forEach { modelContext.delete($0) }
        try? modelContext.save()
        updateActivity()
    }
}

// MARK: - Row
struct ClipItemRow: View {
    let item: ClipboardItem

    var body: some View {
        HStack {
            if let text = item.text {
                Text(text)
                    .lineLimit(2)
                    .font(.body)
            } else if let data = item.imageData,
                      let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 60, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            Spacer()
            Text(item.createdAt.formatted(.relative(presentation: .named)))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

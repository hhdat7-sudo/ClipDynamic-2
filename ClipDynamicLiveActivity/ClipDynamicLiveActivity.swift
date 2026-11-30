// ClipDynamicLiveActivity.swift
// Dynamic Island + màn hình khoá.
//
// Bản 9: mỗi dòng có NÚT SAO CHÉP riêng — bấm là copy.
// Nút dùng Link(clipdynamic://copy?id=…) để app tự copy trong process của app.
// (Button(intent:) của bản 3–8 bị chạy nhầm ở process extension -> không copy được.)
//
// @main BẮT BUỘC có — thiếu là build ra .appex nhưng hệ thống không load.

import Foundation
import ActivityKit
import WidgetKit
import SwiftUI
import AppIntents

struct ClipDynamicLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ClipDynamicAttributes.self) { context in

            // ===== Màn hình khoá / banner =====
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    Image(systemName: "doc.on.clipboard.fill")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.cyan)
                    Text("Bảng tạm")
                        .font(.caption.weight(.semibold))
                    Spacer(minLength: 0)
                    Text("\(context.state.total)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                }

                if context.state.rows.isEmpty {
                    Text("Chưa có gì — copy một đoạn là hiện ở đây")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(context.state.rows.prefix(3)) { row in
                        CopyRow(row: row, copied: context.state.lastCopiedID == row.id)
                    }
                }
            }
            .padding(14)
            .widgetURL(URL(string: "clipdynamic://sheet"))
            .activityBackgroundTint(Color.black.opacity(0.72))
            .activitySystemActionForegroundColor(.white)

        } dynamicIsland: { context in

            DynamicIsland {

                // ===== Mở rộng (nhấn giữ) =====
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "doc.on.clipboard.fill")
                        .font(.title3)
                        .foregroundStyle(.cyan)
                        .padding(.leading, 4)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    Text("\(context.state.total) mục")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.trailing, 6)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 5) {
                        if context.state.rows.isEmpty {
                            Text("Chưa có gì trong bảng tạm")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(context.state.rows.prefix(3)) { row in
                                CopyRow(row: row, copied: context.state.lastCopiedID == row.id)
                            }
                        }

                        Link(destination: URL(string: "clipdynamic://sheet")!) {
                            HStack(spacing: 4) {
                                Text("Mở bảng tạm")
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 8, weight: .bold))
                            }
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.cyan)
                        }
                        .padding(.top, 1)
                    }
                    .padding(.horizontal, 4)
                    .padding(.bottom, 2)
                }

            } compactLeading: {
                Image(systemName: "doc.on.clipboard.fill")
                    .foregroundStyle(.cyan)
            } compactTrailing: {
                Text("\(context.state.total)")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.cyan)
            } minimal: {
                Image(systemName: "doc.on.clipboard.fill")
                    .foregroundStyle(.cyan)
            }
            .keylineTint(.cyan)
        }
    }
}

// Một dòng + nút sao chép
//
// BẢN 9: nút sao chép dùng Link (mở app qua clipdynamic://copy?id=…&p=…)
// thay cho Button(intent:).
//
// Vì sao: Button(intent:) trong Live Activity có thể bị chạy ở process của
// widget extension — ở đó KHÔNG thấy clips.json của app và KHÔNG ghi được vào
// UIPasteboard. Kết quả: bấm không copy được gì, cũng không báo lỗi.
// Link thì luôn mở app thật -> việc copy chạy trong process của app -> chắc chắn.
private struct CopyRow: View {
    let row: ClipRow
    let copied: Bool

    private var copyURL: URL? {
        var c = URLComponents()
        c.scheme = "clipdynamic"
        c.host = "copy"
        c.queryItems = [
            URLQueryItem(name: "id", value: row.id),
            URLQueryItem(name: "p", value: row.preview)
        ]
        return c.url
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: row.isImage ? "photo" : "text.alignleft")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: 12)

            Text(row.preview.isEmpty ? "—" : row.preview)
                .font(.caption2)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 4)

            if let url = copyURL {
                Link(destination: url) {
                    Image(systemName: copied ? "checkmark.circle.fill" : "doc.on.doc")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(copied ? Color.green : Color.cyan)
                        .frame(width: 34, height: 24)
                        .contentShape(Rectangle())
                }
            }
        }
    }
}

// ===== Entry point của extension =====
@main
struct ClipDynamicWidgetBundle: WidgetBundle {
    var body: some Widget {
        ClipDynamicLiveActivityWidget()
    }
}

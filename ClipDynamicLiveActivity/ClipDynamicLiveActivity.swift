// ClipDynamicLiveActivity.swift
// Dynamic Island + màn hình khoá.
//
// @main BẮT BUỘC có — thiếu là build ra .appex nhưng hệ thống không load,
// đảo động không bao giờ hiện dù code đúng.

import ActivityKit
import WidgetKit
import SwiftUI

struct ClipDynamicLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ClipDynamicAttributes.self) { context in

            // ===== Màn hình khoá / banner =====
            VStack(alignment: .leading, spacing: 8) {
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

                ForEach(context.state.rows.prefix(3)) { row in
                    MiniRow(row: row)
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
                                MiniRow(row: row)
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

// Một dòng gọn bên trong đảo / màn hình khoá
private struct MiniRow: View {
    let row: ClipRow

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

            Spacer(minLength: 0)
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

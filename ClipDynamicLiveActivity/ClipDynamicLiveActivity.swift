// ClipDynamicLiveActivity.swift
// ClipDynamic — Dynamic Island / Lock Screen UI
// iOS 18.0, ActivityKit + WidgetKit
//
// LƯU Ý: ClipDynamicAttributes KHÔNG khai báo ở đây nữa.
// Nó nằm ở ClipDynamic/ClipDynamicAttributes.swift và được compile vào cả 2 target.

import ActivityKit
import WidgetKit
import SwiftUI

// MARK: - Widget
struct ClipDynamicLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ClipDynamicAttributes.self) { context in
            // Lock screen banner (bắt buộc phải có)
            HStack(spacing: 12) {
                Image(systemName: "doc.on.clipboard")
                    .font(.title3)
                    .foregroundStyle(.blue)
                Text(context.state.previewText)
                    .lineLimit(1)
                    .font(.subheadline)
                Spacer(minLength: 0)
                Text("\(context.state.itemCount)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .activityBackgroundTint(Color.black.opacity(0.55))
            .activitySystemActionForegroundColor(.white)

        } dynamicIsland: { context in
            DynamicIsland {
                // Expanded — hiện khi nhấn giữ
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "doc.on.clipboard")
                        .font(.title2)
                        .foregroundStyle(.blue)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text("\(context.state.itemCount) items")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.state.previewText)
                        .font(.body)
                        .lineLimit(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal)
                }
            } compactLeading: {
                Image(systemName: "doc.on.clipboard")
                    .foregroundStyle(.blue)
            } compactTrailing: {
                Text("\(context.state.itemCount)")
                    .font(.caption2)
            } minimal: {
                Image(systemName: "doc.on.clipboard")
            }
        }
    }
}

// MARK: - Entry point của extension
// App extension dạng Widget BẮT BUỘC phải có @main + WidgetBundle.
// Thiếu phần này thì build ra .appex nhưng bundle không load được,
// Live Activity không bao giờ hiện dù code đúng.
@main
struct ClipDynamicWidgetBundle: WidgetBundle {
    var body: some Widget {
        ClipDynamicLiveActivityWidget()
    }
}

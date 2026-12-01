// HistoryRowView.swift
// Dòng bảng tạm với swipe trái để xoá (vào thùng rác).
//
// • Vuốt nhẹ (<40% màn hình): snap hiện nút đỏ "Xoá"
// • Vuốt mạnh (≥40% màn hình): xoá thẳng, không cần bấm nút
// • Chạm nút đỏ: xoá
// • Vuốt phải / nhả giữa chừng: snap về 0

import SwiftUI
import UIKit

struct HistoryRowView: View {

    let item: ClipEntry
    let flashID: String?
    let onCopy: () -> Void
    let onDelete: () -> Void
    let onTapThumbnail: () -> Void

    @State private var dragOffset: CGFloat = 0
    @State private var isDraggingH = false   // đang drag ngang (khoá scroll dọc)

    private let deleteWidth: CGFloat  = 80
    private let snapThreshold: CGFloat = 44    // past this → snap to show button
    private let fullThreshold: CGFloat = UIScreen.main.bounds.width * 0.38

    private var flashing: Bool { flashID == item.id }
    private let accent = Color(hex: 0x4FC3F7)

    var body: some View {
        ZStack(alignment: .trailing) {

            // Nút xoá — hiện phía sau khi kéo
            Button {
                triggerDelete()
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "trash.fill")
                        .font(.system(size: 15, weight: .semibold))
                    Text("Xoá")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(.white)
                .frame(width: deleteWidth)
                .frame(maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color(hex: 0xFF3B30))
                )
            }
            .buttonStyle(.plain)
            .opacity(dragOffset < -8 ? 1 : 0)
            .scaleEffect(x: min(1, (-dragOffset) / deleteWidth),
                         y: 1,
                         anchor: .trailing)

            // Nội dung dòng
            rowContent
                .offset(x: dragOffset)
                .gesture(
                    DragGesture(minimumDistance: 10, coordinateSpace: .local)
                        .onChanged { value in
                            let h = value.translation.width
                            let v = value.translation.height
                            // Chỉ bắt đầu lock khi gesture đủ ngang
                            if !isDraggingH {
                                guard abs(h) > abs(v) && abs(h) > 12 else { return }
                                isDraggingH = true
                            }
                            guard isDraggingH else { return }

                            if h < 0 {
                                // Kéo trái — rubber-band sau deleteWidth
                                if h < -deleteWidth {
                                    dragOffset = -deleteWidth + (h + deleteWidth) * 0.25
                                } else {
                                    dragOffset = h
                                }
                            } else if dragOffset < 0 {
                                // Kéo phải để thu lại
                                dragOffset = min(0, dragOffset + h * 0.7)
                            }
                        }
                        .onEnded { value in
                            isDraggingH = false
                            let h = value.translation.width
                            let velocity = value.predictedEndTranslation.width

                            // Full swipe hoặc velocity mạnh
                            if h < -fullThreshold || velocity < -UIScreen.main.bounds.width * 0.6 {
                                triggerDelete()
                            } else if dragOffset < -snapThreshold {
                                // Snap to show button
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
                                    dragOffset = -deleteWidth
                                }
                            } else {
                                // Snap về 0
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
                                    dragOffset = 0
                                }
                            }
                        }
                )
        }
        .clipped()
    }

    private var rowContent: some View {
        HStack(spacing: 12) {
            thumbnailView
                .frame(width: 42, height: 42)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .highPriorityGesture(
                    TapGesture().onEnded { onTapThumbnail() }
                )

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

            Button { onCopy() } label: {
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
            if dragOffset < -8 {
                // Đang mở nút xoá → chạm đâu cũng đóng lại
                withAnimation(.spring(response: 0.3)) { dragOffset = 0 }
            } else {
                onCopy()
            }
        }
        .contextMenu {
            if item.isImage {
                Button { onTapThumbnail() } label: {
                    Label("Xem ảnh to", systemImage: "arrow.up.left.and.arrow.down.right")
                }
            }
            Button { onCopy() } label: {
                Label("Sao chép lại", systemImage: "doc.on.doc")
            }
            Button(role: .destructive) { onDelete() } label: {
                Label("Chuyển vào thùng rác", systemImage: "trash")
            }
        }
    }

    @ViewBuilder
    private var thumbnailView: some View {
        if item.isImage {
            if let image = ClipStorage.shared.image(for: item) {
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
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(hex: 0x1F6FEB).opacity(0.22))
                    Image(systemName: "photo")
                        .font(.system(size: 15))
                        .foregroundStyle(Color(hex: 0x4FC3F7))
                }
            }
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(hex: 0x1F6FEB).opacity(0.22))
                Image(systemName: "doc.text.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(Color(hex: 0x4FC3F7))
            }
        }
    }

    private func triggerDelete() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        withAnimation(.easeIn(duration: 0.22)) {
            dragOffset = -UIScreen.main.bounds.width
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            onDelete()
            dragOffset = 0
        }
    }
}

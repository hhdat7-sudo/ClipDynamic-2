// TrashView.swift
// Thùng rác — xem, khôi phục, xoá vĩnh viễn các mục đã xoá.
// Tự dọn sau 30 ngày.

import SwiftUI
import UIKit

struct TrashView: View {

    @EnvironmentObject private var store: ClipStorage
    @Environment(\.dismiss) private var dismiss

    @State private var confirmClearTrash = false
    private let accent = Color(hex: 0x4FC3F7)

    var body: some View {
        NavigationStack {
            ZStack {
                Color(hex: 0x0A0A0B).ignoresSafeArea()

                if store.trashedItems.isEmpty {
                    emptyState
                } else {
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 0) {
                            Text("Tự xoá sau 30 ngày · \(store.trashedItems.count) mục")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.35))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)

                            VStack(spacing: 0) {
                                ForEach(store.trashedItems) { item in
                                    trashRow(item)

                                    if item.id != store.trashedItems.last?.id {
                                        Rectangle()
                                            .fill(Color.white.opacity(0.06))
                                            .frame(height: 1)
                                            .padding(.leading, 60)
                                    }
                                }
                            }
                            .background(
                                RoundedRectangle(cornerRadius: 22, style: .continuous)
                                    .fill(Color.white.opacity(0.05))
                            )
                            .padding(.horizontal, 16)
                            .padding(.bottom, 32)
                        }
                    }
                }
            }
            .navigationTitle("Thùng rác")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Đóng") { dismiss() }
                        .foregroundStyle(accent)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if !store.trashedItems.isEmpty {
                        Button("Xoá tất cả") {
                            confirmClearTrash = true
                        }
                        .foregroundStyle(Color(hex: 0xFF3B30))
                    }
                }
            }
            .confirmationDialog("Xoá vĩnh viễn tất cả?", isPresented: $confirmClearTrash, titleVisibility: .visible) {
                Button("Xoá vĩnh viễn", role: .destructive) {
                    store.clearTrash()
                }
                Button("Huỷ", role: .cancel) { }
            } message: {
                Text("Các mục trong thùng rác sẽ bị xoá hoàn toàn, không thể khôi phục.")
            }
        }
        .preferredColorScheme(.dark)
    }

    private func trashRow(_ item: ClipEntry) -> some View {
        HStack(spacing: 12) {
            trashThumbnail(item)
                .frame(width: 42, height: 42)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(item.isImage ? "Ảnh" : item.preview)
                    .font(.system(size: 14))
                    .foregroundStyle(.white)
                    .lineLimit(2)

                Text("Xoá \(item.createdAt.formatted(.relative(presentation: .named)))")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.4))
            }

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                // Khôi phục
                Button {
                    store.restoreFromTrash(item)
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(accent)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)

                // Xoá vĩnh viễn
                Button {
                    store.deleteFromTrash(item)
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                } label: {
                    Image(systemName: "trash.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(hex: 0xFF3B30))
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private func trashThumbnail(_ item: ClipEntry) -> some View {
        if item.isImage, let image = store.image(for: item) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .grayscale(0.6)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.1), lineWidth: 1)
                )
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(0.07))
                Image(systemName: item.isImage ? "photo" : "doc.text.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(.white.opacity(0.35))
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "trash")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(.white.opacity(0.2))
            Text("Thùng rác trống")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
            Text("Vuốt trái trên mục bảng tạm để chuyển vào đây.")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.35))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
    }
}

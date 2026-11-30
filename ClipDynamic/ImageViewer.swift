// ImageViewer.swift
// Xem ảnh trong bảng tạm ở dạng phóng to — bản 1.11
//
// Yêu cầu của bạn:
//   • Ảnh thu nhỏ trong bảng tạm để nhìn là biết ảnh gì.
//   • Chạm vào ảnh đó -> phóng to đúng tỉ lệ ảnh (không bóp méo).
//   • Khi đang xem to có nút (x) đóng và nút (copy) sao chép.
//   • Chạm ra ngoài vùng ảnh -> quay lại bảng tạm, không cần bấm (x).
//
// Cách làm: nền đen toàn màn hình, ảnh nằm giữa theo tỉ lệ gốc.
// Chạm vào nền = đóng; chạm vào chính ảnh = không làm gì.

import SwiftUI
import UIKit

/// Gói ảnh đang xem to (Identifiable để dùng với state/overlay).
struct ViewerItem: Identifiable {
    let id: String
    let image: UIImage
}

struct ImageViewerOverlay: View {

    let item: ViewerItem
    var onCopy: () -> Void
    var onClose: () -> Void

    @State private var appeared = false
    @State private var copiedFlash = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // Nền đen — chạm vào đây là quay lại danh sách
                Color.black
                    .opacity(appeared ? 0.97 : 0)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { close() }

                // Ảnh giữ đúng tỉ lệ gốc, vừa khung màn hình
                // Khung ảnh = đúng vùng ảnh sau khi co theo tỉ lệ gốc.
                // Nhờ vậy chạm vào phần viền đen (ngoài ảnh) là hủy, không bị ảnh nuốt cú chạm.
                let fitted = fittedSize(in: geo.size)

                Image(uiImage: item.image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: fitted.width, height: fitted.height)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .scaleEffect(appeared ? 1 : 0.92)
                    .opacity(appeared ? 1 : 0)
                    // Chạm vào ảnh thì không đóng (chỉ nền mới đóng)
                    .onTapGesture { }
                    .accessibilityLabel("Ảnh đang xem to")
            }
            .overlay(alignment: .topLeading) {
                circleButton(
                    icon: "xmark",
                    tint: .white,
                    background: Color.white.opacity(0.14)
                ) {
                    close()
                }
                .padding(.leading, 18)
                .padding(.top, 8)
            }
            .overlay(alignment: .topTrailing) {
                circleButton(
                    icon: copiedFlash ? "checkmark" : "doc.on.doc",
                    tint: copiedFlash ? Color(hex: 0x31D158) : .white,
                    background: Color.white.opacity(0.14)
                ) {
                    onCopy()
                    copiedFlash = true
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                        copiedFlash = false
                    }
                }
                .padding(.trailing, 18)
                .padding(.top, 8)
            }
            .overlay(alignment: .bottom) {
                Text(copiedFlash ? "Sao chép thành công" : "Chạm ra ngoài ảnh để quay lại")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(copiedFlash ? Color(hex: 0x31D158) : .white.opacity(0.55))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(
                        Capsule().fill(Color.white.opacity(0.10))
                    )
                    .padding(.bottom, 26)
                    .animation(.easeOut(duration: 0.2), value: copiedFlash)
            }
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeOut(duration: 0.22)) { appeared = true }
        }
    }

    /// Tính kích thước ảnh khi vừa khung mà vẫn giữ đúng tỉ lệ.
    private func fittedSize(in container: CGSize) -> CGSize {
        let maxW = container.width
        let maxH = container.height
        let imgW = item.image.size.width
        let imgH = item.image.size.height

        guard maxW > 0, maxH > 0, imgW > 0, imgH > 0 else { return container }

        let imageRatio = imgW / imgH
        let containerRatio = maxW / maxH

        if imageRatio > containerRatio {
            return CGSize(width: maxW, height: maxW / imageRatio)
        } else {
            return CGSize(width: maxH * imageRatio, height: maxH)
        }
    }

    private func circleButton(
        icon: String,
        tint: Color,
        background: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 38, height: 38)
                .background(Circle().fill(background))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }

    private func close() {
        withAnimation(.easeIn(duration: 0.16)) { appeared = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            onClose()
        }
    }
}

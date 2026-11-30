// ImageViewer.swift
// Xem ảnh trong bảng tạm ở dạng phóng to — bản 1.12
//
// Thay đổi so với 1.11:
//   • Hai nút (X) và (copy) định vị bằng safeAreaInsets.top — không còn chồng lấn
//     Dynamic Island, tai thỏ hay bất kỳ kiểu status bar nào.
//   • fittedSize tính trong vùng nội dung thực (loại trừ vùng nút và vùng gợi ý)
//     nên ảnh không bị khuất phía sau nút điều khiển.
//   • Hint text dùng safeAreaInsets.bottom để không bị home indicator che.
//   • Không thay đổi kiểu dáng, màu sắc hay logic của bất kỳ thành phần nào.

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

    // Kích thước nút — dùng để tính vùng dự phòng phía trên
    private let buttonSize: CGFloat = 38
    // Khoảng cách giữa đáy safe area và mép trên nút (giống padding ngang 10pt)
    private let buttonTopGap: CGFloat = 10
    // Chiều cao hint text + padding dưới của nó
    private let hintReserved: CGFloat = 50

    var body: some View {
        GeometryReader { geo in
            let topInset    = geo.safeAreaInsets.top
            let bottomInset = geo.safeAreaInsets.bottom

            // Vị trí mép trên của nút (tính từ đỉnh màn hình tuyệt đối)
            let buttonTop   = topInset + buttonTopGap

            // Vùng ảnh: loại bỏ vùng nút phía trên và vùng hint phía dưới
            let reservedTop    = buttonTop + buttonSize + 8
            let reservedBottom = max(bottomInset, 20) + hintReserved
            let availW = geo.size.width
            let availH = max(geo.size.height - reservedTop - reservedBottom, 100)

            ZStack {
                // Nền đen — chạm vào đây là quay lại danh sách
                Color.black
                    .opacity(appeared ? 0.97 : 0)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { close() }

                // Ảnh nằm trong vùng nội dung an toàn (dưới nút, trên hint)
                // Offset dịch ảnh xuống để căn giữa trong vùng nội dung thực
                let fitted = fittedSize(availW: availW, availH: availH)
                let verticalOffset = (reservedTop - reservedBottom) / 2

                Image(uiImage: item.image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: fitted.width, height: fitted.height)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .scaleEffect(appeared ? 1 : 0.92)
                    .opacity(appeared ? 1 : 0)
                    .offset(y: verticalOffset)
                    // Chạm vào ảnh thì không đóng (chỉ nền mới đóng)
                    .onTapGesture { }
                    .accessibilityLabel("Ảnh đang xem to")
            }
            // Nút X — góc trên trái, nằm dưới safe area
            .overlay(alignment: .topLeading) {
                circleButton(
                    icon: "xmark",
                    tint: .white,
                    background: Color.white.opacity(0.14)
                ) {
                    close()
                }
                .padding(.leading, 18)
                .padding(.top, buttonTop)
            }
            // Nút copy — góc trên phải, cùng hàng với nút X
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
                .padding(.top, buttonTop)
            }
            // Hint text — phía dưới, tránh home indicator
            .overlay(alignment: .bottom) {
                Text(copiedFlash ? "Sao chép thành công" : "Chạm ra ngoài ảnh để quay lại")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(copiedFlash ? Color(hex: 0x31D158) : .white.opacity(0.55))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(
                        Capsule().fill(Color.white.opacity(0.10))
                    )
                    .padding(.bottom, max(bottomInset, 20) + 10)
                    .animation(.easeOut(duration: 0.2), value: copiedFlash)
            }
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeOut(duration: 0.22)) { appeared = true }
        }
    }

    /// Tính kích thước ảnh vừa khung nội dung (vùng đã trừ nút và hint) mà giữ đúng tỉ lệ gốc.
    private func fittedSize(availW: CGFloat, availH: CGFloat) -> CGSize {
        let imgW = item.image.size.width
        let imgH = item.image.size.height

        guard availW > 0, availH > 0, imgW > 0, imgH > 0 else {
            return CGSize(width: availW, height: availH)
        }

        let imageRatio     = imgW / imgH
        let containerRatio = availW / availH

        if imageRatio > containerRatio {
            // Ảnh rộng hơn → giới hạn theo chiều ngang
            return CGSize(width: availW, height: availW / imageRatio)
        } else {
            // Ảnh cao hơn → giới hạn theo chiều dọc
            return CGSize(width: availH * imageRatio, height: availH)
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
                .frame(width: buttonSize, height: buttonSize)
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

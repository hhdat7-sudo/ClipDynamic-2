// ImageViewer.swift — bản 1.14
//
// Layout:
//   • Ảnh hiển thị trong khung cố định 3:5 (width:height), căn giữa màn hình.
//     .scaledToFill() + .clipped() → ảnh fill khung, không cắt file gốc.
//   • Hai nút X và copy nằm đúng hàng title header (cùng Y với "ClipDynamic" ở ContentView).
//     Vị trí = safeAreaInsets.top + 10pt (dưới Dynamic Island / tai thỏ / status bar).
//   • Chạm ngoài khung ảnh → đóng. Chạm trong khung → không làm gì.

import SwiftUI
import UIKit

struct ViewerItem: Identifiable {
    let id: String
    let image: UIImage
}

struct ImageViewerOverlay: View {

    let item: ViewerItem
    var onCopy: () -> Void
    var onClose: () -> Void

    @State private var appeared  = false
    @State private var copiedFlash = false

    // Khung 3:5 — width : height
    private let frameRatio: CGFloat = 3.0 / 5.0
    private let cornerRadius: CGFloat = 14

    var body: some View {
        GeometryReader { geo in
            let topInset    = geo.safeAreaInsets.top
            let bottomInset = max(geo.safeAreaInsets.bottom, 8)

            // Vị trí mép trên nút — ngay dưới safe area, cùng hàng title
            let buttonTop: CGFloat = topInset + 10

            // Kích thước khung 3:5, vừa màn hình (với padding ngang 24)
            let maxW = geo.size.width - 48
            let maxH = geo.size.height - buttonTop - 38 - 16 - bottomInset - 60
            let frame = frameSize(maxW: maxW, maxH: maxH)
            let frameW = frame.width
            let frameH = frame.height

            ZStack {
                // Nền đen — chạm = đóng
                Color.black
                    .opacity(appeared ? 0.97 : 0)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { close() }

                // Ảnh trong khung 3:5, căn giữa màn hình
                Image(uiImage: item.image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: frameW, height: frameH)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    .scaleEffect(appeared ? 1 : 0.92)
                    .opacity(appeared ? 1 : 0)
                    .onTapGesture { }   // chặn tap — không lan ra nền
                    .accessibilityLabel("Ảnh đang xem to")
            }

            // Nút X — trái, cùng hàng title
            .overlay(alignment: .topLeading) {
                circleButton(icon: "xmark", tint: .white,
                             background: Color.white.opacity(0.14)) { close() }
                    .padding(.leading, 16)
                    .padding(.top, buttonTop)
            }

            // Nút copy — phải, cùng hàng title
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
                .padding(.trailing, 16)
                .padding(.top, buttonTop)
            }

            // Hint text — phía dưới
            .overlay(alignment: .bottom) {
                Text(copiedFlash ? "Sao chép thành công" : "Chạm ra ngoài ảnh để quay lại")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(copiedFlash ? Color(hex: 0x31D158) : .white.opacity(0.55))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Color.white.opacity(0.10)))
                    .padding(.bottom, bottomInset + 12)
                    .animation(.easeOut(duration: 0.2), value: copiedFlash)
            }
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeOut(duration: 0.22)) { appeared = true }
        }
    }

    // Tính kích thước khung 3:5 vừa trong maxW × maxH
    private func frameSize(maxW: CGFloat, maxH: CGFloat) -> CGSize {
        let safeW = max(maxW, 1)
        let safeH = max(maxH, 1)
        if safeW / frameRatio <= safeH {
            return CGSize(width: safeW, height: safeW / frameRatio)
        } else {
            return CGSize(width: safeH * frameRatio, height: safeH)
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { onClose() }
    }
}

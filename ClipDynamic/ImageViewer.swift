// ImageViewer.swift — bản 1.15
//
// Thay đổi:
//   • Bỏ hoàn toàn 2 nút X và copy.
//   • Fix tap ngoài khung ảnh không đóng được: nguyên nhân là ZStack center ảnh
//     nhưng Color.black dùng .ignoresSafeArea() nên tap region không cover đều.
//     Giải pháp: dùng Color.clear fullscreen làm tap layer riêng bên dưới,
//     ảnh dùng .allowsHitTesting(true) chỉ trên đúng khung của nó.

import SwiftUI
import UIKit

struct ViewerItem: Identifiable {
    let id: String
    let image: UIImage
}

struct ImageViewerOverlay: View {

    let item: ViewerItem
    var onCopy: () -> Void   // giữ signature cũ để ContentView không cần đổi
    var onClose: () -> Void

    @State private var appeared = false

    private let frameRatio: CGFloat  = 3.0 / 5.0   // width : height
    private let cornerRadius: CGFloat = 14

    var body: some View {
        GeometryReader { geo in
            let maxW  = geo.size.width  - 48
            let maxH  = geo.size.height - 120        // khoảng thở trên + dưới
            let frame = frameSize(maxW: maxW, maxH: maxH)

            // Layer 1 — nền đen full màn hình, bắt mọi tap ngoài ảnh
            Color.black
                .opacity(appeared ? 0.97 : 0)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { close() }
                .overlay {
                    // Layer 2 — ảnh căn giữa, chặn tap của chính nó (không lan ra nền)
                    Image(uiImage: item.image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: frame.width, height: frame.height)
                        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                        .scaleEffect(appeared ? 1 : 0.92)
                        .opacity(appeared ? 1 : 0)
                        .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                        .onTapGesture { }   // nuốt tap — không lan ra Color.black
                        .accessibilityLabel("Ảnh đang xem to")
                }
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeOut(duration: 0.22)) { appeared = true }
        }
    }

    private func frameSize(maxW: CGFloat, maxH: CGFloat) -> CGSize {
        let w = max(maxW, 1)
        let h = max(maxH, 1)
        if w / frameRatio <= h {
            return CGSize(width: w, height: w / frameRatio)
        } else {
            return CGSize(width: h * frameRatio, height: h)
        }
    }

    private func close() {
        withAnimation(.easeIn(duration: 0.16)) { appeared = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { onClose() }
    }
}

// ImageViewer.swift — bản 1.13
//
// Logic layout:
//   1. Nền đen toàn màn hình (ignoresSafeArea) — chạm ngoài ảnh = đóng.
//   2. Hai nút (X) và (copy) float phía trên ảnh, luôn dưới status bar / Dynamic Island.
//      Vị trí top = safeAreaInsets.top + 10pt gap — không bao giờ chồng lấn.
//   3. Ảnh scale tối đa trong vùng an toàn:
//      • availH = screenH - (buttonTop + buttonSize + 12) - (bottomInset + hintH + 12)
//      • availW = screenW - 32 (padding trái phải)
//      Nhờ vậy ảnh không chui dưới nút và không bị hint text che.
//   4. Ảnh được đặt trong VStack với Spacer để tự căn giữa trong vùng an toàn đó,
//      không cần offset thủ công.
//   5. Hai nút nằm TRÊN ảnh (overlay .topLeading / .topTrailing trên toàn ZStack),
//      khoảng cách top đúng bằng safeAreaInsets.top + gap.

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

    @State private var appeared = false
    @State private var copiedFlash = false

    private let buttonSize: CGFloat  = 38
    private let buttonGap: CGFloat   = 10   // gap giữa đáy safe area và mép trên nút
    private let imagePadH: CGFloat   = 16   // padding trái + phải cho ảnh
    private let hintHeight: CGFloat  = 36   // chiều cao hint capsule
    private let hintGap: CGFloat     = 12   // gap giữa đáy ảnh và hint

    var body: some View {
        GeometryReader { geo in
            let topInset    = geo.safeAreaInsets.top
            let bottomInset = max(geo.safeAreaInsets.bottom, 8)

            // Vị trí mép trên nút (tuyệt đối từ đỉnh màn hình)
            let buttonTop   = topInset + buttonGap

            // Vùng ảnh: bắt đầu dưới nút, kết thúc trên hint
            let topClear    = buttonTop + buttonSize + 12
            let bottomClear = bottomInset + hintHeight + hintGap + 12
            let availW      = geo.size.width - imagePadH * 2
            let availH      = max(geo.size.height - topClear - bottomClear, 60)

            let fitted = fittedSize(availW: availW, availH: availH)

            ZStack(alignment: .top) {

                // ── Nền đen — chạm = đóng ──────────────────────────────
                Color.black
                    .opacity(appeared ? 0.97 : 0)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { close() }

                // ── Ảnh căn giữa trong vùng an toàn ───────────────────
                VStack(spacing: 0) {
                    Spacer().frame(height: topClear)

                    Image(uiImage: item.image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: fitted.width, height: fitted.height)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .scaleEffect(appeared ? 1 : 0.92)
                        .opacity(appeared ? 1 : 0)
                        .onTapGesture { }          // ảnh không đóng
                        .accessibilityLabel("Ảnh đang xem to")

                    Spacer()
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .allowsHitTesting(false)           // để nền bắt tap ngoài ảnh

                // ── Ảnh vùng hit riêng (chặn tap đúng khung ảnh) ──────
                VStack(spacing: 0) {
                    Spacer().frame(height: topClear)

                    Color.clear
                        .frame(width: fitted.width, height: fitted.height)
                        .contentShape(Rectangle())
                        .onTapGesture { }          // nuốt tap — không lan ra nền

                    Spacer()
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }

            // ── Nút X — góc trên trái, dưới status bar ─────────────────
            .overlay(alignment: .topLeading) {
                circleButton(icon: "xmark", tint: .white,
                             background: Color.white.opacity(0.14)) { close() }
                    .padding(.leading, 18)
                    .padding(.top, buttonTop)
            }

            // ── Nút copy — góc trên phải, cùng hàng nút X ──────────────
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

            // ── Hint text — phía dưới, trên home indicator ──────────────
            .overlay(alignment: .bottom) {
                Text(copiedFlash ? "Sao chép thành công" : "Chạm ra ngoài ảnh để quay lại")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(copiedFlash ? Color(hex: 0x31D158) : .white.opacity(0.55))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Color.white.opacity(0.10)))
                    .padding(.bottom, bottomInset + hintGap)
                    .animation(.easeOut(duration: 0.2), value: copiedFlash)
            }
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeOut(duration: 0.22)) { appeared = true }
        }
    }

    // Tính frame ảnh vừa khít vùng available, giữ đúng tỉ lệ gốc
    private func fittedSize(availW: CGFloat, availH: CGFloat) -> CGSize {
        let imgW = item.image.size.width
        let imgH = item.image.size.height
        guard availW > 0, availH > 0, imgW > 0, imgH > 0 else {
            return CGSize(width: availW, height: availH)
        }
        let ratio     = imgW / imgH
        let contRatio = availW / availH
        if ratio > contRatio {
            return CGSize(width: availW, height: availW / ratio)
        } else {
            return CGSize(width: availH * ratio, height: availH)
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { onClose() }
    }
}

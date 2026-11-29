// PiPKeepAlive.swift
// v5 — Cửa sổ PiP HIỂN THỊ NỘI DUNG + giữ app chạy nền.
//
// Khác bản 4 (bản 4 chỉ phát 1 video đen 16x16 nên khung PiP trống trơn):
//   • Khung PiP được VẼ nội dung thật: khung vuông 1:1, bên trong là thẻ
//     "Đã lưu ✓ + nội dung vừa copy" hoặc danh sách 3 mục mới nhất.
//   • Vuông 1:1 nên cửa sổ PiP là hình vuông; kéo 2 ngón để thu nhỏ đến
//     cỡ gần bằng icon app, iOS sẽ nhớ kích thước cho các lần sau.
//   • PiP và Dynamic Island chạy SONG SONG: module này không bao giờ đụng
//     vào Live Activity, và IslandManager cũng không đụng vào PiP.
//
// Cách vẽ: AVSampleBufferDisplayLayer + AVPictureInPictureController.ContentSource
// (iOS 15+). Mỗi khi clipboard có mục mới -> vẽ lại 1 khung 512x512 -> đẩy vào
// layer. Có ticker 1 giây đẩy lại khung hiện tại để PiP không bị "đứng hình".
//
// Vẫn giữ 2 lớp chạy nền:
//   1. Phiên audio im lặng (.playback + .mixWithOthers) -> không cắt nhạc của bạn.
//   2. Cửa sổ PiP đang phát nội dung.
// Nếu máy/iOS từ chối PiP kiểu vẽ nội dung, app tự chuyển sang engine dự phòng
// (video đen như bản 4) để việc giữ nền không bị mất.

import Foundation
import AVFoundation
import Foundation
import AVKit
import AVFoundation
import UIKit
import Combine

/// Cờ an toàn luồng cho delegate (delegate có thể bị gọi ở thread khác).
private final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    func get() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func set(_ newValue: Bool) {
        lock.lock()
        value = newValue
        lock.unlock()
    }
}

private let pipPausedFlag = LockedFlag()

/// Nội dung sẽ được vẽ vào cửa sổ PiP.
struct PiPCard: Equatable {
    var title: String
    var subtitle: String
    var lines: [String]
    var highlight: Bool
}

@MainActor
final class PiPKeepAlive: NSObject, ObservableObject {

    static let shared = PiPKeepAlive()

    enum Engine: String {
        case content    // vẽ nội dung thật
        case fallback   // video đen (dự phòng)
    }

    /// Đang bật chế độ giữ nền
    @Published private(set) var isRunning = false
    /// Cửa sổ PiP đang hiện thật
    @Published private(set) var isPiPActive = false
    /// Đang vẽ nội dung hay đã rơi về engine dự phòng
    @Published private(set) var engine: Engine = .content
    /// Lỗi gần nhất để hiện lên UI
    @Published private(set) var lastError: String?

    // Engine vẽ nội dung
    private var renderLayer: AVSampleBufferDisplayLayer?
    private var synchronizer: AVSampleBufferRenderSynchronizer?
    private var pool: CVPixelBufferPool?
    private var cached: CVPixelBuffer?
    private var card: PiPCard?
    private var ticker: Task<Void, Never>?
    private var resetTask: Task<Void, Never>?
    private var frameIndex: Int64 = 0

    // Engine dự phòng (video đen)
    private var fallbackPlayer: AVQueuePlayer?
    private var fallbackLooper: AVPlayerLooper?
    private var fallbackLayer: AVPlayerLayer?

    // Dùng chung
    private var host: UIView?
    private var pip: AVPictureInPictureController?
    private var silentPlayer: AVAudioPlayer?
    private var tokens: [NSObjectProtocol] = []
    private var bgTask: UIBackgroundTaskIdentifier = .invalid

    nonisolated override init() {
        super.init()
    }

    var isSupported: Bool {
        AVPictureInPictureController.isPictureInPictureSupported()
    }

    // MARK: - Bật / tắt

    func start() {
        guard !isRunning else { return }

        guard isSupported else {
            lastError = "Máy này không hỗ trợ PiP — chỉ theo dõi khi app đang mở."
            return
        }

        activateAudioSession()
        startSilentAudio()
        observeAppLifecycle()

        isRunning = true
        attachHost()
        buildContentEngine()
        startTicker()
    }

    func stop() {
        resetTask?.cancel()
        resetTask = nil
        ticker?.cancel()
        ticker = nil

        tokens.forEach { NotificationCenter.default.removeObserver($0) }
        tokens.removeAll()

        if let pip, pip.isPictureInPictureActive {
            pip.stopPictureInPicture()
        }
        pip?.delegate = nil
        pip = nil

        teardownEngines()

        silentPlayer?.stop()
        silentPlayer = nil

        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])

        isRunning = false
        isPiPActive = false
    }

    // MARK: - Nội dung hiển thị trong PiP

    /// Gọi mỗi khi danh sách clipboard thay đổi (hoặc khi app vào nền).
    /// `justSaved` khác nil -> hiện thẻ "Đã lưu ✓" trong ~4 giây rồi tự trở lại bảng tạm.
    func present(items: [ClipEntry], justSaved: ClipEntry?) {
        let newCard: PiPCard

        if let saved = justSaved {
            newCard = PiPCard(
                title: "Đã lưu",
                subtitle: saved.isImage ? "Ảnh mới trong bảng tạm" : "\(items.count) mục trong bảng tạm",
                lines: Array(items.prefix(2).map(Self.line)),
                highlight: true
            )
        } else if items.isEmpty {
            newCard = PiPCard(
                title: "Bảng tạm",
                subtitle: "Chưa có gì",
                lines: ["Copy một đoạn là hiện ở đây"],
                highlight: false
            )
        } else {
            newCard = PiPCard(
                title: "Bảng tạm",
                subtitle: "\(items.count) mục",
                lines: Array(items.prefix(3).map(Self.line)),
                highlight: false
            )
        }

        guard newCard != card else { return }
        card = newCard
        render()

        if justSaved != nil {
            resetTask?.cancel()
            resetTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                guard !Task.isCancelled, let self else { return }
                self.present(items: ClipStorage.shared.items, justSaved: nil)
            }
        }
    }

    /// Hiện nhanh trạng thái "đã sao chép" trong cửa sổ PiP.
    func flashCopied(preview: String) {
        let text = preview.isEmpty ? "Đã sao chép" : preview
        let newCard = PiPCard(title: "Đã sao chép", subtitle: "Sẵn sàng dán", lines: [text], highlight: true)
        guard newCard != card else { return }
        card = newCard
        render()

        resetTask?.cancel()
        resetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled, let self else { return }
            self.present(items: ClipStorage.shared.items, justSaved: nil)
        }
    }

    private static func line(_ entry: ClipEntry) -> String {
        let raw = entry.isImage ? "Ảnh đã lưu" : entry.preview
        let one = raw.replacingOccurrences(of: "\n", with: " ")
        return one.count > 34 ? String(one.prefix(34)) + "…" : one
    }

    // MARK: - Audio session

    private func activateAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            lastError = "Không mở được audio nền: \(error.localizedDescription)"
        }
    }

    private func startSilentAudio() {
        guard silentPlayer == nil else { return }
        guard let data = Self.silentWAV() else { return }

        do {
            let p = try AVAudioPlayer(data: data)
            p.numberOfLoops = -1
            p.volume = 0.0
            p.prepareToPlay()
            p.play()
            silentPlayer = p
        } catch {
            // Không chí mạng: vẫn còn lớp PiP
        }
    }

    private func ensureSilentAudioPlaying() {
        if silentPlayer == nil {
            startSilentAudio()
        } else if silentPlayer?.isPlaying != true {
            silentPlayer?.play()
        }
    }

    // MARK: - Host view (khung 44x44 gần như vô hình)

    private func attachHost() {
        if host != nil { return }

        guard let window = Self.keyWindow() else {
            lastError = "Chưa có cửa sổ app để gắn PiP."
            return
        }

        let size: CGFloat = 44
        let view = UIView(frame: CGRect(x: 0, y: window.bounds.height - size - 30, width: size, height: size))
        view.backgroundColor = .clear
        view.alpha = 0.02
        view.isUserInteractionEnabled = false
        view.clipsToBounds = true

        window.addSubview(view)
        window.bringSubviewToFront(view)
        host = view
    }

    // MARK: - Engine 1: vẽ nội dung (AVSampleBufferDisplayLayer)

    private func buildContentEngine() {
        guard engine == .content, renderLayer == nil else { return }
        attachHost()
        guard let host else { return }

        let layer = AVSampleBufferDisplayLayer()
        layer.frame = host.bounds
        layer.videoGravity = .resizeAspect
        layer.requiresFlushToResumeDecoding = false
        host.layer.addSublayer(layer)
        renderLayer = layer

        let sync = AVSampleBufferRenderSynchronizer()
        sync.addRenderer(layer)
        sync.setRate(1.0, time: .zero)
        synchronizer = sync

        pool = Self.makePool(size: Self.canvasSize)

        let source = AVPictureInPictureController.ContentSource(
            sampleBufferDisplayLayer: layer,
            playbackDelegate: self
        )
        let controller = AVPictureInPictureController(contentSource: source)
        controller.delegate = self
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        pip = controller

        // Vẽ ngay khung đầu tiên để PiP có nội dung trước khi bật
        if card == nil {
            present(items: ClipStorage.shared.items, justSaved: nil)
        } else {
            render()
        }
    }

    private static let canvasSize = 512

    private func render() {
        guard let card, let pool else { return }
        let image = Self.drawCard(card, size: CGFloat(Self.canvasSize))
        guard let buffer = Self.pixelBuffer(from: image, pool: pool) else { return }
        cached = buffer
        enqueue(buffer)
    }

    private func enqueue(_ buffer: CVPixelBuffer) {
        guard let layer = renderLayer else { return }

        if layer.status == .failed {
            layer.flush()
        }

        var format: CMFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: buffer,
            formatDescriptionOut: &format
        )
        guard let format else { return }

        // PTS tăng dần nhưng luôn chậm hơn đồng hồ thật -> khung được hiện ngay
        // (kèm cờ DisplayImmediately bên dưới) nên cửa sổ PiP không bao giờ trống.
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 6, timescale: 600),
            presentationTimeStamp: CMTime(value: frameIndex, timescale: 600),
            decodeTimeStamp: .invalid
        )

        var sampleBuffer: CMSampleBuffer?
        let status = CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: buffer,
            formatDescription: format,
            sampleTiming: &timing,
            sampleBufferOut: &sampleBuffer
        )
        guard status == noErr, let sampleBuffer else { return }

        CMSetAttachment(
            sampleBuffer,
            key: kCMSampleAttachmentKey_DisplayImmediately,
            value: kCFBooleanTrue,
            attachmentMode: kCMAttachmentMode_ShouldPropagate
        )

        layer.enqueue(sampleBuffer)
        frameIndex += 1
    }

    private func startTicker() {
        guard ticker == nil else { return }
        ticker = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, let self else { return }
                if let buffer = self.cached {
                    self.enqueue(buffer)
                }
            }
        }
    }

    // MARK: - Engine 2: video đen dự phòng

    private func switchToFallback() {
        guard engine == .content else { return }

        if let pip, pip.isPictureInPictureActive {
            pip.stopPictureInPicture()
        }
        pip?.delegate = nil
        pip = nil

        renderLayer?.flushAndRemoveImage()
        renderLayer?.removeFromSuperlayer()
        renderLayer = nil
        synchronizer = nil

        engine = .fallback
        lastError = "PiP đang chạy chế độ giữ nền (không vẽ được nội dung)."

        buildFallbackEngine()

        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            self?.startPiP(attempt: 6)
        }
    }

    private func buildFallbackEngine() {
        guard fallbackPlayer == nil else { return }

        Task { @MainActor [weak self] in
            guard let self, self.isRunning else { return }

            let url = await Self.silentVideoURL()
            guard self.isRunning, let url, let host = self.host else {
                if self.isRunning { self.lastError = "Không tạo được video nền." }
                return
            }

            let item = AVPlayerItem(url: url)
            let qp = AVQueuePlayer()
            qp.isMuted = true
            qp.actionAtItemEnd = .advance
            qp.automaticallyWaitsToMinimizeStalling = false

            let looper = AVPlayerLooper(player: qp, templateItem: item)
            qp.play()

            let layer = AVPlayerLayer(player: qp)
            layer.videoGravity = .resizeAspectFill
            layer.frame = host.bounds
            host.layer.addSublayer(layer)

            self.fallbackLooper = looper
            self.fallbackPlayer = qp
            self.fallbackLayer = layer

            let source = AVPictureInPictureController.ContentSource(playerLayer: layer)
            let controller = AVPictureInPictureController(contentSource: source)
            controller.delegate = self
            controller.canStartPictureInPictureAutomaticallyFromInline = true
            self.pip = controller
        }
    }

    private func teardownEngines() {
        renderLayer?.flushAndRemoveImage()
        renderLayer?.removeFromSuperlayer()
        renderLayer = nil
        synchronizer = nil

        fallbackPlayer?.pause()
        fallbackPlayer = nil
        fallbackLooper = nil
        fallbackLayer?.removeFromSuperlayer()
        fallbackLayer = nil

        host?.removeFromSuperview()
        host = nil

        cached = nil
        pool = nil
        frameIndex = 0
    }

    // MARK: - Vòng đời app

    private func observeAppLifecycle() {
        guard tokens.isEmpty else { return }

        let center = NotificationCenter.default

        let bg = center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.enterBackground() }
        }

        let fg = center.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.enterForeground() }
        }

        tokens = [bg, fg]
    }

    private func enterBackground() {
        guard isRunning else { return }

        beginExtraBackgroundTime()
        activateAudioSession()
        ensureSilentAudioPlaying()
        attachHost()

        if engine == .content {
            buildContentEngine()
        }
        fallbackPlayer?.play()

        startPiP(attempt: 0)
    }

    private func enterForeground() {
        endExtraBackgroundTime()

        // iOS tự đóng cửa sổ PiP khi app quay lại; giữ nguyên layer + audio
        // để lần sau vào nền là bật lại được ngay. KHÔNG đụng tới Live Activity.
        if let pip, pip.isPictureInPictureActive {
            pip.stopPictureInPicture()
        }

        fallbackPlayer?.play()
        ensureSilentAudioPlaying()
        present(items: ClipStorage.shared.items, justSaved: nil)
    }

    private func startPiP(attempt: Int) {
        guard let pip else { return }
        if pip.isPictureInPictureActive { return }

        if pip.isPictureInPicturePossible {
            pip.startPictureInPicture()
            return
        }

        if attempt < 8 {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 250_000_000)
                self?.startPiP(attempt: attempt + 1)
            }
            return
        }

        if engine == .content {
            switchToFallback()
        } else {
            lastError = "Không bật được cửa sổ PiP. Kiểm tra Cài đặt › ClipDynamic › Hình trong hình."
        }
    }

    private func beginExtraBackgroundTime() {
        guard bgTask == .invalid else { return }
        bgTask = UIApplication.shared.beginBackgroundTask(withName: "pip-boot") { [weak self] in
            Task { @MainActor in self?.endExtraBackgroundTime() }
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 25_000_000_000)
            self?.endExtraBackgroundTime()
        }
    }

    private func endExtraBackgroundTime() {
        guard bgTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(bgTask)
        bgTask = .invalid
    }

    // MARK: - Helpers

    private static func keyWindow() -> UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
    }

    private static func makePool(size: Int) -> CVPixelBufferPool? {
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            kCVPixelBufferWidthKey as String: size,
            kCVPixelBufferHeightKey as String: size,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ]
        var pool: CVPixelBufferPool?
        CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attributes as CFDictionary, &pool)
        return pool
    }

    private static func pixelBuffer(from image: UIImage, pool: CVPixelBufferPool) -> CVPixelBuffer? {
        var pb: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb) == kCVReturnSuccess,
              let buffer = pb else { return nil }

        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        guard let base = CVPixelBufferGetBaseAddress(buffer),
              let cgImage = image.cgImage else { return nil }

        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)

        guard let context = CGContext(
            data: base,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }

        context.clear(CGRect(x: 0, y: 0, width: width, height: height))

        // CGBitmapContext có gốc toạ độ ở dưới, buffer pixel lại đọc từ trên xuống
        // -> phải lật trục y, không thì nội dung trong PiP bị ngược.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        return buffer
    }

    // MARK: - Vẽ thẻ nội dung

    private static func drawCard(_ card: PiPCard, size: CGFloat) -> UIImage {
        let canvas = CGSize(width: size, height: size)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: canvas, format: format)

        return renderer.image { ctx in
            let cg = ctx.cgContext

            let colors = [
                UIColor(red: 0.05, green: 0.07, blue: 0.10, alpha: 1).cgColor,
                UIColor(red: 0.10, green: 0.13, blue: 0.19, alpha: 1).cgColor
            ] as CFArray

            if let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors,
                locations: [0, 1]
            ) {
                cg.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: 0, y: 0),
                    end: CGPoint(x: 0, y: size),
                    options: []
                )
            }

            let pad: CGFloat = 36

            // Chấm trạng thái + tên app
            let dotRect = CGRect(x: pad, y: pad + 4, width: 16, height: 16)
            UIColor(red: 0.18, green: 0.86, blue: 0.55, alpha: 1).setFill()
            UIBezierPath(ovalIn: dotRect).fill()

            drawText(
                "ClipDynamic",
                in: CGRect(x: pad + 26, y: pad - 2, width: size - pad * 2 - 26, height: 40),
                font: .systemFont(ofSize: 28, weight: .semibold),
                color: UIColor.white.withAlphaComponent(0.55)
            )

            if card.highlight {
                let circle = CGRect(x: (size - 190) / 2, y: 116, width: 190, height: 190)
                UIColor(red: 0.13, green: 0.78, blue: 0.44, alpha: 1).setFill()
                UIBezierPath(ovalIn: circle).fill()

                cg.setStrokeColor(UIColor.white.cgColor)
                cg.setLineWidth(18)
                cg.setLineCap(.round)
                cg.setLineJoin(.round)
                cg.move(to: CGPoint(x: circle.minX + 50, y: circle.midY + 6))
                cg.addLine(to: CGPoint(x: circle.midX - 6, y: circle.midY + 46))
                cg.addLine(to: CGPoint(x: circle.maxX - 44, y: circle.minY + 52))
                cg.strokePath()

                drawText(
                    card.title,
                    in: CGRect(x: pad, y: 328, width: size - pad * 2, height: 80),
                    font: .systemFont(ofSize: 62, weight: .bold),
                    color: .white,
                    align: .center
                )

                drawText(
                    card.subtitle,
                    in: CGRect(x: pad, y: 412, width: size - pad * 2, height: 44),
                    font: .systemFont(ofSize: 30, weight: .medium),
                    color: UIColor.white.withAlphaComponent(0.55),
                    align: .center
                )

                if let first = card.lines.first {
                    drawText(
                        first,
                        in: CGRect(x: pad + 10, y: 462, width: size - pad * 2 - 20, height: 40),
                        font: .systemFont(ofSize: 27, weight: .regular),
                        color: UIColor.white.withAlphaComponent(0.75),
                        align: .center
                    )
                }
            } else {
                drawText(
                    card.title,
                    in: CGRect(x: pad, y: 100, width: size - pad * 2, height: 80),
                    font: .systemFont(ofSize: 60, weight: .bold),
                    color: .white
                )

                drawText(
                    card.subtitle,
                    in: CGRect(x: pad, y: 182, width: size - pad * 2, height: 40),
                    font: .systemFont(ofSize: 30, weight: .medium),
                    color: UIColor.white.withAlphaComponent(0.5)
                )

                var y: CGFloat = 252
                for line in card.lines.prefix(3) {
                    UIColor(red: 0.25, green: 0.72, blue: 0.95, alpha: 1).setFill()
                    UIBezierPath(
                        roundedRect: CGRect(x: pad, y: y + 12, width: 8, height: 8),
                        cornerRadius: 4
                    ).fill()

                    drawText(
                        line,
                        in: CGRect(x: pad + 22, y: y - 2, width: size - pad * 2 - 22, height: 44),
                        font: .systemFont(ofSize: 32, weight: .regular),
                        color: UIColor.white.withAlphaComponent(0.86)
                    )
                    y += 62
                }
            }

            drawText(
                "Vuốt 2 ngón để thu nhỏ khung",
                in: CGRect(x: pad, y: size - 66, width: size - pad * 2, height: 30),
                font: .systemFont(ofSize: 22, weight: .regular),
                color: UIColor.white.withAlphaComponent(0.28),
                align: .center
            )
        }
    }

    private static func drawText(
        _ text: String,
        in rect: CGRect,
        font: UIFont,
        color: UIColor,
        align: NSTextAlignment = .left
    ) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = align
        paragraph.lineBreakMode = .byTruncatingTail
        paragraph.minimumLineHeight = font.lineHeight
        paragraph.maximumLineHeight = font.lineHeight

        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraph
        ]

        (text as NSString).draw(
            with: rect,
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            attributes: attributes,
            context: nil
        )
    }

    // MARK: - Video đen dự phòng (giữ nguyên như bản 4)

    private static func silentVideoURL() async -> URL? {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let url = dir.appendingPathComponent("pip-loop.mp4")

        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = attrs[.size] as? Int, size > 1024 {
            return url
        }

        return await withCheckedContinuation { (continuation: CheckedContinuation<URL?, Never>) in
            DispatchQueue.global(qos: .utility).async {
                let ok = generateSilentVideo(at: url)
                continuation.resume(returning: ok ? url : nil)
            }
        }
    }

    nonisolated private static func generateSilentVideo(at url: URL) -> Bool {
        try? FileManager.default.removeItem(at: url)

        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return false }

        let width = 16, height = 16
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 40_000,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264BaselineAutoLevel
            ]
        ]

        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false

        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height
            ]
        )

        guard writer.canAdd(input) else { return false }
        writer.add(input)

        guard writer.startWriting() else { return false }
        writer.startSession(atSourceTime: .zero)

        var pool: CVPixelBufferPool?
        if let adaptorPool = adaptor.pixelBufferPool {
            pool = adaptorPool
        } else {
            var newPool: CVPixelBufferPool?
            CVPixelBufferPoolCreate(
                nil,
                nil,
                [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                    kCVPixelBufferWidthKey as String: width,
                    kCVPixelBufferHeightKey as String: height
                ] as CFDictionary,
                &newPool
            )
            pool = newPool
        }

        guard let bufferPool = pool else { return false }

        let fps: Int32 = 10
        let frames = 30
        let semaphore = DispatchSemaphore(value: 0)

        input.requestMediaDataWhenReady(on: DispatchQueue(label: "pip.video.writer")) {
            var frame = 0
            while input.isReadyForMoreMediaData && frame < frames {
                var pixelBuffer: CVPixelBuffer?
                if CVPixelBufferPoolCreatePixelBuffer(nil, bufferPool, &pixelBuffer) != kCVReturnSuccess {
                    break
                }
                guard let pb = pixelBuffer else { break }

                CVPixelBufferLockBaseAddress(pb, [])
                if let base = CVPixelBufferGetBaseAddress(pb) {
                    memset(base, 0, CVPixelBufferGetDataSize(pb))
                }
                CVPixelBufferUnlockBaseAddress(pb, [])

                let time = CMTime(value: CMTimeValue(frame), timescale: fps)
                if !adaptor.append(pb, withPresentationTime: time) { break }
                frame += 1
            }

            input.markAsFinished()
            writer.finishWriting {
                semaphore.signal()
            }
        }

        _ = semaphore.wait(timeout: .now() + 6)

        guard writer.status == .completed else { return false }
        return true
    }

    // MARK: WAV im lặng

    nonisolated private static func silentWAV(seconds: Double = 1.0, sampleRate: Int = 8000) -> Data? {
        let channels = 1
        let bitsPerSample = 16
        let frames = Int(Double(sampleRate) * seconds)
        let byteCount = frames * channels * bitsPerSample / 8
        let dataSize = byteCount

        var data = Data()

        func appendString(_ s: String) { data.append(contentsOf: Array(s.utf8)) }
        func appendUInt32(_ v: UInt32) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
        func appendUInt16(_ v: UInt16) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }

        appendString("RIFF")
        appendUInt32(UInt32(36 + dataSize))
        appendString("WAVE")
        appendString("fmt ")
        appendUInt32(16)
        appendUInt16(1) // PCM
        appendUInt16(UInt16(channels))
        appendUInt32(UInt32(sampleRate))
        appendUInt32(UInt32(sampleRate * channels * bitsPerSample / 8))
        appendUInt16(UInt16(channels * bitsPerSample / 8))
        appendUInt16(UInt16(bitsPerSample))
        appendString("data")
        appendUInt32(UInt32(dataSize))
        data.append(Data(count: byteCount))

        return data
    }
}

// MARK: - AVPictureInPictureControllerDelegate

extension PiPKeepAlive: AVPictureInPictureControllerDelegate {

    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        Task { @MainActor in
            self.isPiPActive = true
            self.lastError = nil
        }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        Task { @MainActor in
            self.isPiPActive = false
            self.fallbackPlayer?.play()
        }
    }

    nonisolated func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        Task { @MainActor in
            self.isPiPActive = false
            if self.engine == .content {
                // Máy/iOS không nhận PiP kiểu vẽ nội dung -> về engine dự phòng
                self.switchToFallback()
            } else {
                self.lastError = "PiP không bật được: \(error.localizedDescription)"
            }
        }
    }
}

// MARK: - AVPictureInPictureSampleBufferPlaybackDelegate

extension PiPKeepAlive: @preconcurrency AVPictureInPictureSampleBufferPlaybackDelegate {

    nonisolated func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        setPlaying playing: Bool
    ) {
        pipPausedFlag.set(!playing)
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.ensureSilentAudioPlaying()
            if let buffer = self.cached {
                self.enqueue(buffer)
            }
        }
    }

    nonisolated func pictureInPictureControllerTimeRangeForPlayback(
        _ controller: AVPictureInPictureController
    ) -> CMTimeRange {
        // Nội dung "live": ẩn thanh tua, chỉ còn nút tạm dừng / đóng
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }

    nonisolated func pictureInPictureControllerIsPlaybackPaused(
        _ controller: AVPictureInPictureController
    ) -> Bool {
        pipPausedFlag.get()
    }

    nonisolated func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        didTransitionToRenderSize newRenderSize: CMVideoDimensions
    ) {
        // Không cần làm gì: nội dung là ảnh tĩnh, hệ thống tự scale
    }

    nonisolated func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        skipByInterval skipInterval: CMTime,
        completion completionHandler: @escaping () -> Void
    ) {
        completionHandler()
    }
}

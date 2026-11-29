// PiPKeepAlive.swift
// v8 — Cửa sổ PiP hiển thị nội dung + giữ app chạy nền.
//
// v8 sửa phần "app bị treo ở nền nên không quét được clipboard":
//   • Thêm lớp giữ nền thứ hai bằng phiên âm thanh (.playback + WAV im lặng lặp).
//     PiP có bật được hay không thì app vẫn chạy, vòng quét vẫn quay.
//   • Theo dõi ngắt âm thanh / reset audio, tự bật lại.
//   • Watchdog 5 giây: audio tắt thì bật lại, PiP rơi thì thử bật lại (có giãn cách).
//   • Chuẩn bị sẵn khung + audio ngay khi app sắp vào nền (willResignActive)
//     thay vì đợi didEnterBackground xong mới làm.
//   • Sửa mốc thời gian khung hình (PTS bám theo đồng hồ của synchronizer) —
//     bản cũ PTS chạy chậm 600 lần nên khung PiP dễ trắng/đen.
//
//
// Thay đổi so với v5 (bản v5 không biên dịch được):
//   • Bỏ toàn bộ @preconcurrency / nonisolated override init / extension
//     conforming với thuộc tính — những chỗ này làm Swift 6 compiler báo lỗi.
//   • Delegate của AVKit được tách sang một lớp proxy riêng (không @MainActor),
//     proxy nhảy về main bằng Task { @MainActor in ... }.
//   • Phần vẽ / tạo video / tạo WAV đưa ra hàm tự do ở cuối file -> không
//     vướng isolation ở đâu cả.
//   • canStartPictureInPictureAutomaticallyFromInline = false: kéo thanh thông
//     báo / vuốt màn hình không còn tự bật khung PiP (lỗi của bản 5).
//
// Kiến trúc giữ nguyên: AVSampleBufferDisplayLayer vẽ thẻ nội dung vào khung
// vuông 1:1; nếu máy/iOS từ chối thì rơi về engine dự phòng (video đen 16x16
// như bản 4) để việc giữ nền không bị mất. PiP và Dynamic Island chạy song song.

import Foundation
import AVFoundation
import AVKit
import UIKit
import Combine

/// Nội dung sẽ được vẽ vào cửa sổ PiP.
struct PiPCard: Equatable {
    var title: String
    var subtitle: String
    var lines: [String]
    var highlight: Bool
}

@MainActor
final class PiPKeepAlive: ObservableObject {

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
    private var bufferPool: CVPixelBufferPool?
    private var cachedBuffer: CVPixelBuffer?
    private var card: PiPCard?
    private var tickerTask: Task<Void, Never>?
    private var resetTask: Task<Void, Never>?
    private var frameIndex: Int64 = 0
    private var lastPTS = CMTime.zero

    // Engine dự phòng (video đen)
    private var fallbackPlayer: AVQueuePlayer?
    private var fallbackLooper: AVPlayerLooper?
    private var fallbackLayer: AVPlayerLayer?

    // Dùng chung
    private var host: UIView?
    private var pip: AVPictureInPictureController?
    private var delegateProxy: PiPDelegateProxy?
    private var silentPlayer: AVAudioPlayer?
    private var observers: [NSObjectProtocol] = []
    private var bgTask: UIBackgroundTaskIdentifier = .invalid
    private var audioWatchdog: Task<Void, Never>?
    private var lastPiPAttempt = Date.distantPast

    private let canvasSize = 512

    private init() {}

    var isSupported: Bool {
        AVPictureInPictureController.isPictureInPictureSupported()
    }

    // MARK: - Bật / tắt

    func start() {
        guard !isRunning else { return }

        activateAudioSession()
        startSilentAudio()
        observeLifecycle()
        observeAudioSession()

        isRunning = true
        startAudioWatchdog()

        guard isSupported else {
            lastError = "Máy này không hỗ trợ PiP — vẫn giữ nền bằng âm thanh."
            return
        }

        attachHost()
        buildContentEngine()
        startTicker()
    }

    func stop() {
        resetTask?.cancel()
        resetTask = nil
        tickerTask?.cancel()
        tickerTask = nil
        audioWatchdog?.cancel()
        audioWatchdog = nil

        for token in observers {
            NotificationCenter.default.removeObserver(token)
        }
        observers.removeAll()

        if let controller = pip, controller.isPictureInPictureActive {
            controller.stopPictureInPicture()
        }
        pip?.delegate = nil
        pip = nil
        delegateProxy = nil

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
                lines: items.prefix(2).map { cardLine(for: $0) },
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
                lines: items.prefix(3).map { cardLine(for: $0) },
                highlight: false
            )
        }

        guard newCard != card else { return }
        card = newCard
        render()

        if justSaved != nil {
            scheduleReset(after: 4.0)
        }
    }

    /// Hiện nhanh trạng thái "đã sao chép" trong cửa sổ PiP.
    func flashCopied(preview: String) {
        let text = preview.isEmpty ? "Đã sao chép" : preview
        let newCard = PiPCard(
            title: "Đã sao chép",
            subtitle: "Sẵn sàng dán",
            lines: [text],
            highlight: true
        )
        guard newCard != card else { return }
        card = newCard
        render()
        scheduleReset(after: 3.0)
    }

    private func scheduleReset(after seconds: TimeInterval) {
        resetTask?.cancel()
        resetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            self.present(items: ClipStorage.shared.items, justSaved: nil)
        }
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
        guard let data = makeSilentWAVData() else { return }

        do {
            let player = try AVAudioPlayer(data: data)
            player.numberOfLoops = -1
            player.volume = 0.0
            player.prepareToPlay()
            player.play()
            silentPlayer = player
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

        guard let window = currentKeyWindow() else {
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

    private func currentKeyWindow() -> UIWindow? {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows where window.isKeyWindow {
                return window
            }
        }
        return nil
    }

    // MARK: - Engine 1: vẽ nội dung (AVSampleBufferDisplayLayer)

    private func buildContentEngine() {
        guard engine == .content, renderLayer == nil else { return }
        attachHost()
        guard let hostView = host else { return }

        let layer = AVSampleBufferDisplayLayer()
        layer.frame = hostView.bounds
        layer.videoGravity = .resizeAspect
        // requiresFlushToResumeDecoding is get-only on AVSampleBufferDisplayLayer (iOS 18 SDK)
        hostView.layer.addSublayer(layer)
        renderLayer = layer

        let sync = AVSampleBufferRenderSynchronizer()
        sync.addRenderer(layer)
        sync.setRate(1.0, time: .zero)
        synchronizer = sync

        bufferPool = makePixelBufferPool(size: canvasSize)

        let proxy = delegateProxy ?? PiPDelegateProxy()
        proxy.owner = self
        delegateProxy = proxy

        let source = AVPictureInPictureController.ContentSource(
            sampleBufferDisplayLayer: layer,
            playbackDelegate: proxy
        )
        let controller = AVPictureInPictureController(contentSource: source)
        controller.delegate = proxy
        // Không tự bật PiP: tránh chuyện kéo thanh thông báo / vuốt màn hình
        // là khung PiP tự hiện ra.
        controller.canStartPictureInPictureAutomaticallyFromInline = false
        pip = controller

        if card == nil {
            present(items: ClipStorage.shared.items, justSaved: nil)
        } else {
            render()
        }
    }

    private func render() {
        guard let currentCard = card, let pool = bufferPool else { return }
        let image = drawClipCard(currentCard, size: CGFloat(canvasSize))
        guard let buffer = makePixelBuffer(from: image, pool: pool) else { return }
        cachedBuffer = buffer
        enqueue(buffer)
    }

    private func enqueue(_ buffer: CVPixelBuffer) {
        guard let layer = renderLayer else { return }

        if layer.status == .failed {
            layer.flush()
        }

        // PTS bám theo đồng hồ thật của synchronizer (bản cũ lệch 600 lần ->
        // khung bị coi là quá khứ, PiP dễ trắng/đen). Luôn tăng dần để layer
        // không từ chối khung trùng mốc thời gian.
        var now = synchronizer?.currentTime() ?? CMTime(value: frameIndex, timescale: 1)
        if now <= lastPTS {
            now = CMTimeAdd(lastPTS, CMTime(value: 1, timescale: 600))
        }
        lastPTS = now

        let sample = makeSampleBuffer(from: buffer, at: now)
        guard let sample else { return }

        layer.enqueue(sample)
        frameIndex += 1
    }

    private func startTicker() {
        guard tickerTask == nil else { return }
        tickerTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, let self else { return }
                guard self.engine == .content, let buffer = self.cachedBuffer else { continue }
                self.enqueue(buffer)
            }
        }
    }

    // MARK: - Engine 2: video đen dự phòng

    private func switchToFallback() {
        guard engine == .content else { return }

        if let controller = pip, controller.isPictureInPictureActive {
            controller.stopPictureInPicture()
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
        guard host != nil else { return }

        Task { @MainActor [weak self] in
            guard let self, self.isRunning else { return }
            let url = await silentLoopVideoURL()
            guard self.isRunning, let url else {
                if self.isRunning { self.lastError = "Không tạo được video nền." }
                return
            }
            self.installFallbackPlayer(url: url)
        }
    }

    private func installFallbackPlayer(url: URL) {
        guard fallbackPlayer == nil, let hostView = host else { return }

        let item = AVPlayerItem(url: url)
        let player = AVQueuePlayer()
        player.isMuted = true
        player.actionAtItemEnd = .advance
        player.automaticallyWaitsToMinimizeStalling = false

        fallbackLooper = AVPlayerLooper(player: player, templateItem: item)
        player.play()

        let layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resizeAspectFill
        layer.frame = hostView.bounds
        hostView.layer.addSublayer(layer)

        fallbackPlayer = player
        fallbackLayer = layer

        let proxy = delegateProxy ?? PiPDelegateProxy()
        proxy.owner = self
        delegateProxy = proxy

        let source = AVPictureInPictureController.ContentSource(playerLayer: layer)
        let controller = AVPictureInPictureController(contentSource: source)
        controller.delegate = proxy
        controller.canStartPictureInPictureAutomaticallyFromInline = false
        pip = controller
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

        cachedBuffer = nil
        bufferPool = nil
        frameIndex = 0
    }

    // MARK: - Vòng đời app

    private func observeLifecycle() {
        guard observers.isEmpty else { return }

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

        // Chuẩn bị trước khi iOS đẩy app xuống nền: mở audio + làm nóng khung vẽ
        let resign = center.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.prepareForBackground() }
        }

        let active = center.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.ensureSilentAudioPlaying() }
        }

        observers = [bg, fg, resign, active]
    }

    // MARK: - Âm thanh nền (lớp giữ nền thứ hai, không phụ thuộc PiP)

    private func observeAudioSession() {
        let center = NotificationCenter.default

        let interrupted = center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt ?? 0
            let type = AVAudioSession.InterruptionType(rawValue: raw)
            Task { @MainActor in
                guard let self, self.isRunning, type == .ended else { return }
                self.activateAudioSession()
                self.ensureSilentAudioPlaying()
            }
        }

        let reset = center.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isRunning else { return }
                self.silentPlayer = nil
                self.activateAudioSession()
                self.ensureSilentAudioPlaying()
            }
        }

        observers.append(contentsOf: [interrupted, reset])
    }

    private func startAudioWatchdog() {
        guard audioWatchdog == nil else { return }

        audioWatchdog = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard !Task.isCancelled, let self, self.isRunning else { return }

                // 1. Âm thanh nền phải luôn chạy
                self.ensureSilentAudioPlaying()

                // 2. Ở nền mà PiP rơi -> thử bật lại, tối đa 30 giây 1 lần
                guard UIApplication.shared.applicationState != .active,
                      self.isSupported,
                      !self.isPiPActive,
                      Date().timeIntervalSince(self.lastPiPAttempt) > 30
                else { continue }

                if let controller = self.pip, controller.isPictureInPicturePossible {
                    self.lastPiPAttempt = Date()
                    controller.startPictureInPicture()
                }
            }
        }
    }

    /// Gọi ngay trước khi app rời trạng thái active.
    private func prepareForBackground() {
        guard isRunning else { return }

        activateAudioSession()
        ensureSilentAudioPlaying()
        attachHost()

        if isSupported, engine == .content {
            buildContentEngine()
            // Đẩy 1 khung tươi để layer chắc chắn có nội dung trước khi vào nền
            if let buffer = cachedBuffer { enqueue(buffer) }
        }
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
        if let controller = pip, controller.isPictureInPictureActive {
            controller.stopPictureInPicture()
        }

        fallbackPlayer?.play()
        ensureSilentAudioPlaying()
        present(items: ClipStorage.shared.items, justSaved: nil)
    }

    private func startPiP(attempt: Int) {
        guard let controller = pip else { return }
        if controller.isPictureInPictureActive { return }

        if attempt == 0 {
            lastPiPAttempt = Date()
        }

        if controller.isPictureInPicturePossible {
            controller.startPictureInPicture()
            return
        }

        if attempt < 12 {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 300_000_000)
                self?.startPiP(attempt: attempt + 1)
            }
            return
        }

        if engine == .content {
            switchToFallback()
        } else {
            // Không có PiP vẫn không chết: phiên âm thanh nền giữ app chạy,
            // vòng quét clipboard và thông báo vẫn hoạt động.
            lastError = "Chưa mở được khung PiP — app vẫn chạy nền bằng âm thanh. Kiểm tra Cài đặt › ClipDynamic › Hình trong hình nếu muốn có khung."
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

    // MARK: - Hook cho delegate proxy

    fileprivate func handlePiPStarted() {
        isPiPActive = true
        lastError = nil
    }

    fileprivate func handlePiPStopped() {
        isPiPActive = false
        fallbackPlayer?.play()
    }

    fileprivate func handlePiPFailed() {
        isPiPActive = false
        if engine == .content {
            // Máy/iOS không nhận PiP kiểu vẽ nội dung -> về engine dự phòng
            switchToFallback()
        } else {
            lastError = "PiP không bật được. Kiểm tra Cài đặt › ClipDynamic › Hình trong hình."
        }
    }

    fileprivate func handlePiPPlaybackChanged(playing: Bool) {
        ensureSilentAudioPlaying()
        if let buffer = cachedBuffer {
            enqueue(buffer)
        }
    }
}

// MARK: - Delegate proxy (không @MainActor)

private final class PiPDelegateProxy: NSObject,
                                      AVPictureInPictureControllerDelegate,
                                      AVPictureInPictureSampleBufferPlaybackDelegate {

    weak var owner: PiPKeepAlive?
    private var isPaused = false

    func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        Task { @MainActor [weak self] in
            self?.owner?.handlePiPStarted()
        }
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        Task { @MainActor [weak self] in
            self?.owner?.handlePiPStopped()
        }
    }

    func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        Task { @MainActor [weak self] in
            self?.owner?.handlePiPFailed()
        }
    }

    // MARK: AVPictureInPictureSampleBufferPlaybackDelegate

    func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        setPlaying playing: Bool
    ) {
        isPaused = !playing
        Task { @MainActor [weak self] in
            self?.owner?.handlePiPPlaybackChanged(playing: playing)
        }
    }

    func pictureInPictureControllerTimeRangeForPlayback(
        _ controller: AVPictureInPictureController
    ) -> CMTimeRange {
        // Nội dung "live": ẩn thanh tua, chỉ còn nút tạm dừng / đóng
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }

    func pictureInPictureControllerIsPlaybackPaused(
        _ controller: AVPictureInPictureController
    ) -> Bool {
        isPaused
    }

    func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        didTransitionToRenderSize newRenderSize: CMVideoDimensions
    ) {
        // Không cần làm gì: nội dung là ảnh tĩnh, hệ thống tự scale
    }

    func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        skipByInterval skipInterval: CMTime,
        completion completionHandler: @escaping () -> Void
    ) {
        completionHandler()
    }
}

// MARK: - Hàm vẽ / tạo dữ liệu (tự do, không vướng isolation)

private func cardLine(for entry: ClipEntry) -> String {
    let raw = entry.isImage ? "Ảnh đã lưu" : entry.preview
    let one = raw.replacingOccurrences(of: "\n", with: " ")
    return one.count > 34 ? String(one.prefix(34)) + "…" : one
}

private func makeSampleBuffer(from buffer: CVPixelBuffer, at presentationTime: CMTime) -> CMSampleBuffer? {
    var format: CMFormatDescription?
    CMVideoFormatDescriptionCreateForImageBuffer(
        allocator: kCFAllocatorDefault,
        imageBuffer: buffer,
        formatDescriptionOut: &format
    )
    guard let description = format else { return nil }

    // Mốc thời gian = thời điểm hiện tại của đồng hồ phát, mỗi khung sống 1 giây
    // (ticker đẩy lại 1 giây/lần) -> khung luôn "đang hiện", PiP không trống.
    var timing = CMSampleTimingInfo(
        duration: CMTime(value: 1, timescale: 1),
        presentationTimeStamp: presentationTime,
        decodeTimeStamp: .invalid
    )

    var sampleBuffer: CMSampleBuffer?
    let status = CMSampleBufferCreateReadyWithImageBuffer(
        allocator: kCFAllocatorDefault,
        imageBuffer: buffer,
        formatDescription: description,
        sampleTiming: &timing,
        sampleBufferOut: &sampleBuffer
    )
    guard status == noErr, let sample = sampleBuffer else { return nil }

    CMSetAttachment(
        sample,
        key: kCMSampleAttachmentKey_DisplayImmediately,
        value: kCFBooleanTrue,
        attachmentMode: kCMAttachmentMode_ShouldPropagate
    )

    return sample
}

private func makePixelBufferPool(size: Int) -> CVPixelBufferPool? {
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

private func makePixelBuffer(from image: UIImage, pool: CVPixelBufferPool) -> CVPixelBuffer? {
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

private func drawClipCard(_ card: PiPCard, size: CGFloat) -> UIImage {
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

        drawCardText(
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

            drawCardText(
                card.title,
                in: CGRect(x: pad, y: 328, width: size - pad * 2, height: 80),
                font: .systemFont(ofSize: 62, weight: .bold),
                color: .white,
                align: .center
            )

            drawCardText(
                card.subtitle,
                in: CGRect(x: pad, y: 412, width: size - pad * 2, height: 44),
                font: .systemFont(ofSize: 30, weight: .medium),
                color: UIColor.white.withAlphaComponent(0.55),
                align: .center
            )

            if let first = card.lines.first {
                drawCardText(
                    first,
                    in: CGRect(x: pad + 10, y: 462, width: size - pad * 2 - 20, height: 40),
                    font: .systemFont(ofSize: 27, weight: .regular),
                    color: UIColor.white.withAlphaComponent(0.75),
                    align: .center
                )
            }
        } else {
            drawCardText(
                card.title,
                in: CGRect(x: pad, y: 100, width: size - pad * 2, height: 80),
                font: .systemFont(ofSize: 60, weight: .bold),
                color: .white
            )

            drawCardText(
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

                drawCardText(
                    line,
                    in: CGRect(x: pad + 22, y: y - 2, width: size - pad * 2 - 22, height: 44),
                    font: .systemFont(ofSize: 32, weight: .regular),
                    color: UIColor.white.withAlphaComponent(0.86)
                )
                y += 62
            }
        }

        drawCardText(
            "Vuốt 2 ngón để thu nhỏ khung",
            in: CGRect(x: pad, y: size - 66, width: size - pad * 2, height: 30),
            font: .systemFont(ofSize: 22, weight: .regular),
            color: UIColor.white.withAlphaComponent(0.28),
            align: .center
        )
    }
}

private func drawCardText(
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

// MARK: - Video đen dự phòng

private func silentLoopVideoURL() async -> URL? {
    let url = silentLoopVideoPath()

    if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
       let size = attrs[.size] as? Int, size > 1024 {
        return url
    }

    let built = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
        DispatchQueue.global(qos: .utility).async {
            let ok = generateSilentVideo(at: url)
            continuation.resume(returning: ok)
        }
    }
    return built ? url : nil
}

private func silentLoopVideoPath() -> URL {
    let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    return dir.appendingPathComponent("pip-loop.mp4")
}

private func generateSilentVideo(at url: URL) -> Bool {
    try? FileManager.default.removeItem(at: url)

    guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return false }

    let width = 16
    let height = 16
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

// MARK: - WAV im lặng

private func makeSilentWAVData(seconds: Double = 1.0, sampleRate: Int = 8000) -> Data? {
    let channels = 1
    let bitsPerSample = 16
    let frames = Int(Double(sampleRate) * seconds)
    let byteCount = frames * channels * bitsPerSample / 8
    let dataSize = byteCount

    var data = Data()

    func appendString(_ s: String) {
        data.append(contentsOf: Array(s.utf8))
    }
    func appendUInt32(_ v: UInt32) {
        var le = v.littleEndian
        withUnsafeBytes(of: &le) { raw in
            data.append(contentsOf: raw)
        }
    }
    func appendUInt16(_ v: UInt16) {
        var le = v.littleEndian
        withUnsafeBytes(of: &le) { raw in
            data.append(contentsOf: raw)
        }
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

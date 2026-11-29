// PiPKeepAlive.swift
// Giữ app chạy nền bằng Picture in Picture (PiP) + phiên audio nền.
//
// Vì sao cần: iOS treo app vài giây sau khi bạn vuốt ra khỏi app (vào Home hoặc
// sang app khác). App bị treo => vòng quét clipboard dừng => copy ở app khác
// không được lưu cho tới khi mở lại app.
//
// Cách làm ở đây (2 lớp, lớp nào sống thì app sống):
//   1. Một video đen 16x16 tự sinh, phát lặp trong AVPlayerLayer ẩn 2x2 point.
//      Khi app vào nền, iOS tự bật cửa sổ PiP -> app được phép chạy tiếp.
//   2. Một file WAV im lặng phát lặp, audio session .playback + .mixWithOthers
//      => app được coi là "đang phát audio nền" nên không bị treo.
//
// Không cần asset nào trong bundle: video và WAV đều sinh tại chỗ (cache).

import Foundation
import AVFoundation
import AVKit
import UIKit
import Combine

@MainActor
final class PiPKeepAlive: NSObject, ObservableObject {

    static let shared = PiPKeepAlive()

    /// Đang giữ nền (đã bật player + audio)
    @Published private(set) var isRunning = false
    /// Cửa sổ PiP đang hiện thật
    @Published private(set) var isPiPActive = false
    /// Lỗi gần nhất để hiện lên UI
    @Published private(set) var lastError: String?

    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var playerLayer: AVPlayerLayer?
    private var pip: AVPictureInPictureController?
    private var hostView: UIView?
    private var silentPlayer: AVAudioPlayer?
    private var notificationTokens: [NSObjectProtocol] = []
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

        // Sinh video nền ở luồng phụ rồi mới gắn player (không chặn UI)
        Task { @MainActor [weak self] in
            let url = await Self.silentVideoURL()
            guard let self, self.isRunning, self.player == nil else { return }
            guard let url else {
                self.lastError = "Không tạo được video nền."
                return
            }
            self.buildHiddenPlayer(videoURL: url)
        }
    }

    func stop() {
        notificationTokens.forEach { NotificationCenter.default.removeObserver($0) }
        notificationTokens.removeAll()

        if let pip, pip.isPictureInPictureActive {
            pip.stopPictureInPicture()
        }
        pip?.delegate = nil
        pip = nil

        player?.pause()
        player = nil
        looper = nil
        playerLayer?.removeFromSuperlayer()
        playerLayer = nil
        hostView?.removeFromSuperview()
        hostView = nil

        silentPlayer?.stop()
        silentPlayer = nil

        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])

        isRunning = false
        isPiPActive = false
    }

    // MARK: - Audio session

    private func activateAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            // .mixWithOthers: không cắt nhạc/zvideo người dùng đang nghe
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

    // MARK: - Player ẩn + PiP

    private func buildHiddenPlayer(videoURL: URL) {
        guard player == nil else { return }

        let item = AVPlayerItem(url: videoURL)
        let qp = AVQueuePlayer()
        qp.isMuted = true
        qp.actionAtItemEnd = .advance
        qp.automaticallyWaitsToMinimizeStalling = false

        looper = AVPlayerLooper(player: qp, templateItem: item)
        qp.play()

        let layer = AVPlayerLayer(player: qp)
        layer.videoGravity = .resizeAspectFill

        guard let window = Self.keyWindow() else {
            lastError = "Chưa có cửa sổ app để gắn PiP."
            return
        }

        // Khung 2x2 point ở góc dưới: đủ "hiển thị" để iOS cho bật PiP, mắt gần như không thấy.
        let host = UIView(frame: CGRect(x: 0, y: window.bounds.height - 2, width: 2, height: 2))
        host.backgroundColor = .clear
        host.isUserInteractionEnabled = false
        host.clipsToBounds = true
        layer.frame = host.bounds
        host.layer.addSublayer(layer)

        window.addSubview(host)
        window.bringSubviewToFront(host)

        hostView = host
        playerLayer = layer
        player = qp

        let source = AVPictureInPictureController.ContentSource(playerLayer: layer)
        let controller = AVPictureInPictureController(contentSource: source)
        controller.delegate = self
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        pip = controller
    }

    // MARK: - Theo dõi vòng đời app

    private func observeAppLifecycle() {
        guard notificationTokens.isEmpty else { return }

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

        notificationTokens = [bg, fg]
    }

    private func enterBackground() {
        guard isRunning else { return }

        // Xin thêm ~30s nền để kịp bật PiP trước khi iOS treo app
        beginExtraBackgroundTime()

        // Audio session có thể bị hệ thống hạ sau khi ở nền lâu -> bật lại
        activateAudioSession()
        ensureSilentAudioPlaying()
        player?.play()

        // PiP tự bật nhờ canStartPictureInPictureAutomaticallyFromInline,
        // nhưng gọi tay cho chắc (một số máy không tự bật).
        if let pip, pip.isPictureInPicturePossible, !pip.isPictureInPictureActive {
            pip.startPictureInPicture()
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

    private func enterForeground() {
        endExtraBackgroundTime()
        // Về app thì tắt cửa sổ PiP cho gọn, vẫn giữ player + audio để lần sau bật lại
        if let pip, pip.isPictureInPictureActive {
            pip.stopPictureInPicture()
        }
        player?.play()
        ensureSilentAudioPlaying()
    }

    private func ensureSilentAudioPlaying() {
        if silentPlayer == nil {
            startSilentAudio()
        } else if silentPlayer?.isPlaying != true {
            silentPlayer?.play()
        }
    }

    // MARK: - Helpers

    private static func keyWindow() -> UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
    }

    // MARK: Video đen 3 giây, 16x16, sinh bằng AVAssetWriter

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
        let frames = 30 // 3 giây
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

// MARK: - PiP delegate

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
            // Người dùng tắt cửa sổ PiP -> app sẽ bị treo như cũ, bật lại player
            self.player?.play()
        }
    }

    nonisolated func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        Task { @MainActor in
            self.isPiPActive = false
            self.lastError = "PiP không bật được: \(error.localizedDescription)"
        }
    }
}

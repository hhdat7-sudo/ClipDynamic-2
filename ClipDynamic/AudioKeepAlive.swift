// AudioKeepAlive.swift
// Giữ app sống ở nền — BẢN 1.11: bỏ hoàn toàn PiP, chỉ còn phiên âm thanh im lặng.
//
// Cách hoạt động:
//   • Bật AVAudioSession (.playback + mixWithOthers, để không tắt nhạc của bạn)
//   • Phát một file WAV toàn số 0, lặp vô hạn, âm lượng thật nhỏ -> không nghe thấy gì
//   • UIBackgroundModes = audio trong Info.plist -> iOS cho app tiếp tục chạy
//   • Watchdog 6 giây: nếu iOS ngắt audio (cuộc gọi, tai nghe rút, reset media)
//     thì bật lại ngay. Không có cửa sổ nổi, không có khung PiP.

import Foundation
import AVFoundation
import UIKit
import Combine

@MainActor
final class AudioKeepAlive: ObservableObject {

    static let shared = AudioKeepAlive()

    /// Đang phát audio nền hay không.
    @Published private(set) var isRunning = false
    @Published private(set) var lastError: String?

    private var player: AVAudioPlayer?
    private var watchdog: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []

    private init() {
        observeAudioSession()
    }

    // MARK: - Bật / tắt

    func start() {
        activateAudioSession()
        startSilentAudio()
        ensurePlaying()

        isRunning = player?.isPlaying == true

        if isRunning {
            if lastError != nil { lastError = nil }
        } else if lastError == nil {
            lastError = "iOS chưa cho chạy âm thanh nền."
        }

        startWatchdog()
    }

    func stop() {
        isRunning = false
        watchdog?.cancel()
        watchdog = nil

        player?.stop()
        player = nil

        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    /// Gọi khi app chuẩn bị vào nền: giữ audio tươi để iOS không cho app "ngủ".
    func prepareForBackground() {
        guard isRunning else { return }
        activateAudioSession()
        ensurePlaying()
    }

    // MARK: - Audio session

    private func activateAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            lastError = "Không mở được âm thanh nền: \(error.localizedDescription)"
        }
    }

    private func startSilentAudio() {
        guard player == nil else { return }
        guard let data = Self.makeSilentWAVData() else {
            lastError = "Không tạo được file âm thanh im lặng."
            return
        }

        do {
            let p = try AVAudioPlayer(data: data)
            p.numberOfLoops = -1
            p.volume = 0.05          // dữ liệu toàn số 0 -> vẫn tuyệt đối im lặng
            p.prepareToPlay()
            p.play()
            player = p
        } catch {
            lastError = "Không phát được âm thanh nền: \(error.localizedDescription)"
        }
    }

    private func ensurePlaying() {
        if player == nil {
            startSilentAudio()
        } else if player?.isPlaying != true {
            activateAudioSession()
            player?.play()
        }
    }

    private func startWatchdog() {
        guard watchdog == nil else { return }

        watchdog = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                guard !Task.isCancelled, let self, self.isRunning else { return }
                self.ensurePlaying()

                if self.player?.isPlaying == true {
                    if self.lastError != nil { self.lastError = nil }
                } else {
                    self.lastError = "iOS vừa dừng âm thanh nền, đang bật lại…"
                }
            }
        }
    }

    // MARK: - Ngắt âm thanh / reset

    private func observeAudioSession() {
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()

        observers.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: session,
            queue: .main
        ) { [weak self] note in
            let raw = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? NSNumber)?.uintValue ?? 0
            let type = AVAudioSession.InterruptionType(rawValue: raw)
            Task { @MainActor in
                guard let self, self.isRunning else { return }
                switch type {
                case .ended:
                    self.activateAudioSession()
                    self.ensurePlaying()
                default:
                    // đang bị ngắt (ví dụ có cuộc gọi) -> watchdog sẽ bật lại sau
                    break
                }
            }
        })

        observers.append(center.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification,
            object: session,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isRunning else { return }
                self.player = nil
                self.activateAudioSession()
                self.startSilentAudio()
                self.ensurePlaying()
            }
        })

        observers.append(center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.prepareForBackground() }
        })
    }

    // MARK: - File WAV im lặng

    private static func makeSilentWAVData(seconds: Double = 1.0, sampleRate: Int = 8_000) -> Data? {
        let channels = 1
        let bitsPerSample = 16
        let frames = Int(Double(sampleRate) * seconds)
        let byteCount = frames * channels * bitsPerSample / 8

        var data = Data()

        func appendString(_ s: String) {
            data.append(contentsOf: Array(s.utf8))
        }
        func appendUInt32(_ v: UInt32) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
        func appendUInt16(_ v: UInt16) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }

        appendString("RIFF")
        appendUInt32(UInt32(36 + byteCount))
        appendString("WAVE")
        appendString("fmt ")
        appendUInt32(16)
        appendUInt16(1)                                     // PCM
        appendUInt16(UInt16(channels))
        appendUInt32(UInt32(sampleRate))
        appendUInt32(UInt32(sampleRate * channels * bitsPerSample / 8))
        appendUInt16(UInt16(channels * bitsPerSample / 8))
        appendUInt16(UInt16(bitsPerSample))
        appendString("data")
        appendUInt32(UInt32(byteCount))
        data.append(Data(count: byteCount))                 // toàn số 0 = im lặng

        return data
    }
}

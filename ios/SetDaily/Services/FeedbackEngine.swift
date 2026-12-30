import AVFoundation
import Foundation

/// Crafted Core Haptics patterns and subtle synthesized sine-wave audio chimes matching the web `SoundProvider`.
@MainActor
public final class FeedbackEngine {
    public static let shared = FeedbackEngine()

    private let haptics = HapticPlayer()
    /// Lets tests observe each haptic moment that was played.
    var onHaptic: ((HapticMoment) -> Void)?

    private var audioEngine: AVAudioEngine?
    private var playerNode: AVAudioPlayerNode?
    private var audioFormat: AVAudioFormat?
    private var toneBuffers: [String: AVAudioPCMBuffer] = [:]
    private let sampleRate: Double = 44_100

    private init() {}

    /// Keeps the haptic engine warm while a board is on screen, so the first tap is instant.
    public func setGameplayActive(_ active: Bool) {
        haptics.setGameplayActive(active)
    }

    /// Applies a change of the Haptics toggle: a confirming tick when turned on, silence when off.
    public func hapticsSettingChanged(enabled: Bool) {
        if enabled {
            play(.selectFirst, enabled: true)
        } else {
            haptics.stop()
        }
    }

    public func playGameStart(hapticsEnabled: Bool) {
        play(.gameStart, enabled: hapticsEnabled)
    }

    public func playSelection(soundEnabled: Bool, hapticsEnabled: Bool, selectedCount: Int = 1) {
        play(selectedCount >= 2 ? .selectSecond : .selectFirst, enabled: hapticsEnabled)
        if soundEnabled {
            playToneSequence(frequencies: [660], gain: 0.14, duration: 0.055, spacing: 0)
        }
    }

    public func playDeselection(hapticsEnabled: Bool) {
        play(.deselect, enabled: hapticsEnabled)
    }

    public func playAutoComplete(hapticsEnabled: Bool) {
        play(.autoComplete, enabled: hapticsEnabled)
    }

    public func playSetFound(
        soundEnabled: Bool,
        hapticsEnabled: Bool,
        finishesGame: Bool = false,
        dealsExtraCards: Bool = false
    ) {
        play(finishesGame ? .gameFinished : .setFound, enabled: hapticsEnabled)
        if dealsExtraCards && !finishesGame {
            play(.extraCards, enabled: hapticsEnabled)
        }
        if soundEnabled {
            playToneSequence(frequencies: [523.25, 659.25, 783.99], gain: 0.22, duration: 0.18, spacing: 0.07)
        }
    }

    public func playInvalidSet(hapticsEnabled: Bool) {
        play(.invalidSet, enabled: hapticsEnabled)
    }

    public func playAlreadyFound(hapticsEnabled: Bool) {
        play(.alreadyFound, enabled: hapticsEnabled)
    }

    private func play(_ moment: HapticMoment, enabled: Bool) {
        guard enabled else { return }
        onHaptic?(moment)
        haptics.play(moment)
    }

    private func ensureAudioReady() -> (AVAudioPlayerNode, AVAudioFormat)? {
        if let engine = audioEngine, let node = playerNode, let format = audioFormat, engine.isRunning {
            if !node.isPlaying {
                node.play()
            }
            return (node, format)
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            return nil
        }

        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else {
            return nil
        }

        if audioEngine == nil {
            let engine = AVAudioEngine()
            let node = AVAudioPlayerNode()
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
            self.audioEngine = engine
            self.playerNode = node
            self.audioFormat = format
        }

        guard let engine = audioEngine, let node = playerNode else { return nil }
        if !engine.isRunning {
            do {
                try engine.start()
            } catch {
                return nil
            }
        }
        if !node.isPlaying {
            node.play()
        }
        return (node, format)
    }

    private func playToneSequence(frequencies: [Double], gain: Float, duration: Double, spacing: Double) {
        guard let (node, format) = ensureAudioReady(), !frequencies.isEmpty else { return }

        let key = "\(frequencies)-\(gain)-\(duration)-\(spacing)"
        guard let buffer = toneBuffers[key]
            ?? makeToneBuffer(format: format, frequencies: frequencies, gain: gain, duration: duration, spacing: spacing)
        else { return }
        toneBuffers[key] = buffer
        // Fast taps replace the previous tone instead of queueing behind it.
        node.scheduleBuffer(buffer, at: nil, options: [.interrupts], completionHandler: nil)
    }

    private func makeToneBuffer(
        format: AVAudioFormat,
        frequencies: [Double],
        gain: Float,
        duration: Double,
        spacing: Double
    ) -> AVAudioPCMBuffer? {
        let totalDuration = duration + spacing * Double(max(0, frequencies.count - 1))
        let totalFrames = AVAudioFrameCount(totalDuration * sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: totalFrames) else { return nil }
        buffer.frameLength = totalFrames

        guard let samples = buffer.floatChannelData?[0] else { return nil }
        for i in 0..<Int(totalFrames) {
            samples[i] = 0
        }

        let attackFrames = max(1, Int(0.008 * sampleRate))
        for (noteIndex, freq) in frequencies.enumerated() {
            let startFrame = Int(Double(noteIndex) * spacing * sampleRate)
            let noteFrames = Int(duration * sampleRate)
            let angular = 2.0 * Double.pi * freq / sampleRate

            for offset in 0..<noteFrames {
                let idx = startFrame + offset
                guard idx < Int(totalFrames) else { break }
                let env: Float
                if offset < attackFrames {
                    env = Float(offset) / Float(attackFrames)
                } else {
                    let progress = Float(offset - attackFrames) / Float(max(1, noteFrames - attackFrames))
                    env = pow(0.001, progress)
                }
                let sample = Float(sin(angular * Double(offset))) * gain * env
                samples[idx] = max(-0.95, min(0.95, samples[idx] + sample))
            }
        }

        return buffer
    }
}

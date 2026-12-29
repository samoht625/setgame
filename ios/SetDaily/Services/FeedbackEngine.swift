import AVFoundation
import Foundation
import UIKit

/// Haptics and subtle synthesized sine-wave audio chimes matching the web `SoundProvider`.
@MainActor
public final class FeedbackEngine {
    public static let shared = FeedbackEngine()

    private let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private let notification = UINotificationFeedbackGenerator()

    private var audioEngine: AVAudioEngine?
    private var playerNode: AVAudioPlayerNode?
    private let sampleRate: Double = 44_100

    private init() {}

    public func playSelection(soundEnabled: Bool, hapticsEnabled: Bool) {
        if hapticsEnabled {
            lightImpact.impactOccurred(intensity: 0.7)
        }
        if soundEnabled {
            playToneSequence(frequencies: [660], gain: 0.14, duration: 0.055, spacing: 0)
        }
    }

    public func playAutoComplete(hapticsEnabled: Bool) {
        if hapticsEnabled {
            mediumImpact.impactOccurred(intensity: 0.85)
        }
    }

    public func playSetFound(soundEnabled: Bool, hapticsEnabled: Bool) {
        if hapticsEnabled {
            notification.notificationOccurred(.success)
        }
        if soundEnabled {
            playToneSequence(frequencies: [523.25, 659.25, 783.99], gain: 0.22, duration: 0.18, spacing: 0.07)
        }
    }

    public func playInvalidSet(hapticsEnabled: Bool) {
        if hapticsEnabled {
            notification.notificationOccurred(.error)
        }
    }

    private func ensureAudioReady() -> (AVAudioEngine, AVAudioPlayerNode, AVAudioFormat)? {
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
        return (engine, node, format)
    }

    private func playToneSequence(frequencies: [Double], gain: Float, duration: Double, spacing: Double) {
        guard let (_, node, format) = ensureAudioReady(), !frequencies.isEmpty else { return }

        let totalDuration = duration + spacing * Double(max(0, frequencies.count - 1))
        let totalFrames = AVAudioFrameCount(totalDuration * sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: totalFrames) else { return }
        buffer.frameLength = totalFrames

        guard let samples = buffer.floatChannelData?[0] else { return }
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

        node.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
    }
}

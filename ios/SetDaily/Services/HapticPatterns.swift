import CoreHaptics
import Foundation
import UIKit

/// One gameplay moment that has its own haptic feel.
enum HapticMoment: String, CaseIterable, Sendable {
    case gameStart
    case selectFirst
    case selectSecond
    case deselect
    case autoComplete
    case setFound
    case extraCards
    case invalidSet
    case alreadyFound
    case gameFinished

    var pattern: HapticPattern {
        switch self {
        case .gameStart:
            // Three soft taps, like cards being dealt onto the table.
            return HapticPattern(taps: [
                .init(0.000, 0.30, 0.35),
                .init(0.060, 0.38, 0.40),
                .init(0.120, 0.50, 0.50),
            ])
        case .selectFirst:
            return HapticPattern(taps: [.init(0.000, 0.45, 0.75)])
        case .selectSecond:
            return HapticPattern(taps: [.init(0.000, 0.58, 0.80)])
        case .deselect:
            return HapticPattern(taps: [.init(0.000, 0.28, 0.30)])
        case .autoComplete:
            // The tapped card, then the filled-in card, well inside the 220 ms glow.
            return HapticPattern(taps: [
                .init(0.000, 0.55, 0.80),
                .init(0.065, 0.40, 0.55),
            ])
        case .setFound:
            return HapticPattern(
                taps: Self.setFoundTaps,
                swell: .init(start: 0.140, duration: 0.120, intensity: 0.18, sharpness: 0.20)
            )
        case .extraCards:
            // Follows the set-found pattern as the extra cards spring onto the board.
            return HapticPattern(
                taps: [
                    .init(0.000, 0.22, 0.25),
                    .init(0.070, 0.26, 0.25),
                    .init(0.140, 0.30, 0.30),
                ],
                delay: 0.320
            )
        case .invalidSet:
            // Two muted knocks: on the tap and on the second swing of the 320 ms shake.
            return HapticPattern(
                taps: [
                    .init(0.000, 0.70, 0.12),
                    .init(0.136, 0.55, 0.10),
                ],
                swell: .init(start: 0.000, duration: 0.180, intensity: 0.15, sharpness: 0.05)
            )
        case .alreadyFound:
            return HapticPattern(taps: [
                .init(0.000, 0.38, 0.40),
                .init(0.100, 0.38, 0.40),
            ])
        case .gameFinished:
            // The set-found opening, then a resolving cadence as the result fades in.
            return HapticPattern(
                taps: Self.setFoundTaps + [
                    .init(0.300, 0.50, 0.55),
                    .init(0.400, 0.65, 0.65),
                    .init(0.520, 0.90, 0.60),
                ],
                swell: .init(start: 0.520, duration: 0.350, intensity: 0.25, sharpness: 0.20)
            )
        }
    }

    /// One tap on each note of the set-found chime, which are 70 ms apart.
    private static let setFoundTaps: [HapticPattern.Tap] = [
        .init(0.000, 0.45, 0.55),
        .init(0.070, 0.60, 0.65),
        .init(0.140, 0.80, 0.75),
    ]
}

/// A haptic pattern described independently of the hardware that plays it.
struct HapticPattern: Equatable, Sendable {
    struct Tap: Equatable, Sendable {
        let time: TimeInterval
        let intensity: Float
        let sharpness: Float

        init(_ time: TimeInterval, _ intensity: Float, _ sharpness: Float) {
            self.time = time
            self.intensity = intensity
            self.sharpness = sharpness
        }
    }

    /// A faint continuous hum that fades out under the taps.
    struct Swell: Equatable, Sendable {
        let start: TimeInterval
        let duration: TimeInterval
        let intensity: Float
        let sharpness: Float
    }

    let taps: [Tap]
    var swell: Swell? = nil
    /// Time to wait after the moment before playing, without cutting off the pattern before it.
    var delay: TimeInterval = 0

    var duration: TimeInterval {
        let lastTap = taps.last?.time ?? 0
        let swellEnd = swell.map { $0.start + $0.duration } ?? 0
        return max(lastTap, swellEnd)
    }

    func makeCoreHapticsPattern() throws -> CHHapticPattern {
        var events = taps.map { tap in
            CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: tap.intensity),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: tap.sharpness),
                ],
                relativeTime: tap.time
            )
        }
        if let swell {
            events.append(CHHapticEvent(
                eventType: .hapticContinuous,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: swell.intensity),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: swell.sharpness),
                    CHHapticEventParameter(parameterID: .sustained, value: 0),
                    CHHapticEventParameter(parameterID: .decayTime, value: Float(swell.duration)),
                ],
                relativeTime: swell.start,
                duration: swell.duration
            ))
        }
        return try CHHapticPattern(events: events, parameters: [])
    }

    var traceDescription: String {
        var parts = taps.map {
            String(format: "%dms i%.2f s%.2f", Int(($0.time * 1000).rounded()), $0.intensity, $0.sharpness)
        }
        if let swell {
            parts.append(String(
                format: "swell %d-%dms i%.2f s%.2f",
                Int((swell.start * 1000).rounded()),
                Int(((swell.start + swell.duration) * 1000).rounded()),
                swell.intensity,
                swell.sharpness
            ))
        }
        let prefix = delay > 0 ? "after \(Int((delay * 1000).rounded()))ms: " : ""
        return prefix + parts.joined(separator: " | ")
    }
}

/// Plays `HapticMoment` patterns through Core Haptics on a queue of its own, so a tap
/// never waits on the haptic engine. Every player is built ahead of time.
final class HapticPlayer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "app.setdaily.haptics", qos: .userInteractive)
    static let hardwareSupportsHaptics = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    private let supportsHaptics = HapticPlayer.hardwareSupportsHaptics
    private var engine: CHHapticEngine?
    private var isRunning = false
    private var players: [HapticMoment: CHHapticPatternPlayer] = [:]
    private var active: [CHHapticPatternPlayer] = []
    private var idleStop: DispatchWorkItem?
    private var gameplayCount = 0
    private var isGameplayActive: Bool { gameplayCount > 0 }

    #if DEBUG
    private let traces = ProcessInfo.processInfo.arguments.contains("-HapticsTrace")
    private let traceStart = ProcessInfo.processInfo.systemUptime
    #endif

    func setGameplayActive(_ active: Bool) {
        queue.async {
            self.gameplayCount = max(0, self.gameplayCount + (active ? 1 : -1))
            if self.isGameplayActive {
                self.idleStop?.cancel()
                self.idleStop = nil
                _ = self.ensureRunning()
            } else {
                self.scheduleIdleStop()
            }
        }
    }

    func play(_ moment: HapticMoment) {
        queue.async {
            let pattern = moment.pattern
            #if DEBUG
            self.trace(moment, pattern)
            #endif
            guard self.supportsHaptics else { return }

            if self.ensureRunning(), let engine = self.engine, let player = self.players[moment] {
                if pattern.delay == 0 {
                    self.stopActive()
                }
                let startTime = pattern.delay > 0 ? engine.currentTime + pattern.delay : CHHapticTimeImmediate
                do {
                    try player.start(atTime: startTime)
                    self.active.append(player)
                } catch {
                    self.isRunning = false
                    self.playFallback(pattern)
                }
            } else {
                self.playFallback(pattern)
            }
            if !self.isGameplayActive {
                self.scheduleIdleStop()
            }
        }
    }

    func stop() {
        queue.async {
            self.idleStop?.cancel()
            self.idleStop = nil
            self.stopActive()
            self.engine?.stop()
            self.isRunning = false
        }
    }

    private func ensureRunning() -> Bool {
        guard supportsHaptics else { return false }
        if isRunning { return true }
        do {
            let engine = try self.engine ?? makeEngine()
            try engine.start()
            if players.isEmpty {
                for moment in HapticMoment.allCases {
                    players[moment] = try engine.makePlayer(with: moment.pattern.makeCoreHapticsPattern())
                }
            }
            isRunning = true
            return true
        } catch {
            engine = nil
            players = [:]
            active = []
            isRunning = false
            return false
        }
    }

    private func makeEngine() throws -> CHHapticEngine {
        let engine = try CHHapticEngine()
        engine.playsHapticsOnly = true
        engine.isAutoShutdownEnabled = false
        engine.stoppedHandler = { [weak self] _ in
            guard let self else { return }
            self.queue.async {
                self.isRunning = false
                self.active = []
            }
        }
        engine.resetHandler = { [weak self] in
            guard let self else { return }
            self.queue.async {
                self.players = [:]
                self.active = []
                self.isRunning = false
                if self.isGameplayActive {
                    _ = self.ensureRunning()
                }
            }
        }
        self.engine = engine
        return engine
    }

    private func stopActive() {
        for player in active {
            try? player.stop(atTime: CHHapticTimeImmediate)
        }
        active = []
    }

    private func scheduleIdleStop() {
        idleStop?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isGameplayActive else { return }
            self.active = []
            self.engine?.stop()
            self.isRunning = false
        }
        idleStop = work
        queue.asyncAfter(deadline: .now() + 2, execute: work)
    }

    private func playFallback(_ pattern: HapticPattern) {
        Task { @MainActor in
            FallbackHaptics.shared.play(pattern)
        }
    }

    #if DEBUG
    private func trace(_ moment: HapticMoment, _ pattern: HapticPattern) {
        guard traces else { return }
        let elapsed = ProcessInfo.processInfo.systemUptime - traceStart
        let line = String(format: "[haptics] %7.3fs ", elapsed) + "\(moment.rawValue): \(pattern.traceDescription)\n"
        FileHandle.standardError.write(Data(line.utf8))
    }
    #endif
}

/// Stand-in used only when the Core Haptics engine cannot start.
@MainActor
private final class FallbackHaptics {
    static let shared = FallbackHaptics()

    private let soft = UIImpactFeedbackGenerator(style: .soft)
    private let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private var pending: Task<Void, Never>?

    func play(_ pattern: HapticPattern) {
        if pattern.delay == 0 {
            pending?.cancel()
        }
        pending = Task {
            var elapsed: TimeInterval = 0
            for tap in pattern.taps {
                let wait = pattern.delay + tap.time - elapsed
                if wait > 0 {
                    try? await Task.sleep(for: .seconds(wait))
                    elapsed += wait
                }
                guard !Task.isCancelled else { return }
                let generator = tap.sharpness >= 0.5 ? rigid : soft
                generator.impactOccurred(intensity: CGFloat(tap.intensity))
            }
        }
    }
}

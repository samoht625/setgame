import Foundation
import Observation
import SwiftUI

@Observable
@MainActor
public final class ClassicPuzzleViewModel {
    public enum Phase: Equatable {
        case loading
        case ready
        case playing
        case finished
        case error(String)
    }

    public static let totalSets = 6

    public var phase: Phase = .loading
    public var status: DailyStatusResponse?
    public var isStarting = false
    public var isSubmitting = false

    // Active run state
    public var gameId: String?
    public var puzzleNumber: Int = 1
    public var puzzleDate: String = ""
    public var cards: [Int] = []
    public var found: [PuzzleClaim] = []
    public var misses: Int = 0
    public var attempts: String = ""
    public var startedAt: Date = Date()
    public var elapsedMs: Int = 0
    public var isOfflinePractice = false

    // Selection & animations
    public var selectedCards: [Int] = []
    public var rejectedCards: [Int] = []
    public var completedCards: [Int] = []

    // Finished result
    public var finishedResult: DailyResult?
    public var finishedStreak: Int = 0
    public var submitError: String?

    private var timerTask: Task<Void, Never>?
    private var feedbackResetTask: Task<Void, Never>?

    public init() {}

    public func loadStatus(appState: AppState) async {
        if phase != .playing && phase != .finished {
            phase = .loading
        }
        do {
            let fetched = try await appState.api.fetchPuzzleStatus()
            self.status = fetched
            self.puzzleNumber = fetched.number
            self.puzzleDate = fetched.date
            if let existingResult = fetched.me.result {
                self.finishedResult = existingResult
                self.finishedStreak = fetched.me.streak
                if phase != .playing {
                    self.phase = .finished
                }
            } else if phase != .playing {
                self.phase = .ready
            }
        } catch {
            if phase != .playing && phase != .finished {
                self.phase = .error(error.localizedDescription)
            }
        }
    }

    public func startGame(appState: AppState) async {
        guard !isStarting else { return }
        isStarting = true
        selectedCards = []
        rejectedCards = []
        completedCards = []
        isOfflinePractice = false
        defer { isStarting = false }

        do {
            let started = try await appState.api.startPuzzle()
            self.gameId = started.gameId
            self.puzzleNumber = started.number
            self.puzzleDate = started.date
            self.cards = started.cards
            self.found = started.found
            self.misses = 0
            self.attempts = String(repeating: "h", count: started.found.count)

            let resumed = !started.found.isEmpty || (status?.me.attempted == true)
            if resumed, let serverStart = TimeFormatting.parseISO8601(started.startedAt) {
                self.startedAt = min(serverStart, Date())
            } else {
                self.startedAt = Date()
            }
            self.elapsedMs = max(0, Int(Date().timeIntervalSince(startedAt) * 1000))
            self.phase = .playing
            startTimer()
        } catch let error as APIError where error.statusCode == 409 {
            appState.showToast("You’ve already solved today’s puzzle", style: .info)
            await loadStatus(appState: appState)
        } catch {
            appState.showToast("Couldn’t start today’s puzzle. Check your connection.", style: .error)
        }
    }

    public func startOfflinePractice() {
        isOfflinePractice = true
        gameId = nil
        cards = SetRules.generateLocalPuzzleBoard()
        found = []
        misses = 0
        attempts = ""
        selectedCards = []
        rejectedCards = []
        completedCards = []
        startedAt = Date()
        elapsedMs = 0
        phase = .playing
        startTimer()
    }

    public func handleCardTap(_ cardId: Int, appState: AppState) {
        guard phase == .playing, completedCards.isEmpty else { return }

        let picked: [Int]
        if selectedCards.contains(cardId) {
            picked = selectedCards.filter { $0 != cardId }
        } else if selectedCards.count < 3 {
            picked = selectedCards + [cardId]
        } else {
            picked = selectedCards
        }

        let pick = SetRules.autoCompletePick(picked: picked, board: cards, enabled: appState.twoCardMode)

        if pick.cards.count > selectedCards.count && pick.cards.count < 3 && !pick.missing {
            FeedbackEngine.shared.playSelection(soundEnabled: appState.soundEnabled, hapticsEnabled: appState.hapticsEnabled)
        }

        selectedCards = pick.cards

        if let filled = pick.filled {
            let sorted = pick.cards.sorted()
            if found.contains(where: { $0.cards.sorted() == sorted }) {
                selectedCards = []
                FeedbackEngine.shared.playInvalidSet(hapticsEnabled: appState.hapticsEnabled)
                appState.showToast("Already found", style: .error)
                flashRejection(pick.cards)
                return
            }

            FeedbackEngine.shared.playAutoComplete(hapticsEnabled: appState.hapticsEnabled)
            completedCards = pick.cards
            let captureMs = max(0, Int(Date().timeIntervalSince(startedAt) * 1000))
            _ = filled
            Task {
                try? await Task.sleep(for: .milliseconds(220))
                self.completedCards = []
                self.claim(cards: pick.cards, thirdCardMissing: false, atMs: captureMs, appState: appState)
            }
        } else if pick.cards.count == 3 || pick.missing {
            let captureMs = max(0, Int(Date().timeIntervalSince(startedAt) * 1000))
            claim(cards: pick.cards, thirdCardMissing: pick.missing, atMs: captureMs, appState: appState)
        }
    }

    private func claim(cards claimCards: [Int], thirdCardMissing: Bool, atMs: Int, appState: AppState) {
        guard phase == .playing else { return }
        let sorted = claimCards.sorted()
        selectedCards = []

        if thirdCardMissing || sorted.count != 3 || !SetRules.isSet(sorted[0], sorted[1], sorted[2]) {
            misses += 1
            attempts.append("m")
            FeedbackEngine.shared.playInvalidSet(hapticsEnabled: appState.hapticsEnabled)
            appState.showToast(thirdCardMissing ? SetRules.thirdCardMissingMessage : "Not a set", style: .error)
            flashRejection(claimCards)
            return
        }

        if found.contains(where: { $0.cards.sorted() == sorted }) {
            FeedbackEngine.shared.playInvalidSet(hapticsEnabled: appState.hapticsEnabled)
            appState.showToast("Already found", style: .error)
            flashRejection(claimCards)
            return
        }

        // Enforce strictly non-decreasing timestamps with server minimum gap (100ms)
        let prevT = found.last?.tMs ?? -100
        let tMs = max(atMs, prevT + 100)
        found.append(PuzzleClaim(cards: sorted, tMs: tMs))
        attempts.append("h")
        elapsedMs = tMs

        FeedbackEngine.shared.playSetFound(soundEnabled: appState.soundEnabled, hapticsEnabled: appState.hapticsEnabled)

        if found.count < Self.totalSets {
            appState.showToast("\(found.count) of \(Self.totalSets)", style: .success)
            if let gameId, !isOfflinePractice {
                let snapshot = found
                Task { await appState.api.reportPuzzleProgress(gameId: gameId, claims: snapshot) }
            }
            return
        }

        // Completed all 6 sets!
        stopTimer()
        phase = .finished
        finishedResult = DailyResult(
            displayName: appState.savedDisplayNameOrNil,
            elapsedMs: tMs,
            misses: misses,
            rank: nil,
            total: nil,
            streak: status?.me.streak,
            marks: attempts
        )

        if isOfflinePractice {
            appState.showToast("Puzzle complete! (Offline practice)", style: .success)
            return
        }

        Task { await submitFinish(appState: appState) }
    }

    public func submitFinish(appState: AppState) async {
        guard let gameId else { return }
        isSubmitting = true
        submitError = nil
        defer { isSubmitting = false }

        let payload = PuzzleFinishRequest(
            elapsedMs: elapsedMs,
            claims: found,
            misses: misses,
            attempts: attempts,
            displayName: appState.savedDisplayNameOrNil
        )
        do {
            let res = try await appState.api.finishPuzzle(gameId: gameId, payload: payload)
            if let serverResult = res.result {
                self.finishedResult = serverResult
            }
            if let streak = res.streak {
                self.finishedStreak = streak
            }
            await loadStatus(appState: appState)
        } catch {
            submitError = error.localizedDescription
        }
    }

    public func saveDisplayName(_ name: String, appState: AppState) async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        appState.displayName = trimmed
        guard let gameId else { return }
        do {
            try await appState.api.namePuzzleRun(gameId: gameId, displayName: trimmed)
            await loadStatus(appState: appState)
            appState.showToast("Name updated", style: .success)
        } catch {
            appState.showToast(error.localizedDescription, style: .error)
        }
    }

    private func flashRejection(_ cards: [Int]) {
        rejectedCards = cards
        feedbackResetTask?.cancel()
        feedbackResetTask = Task {
            try? await Task.sleep(for: .milliseconds(360))
            guard !Task.isCancelled else { return }
            self.rejectedCards = []
        }
    }

    private func startTimer() {
        stopTimer()
        timerTask = Task {
            while !Task.isCancelled && self.phase == .playing {
                self.elapsedMs = max(0, Int(Date().timeIntervalSince(self.startedAt) * 1000))
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    public func stopTimer() {
        timerTask?.cancel()
        timerTask = nil
    }
}

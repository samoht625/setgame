import Foundation
import Observation
import SwiftUI

@Observable
@MainActor
public final class PracticeViewModel {
    public enum Phase: Equatable {
        case idle
        case playing
        case paused
        case finished
    }

    public var phase: Phase = .idle
    public var isStarting = false
    public var isSubmitting = false

    public var gameId: String?
    public var isRankedEligible = false
    public var deal: SoloDeal?
    public var events: [ClaimEvent] = []
    public var misses: Int = 0
    public var elapsedMs: Int = 0

    public var selectedCards: [Int] = []
    public var rejectedCards: [Int] = []
    public var completedCards: [Int] = []

    public var previousBestMs: Int?
    public var personalBests: PersonalBestsResponse?
    public var selectedPeriod: SoloLeaderboardPeriod = .daily
    public var leaderboardEntries: [DailyEntry] = []
    public var isLoadingLeaderboard = false

    private var runStartDate: Date = Date()
    private var accumulatedMs: Int = 0
    private var timerTask: Task<Void, Never>?
    private var rejectionTask: Task<Void, Never>?

    public init() {}

    public func loadStats(appState: AppState) async {
        async let bestsTask: PersonalBestsResponse? = try? appState.api.fetchPersonalBests()
        async let lbTask: [DailyEntry]? = try? appState.api.fetchSoloLeaderboard(period: selectedPeriod)
        self.personalBests = await bestsTask
        if let entries = await lbTask {
            self.leaderboardEntries = entries
        }
    }

    public func loadLeaderboard(period: SoloLeaderboardPeriod, appState: AppState) async {
        selectedPeriod = period
        isLoadingLeaderboard = true
        defer { isLoadingLeaderboard = false }
        if let entries = try? await appState.api.fetchSoloLeaderboard(period: period) {
            self.leaderboardEntries = entries
        }
    }

    public func startNewGame(appState: AppState) async {
        guard !isStarting else { return }
        isStarting = true
        selectedCards = []
        rejectedCards = []
        completedCards = []
        events = []
        misses = 0
        accumulatedMs = 0
        elapsedMs = 0
        previousBestMs = nil
        defer { isStarting = false }

        if let started = try? await appState.api.startSoloGame() {
            self.gameId = started.gameId
            self.isRankedEligible = true
            self.deal = SoloDeal(seed: started.seed)
        } else {
            self.gameId = nil
            self.isRankedEligible = false
            self.deal = SoloDeal(seed: UInt32.random(in: 1...UInt32.max))
        }

        self.runStartDate = Date()
        self.phase = .playing
        startTimer()
    }

    public func pause() {
        guard phase == .playing else { return }
        accumulatedMs = currentElapsedMs()
        elapsedMs = accumulatedMs
        // SoloReplay::Verifier rejects paused games from ranked leaderboards
        isRankedEligible = false
        stopTimer()
        phase = .paused
    }

    public func resume() {
        guard phase == .paused else { return }
        runStartDate = Date()
        phase = .playing
        startTimer()
    }

    public func handleCardTap(_ cardId: Int, appState: AppState) {
        guard phase == .playing, let currentDeal = deal, completedCards.isEmpty else { return }

        let picked: [Int]
        if selectedCards.contains(cardId) {
            picked = selectedCards.filter { $0 != cardId }
        } else if selectedCards.count < 3 {
            picked = selectedCards + [cardId]
        } else {
            picked = selectedCards
        }

        let pick = SetRules.autoCompletePick(picked: picked, board: currentDeal.board, enabled: appState.twoCardMode)
        if pick.cards.count > selectedCards.count && pick.cards.count < 3 && !pick.missing {
            FeedbackEngine.shared.playSelection(soundEnabled: appState.soundEnabled, hapticsEnabled: appState.hapticsEnabled)
        }

        selectedCards = pick.cards

        if pick.filled != nil {
            FeedbackEngine.shared.playAutoComplete(hapticsEnabled: appState.hapticsEnabled)
            completedCards = pick.cards
            let captureMs = currentElapsedMs()
            Task {
                try? await Task.sleep(for: .milliseconds(220))
                self.completedCards = []
                self.claim(cards: pick.cards, thirdCardMissing: false, atMs: captureMs, appState: appState)
            }
        } else if pick.cards.count == 3 || pick.missing {
            let captureMs = currentElapsedMs()
            claim(cards: pick.cards, thirdCardMissing: pick.missing, atMs: captureMs, appState: appState)
        }
    }

    private func claim(cards claimCards: [Int], thirdCardMissing: Bool, atMs: Int, appState: AppState) {
        guard phase == .playing, var currentDeal = deal else { return }
        selectedCards = []

        if thirdCardMissing {
            misses += 1
            FeedbackEngine.shared.playInvalidSet(hapticsEnabled: appState.hapticsEnabled)
            appState.showToast(SetRules.thirdCardMissingMessage, style: .error)
            flashRejection(claimCards)
            return
        }

        switch currentDeal.applyClaim(claimCards) {
        case .failure(let err):
            misses += 1
            FeedbackEngine.shared.playInvalidSet(hapticsEnabled: appState.hapticsEnabled)
            appState.showToast(err.message, style: .error)
            flashRejection(claimCards)
            return

        case .success:
            self.deal = currentDeal
            let prevT = events.last?.tMs ?? -200
            let tMs = max(atMs, prevT + 200)
            events.append(ClaimEvent(cards: claimCards, tMs: tMs))
            elapsedMs = tMs

            FeedbackEngine.shared.playSetFound(soundEnabled: appState.soundEnabled, hapticsEnabled: appState.hapticsEnabled)

            if currentDeal.isRoundOver {
                stopTimer()
                phase = .finished
                if isRankedEligible, let gameId {
                    Task { await submitScore(gameId: gameId, elapsedMs: tMs, appState: appState) }
                }
            } else if isRankedEligible, events.count % 3 == 0, let gameId {
                let snapshot = events
                Task { await appState.api.reportSoloProgress(gameId: gameId, events: snapshot) }
            }
        }
    }

    private func submitScore(gameId: String, elapsedMs: Int, appState: AppState) async {
        isSubmitting = true
        defer { isSubmitting = false }
        let payload = SoloScoreRequest(
            gameId: gameId,
            elapsedMs: elapsedMs,
            events: events,
            misses: misses,
            displayName: appState.savedDisplayNameOrNil
        )
        if let res = try? await appState.api.submitSoloScore(payload) {
            self.previousBestMs = res.previousBestMs
            await loadStats(appState: appState)
        }
    }

    private func currentElapsedMs() -> Int {
        accumulatedMs + max(0, Int(Date().timeIntervalSince(runStartDate) * 1000))
    }

    private func flashRejection(_ cards: [Int]) {
        rejectedCards = cards
        rejectionTask?.cancel()
        rejectionTask = Task {
            try? await Task.sleep(for: .milliseconds(360))
            guard !Task.isCancelled else { return }
            self.rejectedCards = []
        }
    }

    private func startTimer() {
        stopTimer()
        timerTask = Task {
            while !Task.isCancelled && self.phase == .playing {
                self.elapsedMs = self.currentElapsedMs()
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    public func stopTimer() {
        timerTask?.cancel()
        timerTask = nil
    }
}

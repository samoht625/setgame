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

    public let cache: LocalCacheStore

    public var phase: Phase = .idle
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
    public var leaderboardsByPeriod: [SoloLeaderboardPeriod: [DailyEntry]] = [:]

    public var leaderboardEntries: [DailyEntry] {
        leaderboardsByPeriod[selectedPeriod] ?? []
    }

    private var prefetchedSoloGame: SoloGameStartResponse?
    private var warmSoloTask: Task<Void, Never>?
    private var statsFetchTask: Task<Void, Never>?
    private var runStartDate: Date = Date()
    private var accumulatedMs: Int = 0
    private var timerTask: Task<Void, Never>?
    private var rejectionTask: Task<Void, Never>?

    public init(cache: LocalCacheStore = .shared) {
        self.cache = cache
        hydrateFromCache()
    }

    /// Synchronously restores cached personal bests and all 3 leaderboard periods on frame 0.
    public func hydrateFromCache() {
        if let bests = cache.load(PersonalBestsResponse.self, forKey: CacheKey.practicePersonalBests) {
            self.personalBests = bests
        }
        for period in SoloLeaderboardPeriod.allCases {
            if let entries = cache.load([DailyEntry].self, forKey: CacheKey.practiceLeaderboard(period: period)) {
                self.leaderboardsByPeriod[period] = entries
            }
        }
    }

    /// Prefetches personal bests, all 3 practice leaderboard periods, and a ranked solo seed
    /// in parallel so Practice never shows a spinner or waits on the network.
    public func loadStats(appState: AppState) async {
        if let existing = statsFetchTask {
            await existing.value
            return
        }
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performLoadStats(appState: appState)
        }
        statsFetchTask = task
        await task.value
        statsFetchTask = nil
    }

    private func performLoadStats(appState: AppState) async {
        let api = appState.api
        async let bestsTask: PersonalBestsResponse? = try? api.fetchPersonalBests()
        async let dailyTask: [DailyEntry]? = try? api.fetchSoloLeaderboard(period: .daily)
        async let weeklyTask: [DailyEntry]? = try? api.fetchSoloLeaderboard(period: .weekly)
        async let monthlyTask: [DailyEntry]? = try? api.fetchSoloLeaderboard(period: .monthly)

        if prefetchedSoloGame == nil {
            warmNextSoloGame(appState: appState)
        }

        if let bests = await bestsTask {
            cache.save(bests, forKey: CacheKey.practicePersonalBests)
            if self.personalBests != bests {
                self.personalBests = bests
            }
        }
        if let daily = await dailyTask {
            updateLeaderboard(daily, for: .daily)
        }
        if let weekly = await weeklyTask {
            updateLeaderboard(weekly, for: .weekly)
        }
        if let monthly = await monthlyTask {
            updateLeaderboard(monthly, for: .monthly)
        }
    }

    public func loadLeaderboard(period: SoloLeaderboardPeriod, appState: AppState) async {
        selectedPeriod = period
        if let entries = try? await appState.api.fetchSoloLeaderboard(period: period) {
            updateLeaderboard(entries, for: period)
        }
    }

    private func updateLeaderboard(_ entries: [DailyEntry], for period: SoloLeaderboardPeriod) {
        cache.save(entries, forKey: CacheKey.practiceLeaderboard(period: period))
        if leaderboardsByPeriod[period] != entries {
            leaderboardsByPeriod[period] = entries
        }
    }

    /// Quietly fetches a server-seeded solo game in the background so tapping Start is 0 ms instant.
    public func warmNextSoloGame(appState: AppState) {
        guard prefetchedSoloGame == nil, warmSoloTask == nil else { return }
        let api = appState.api
        warmSoloTask = Task(priority: .utility) { [weak self] in
            let fetched = try? await api.startSoloGame()
            guard let self else { return }
            if self.prefetchedSoloGame == nil {
                self.prefetchedSoloGame = fetched
            }
            self.warmSoloTask = nil
        }
    }

    /// Starts a full 81-card Practice deal synchronously in 0 ms with zero network wait or spinner.
    public func startNewGame(appState: AppState) {
        selectedCards = []
        rejectedCards = []
        completedCards = []
        events = []
        misses = 0
        accumulatedMs = 0
        elapsedMs = 0
        previousBestMs = nil

        if let prefetched = prefetchedSoloGame {
            self.prefetchedSoloGame = nil
            self.gameId = prefetched.gameId
            self.isRankedEligible = true
            self.deal = SoloDeal(seed: prefetched.seed)
        } else {
            self.gameId = nil
            self.isRankedEligible = false
            self.deal = SoloDeal(seed: UInt32.random(in: 1...UInt32.max))
        }

        self.runStartDate = Date()
        self.phase = .playing
        FeedbackEngine.shared.playGameStart(hapticsEnabled: appState.hapticsEnabled)
        startTimer()

        // Silently warm the next ranked seed for the following round
        warmNextSoloGame(appState: appState)
    }

    public func resetForAccountChange(appState: AppState) async {
        prefetchedSoloGame = nil
        warmSoloTask?.cancel()
        warmSoloTask = nil
        personalBests = nil
        await loadStats(appState: appState)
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
            FeedbackEngine.shared.playSelection(
                soundEnabled: appState.soundEnabled,
                hapticsEnabled: appState.hapticsEnabled,
                selectedCount: pick.cards.count
            )
        } else if pick.cards.count < selectedCards.count {
            FeedbackEngine.shared.playDeselection(hapticsEnabled: appState.hapticsEnabled)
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
            let dealsExtraCards = currentDeal.dealtExtraCards(since: deal)
            self.deal = currentDeal
            let prevT = events.last?.tMs ?? -200
            let tMs = max(atMs, prevT + 200)
            events.append(ClaimEvent(cards: claimCards, tMs: tMs))
            elapsedMs = tMs

            FeedbackEngine.shared.playSetFound(
                soundEnabled: appState.soundEnabled,
                hapticsEnabled: appState.hapticsEnabled,
                finishesGame: currentDeal.isRoundOver,
                dealsExtraCards: dealsExtraCards
            )

            if currentDeal.isRoundOver {
                stopTimer()
                if let cachedBest = personalBests?.allTime?.elapsedMs, tMs < cachedBest {
                    self.previousBestMs = cachedBest
                }
                phase = .finished
                if isRankedEligible, let gameId {
                    let snapshotEvents = events
                    let snapshotMisses = misses
                    Task {
                        await submitScore(
                            gameId: gameId,
                            elapsedMs: tMs,
                            events: snapshotEvents,
                            misses: snapshotMisses,
                            appState: appState
                        )
                    }
                }
            } else if isRankedEligible, events.count % 3 == 0, let gameId {
                let snapshot = events
                Task { await appState.api.reportSoloProgress(gameId: gameId, events: snapshot) }
            }
        }
    }

    private func submitScore(
        gameId: String,
        elapsedMs: Int,
        events: [ClaimEvent],
        misses: Int,
        appState: AppState
    ) async {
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

import Foundation
import Observation
import SwiftUI

@Observable
@MainActor
public final class DailyDealViewModel {
    public enum Phase: Equatable {
        case loading
        case ready
        case playing
        case finished
        case error(String)
    }

    public static let progressSyncEvery = 3

    public let cache: LocalCacheStore

    public var phase: Phase = .loading
    public var status: DailyStatusResponse?
    public var isStarting = false
    public var isSubmitting = false

    public var gameId: String?
    public var dealNumber: Int = 1
    public var dealDate: String = ""
    public var dealNextAt: String = ""
    public var seed: UInt32 = 0
    public var deal: SoloDeal?
    public var events: [ClaimEvent] = []
    public var misses: Int = 0
    public var startedAt: Date = Date()
    public var elapsedMs: Int = 0

    public var selectedCards: [Int] = []
    public var rejectedCards: [Int] = []
    public var completedCards: [Int] = []

    public var finishedResult: DailyResult?
    public var finishedStreak: Int = 0
    public var submitError: String?

    private var timerTask: Task<Void, Never>?
    private var rejectionTask: Task<Void, Never>?
    private var statusFetchTask: Task<Void, Never>?

    public init(cache: LocalCacheStore = .shared, now: Date = Date()) {
        self.cache = cache
        hydrateFromCache(now: now)
    }

    /// Synchronously restores cached status or an in-progress Daily Deal on frame 0.
    public func hydrateFromCache(now: Date = Date()) {
        let cachedStatus = cache.load(DailyStatusResponse.self, forKey: CacheKey.dailyDealStatus)
        if let cachedStatus {
            self.status = cachedStatus
            self.dealNumber = cachedStatus.number
            self.dealDate = cachedStatus.date
            self.dealNextAt = cachedStatus.nextAt
            self.finishedStreak = cachedStatus.me.streak
        }

        if let cachedRun = cache.load(CachedDailyRun.self, forKey: CacheKey.dailyDealActiveRun),
           cachedRun.isValid(at: now) {
            let alreadyDoneOnCachedDay = cachedStatus?.date == cachedRun.date &&
                (cachedStatus?.me.result != nil || (cachedStatus?.me.attempted == true && cachedStatus?.me.resumable != true))
            if !alreadyDoneOnCachedDay {
                var soloDeal = SoloDeal(seed: cachedRun.seed)
                var replayedEvents: [ClaimEvent] = []
                for ev in cachedRun.events {
                    if case .success = soloDeal.applyClaim(ev.cards) {
                        replayedEvents.append(ev)
                    } else {
                        break
                    }
                }
                self.gameId = cachedRun.gameId
                self.dealNumber = cachedRun.number
                self.dealDate = cachedRun.date
                self.dealNextAt = cachedRun.nextAt
                self.seed = cachedRun.seed
                self.deal = soloDeal
                self.events = replayedEvents
                self.misses = cachedRun.misses
                self.startedAt = min(cachedRun.startedAt, now)
                self.elapsedMs = max(0, Int(now.timeIntervalSince(self.startedAt) * 1000))
                self.phase = .playing
                startTimer()
                return
            } else {
                cache.remove(forKey: CacheKey.dailyDealActiveRun)
            }
        }

        if let cachedStatus {
            if let existing = cachedStatus.me.result {
                self.finishedResult = existing
                self.finishedStreak = cachedStatus.me.streak
                self.phase = .finished
            } else if cachedStatus.me.attempted && cachedStatus.me.resumable != true {
                self.finishedResult = nil
                self.finishedStreak = cachedStatus.me.streak
                self.phase = .finished
            } else {
                self.phase = .ready
            }
        } else {
            self.phase = .loading
        }
    }

    public func loadStatus(appState: AppState) async {
        if let existing = statusFetchTask {
            await existing.value
            return
        }
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performLoadStatus(appState: appState)
        }
        statusFetchTask = task
        await task.value
        statusFetchTask = nil
    }

    private func performLoadStatus(appState: AppState) async {
        let hadCachedUI = (status != nil || phase == .playing || phase == .ready || phase == .finished)
        if !hadCachedUI {
            phase = .loading
        }
        do {
            let fetched = try await appState.api.fetchDailyStatus()
            applyFetchedStatus(fetched)
        } catch {
            if !hadCachedUI && phase != .playing && phase != .finished {
                self.phase = .error(error.localizedDescription)
            }
        }
    }

    public func applyFetchedStatus(_ fetched: DailyStatusResponse) {
        cache.save(fetched, forKey: CacheKey.dailyDealStatus)

        if self.status != fetched {
            self.status = fetched
        }

        if phase == .playing {
            if fetched.date == self.dealDate {
                if let serverResult = fetched.me.result {
                    stopTimer()
                    cache.remove(forKey: CacheKey.dailyDealActiveRun)
                    self.finishedResult = serverResult
                    self.finishedStreak = fetched.me.streak
                    self.phase = .finished
                }
                return
            }

            // Day rolled over
            stopTimer()
            cache.remove(forKey: CacheKey.dailyDealActiveRun)
            self.gameId = nil
            self.deal = nil
            self.events = []
            self.selectedCards = []
            self.rejectedCards = []
            self.completedCards = []
            self.phase = .ready
        }

        if self.dealNumber != fetched.number {
            self.dealNumber = fetched.number
        }
        if self.dealDate != fetched.date {
            self.dealDate = fetched.date
        }
        if self.dealNextAt != fetched.nextAt {
            self.dealNextAt = fetched.nextAt
        }

        if let existing = fetched.me.result {
            cache.remove(forKey: CacheKey.dailyDealActiveRun)
            if self.finishedResult != existing {
                self.finishedResult = existing
            }
            if self.finishedStreak != fetched.me.streak {
                self.finishedStreak = fetched.me.streak
            }
            if phase != .playing {
                self.phase = .finished
            }
        } else if fetched.me.attempted && fetched.me.resumable != true {
            cache.remove(forKey: CacheKey.dailyDealActiveRun)
            self.finishedResult = nil
            self.finishedStreak = fetched.me.streak
            if phase != .playing {
                self.phase = .finished
            }
        } else if phase != .playing {
            self.finishedResult = nil
            self.finishedStreak = fetched.me.streak
            self.phase = .ready
        }
    }

    public func resetForAccountChange(appState: AppState) async {
        stopTimer()
        statusFetchTask?.cancel()
        statusFetchTask = nil
        status = nil
        gameId = nil
        deal = nil
        events = []
        misses = 0
        selectedCards = []
        rejectedCards = []
        completedCards = []
        finishedResult = nil
        finishedStreak = 0
        submitError = nil
        phase = .loading
        await loadStatus(appState: appState)
    }

    public func startGame(appState: AppState) async {
        guard !isStarting else { return }
        isStarting = true
        selectedCards = []
        rejectedCards = []
        completedCards = []
        defer { isStarting = false }

        do {
            let started = try await appState.api.startDailyGame()
            self.gameId = started.gameId
            self.dealNumber = started.number
            self.dealDate = started.date
            self.dealNextAt = started.nextAt
            self.seed = started.seed

            var soloDeal = SoloDeal(seed: started.seed)
            var replayedEvents: [ClaimEvent] = []
            if let savedEvents = started.events {
                for ev in savedEvents {
                    if case .success = soloDeal.applyClaim(ev.cards) {
                        replayedEvents.append(ev)
                    } else {
                        break
                    }
                }
            }
            self.deal = soloDeal
            self.events = replayedEvents
            self.misses = 0

            if started.resumed == true,
               let startStr = started.startedAt,
               let serverDate = TimeFormatting.parseISO8601(startStr) {
                self.startedAt = min(serverDate, Date())
            } else {
                self.startedAt = Date()
            }
            self.elapsedMs = max(0, Int(Date().timeIntervalSince(startedAt) * 1000))
            self.phase = .playing
            FeedbackEngine.shared.playGameStart(hapticsEnabled: appState.hapticsEnabled)
            persistActiveRun(immediately: true)
            startTimer()
        } catch let error as APIError where error.statusCode == 409 {
            cache.remove(forKey: CacheKey.dailyDealActiveRun)
            appState.showToast("You’ve already used today’s Daily Deal try", style: .info)
            await loadStatus(appState: appState)
        } catch {
            appState.showToast("Couldn’t load today’s Daily Deal. Check your connection.", style: .error)
        }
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
            let captureMs = max(0, Int(Date().timeIntervalSince(startedAt) * 1000))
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
        guard phase == .playing, var currentDeal = deal else { return }
        selectedCards = []

        if thirdCardMissing {
            misses += 1
            persistActiveRun(immediately: false)
            FeedbackEngine.shared.playInvalidSet(hapticsEnabled: appState.hapticsEnabled)
            appState.showToast(SetRules.thirdCardMissingMessage, style: .error)
            flashRejection(claimCards)
            return
        }

        switch currentDeal.applyClaim(claimCards) {
        case .failure(let err):
            misses += 1
            persistActiveRun(immediately: false)
            FeedbackEngine.shared.playInvalidSet(hapticsEnabled: appState.hapticsEnabled)
            appState.showToast(err.message, style: .error)
            flashRejection(claimCards)
            return

        case .success:
            let dealsExtraCards = currentDeal.dealtExtraCards(since: deal)
            self.deal = currentDeal
            // SoloReplay::Verifier enforces >= 200ms between consecutive claims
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
                cache.remove(forKey: CacheKey.dailyDealActiveRun)
                let optimisticResult = DailyResult(
                    displayName: appState.savedDisplayNameOrNil,
                    elapsedMs: tMs,
                    misses: misses,
                    streak: status?.me.streak
                )
                finishedResult = optimisticResult
                phase = .finished

                if let currentStatus = status {
                    let optimisticStatus = DailyStatusResponse(
                        date: currentStatus.date,
                        number: currentStatus.number,
                        nextAt: currentStatus.nextAt,
                        total: currentStatus.total + 1,
                        stats: currentStatus.stats,
                        leaderboard: currentStatus.leaderboard,
                        me: DailyMe(
                            attempted: true,
                            resumable: false,
                            streak: max(currentStatus.me.streak, 1),
                            result: optimisticResult,
                            yesterday: currentStatus.me.yesterday
                        )
                    )
                    cache.save(optimisticStatus, forKey: CacheKey.dailyDealStatus, immediately: true)
                }

                Task { await submitFinish(appState: appState) }
            } else {
                persistActiveRun(immediately: false)
                if events.count % Self.progressSyncEvery == 0, let gameId {
                    let snapshot = events
                    Task { await appState.api.reportSoloProgress(gameId: gameId, events: snapshot) }
                }
            }
        }
    }

    public func submitFinish(appState: AppState) async {
        guard let gameId else { return }
        isSubmitting = true
        submitError = nil
        defer { isSubmitting = false }

        let payload = SoloScoreRequest(
            gameId: gameId,
            elapsedMs: elapsedMs,
            events: events,
            misses: misses,
            displayName: appState.savedDisplayNameOrNil
        )
        do {
            let res = try await appState.api.submitSoloScore(payload)
            if let daily = res.daily {
                finishedStreak = daily.streak
                finishedResult = DailyResult(
                    displayName: res.score?.displayName ?? appState.savedDisplayNameOrNil,
                    elapsedMs: elapsedMs,
                    misses: misses,
                    rank: daily.rank,
                    total: daily.total,
                    streak: daily.streak,
                    replay: true
                )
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
            try await appState.api.nameDailyScore(gameId: gameId, displayName: trimmed)
            await loadStatus(appState: appState)
            appState.showToast("Name updated", style: .success)
        } catch {
            appState.showToast(error.localizedDescription, style: .error)
        }
    }

    private func persistActiveRun(immediately: Bool) {
        guard let gameId, deal != nil else { return }
        let snapshot = CachedDailyRun(
            date: dealDate,
            number: dealNumber,
            nextAt: dealNextAt,
            gameId: gameId,
            seed: seed,
            events: events,
            misses: misses,
            startedAt: startedAt
        )
        cache.save(snapshot, forKey: CacheKey.dailyDealActiveRun, immediately: immediately)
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

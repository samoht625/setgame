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

    public let cache: LocalCacheStore

    public var phase: Phase = .loading
    public var status: DailyStatusResponse?
    public var isStarting = false
    public var isSubmitting = false

    // Active run state
    public var gameId: String?
    public var puzzleNumber: Int = 1
    public var puzzleDate: String = ""
    public var puzzleNextAt: String = ""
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
    private var statusFetchTask: Task<Void, Never>?

    public init(cache: LocalCacheStore = .shared, now: Date = Date()) {
        self.cache = cache
        hydrateFromCache(now: now)
    }

    /// Synchronously loads cached status and/or active 12-card run on frame 0 so the UI
    /// renders immediately with zero spinner, even while offline.
    public func hydrateFromCache(now: Date = Date()) {
        let cachedStatus = cache.load(DailyStatusResponse.self, forKey: CacheKey.classicPuzzleStatus)
        if let cachedStatus {
            self.status = cachedStatus
            self.puzzleNumber = cachedStatus.number
            self.puzzleDate = cachedStatus.date
            self.puzzleNextAt = cachedStatus.nextAt
            self.finishedStreak = cachedStatus.me.streak
        }

        if let cachedRun = cache.load(CachedPuzzleRun.self, forKey: CacheKey.classicPuzzleActiveRun),
           cachedRun.isValid(at: now) {
            let alreadyFinishedOnCachedDay = cachedStatus?.date == cachedRun.date && cachedStatus?.me.result != nil
            if !alreadyFinishedOnCachedDay {
                self.gameId = cachedRun.gameId
                self.puzzleNumber = cachedRun.number
                self.puzzleDate = cachedRun.date
                self.puzzleNextAt = cachedRun.nextAt
                self.cards = cachedRun.cards
                self.found = cachedRun.found
                self.misses = cachedRun.misses
                self.attempts = cachedRun.attempts
                self.startedAt = min(cachedRun.startedAt, now)
                self.elapsedMs = max(0, Int(now.timeIntervalSince(self.startedAt) * 1000))
                self.isOfflinePractice = false
                self.phase = .playing
                startTimer()
                return
            } else {
                cache.remove(forKey: CacheKey.classicPuzzleActiveRun)
            }
        }

        if let cachedStatus {
            if let existingResult = cachedStatus.me.result {
                self.finishedResult = existingResult
                self.finishedStreak = cachedStatus.me.streak
                self.phase = .finished
            } else {
                self.phase = .ready
            }
        } else {
            self.phase = .loading
        }
    }

    /// Coalesced SWR revalidation: renders cached data untouched while refreshing in the background.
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
            let fetched = try await appState.api.fetchPuzzleStatus()
            applyFetchedStatus(fetched)
        } catch {
            // Never wipe cached cards/board or flash an error screen when we already have data.
            if !hadCachedUI && phase != .playing && phase != .finished {
                self.phase = .error(error.localizedDescription)
            }
        }
    }

    /// Smoothly merges a fresh server status response without resetting an active game,
    /// timer, or card selection.
    public func applyFetchedStatus(_ fetched: DailyStatusResponse) {
        cache.save(fetched, forKey: CacheKey.classicPuzzleStatus)

        if self.status != fetched {
            self.status = fetched
        }

        if phase == .playing && !isOfflinePractice {
            if fetched.date == self.puzzleDate {
                // Keep active board, timer, and selectedCards completely untouched unless
                // the puzzle was finished on another device.
                if let serverResult = fetched.me.result {
                    stopTimer()
                    cache.remove(forKey: CacheKey.classicPuzzleActiveRun)
                    self.finishedResult = serverResult
                    self.finishedStreak = fetched.me.streak
                    self.phase = .finished
                }
                return
            }

            // Day rolled over while app was backgrounded/closed — switch cleanly to the new day.
            stopTimer()
            cache.remove(forKey: CacheKey.classicPuzzleActiveRun)
            self.gameId = nil
            self.cards = []
            self.found = []
            self.selectedCards = []
            self.rejectedCards = []
            self.completedCards = []
            self.phase = .ready
        }

        if self.puzzleNumber != fetched.number {
            self.puzzleNumber = fetched.number
        }
        if self.puzzleDate != fetched.date {
            self.puzzleDate = fetched.date
        }
        if self.puzzleNextAt != fetched.nextAt {
            self.puzzleNextAt = fetched.nextAt
        }

        if let existingResult = fetched.me.result {
            cache.remove(forKey: CacheKey.classicPuzzleActiveRun)
            if self.finishedResult != existingResult {
                self.finishedResult = existingResult
            }
            if self.finishedStreak != fetched.me.streak {
                self.finishedStreak = fetched.me.streak
            }
            if phase != .playing {
                self.phase = .finished
            }
        } else if phase != .playing {
            if self.finishedResult != nil {
                self.finishedResult = nil
            }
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
        cards = []
        found = []
        misses = 0
        attempts = ""
        selectedCards = []
        rejectedCards = []
        completedCards = []
        finishedResult = nil
        finishedStreak = 0
        submitError = nil
        isOfflinePractice = false
        phase = .loading
        await loadStatus(appState: appState)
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
            self.puzzleNextAt = started.nextAt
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
            FeedbackEngine.shared.playGameStart(hapticsEnabled: appState.hapticsEnabled)
            persistActiveRun(immediately: true)
            startTimer()
        } catch let error as APIError where error.statusCode == 409 {
            cache.remove(forKey: CacheKey.classicPuzzleActiveRun)
            appState.showToast("You’ve already solved today’s puzzle", style: .info)
            await loadStatus(appState: appState)
        } catch {
            appState.showToast("Couldn’t start today’s puzzle. Check your connection.", style: .error)
        }
    }

    public func startOfflinePractice(hapticsEnabled: Bool = false) {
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
        FeedbackEngine.shared.playGameStart(hapticsEnabled: hapticsEnabled)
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
            FeedbackEngine.shared.playSelection(
                soundEnabled: appState.soundEnabled,
                hapticsEnabled: appState.hapticsEnabled,
                selectedCount: pick.cards.count
            )
        } else if pick.cards.count < selectedCards.count {
            FeedbackEngine.shared.playDeselection(hapticsEnabled: appState.hapticsEnabled)
        }

        selectedCards = pick.cards

        if let filled = pick.filled {
            let sorted = pick.cards.sorted()
            if found.contains(where: { $0.cards.sorted() == sorted }) {
                selectedCards = []
                FeedbackEngine.shared.playAlreadyFound(hapticsEnabled: appState.hapticsEnabled)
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
            persistActiveRun(immediately: false)
            FeedbackEngine.shared.playInvalidSet(hapticsEnabled: appState.hapticsEnabled)
            appState.showToast(thirdCardMissing ? SetRules.thirdCardMissingMessage : "Not a set", style: .error)
            flashRejection(claimCards)
            return
        }

        if found.contains(where: { $0.cards.sorted() == sorted }) {
            FeedbackEngine.shared.playAlreadyFound(hapticsEnabled: appState.hapticsEnabled)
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

        FeedbackEngine.shared.playSetFound(
            soundEnabled: appState.soundEnabled,
            hapticsEnabled: appState.hapticsEnabled,
            finishesGame: found.count >= Self.totalSets
        )

        if found.count < Self.totalSets {
            persistActiveRun(immediately: true)
            appState.showToast("\(found.count) of \(Self.totalSets)", style: .success)
            if let gameId, !isOfflinePractice {
                let snapshot = found
                Task { await appState.api.reportPuzzleProgress(gameId: gameId, claims: snapshot) }
            }
            return
        }

        // Completed all 6 sets — transition immediately (optimistic completion)
        stopTimer()
        let optimisticResult = DailyResult(
            displayName: appState.savedDisplayNameOrNil,
            elapsedMs: tMs,
            misses: misses,
            rank: nil,
            total: nil,
            streak: status?.me.streak,
            marks: attempts
        )
        finishedResult = optimisticResult
        phase = .finished

        if isOfflinePractice {
            appState.showToast("Puzzle complete! (Offline practice)", style: .success)
            return
        }

        cache.remove(forKey: CacheKey.classicPuzzleActiveRun)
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
            cache.save(optimisticStatus, forKey: CacheKey.classicPuzzleStatus, immediately: true)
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

    private func persistActiveRun(immediately: Bool) {
        guard !isOfflinePractice, let gameId, cards.count == 12 else { return }
        let snapshot = CachedPuzzleRun(
            date: puzzleDate,
            number: puzzleNumber,
            nextAt: puzzleNextAt,
            gameId: gameId,
            cards: cards,
            found: found,
            misses: misses,
            attempts: attempts,
            startedAt: startedAt
        )
        cache.save(snapshot, forKey: CacheKey.classicPuzzleActiveRun, immediately: immediately)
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

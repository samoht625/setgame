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

    public var phase: Phase = .loading
    public var status: DailyStatusResponse?
    public var isStarting = false
    public var isSubmitting = false

    public var gameId: String?
    public var dealNumber: Int = 1
    public var dealDate: String = ""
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

    public init() {}

    public func loadStatus(appState: AppState) async {
        if phase != .playing && phase != .finished {
            phase = .loading
        }
        do {
            let fetched = try await appState.api.fetchDailyStatus()
            self.status = fetched
            self.dealNumber = fetched.number
            self.dealDate = fetched.date
            if let existing = fetched.me.result {
                self.finishedResult = existing
                self.finishedStreak = fetched.me.streak
                if phase != .playing {
                    self.phase = .finished
                }
            } else if fetched.me.attempted && fetched.me.resumable != true {
                self.finishedResult = nil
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
        defer { isStarting = false }

        do {
            let started = try await appState.api.startDailyGame()
            self.gameId = started.gameId
            self.dealNumber = started.number
            self.dealDate = started.date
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
            startTimer()
        } catch let error as APIError where error.statusCode == 409 {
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
            FeedbackEngine.shared.playSelection(soundEnabled: appState.soundEnabled, hapticsEnabled: appState.hapticsEnabled)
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
            // SoloReplay::Verifier enforces >= 200ms between consecutive claims
            let prevT = events.last?.tMs ?? -200
            let tMs = max(atMs, prevT + 200)
            events.append(ClaimEvent(cards: claimCards, tMs: tMs))
            elapsedMs = tMs

            FeedbackEngine.shared.playSetFound(soundEnabled: appState.soundEnabled, hapticsEnabled: appState.hapticsEnabled)

            if currentDeal.isRoundOver {
                stopTimer()
                phase = .finished
                finishedResult = DailyResult(
                    displayName: appState.savedDisplayNameOrNil,
                    elapsedMs: tMs,
                    misses: misses,
                    streak: status?.me.streak
                )
                Task { await submitFinish(appState: appState) }
            } else if events.count % Self.progressSyncEvery == 0, let gameId {
                let snapshot = events
                Task { await appState.api.reportSoloProgress(gameId: gameId, events: snapshot) }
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

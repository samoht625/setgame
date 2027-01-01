import SwiftUI

/// Detailed view and unranked practice player for a single archived day (`/api/archive/:kind/:number`).
public struct ArchiveDayView: View {
    public let kind: DailyKind
    public let number: Int
    public let date: String
    private let cache: LocalCacheStore

    @Environment(AppState.self) private var appState
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var detail: ArchiveDayResponse?
    @State private var isLoading: Bool
    @State private var errorMessage: String?

    // Unranked practice state
    @State private var isPlaying = false
    @State private var showingSolution = false
    @State private var puzzleCards: [Int] = []
    @State private var foundPuzzleSets: [PuzzleClaim] = []
    @State private var dailyDeal: SoloDeal?
    @State private var dailySetsFound = 0
    @State private var selectedCards: [Int] = []
    @State private var rejectedCards: [Int] = []
    @State private var completedCards: [Int] = []
    @State private var misses = 0
    @State private var startedAt = Date()
    @State private var elapsedMs = 0
    @State private var practiceFinishedMs: Int?
    @State private var timerTask: Task<Void, Never>?

    public init(kind: DailyKind, number: Int, date: String, cache: LocalCacheStore = .shared) {
        self.kind = kind
        self.number = number
        self.date = date
        self.cache = cache

        let cached = cache.load(ArchiveDayResponse.self, forKey: CacheKey.archiveDay(kind: kind, number: number))
        _detail = State(initialValue: cached)
        _isLoading = State(initialValue: cached == nil)
    }

    public var body: some View {
        ZStack {
            SetDailyTheme.pageBackground.ignoresSafeArea()

            if isLoading && detail == nil {
                ArchiveDaySkeletonView()
                    .transition(.opacity)
            } else if let errorMessage, detail == nil {
                VStack(spacing: 12) {
                    Text("Couldn’t load archived day")
                        .font(.headline)
                    Text(errorMessage)
                        .font(.subheadline)
                        .foregroundStyle(SetDailyTheme.secondaryText)
                        .multilineTextAlignment(.center)
                    Button("Try Again") {
                        Task { await loadDay() }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(SetDailyTheme.setPurple)
                }
                .padding(24)
            } else if isPlaying {
                practicePlayView
            } else {
                overviewView
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: detail != nil)
        .navigationTitle("\(kind.displayName) #\(number)")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            // Past closed archive days are immutable — skip network once permanently cached on disk.
            // A day cached without its rating or board is asked for again: the server used not to send them.
            if detail?.stats == nil || detail?.cards == nil {
                await loadDay()
            }
            #if DEBUG
            if ScreenshotLaunch.has("-ScreenshotArchivePlay"), !isPlaying, practiceFinishedMs == nil {
                startPractice()
            }
            #endif
        }
        .onAppear {
            // The clock picks up again if the view was only briefly off screen.
            if PadDevice.isPad, isPlaying, timerTask?.isCancelled ?? true {
                startTimer()
            }
        }
        .onDisappear {
            timerTask?.cancel()
        }
        .focusedGameplayChrome(isActive: isPlaying, hidesTabBar: false)
    }

    private var overviewView: some View {
        AdaptiveScreen(clearsTabBar: false) {
            VStack(spacing: 24) {
                HStack(spacing: 10) {
                    Text(TimeFormatting.shortDateLabel(detail?.date ?? date))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SetDailyTheme.secondaryText)
                    if let stats = detail?.stats {
                        DifficultyPillView(stats: stats, kind: kind, title: "\(kind.displayName) #\(number)")
                    }
                }

                if let ranked = detail?.result {
                    ResultHeader(
                        title: "Your time",
                        elapsedMs: ranked.elapsedMs,
                        marks: ranked.marks,
                        largeMarks: kind == .puzzle
                    )
                    if let rank = ranked.rank, let total = ranked.total {
                        Text("#\(rank) of \(total)")
                            .font(.title3.weight(.semibold).monospacedDigit())
                            .foregroundStyle(SetDailyTheme.primaryText)
                    }
                } else if let practiceMs = practiceFinishedMs {
                    ResultHeader(title: "Practice, not ranked", elapsedMs: practiceMs)
                    Text("\(misses) \(misses == 1 ? "miss" : "misses")")
                        .font(.footnote)
                        .foregroundStyle(SetDailyTheme.secondaryText)
                } else {
                    Text(kind == .puzzle ? "12 cards. 6 sets. Not ranked." : "The full 81-card deck. Not ranked.")
                        .font(.body)
                        .foregroundStyle(SetDailyTheme.secondaryText)
                        .multilineTextAlignment(.center)
                }

                VStack(spacing: 14) {
                    if canPlay {
                        Button {
                            startPractice()
                        } label: {
                            PrimaryActionLabel(title: practiceFinishedMs != nil ? "Play Again" : "Play")
                        }
                        .primaryActionStyle()
                        .padShortcut(.return, inSheet: true)
                    }

                    if let sets = resolvedSets, !sets.isEmpty {
                        Button(showingSolution ? "Hide Solution" : "Show Solution") {
                            withAnimation { showingSolution.toggle() }
                        }
                        .secondaryActionStyle()
                    }
                }
            }
            .padding(.vertical, 12)
        } secondary: {
            if hasOverviewDetails {
                VStack(spacing: 16) {
                    overviewDetails
                }
            }
        }
    }

    private var hasOverviewDetails: Bool {
        (showingSolution && resolvedSets != nil) || !(detail?.leaderboard ?? []).isEmpty
    }

    @ViewBuilder
    private var overviewDetails: some View {
        if showingSolution, let sets = resolvedSets {
            VStack(alignment: .leading, spacing: 12) {
                Text(kind == .puzzle ? "All 6 Sets" : "Opening Board Sets")
                    .font(.headline)
                    .foregroundStyle(SetDailyTheme.primaryText)

                FoundSetsGridView(
                    found: sets.map { PuzzleClaim(cards: $0, tMs: 0) },
                    total: sets.count
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .surface(padding: 20)
        }

        if let lb = detail?.leaderboard, !lb.isEmpty {
            LeaderboardSectionView(
                entries: lb.enumerated().map { idx, row in
                    DailyEntry(
                        playerId: idx + 1 == detail?.result?.rank ? appState.playerId : "archive \(kind.displayName) #\(number), rank \(idx + 1)",
                        displayName: row.displayName,
                        elapsedMs: row.elapsedMs
                    )
                },
                currentPlayerId: appState.playerId
            )
        }
    }

    private var practicePlayView: some View {
        let isPuzzle = kind == .puzzle

        return FocusedGameplayView(
            title: "\(kind.displayName) #\(number) · Practice",
            elapsedMs: elapsedMs,
            progress: isPuzzle
                ? FocusedGameplayLayout.setsProgress(found: foundPuzzleSets.count, total: 6)
                : FocusedGameplayLayout.dealProgress(remaining: dailyDeal?.deck.count ?? 0, sets: dailySetsFound),
            progressLabel: isPuzzle ? "\(foundPuzzleSets.count) of 6 sets found" : nil,
            board: CardBoardView(
                cards: isPuzzle ? puzzleCards : (dailyDeal?.board ?? []),
                selectedCards: selectedCards,
                rejectedCards: rejectedCards,
                completedCards: completedCards,
                isInteractionLocked: !completedCards.isEmpty,
                onCardTap: handleCardTap
            ),
            tray: isPuzzle ? GameplayTray(found: foundPuzzleSets, total: 6) : nil,
            actions: [
                GameplayMenuAction(title: "Stop Practice", systemImage: "stop.circle", perform: stopPractice)
            ],
            onExitArchive: stopPractice
        )
    }

    private func stopPractice() {
        timerTask?.cancel()
        isPlaying = false
    }

    private var canPlay: Bool {
        if kind == .puzzle {
            return (detail?.cards?.count ?? 0) == 12
        }
        return detail?.seed != nil
    }

    private var resolvedSets: [[Int]]? {
        if let sets = detail?.sets, !sets.isEmpty { return sets }
        if let cards = detail?.cards, !cards.isEmpty { return SetRules.setsIn(board: cards) }
        return nil
    }

    private func loadDay() async {
        if detail == nil {
            isLoading = true
        }
        errorMessage = nil
        defer { isLoading = false }
        do {
            let fetched = try await appState.api.fetchArchiveDay(kind: kind, number: number)
            cache.save(fetched, forKey: CacheKey.archiveDay(kind: kind, number: number))
            self.detail = fetched
        } catch {
            if detail == nil {
                self.errorMessage = error.localizedDescription
            }
        }
    }

    private func startPractice() {
        selectedCards = []
        rejectedCards = []
        completedCards = []
        misses = 0
        practiceFinishedMs = nil
        startedAt = Date()
        elapsedMs = 0

        if kind == .puzzle, let cards = detail?.cards {
            puzzleCards = cards
            foundPuzzleSets = []
        } else if kind == .daily, let seed = detail?.seed {
            dailyDeal = SoloDeal(seed: seed)
            dailySetsFound = 0
        } else {
            return
        }

        isPlaying = true
        FeedbackEngine.shared.playGameStart(hapticsEnabled: appState.hapticsEnabled)
        startTimer()
    }

    private func startTimer() {
        timerTask?.cancel()
        timerTask = Task {
            while !Task.isCancelled && isPlaying {
                elapsedMs = max(0, Int(Date().timeIntervalSince(startedAt) * 1000))
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    private func handleCardTap(_ cardId: Int) {
        let board = kind == .puzzle ? puzzleCards : (dailyDeal?.board ?? [])
        guard isPlaying, completedCards.isEmpty else { return }

        let picked: [Int]
        if selectedCards.contains(cardId) {
            picked = selectedCards.filter { $0 != cardId }
        } else if selectedCards.count < 3 {
            picked = selectedCards + [cardId]
        } else {
            picked = selectedCards
        }

        let pick = SetRules.autoCompletePick(picked: picked, board: board, enabled: appState.twoCardMode)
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
            if kind == .puzzle {
                let sorted = pick.cards.sorted()
                if foundPuzzleSets.contains(where: { $0.cards.sorted() == sorted }) {
                    selectedCards = []
                    FeedbackEngine.shared.playAlreadyFound(hapticsEnabled: appState.hapticsEnabled)
                    appState.showToast("Already found", style: .error)
                    flashRejection(pick.cards)
                    return
                }
            }
            FeedbackEngine.shared.playAutoComplete(hapticsEnabled: appState.hapticsEnabled)
            completedCards = pick.cards
            Task {
                try? await Task.sleep(for: .milliseconds(220))
                completedCards = []
                claim(pick.cards, thirdCardMissing: false)
            }
        } else if pick.cards.count == 3 || pick.missing {
            claim(pick.cards, thirdCardMissing: pick.missing)
        }
    }

    private func claim(_ cards: [Int], thirdCardMissing: Bool) {
        selectedCards = []
        let tMs = max(0, Int(Date().timeIntervalSince(startedAt) * 1000))

        if thirdCardMissing {
            misses += 1
            FeedbackEngine.shared.playInvalidSet(hapticsEnabled: appState.hapticsEnabled)
            appState.showToast(SetRules.thirdCardMissingMessage, style: .error)
            flashRejection(cards)
            return
        }

        if kind == .puzzle {
            let sorted = cards.sorted()
            guard sorted.count == 3, SetRules.isSet(sorted[0], sorted[1], sorted[2]) else {
                misses += 1
                FeedbackEngine.shared.playInvalidSet(hapticsEnabled: appState.hapticsEnabled)
                appState.showToast("Not a set", style: .error)
                flashRejection(cards)
                return
            }
            if foundPuzzleSets.contains(where: { $0.cards.sorted() == sorted }) {
                FeedbackEngine.shared.playAlreadyFound(hapticsEnabled: appState.hapticsEnabled)
                appState.showToast("Already found", style: .error)
                flashRejection(cards)
                return
            }
            foundPuzzleSets.append(PuzzleClaim(cards: sorted, tMs: tMs))
            FeedbackEngine.shared.playSetFound(
                soundEnabled: appState.soundEnabled,
                hapticsEnabled: appState.hapticsEnabled,
                finishesGame: foundPuzzleSets.count == 6
            )
            if foundPuzzleSets.count == 6 {
                timerTask?.cancel()
                practiceFinishedMs = tMs
                isPlaying = false
            }
        } else if var deal = dailyDeal {
            switch deal.applyClaim(cards) {
            case .failure(let err):
                misses += 1
                FeedbackEngine.shared.playInvalidSet(hapticsEnabled: appState.hapticsEnabled)
                appState.showToast(err.message, style: .error)
                flashRejection(cards)
            case .success:
                let dealsExtraCards = deal.dealtExtraCards(since: dailyDeal)
                dailyDeal = deal
                dailySetsFound += 1
                FeedbackEngine.shared.playSetFound(
                    soundEnabled: appState.soundEnabled,
                    hapticsEnabled: appState.hapticsEnabled,
                    finishesGame: deal.isRoundOver,
                    dealsExtraCards: dealsExtraCards
                )
                if deal.isRoundOver {
                    timerTask?.cancel()
                    practiceFinishedMs = tMs
                    isPlaying = false
                }
            }
        }
    }

    private func flashRejection(_ cards: [Int]) {
        rejectedCards = cards
        Task {
            try? await Task.sleep(for: .milliseconds(360))
            rejectedCards = []
        }
    }
}

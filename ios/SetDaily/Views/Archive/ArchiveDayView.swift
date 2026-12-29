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
            if detail == nil {
                await loadDay()
            }
        }
        .onDisappear {
            timerTask?.cancel()
        }
    }

    private var overviewView: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 12) {
                    HStack(spacing: 8) {
                        Text(TimeFormatting.shortDateLabel(detail?.date ?? date).uppercased())
                            .font(.caption.weight(.semibold))
                            .tracking(0.8)
                            .foregroundStyle(SetDailyTheme.secondaryText)
                        if let stats = detail?.stats {
                            DifficultyPillView(stats: stats, kind: kind, title: "\(kind.displayName) #\(number)")
                        }
                    }

                    if let ranked = detail?.result {
                        Text("Your Ranked Result")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(SetDailyTheme.setPurple)
                        Text(TimeFormatting.formatTime(ranked.elapsedMs))
                            .font(.system(size: 44, weight: .bold, design: .rounded).monospacedDigit())
                        if let rank = ranked.rank, let total = ranked.total {
                            Text("#\(rank) of \(total)")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(SetDailyTheme.secondaryText)
                        }
                        if let marks = ranked.marks, !marks.isEmpty {
                            MarkGridView(marks: marks, large: kind == .puzzle)
                        }
                    } else if let practiceMs = practiceFinishedMs {
                        Text("Practice · Not Ranked")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(SetDailyTheme.setGreen)
                        Text(TimeFormatting.formatTime(practiceMs))
                            .font(.system(size: 44, weight: .bold, design: .rounded).monospacedDigit())
                        Text("\(misses) \(misses == 1 ? "miss" : "misses")")
                            .font(.subheadline)
                            .foregroundStyle(SetDailyTheme.secondaryText)
                    } else {
                        Text(kind == .puzzle ? "12 cards. 6 sets. Unranked practice." : "81-card deal. Unranked practice.")
                            .font(.headline)
                            .foregroundStyle(SetDailyTheme.primaryText)
                            .multilineTextAlignment(.center)
                    }

                    if canPlay {
                        Button {
                            startPractice()
                        } label: {
                            Text(practiceFinishedMs != nil ? "Play Again (Unranked)" : "Start Practice")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(SetDailyTheme.setPurple)
                        .clipShape(Capsule())
                    }

                    if let sets = resolvedSets, !sets.isEmpty {
                        Button(showingSolution ? "Hide Solution" : "Show Board & Solution") {
                            withAnimation { showingSolution.toggle() }
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(SetDailyTheme.setPurple)
                    }
                }
                .padding(20)
                .background(SetDailyTheme.surfaceBackground, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(SetDailyTheme.subtleBorder, lineWidth: 1)
                )

                if showingSolution, let sets = resolvedSets {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(kind == .puzzle ? "All 6 Sets" : "Opening Board Sets")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(SetDailyTheme.primaryText)

                        FoundSetsGridView(
                            found: sets.map { PuzzleClaim(cards: $0, tMs: 0) },
                            total: sets.count
                        )
                    }
                    .padding(16)
                    .background(SetDailyTheme.surfaceBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }

                if let lb = detail?.leaderboard, !lb.isEmpty {
                    LeaderboardSectionView(
                        title: "Final Leaderboard",
                        kind: kind,
                        entries: lb.enumerated().map { idx, row in
                            DailyEntry(
                                playerId: "archive-\(idx)",
                                displayName: row.displayName,
                                elapsedMs: row.elapsedMs
                            )
                        },
                        stats: detail?.stats,
                        currentPlayerId: ""
                    )
                }
            }
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
            .padding(16)
        }
    }

    private var practicePlayView: some View {
        GeometryReader { proxy in
            let mode = CardBoardLayout.presentationMode(
                for: proxy.size,
                horizontalSizeClass: horizontalSizeClass
            )
            let isWide = proxy.size.width >= 560
            let isCompactHeight = proxy.size.height < 420

            if kind == .puzzle, case .sideBySide(let railWidth, let foundSetsColumns) = mode {
                let isSpacious = proxy.size.width >= 820
                let isCompactRail = foundSetsColumns > 1

                HStack(alignment: .center, spacing: isSpacious ? 18 : 12) {
                    CardBoardView(
                        cards: puzzleCards,
                        selectedCards: selectedCards,
                        rejectedCards: rejectedCards,
                        completedCards: completedCards,
                        isInteractionLocked: !completedCards.isEmpty,
                        onCardTap: handleCardTap
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    VStack(alignment: .leading, spacing: isCompactRail ? 8 : 12) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(TimeFormatting.formatTime(elapsedMs))
                                .font((isCompactRail ? Font.headline : Font.title2).weight(.semibold).monospacedDigit())
                                .foregroundStyle(SetDailyTheme.primaryText)
                            Spacer(minLength: 4)
                            Text("\(foundPuzzleSets.count)/6 sets")
                                .font(.subheadline.weight(.bold).monospacedDigit())
                        }

                        HStack {
                            Text("Practice")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3)
                                .background(Color.orange.opacity(0.14), in: Capsule())
                            Spacer()
                            Button("Stop") {
                                timerTask?.cancel()
                                isPlaying = false
                            }
                            .font(.caption.weight(.medium))
                            .foregroundStyle(SetDailyTheme.secondaryText)
                        }

                        Divider().opacity(0.6)

                        FoundSetsGridView(
                            found: foundPuzzleSets,
                            total: 6,
                            columns: foundSetsColumns,
                            compact: isCompactRail
                        )
                    }
                    .padding(isCompactRail ? 10 : 14)
                    .frame(width: railWidth)
                    .background(SetDailyTheme.surfaceBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(SetDailyTheme.subtleBorder, lineWidth: 1)
                    )
                }
                .padding(.horizontal, isSpacious ? 20 : 12)
                .padding(.vertical, proxy.size.height >= 440 ? 12 : 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let horizontalInset: CGFloat = isWide ? 20 : 12
                let contentMaxWidth = min(max(0, proxy.size.width - horizontalInset * 2), kind == .puzzle ? 940 : 980)
                let foundSetsColumns: Int = {
                    if case .stacked(let cols) = mode { return cols }
                    return isWide ? 3 : 2
                }()
                let isLandscape = proxy.size.width > proxy.size.height

                VStack(spacing: isCompactHeight ? 6 : 10) {
                    HStack(spacing: 10) {
                        Text(TimeFormatting.formatTime(elapsedMs))
                            .font((isCompactHeight ? Font.headline : Font.title3).weight(.semibold).monospacedDigit())
                            .foregroundStyle(SetDailyTheme.primaryText)

                        Text("Practice")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 9)
                            .padding(.vertical, isCompactHeight ? 3 : 4)
                            .background(Color.orange.opacity(0.14), in: Capsule())

                        Spacer()

                        if isLandscape {
                            Button("Stop") {
                                timerTask?.cancel()
                                isPlaying = false
                            }
                            .font(.caption.weight(.medium))
                            .foregroundStyle(SetDailyTheme.secondaryText)
                        }

                        if kind == .puzzle {
                            Text("\(foundPuzzleSets.count)/6 sets")
                                .font(.subheadline.weight(.bold).monospacedDigit())
                        } else {
                            Text("\(dailyDeal?.deck.count ?? 0) left · \(dailySetsFound) sets")
                                .font(.subheadline.weight(.bold).monospacedDigit())
                        }
                    }
                    .frame(maxWidth: contentMaxWidth)
                    .padding(.top, isCompactHeight ? 4 : 6)

                    CardBoardView(
                        cards: kind == .puzzle ? puzzleCards : (dailyDeal?.board ?? []),
                        selectedCards: selectedCards,
                        rejectedCards: rejectedCards,
                        completedCards: completedCards,
                        isInteractionLocked: !completedCards.isEmpty,
                        onCardTap: handleCardTap
                    )
                    .frame(maxWidth: contentMaxWidth, maxHeight: .infinity)

                    if kind == .puzzle {
                        FoundSetsGridView(found: foundPuzzleSets, total: 6, columns: foundSetsColumns)
                            .frame(maxWidth: contentMaxWidth)
                    }

                    if !isLandscape {
                        Button("Stop Practice") {
                            timerTask?.cancel()
                            isPlaying = false
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(SetDailyTheme.secondaryText)
                        .padding(.bottom, 10)
                    } else {
                        Spacer().frame(height: 6)
                    }
                }
                .padding(.horizontal, horizontalInset)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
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
            FeedbackEngine.shared.playSelection(soundEnabled: appState.soundEnabled, hapticsEnabled: appState.hapticsEnabled)
        }

        selectedCards = pick.cards

        if pick.filled != nil {
            if kind == .puzzle {
                let sorted = pick.cards.sorted()
                if foundPuzzleSets.contains(where: { $0.cards.sorted() == sorted }) {
                    selectedCards = []
                    FeedbackEngine.shared.playInvalidSet(hapticsEnabled: appState.hapticsEnabled)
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
                FeedbackEngine.shared.playInvalidSet(hapticsEnabled: appState.hapticsEnabled)
                appState.showToast("Already found", style: .error)
                flashRejection(cards)
                return
            }
            foundPuzzleSets.append(PuzzleClaim(cards: sorted, tMs: tMs))
            FeedbackEngine.shared.playSetFound(soundEnabled: appState.soundEnabled, hapticsEnabled: appState.hapticsEnabled)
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
                dailyDeal = deal
                dailySetsFound += 1
                FeedbackEngine.shared.playSetFound(soundEnabled: appState.soundEnabled, hapticsEnabled: appState.hapticsEnabled)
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

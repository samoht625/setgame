import SwiftUI

/// Home default screen: Classic Puzzle (12 cards, 6 sets, daily ranked leaderboard).
public struct ClassicPuzzleView: View {
    @Environment(AppState.self) private var appState
    private let viewModel: ClassicPuzzleViewModel
    @State private var showingLeaderboardSheet = false
    @State private var showingNameAlert = false
    @State private var nameDraft = ""

    public init(viewModel: ClassicPuzzleViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                SetDailyTheme.pageBackground.ignoresSafeArea()

                switch viewModel.phase {
                case .loading:
                    CardBoardSkeletonView(showFoundSets: true, badgeLabel: "Puzzle")
                        .transition(.opacity)
                case .ready:
                    startStageView
                        .transition(.opacity)
                case .playing:
                    activePlayView
                        .transition(.opacity)
                case .finished:
                    finishedView
                        .transition(.opacity)
                case .error(let message):
                    errorView(message)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: viewModel.phase)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                HomeToolbar(appState: appState)
            }
            .focusedGameplayChrome(isActive: viewModel.phase == .playing)
            .sheet(isPresented: $showingLeaderboardSheet) {
                NavigationStack {
                    ScrollView {
                        LeaderboardSectionView(
                            title: "Puzzle #\(viewModel.puzzleNumber)",
                            stats: viewModel.status?.stats,
                            kind: .puzzle,
                            entries: viewModel.status?.leaderboard ?? [],
                            currentPlayerId: appState.playerId
                        )
                        .readableColumn()
                        .padding(16)
                    }
                    .background(SetDailyTheme.pageBackground)
                    .navigationTitle("Leaderboard")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Done") { showingLeaderboardSheet = false }.padDismissShortcut()
                        }
                    }
                }
                .scalesTextToCanvas()
                .presentationDetents([.medium, .large])
            }
            .alert("Your Display Name", isPresented: $showingNameAlert) {
                TextField("Name", text: $nameDraft)
                Button("Save") {
                    Task { await viewModel.saveDisplayName(nameDraft, appState: appState) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Shown next to your time on today’s leaderboard.")
            }
            .task {
                let args = ProcessInfo.processInfo.arguments
                if args.contains("-OfflineDemoPuzzle") {
                    if viewModel.phase != .playing {
                        viewModel.startOfflinePractice()
                    }
                    return
                }
                await viewModel.loadStatus(appState: appState)
                if args.contains("-AutoStartPuzzle") && viewModel.phase == .ready {
                    await viewModel.startGame(appState: appState)
                    #if DEBUG
                    viewModel.selectedCards = ScreenshotLaunch.picks(board: viewModel.cards, found: viewModel.found.map(\.cards))
                    #endif
                }
            }
        }
    }

    // MARK: - Subviews

    private func errorView(_ message: String) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.largeTitle)
                    .foregroundStyle(SetDailyTheme.secondaryText)
                Text("Couldn’t load today’s puzzle")
                    .font(.headline)
                    .foregroundStyle(SetDailyTheme.primaryText)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(SetDailyTheme.secondaryText)
                    .multilineTextAlignment(.center)
                HStack(spacing: 12) {
                    Button("Try Again") {
                        Task { await viewModel.loadStatus(appState: appState) }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(SetDailyTheme.setPurple)

                    Button("Practice Offline") {
                        viewModel.startOfflinePractice(hapticsEnabled: appState.hapticsEnabled)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(28)
        }
    }

    private var startStageView: some View {
        let resuming = viewModel.status?.me.attempted == true

        return AdaptiveScreen {
            StartHero(
                title: "Puzzle #\(viewModel.puzzleNumber)",
                stats: viewModel.status?.stats,
                kind: .puzzle,
                sampleCards: [1, 41, 81],
                message: resuming ? "Your clock is still running." : "12 cards. 6 sets. Find them all.",
                actionTitle: resuming ? "Continue Puzzle" : "Start Puzzle",
                isBusy: viewModel.isStarting,
                streak: viewModel.status?.me.streak ?? 0,
                detail: yesterdayText
            ) {
                Task { await viewModel.startGame(appState: appState) }
            }
        } secondary: {
            if let status = viewModel.status {
                LeaderboardSectionView(
                    entries: Array(status.leaderboard.prefix(10)),
                    currentPlayerId: appState.playerId
                )
            }
        }
        .refreshable {
            await viewModel.loadStatus(appState: appState)
        }
    }

    private var activePlayView: some View {
        let found = viewModel.found.count
        let total = ClassicPuzzleViewModel.totalSets

        return FocusedGameplayView(
            title: viewModel.isOfflinePractice ? "Offline Practice" : "Puzzle #\(viewModel.puzzleNumber)",
            elapsedMs: viewModel.elapsedMs,
            progress: FocusedGameplayLayout.setsProgress(found: found, total: total),
            progressLabel: "\(found) of \(total) sets found",
            board: CardBoardView(
                cards: viewModel.cards,
                selectedCards: viewModel.selectedCards,
                rejectedCards: viewModel.rejectedCards,
                completedCards: viewModel.completedCards,
                isInteractionLocked: !viewModel.completedCards.isEmpty,
                onCardTap: { cardId in
                    viewModel.handleCardTap(cardId, appState: appState)
                }
            ),
            tray: GameplayTray(found: viewModel.found, total: total),
            actions: viewModel.isOfflinePractice ? [] : [
                GameplayMenuAction(title: "Leaderboard", systemImage: "list.number") {
                    showingLeaderboardSheet = true
                }
            ]
        )
    }

    private var finishedView: some View {
        let result = viewModel.finishedResult ?? viewModel.status?.me.result
        let streak = max(viewModel.finishedStreak, viewModel.status?.me.streak ?? 0)

        return AdaptiveScreen {
            VStack(spacing: 24) {
                if let result {
                    ResultHeader(
                        title: viewModel.isOfflinePractice ? "Offline Practice" : "Puzzle #\(viewModel.puzzleNumber)",
                        stats: viewModel.isOfflinePractice ? nil : viewModel.status?.stats,
                        kind: .puzzle,
                        elapsedMs: result.elapsedMs,
                        marks: result.marks,
                        largeMarks: true
                    )

                    if let rank = result.rank, let total = result.total {
                        Text("#\(rank) of \(total)")
                            .font(.title3.weight(.semibold).monospacedDigit())
                            .foregroundStyle(SetDailyTheme.primaryText)
                            .transition(.opacity)
                    } else if viewModel.isSubmitting {
                        InlineRankPlaceholder(label: "Syncing rank")
                            .transition(.opacity)
                    }

                    if let submitError = viewModel.submitError {
                        VStack(spacing: 6) {
                            Text(submitError)
                                .font(.footnote)
                                .foregroundStyle(SetDailyTheme.setRed)
                                .multilineTextAlignment(.center)
                            Button("Retry Submit") {
                                Task { await viewModel.submitFinish(appState: appState) }
                            }
                            .secondaryActionStyle()
                        }
                    }

                    VStack(spacing: 14) {
                        ShareLink(
                            item: TimeFormatting.shareText(
                                kind: .puzzle,
                                number: viewModel.puzzleNumber,
                                elapsedMs: result.elapsedMs,
                                marks: result.marks,
                                rank: result.rank,
                                total: result.total,
                                streak: streak,
                                shareToken: result.shareToken
                            )
                        ) {
                            PrimaryActionLabel(title: "Share", systemImage: "square.and.arrow.up")
                        }
                        .primaryActionStyle()

                        if viewModel.isOfflinePractice {
                            Button("Play Another Board") {
                                viewModel.startOfflinePractice(hapticsEnabled: appState.hapticsEnabled)
                            }
                            .secondaryActionStyle()
                        } else {
                            Button("Play Daily Deal") {
                                appState.selectedTab = .daily
                            }
                            .secondaryActionStyle()
                        }

                        StreakFootnote(streak: streak, detail: yesterdayText)
                    }
                }
            }
            .padding(.vertical, 12)
        } secondary: {
            if let status = viewModel.status {
                LeaderboardSectionView(
                    entries: Array(status.leaderboard.prefix(10)),
                    currentPlayerId: appState.playerId,
                    onEditName: {
                        nameDraft = appState.displayName
                        showingNameAlert = true
                    }
                )
            }
        }
        .refreshable {
            await viewModel.loadStatus(appState: appState)
        }
    }

    private var yesterdayText: String? {
        guard let yesterday = viewModel.status?.me.yesterday else { return nil }
        return "Yesterday \(TimeFormatting.formatTime(yesterday.elapsedMs)) · #\(yesterday.rank) of \(yesterday.total)"
    }
}

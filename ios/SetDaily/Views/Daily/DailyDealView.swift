import SwiftUI

/// Daily Deal screen: full 81-card seeded Mulberry32 deck, verified leaderboard, and Replay Compare.
public struct DailyDealView: View {
    @Environment(AppState.self) private var appState
    private let viewModel: DailyDealViewModel
    @State private var comparingOpponent: DailyEntry?
    @State private var showingLeaderboardSheet = false
    @State private var showingNameAlert = false
    @State private var nameDraft = ""

    @Environment(\.canvasClass) private var canvas

    public init(viewModel: DailyDealViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                SetDailyTheme.pageBackground.ignoresSafeArea()

                switch viewModel.phase {
                case .loading:
                    CardBoardSkeletonView(showFoundSets: false, badgeLabel: "Daily Deal")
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
            .sheet(item: $comparingOpponent) { opponent in
                DailyCompareSheet(
                    date: viewModel.status?.date ?? viewModel.dealDate,
                    number: viewModel.status?.number ?? viewModel.dealNumber,
                    opponent: opponent
                )
                .boardSheet()
            }
            .sheet(isPresented: $showingLeaderboardSheet) {
                NavigationStack {
                    ScrollView {
                        LeaderboardSectionView(
                            title: "Daily Deal #\(viewModel.dealNumber)",
                            stats: viewModel.status?.stats,
                            kind: .daily,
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
                await viewModel.loadStatus(appState: appState)
                #if DEBUG
                if ScreenshotLaunch.has("-AutoStartDaily") && viewModel.phase == .ready {
                    await viewModel.startGame(appState: appState)
                    viewModel.selectedCards = ScreenshotLaunch.picks(board: viewModel.deal?.board ?? [])
                }
                if ScreenshotLaunch.has("-ScreenshotCompare") {
                    comparingOpponent = viewModel.status?.leaderboard.first
                }
                #endif
            }
        }
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi.exclamationmark")
                .font(.largeTitle)
                .foregroundStyle(SetDailyTheme.secondaryText)
            Text("Couldn’t load today’s Daily Deal")
                .font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(SetDailyTheme.secondaryText)
                .multilineTextAlignment(.center)
            Button("Try Again") {
                Task { await viewModel.loadStatus(appState: appState) }
            }
            .buttonStyle(.borderedProminent)
            .tint(SetDailyTheme.setPurple)
        }
        .padding(28)
    }

    private var startStageView: some View {
        let resuming = viewModel.status?.me.resumable == true

        return AdaptiveScreen {
            StartHero(
                title: "Daily Deal #\(viewModel.dealNumber)",
                stats: viewModel.status?.stats,
                kind: .daily,
                sampleCards: [64, 23, 36],
                message: resuming ? "Your clock is still running." : "The full 81-card deck. Same deal for everyone.",
                actionTitle: resuming ? "Continue Daily Deal" : "Start Daily Deal",
                isBusy: viewModel.isStarting,
                streak: viewModel.status?.me.streak ?? 0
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
        FocusedGameplayView(
            title: "Daily Deal #\(viewModel.dealNumber)",
            elapsedMs: viewModel.elapsedMs,
            progress: FocusedGameplayLayout.dealProgress(
                remaining: viewModel.deal?.deck.count ?? 0,
                sets: viewModel.events.count
            ),
            board: CardBoardView(
                cards: viewModel.deal?.board ?? [],
                selectedCards: viewModel.selectedCards,
                rejectedCards: viewModel.rejectedCards,
                completedCards: viewModel.completedCards,
                isInteractionLocked: !viewModel.completedCards.isEmpty,
                onCardTap: { cardId in
                    viewModel.handleCardTap(cardId, appState: appState)
                }
            ),
            actions: [
                GameplayMenuAction(title: "Leaderboard", systemImage: "list.number") {
                    showingLeaderboardSheet = true
                }
            ]
        )
    }

    private var finishedView: some View {
        let result = viewModel.finishedResult ?? viewModel.status?.me.result
        let streak = max(viewModel.finishedStreak, viewModel.status?.me.streak ?? 0)
        let canCompare = viewModel.status?.me.result?.replay == true
        let onCompare: ((DailyEntry) -> Void)? = canCompare ? { opponent in comparingOpponent = opponent } : nil

        return AdaptiveScreen {
            VStack(spacing: 24) {
                if let result {
                    ResultHeader(
                        title: "Daily Deal #\(viewModel.dealNumber)",
                        stats: viewModel.status?.stats,
                        kind: .daily,
                        elapsedMs: result.elapsedMs,
                        marks: result.marks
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
                                kind: .daily,
                                number: viewModel.dealNumber,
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

                        Button("Play Practice") {
                            appState.selectedTab = .practice
                        }
                        .secondaryActionStyle()

                        StreakFootnote(streak: streak)
                    }
                } else {
                    HStack(spacing: 10) {
                        Text("Daily Deal #\(viewModel.dealNumber)")
                            .font(TypeScale.screenTitle(on: canvas))
                            .foregroundStyle(SetDailyTheme.primaryText)
                        if let stats = viewModel.status?.stats {
                            DifficultyPillView(stats: stats, kind: .daily, title: "Daily Deal #\(viewModel.dealNumber)")
                        }
                    }
                    Text("You’ve used today’s try. It wasn’t finished, so it isn’t on the leaderboard.")
                        .font(.body)
                        .foregroundStyle(SetDailyTheme.secondaryText)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.vertical, 12)
        } secondary: {
            if let status = viewModel.status {
                LeaderboardSectionView(
                    entries: Array(status.leaderboard.prefix(10)),
                    currentPlayerId: appState.playerId,
                    onCompare: onCompare,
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
}

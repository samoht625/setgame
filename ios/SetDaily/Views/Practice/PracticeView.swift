import SwiftUI

/// Practice (Timed Solo) mode with personal bests and period leaderboards.
public struct PracticeView: View {
    @Environment(AppState.self) private var appState
    private let viewModel: PracticeViewModel
    @State private var showingLeaderboard = false

    @Environment(\.canvasClass) private var canvas

    public init(viewModel: PracticeViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                SetDailyTheme.pageBackground.ignoresSafeArea()

                switch viewModel.phase {
                case .idle:
                    idleView
                case .playing:
                    activePlayView
                case .paused:
                    pausedOverlayView
                case .finished:
                    finishedView
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                HomeToolbar(appState: appState)
            }
            .focusedGameplayChrome(isActive: viewModel.phase == .playing)
            .sheet(isPresented: $showingLeaderboard) {
                leaderboardSheet
            }
            .task {
                await viewModel.loadStats(appState: appState)
            }
        }
    }

    private var idleView: some View {
        AdaptiveScreen {
            StartHero(
                title: "Practice",
                sampleCards: [52, 56, 15],
                message: "Clear the full 81-card deck against the clock.",
                actionTitle: "Start Practice"
            ) {
                viewModel.startNewGame(appState: appState)
            }
        } secondary: {
            VStack(spacing: 16) {
                personalBestsCard
                leaderboardPreviewCard
            }
        }
        .refreshable {
            await viewModel.loadStats(appState: appState)
        }
    }

    private var activePlayView: some View {
        FocusedGameplayView(
            title: "Practice",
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
                GameplayMenuAction(title: "Pause", systemImage: "pause.circle") {
                    viewModel.pause()
                },
                GameplayMenuAction(title: "New Deal", systemImage: "arrow.clockwise") {
                    viewModel.startNewGame(appState: appState)
                },
                GameplayMenuAction(title: "Practice Leaderboard", systemImage: "trophy") {
                    showingLeaderboard = true
                }
            ]
        )
    }

    private var pausedOverlayView: some View {
        VStack(spacing: 20) {
            Text("Paused")
                .font(TypeScale.screenTitle(on: canvas))
                .foregroundStyle(SetDailyTheme.primaryText)
            Text("Paused runs don’t count for the leaderboard.")
                .font(.body)
                .foregroundStyle(SetDailyTheme.secondaryText)
                .multilineTextAlignment(.center)

            VStack(spacing: 14) {
                Button {
                    viewModel.resume()
                } label: {
                    PrimaryActionLabel(title: "Resume")
                }
                .primaryActionStyle()
                .padShortcut(.return)

                Button("New Deal") {
                    viewModel.startNewGame(appState: appState)
                }
                .secondaryActionStyle()
            }
        }
        .padding(28)
        .readableColumn()
    }

    private var finishedView: some View {
        AdaptiveScreen {
            VStack(spacing: 24) {
                ResultHeader(title: "Practice", elapsedMs: viewModel.elapsedMs)

                VStack(spacing: 6) {
                    if let previous = viewModel.previousBestMs, viewModel.elapsedMs < previous {
                        Text("New personal best")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.orange)
                    }
                    Text("\(viewModel.events.count) sets · \(viewModel.misses) \(viewModel.misses == 1 ? "miss" : "misses")")
                        .font(.footnote)
                        .foregroundStyle(SetDailyTheme.secondaryText)
                }

                Button {
                    viewModel.startNewGame(appState: appState)
                } label: {
                    PrimaryActionLabel(title: "Play Again")
                }
                .primaryActionStyle()
                .padShortcut(.return)
            }
            .padding(.vertical, 12)
        } secondary: {
            personalBestsCard
        }
    }

    private var personalBestsCard: some View {
        let bests = viewModel.personalBests

        return VStack(alignment: .leading, spacing: 14) {
            Text("Your Bests")
                .font(.headline)
                .foregroundStyle(SetDailyTheme.primaryText)

            HStack(alignment: .top, spacing: 8) {
                bestColumn("Today", entry: bests?.daily)
                bestColumn("Week", entry: bests?.weekly)
                bestColumn("Month", entry: bests?.monthly)
                bestColumn("All time", entry: bests?.allTime)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(padding: 20)
    }

    private func bestColumn(_ label: String, entry: DailyEntry?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(entry.map { TimeFormatting.formatTime($0.elapsedMs) } ?? "–")
                .font(.title3.weight(.semibold).monospacedDigit())
                .foregroundStyle(SetDailyTheme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.footnote)
                .foregroundStyle(SetDailyTheme.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var periodPicker: some View {
        @Bindable var vm = viewModel

        return Picker("Period", selection: $vm.selectedPeriod) {
            ForEach(SoloLeaderboardPeriod.allCases, id: \.self) { period in
                Text(period.label).tag(period)
            }
        }
        .segmentedForCanvas()
        .onChange(of: viewModel.selectedPeriod) { _, next in
            Task { await viewModel.loadLeaderboard(period: next, appState: appState) }
        }
    }

    private var leaderboardPreviewCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Leaderboard")
                    .font(.headline)
                    .foregroundStyle(SetDailyTheme.primaryText)
                Spacer()
                Button("See all") {
                    showingLeaderboard = true
                }
                .secondaryActionStyle()
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)

            periodPicker
                .padding(.horizontal, 10)

            LeaderboardRows(
                entries: Array(viewModel.leaderboardEntries.prefix(5)),
                currentPlayerId: appState.playerId
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(padding: 10)
    }

    private var leaderboardSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    periodPicker

                    LeaderboardSectionView(
                        title: "Top 20",
                        entries: viewModel.leaderboardEntries,
                        currentPlayerId: appState.playerId
                    )
                }
                .readableColumn()
                .padding(16)
            }
            .background(SetDailyTheme.pageBackground)
            .navigationTitle("Practice Leaderboard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { showingLeaderboard = false }.padDismissShortcut()
                }
            }
        }
        .scalesTextToCanvas()
    }
}

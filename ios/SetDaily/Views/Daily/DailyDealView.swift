import SwiftUI

/// Daily Deal screen: full 81-card seeded Mulberry32 deck, verified leaderboard, and Replay Compare.
public struct DailyDealView: View {
    @Environment(AppState.self) private var appState
    private let viewModel: DailyDealViewModel
    @State private var comparingOpponent: DailyEntry?
    @State private var showingLeaderboardSheet = false
    @State private var showingNameAlert = false
    @State private var nameDraft = ""

    public init(viewModel: DailyDealViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                SetDailyTheme.pageBackground.ignoresSafeArea()

                switch viewModel.phase {
                case .loading:
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Loading today’s Daily Deal…")
                            .font(.subheadline)
                            .foregroundStyle(SetDailyTheme.secondaryText)
                    }
                case .ready:
                    startStageView
                case .playing:
                    activePlayView
                case .finished:
                    finishedView
                case .error(let message):
                    errorView(message)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                WordmarkToolbarItem()
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if viewModel.phase == .playing {
                        Button {
                            showingLeaderboardSheet = true
                        } label: {
                            Image(systemName: "list.number")
                        }
                        .accessibilityLabel("Leaderboard")
                    }
                    Button {
                        appState.showingArchiveSheet = true
                    } label: {
                        Image(systemName: AppTab.archiveSystemImage)
                            .environment(\.symbolVariants, .none)
                    }
                    .accessibilityLabel("Archive")
                    Button {
                        appState.showingHowToPlay = true
                    } label: {
                        Image(systemName: "questionmark.circle")
                    }
                    .accessibilityLabel("How to play")
                    Button {
                        appState.showingSettingsSheet = true
                    } label: {
                        Image(systemName: AppTab.settingsSystemImage)
                            .environment(\.symbolVariants, .none)
                    }
                    .accessibilityLabel("Settings")
                }
            }
            .sheet(item: $comparingOpponent) { opponent in
                DailyCompareSheet(
                    date: viewModel.status?.date ?? viewModel.dealDate,
                    number: viewModel.status?.number ?? viewModel.dealNumber,
                    opponent: opponent
                )
            }
            .sheet(isPresented: $showingLeaderboardSheet) {
                NavigationStack {
                    ScrollView {
                        LeaderboardSectionView(
                            title: "Daily Deal #\(viewModel.dealNumber)",
                            kind: .daily,
                            entries: viewModel.status?.leaderboard ?? [],
                            stats: viewModel.status?.stats,
                            currentPlayerId: appState.playerId
                        )
                        .padding(16)
                    }
                    .background(SetDailyTheme.pageBackground)
                    .navigationTitle("Leaderboard")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Done") { showingLeaderboardSheet = false }
                        }
                    }
                }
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
                guard viewModel.phase == .loading else { return }
                await viewModel.loadStatus(appState: appState)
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
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 12) {
                    HStack(spacing: 8) {
                        Text("DAILY DEAL #\(viewModel.dealNumber)")
                            .font(.caption.weight(.semibold))
                            .tracking(0.8)
                            .foregroundStyle(SetDailyTheme.secondaryText)
                        if let stats = viewModel.status?.stats {
                            DifficultyPillView(stats: stats, kind: .daily, title: "Daily Deal #\(viewModel.dealNumber)")
                        }
                    }

                    let resuming = viewModel.status?.me.resumable == true
                    Text(resuming ? "Resume today’s 81-card deal." : "Full 81-card deck. Same deal for everyone.")
                        .font(.headline)
                        .foregroundStyle(SetDailyTheme.primaryText)
                        .multilineTextAlignment(.center)
                    Text(resuming ? "Your clock kept running." : "Clear the deck to compare your replay claim-by-claim.")
                        .font(.subheadline)
                        .foregroundStyle(SetDailyTheme.secondaryText)
                        .multilineTextAlignment(.center)

                    if let streak = viewModel.status?.me.streak, streak > 0 {
                        Label("\(streak) day streak", systemImage: "flame.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.orange.opacity(0.12), in: Capsule())
                    }

                    Button {
                        Task { await viewModel.startGame(appState: appState) }
                    } label: {
                        HStack {
                            if viewModel.isStarting {
                                ProgressView().tint(.white)
                            }
                            Text(resuming ? "Continue Daily Deal" : "Start Daily Deal")
                                .font(.headline)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(SetDailyTheme.setPurple)
                    .clipShape(Capsule())
                    .frame(maxWidth: 360)
                    .disabled(viewModel.isStarting)
                    .padding(.top, 4)
                }
                .padding(20)
                .background(SetDailyTheme.surfaceBackground, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(SetDailyTheme.subtleBorder, lineWidth: 1)
                )

                if let status = viewModel.status {
                    LeaderboardSectionView(
                        title: "Today’s Leaderboard",
                        kind: .daily,
                        entries: Array(status.leaderboard.prefix(10)),
                        stats: status.stats,
                        currentPlayerId: appState.playerId,
                        emptyText: "No times yet — clear the deck to set the pace."
                    )
                }
            }
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
            .padding(16)
        }
        .refreshable {
            await viewModel.loadStatus(appState: appState)
        }
    }

    private var activePlayView: some View {
        GeometryReader { proxy in
            let isWide = proxy.size.width >= 560
            let isCompactHeight = proxy.size.height < 420
            let horizontalInset: CGFloat = isWide ? 20 : 12
            let contentMaxWidth = min(max(0, proxy.size.width - horizontalInset * 2), 980)

            VStack(spacing: isCompactHeight ? 6 : (isWide ? 12 : 10)) {
                HStack(spacing: 12) {
                    Text(TimeFormatting.formatTime(viewModel.elapsedMs))
                        .font((isCompactHeight ? Font.headline : Font.title3).weight(.semibold).monospacedDigit())
                        .foregroundStyle(SetDailyTheme.primaryText)

                    Text("Deal #\(viewModel.dealNumber)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SetDailyTheme.setPurple)
                        .padding(.horizontal, 9)
                        .padding(.vertical, isCompactHeight ? 3 : 4)
                        .background(SetDailyTheme.setPurple.opacity(0.12), in: Capsule())

                    Spacer()

                    if isCompactHeight {
                        HStack(spacing: 8) {
                            Text("\(viewModel.deal?.deck.count ?? 0) left")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(SetDailyTheme.primaryText)
                            Text("·")
                                .font(.caption)
                                .foregroundStyle(SetDailyTheme.secondaryText)
                            Text("\(viewModel.events.count) \(viewModel.events.count == 1 ? "set" : "sets")")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(SetDailyTheme.primaryText)
                        }
                    } else {
                        HStack(spacing: 12) {
                            VStack(alignment: .trailing, spacing: 0) {
                                Text("\(viewModel.deal?.deck.count ?? 0)")
                                    .font(.subheadline.weight(.bold).monospacedDigit())
                                    .foregroundStyle(SetDailyTheme.primaryText)
                                Text("left")
                                    .font(.caption2)
                                    .foregroundStyle(SetDailyTheme.secondaryText)
                            }
                            VStack(alignment: .trailing, spacing: 0) {
                                Text("\(viewModel.events.count)")
                                    .font(.subheadline.weight(.bold).monospacedDigit())
                                    .foregroundStyle(SetDailyTheme.primaryText)
                                Text(viewModel.events.count == 1 ? "set" : "sets")
                                    .font(.caption2)
                                    .foregroundStyle(SetDailyTheme.secondaryText)
                            }
                        }
                    }
                }
                .frame(maxWidth: contentMaxWidth)
                .padding(.top, isCompactHeight ? 4 : 6)

                CardBoardView(
                    cards: viewModel.deal?.board ?? [],
                    selectedCards: viewModel.selectedCards,
                    rejectedCards: viewModel.rejectedCards,
                    completedCards: viewModel.completedCards,
                    isInteractionLocked: !viewModel.completedCards.isEmpty,
                    onCardTap: { cardId in
                        viewModel.handleCardTap(cardId, appState: appState)
                    }
                )
                .frame(maxWidth: contentMaxWidth, maxHeight: .infinity)
                .padding(.bottom, isCompactHeight ? 6 : 10)
            }
            .padding(.horizontal, horizontalInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var finishedView: some View {
        let result = viewModel.finishedResult ?? viewModel.status?.me.result
        let streak = max(viewModel.finishedStreak, viewModel.status?.me.streak ?? 0)
        let canCompare = viewModel.status?.me.result?.replay == true

        return ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 12) {
                    Text("DAILY DEAL #\(viewModel.dealNumber)")
                        .font(.caption.weight(.semibold))
                        .tracking(0.8)
                        .foregroundStyle(SetDailyTheme.secondaryText)

                    if let result {
                        Text(TimeFormatting.formatTime(result.elapsedMs))
                            .font(.system(size: 52, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(SetDailyTheme.primaryText)

                        if let marks = result.marks, !marks.isEmpty {
                            MarkGridView(marks: marks, large: false)
                                .padding(.vertical, 4)
                        }

                        HStack(spacing: 32) {
                            if viewModel.isSubmitting {
                                VStack(spacing: 2) {
                                    ProgressView()
                                    Text("Verifying…")
                                        .font(.caption)
                                        .foregroundStyle(SetDailyTheme.secondaryText)
                                }
                            } else if let rank = result.rank, let total = result.total {
                                VStack(spacing: 2) {
                                    Text("#\(rank)")
                                        .font(.title3.weight(.bold).monospacedDigit())
                                        .foregroundStyle(SetDailyTheme.primaryText)
                                    Text("of \(total) today")
                                        .font(.caption)
                                        .foregroundStyle(SetDailyTheme.secondaryText)
                                }
                            }

                            if streak > 0 {
                                VStack(spacing: 2) {
                                    HStack(spacing: 4) {
                                        Image(systemName: "flame.fill").foregroundStyle(.orange)
                                        Text("\(streak)")
                                            .font(.title3.weight(.bold).monospacedDigit())
                                            .foregroundStyle(SetDailyTheme.primaryText)
                                    }
                                    Text("day streak")
                                        .font(.caption)
                                        .foregroundStyle(SetDailyTheme.secondaryText)
                                }
                            }
                        }

                        if let submitError = viewModel.submitError {
                            VStack(spacing: 6) {
                                Text(submitError)
                                    .font(.caption)
                                    .foregroundStyle(SetDailyTheme.setRed)
                                Button("Retry Submit") {
                                    Task { await viewModel.submitFinish(appState: appState) }
                                }
                                .font(.caption.weight(.semibold))
                            }
                        }

                        HStack(spacing: 10) {
                            let shareBody = TimeFormatting.shareText(
                                kind: .daily,
                                number: viewModel.dealNumber,
                                elapsedMs: result.elapsedMs,
                                marks: result.marks,
                                rank: result.rank,
                                total: result.total,
                                streak: streak,
                                shareToken: result.shareToken
                            )
                            ShareLink(item: shareBody) {
                                Label("Share", systemImage: "square.and.arrow.up")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(SetDailyTheme.setPurple)
                            .clipShape(Capsule())

                            Button {
                                appState.selectedTab = .practice
                            } label: {
                                Text("Practice")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                            }
                            .buttonStyle(.bordered)
                            .clipShape(Capsule())
                        }
                        .padding(.top, 4)
                    } else {
                        Text("You’ve used today’s try.")
                            .font(.headline)
                            .foregroundStyle(SetDailyTheme.primaryText)
                        Text("It wasn’t finished, so it isn’t on the leaderboard.")
                            .font(.subheadline)
                            .foregroundStyle(SetDailyTheme.secondaryText)
                    }
                }
                .padding(20)
                .background(SetDailyTheme.surfaceBackground, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(SetDailyTheme.subtleBorder, lineWidth: 1)
                )

                if let status = viewModel.status {
                    LeaderboardSectionView(
                        title: "Daily Deal #\(status.number) Leaderboard",
                        kind: .daily,
                        entries: Array(status.leaderboard.prefix(10)),
                        stats: status.stats,
                        currentPlayerId: appState.playerId,
                        emptyText: "No times yet.",
                        canCompare: canCompare,
                        onCompare: { opponent in
                            comparingOpponent = opponent
                        },
                        onEditName: {
                            nameDraft = appState.displayName
                            showingNameAlert = true
                        }
                    )
                }
            }
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
            .padding(16)
        }
        .refreshable {
            await viewModel.loadStatus(appState: appState)
        }
    }
}

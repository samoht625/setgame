import SwiftUI

/// Home default screen: Classic Puzzle (12 cards, 6 sets, daily ranked leaderboard).
public struct ClassicPuzzleView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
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
                    loadingView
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
                    if viewModel.phase == .playing && !viewModel.isOfflinePractice {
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
            .sheet(isPresented: $showingLeaderboardSheet) {
                NavigationStack {
                    ScrollView {
                        LeaderboardSectionView(
                            title: "Puzzle #\(viewModel.puzzleNumber)",
                            kind: .puzzle,
                            entries: viewModel.status?.leaderboard ?? [],
                            stats: viewModel.status?.stats,
                            currentPlayerId: appState.playerId,
                            emptyText: "No times yet — find all 6 sets to take the top spot."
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
                let args = ProcessInfo.processInfo.arguments
                if args.contains("-OfflineDemoPuzzle") {
                    viewModel.startOfflinePractice()
                    return
                }
                await viewModel.loadStatus(appState: appState)
                if args.contains("-AutoStartPuzzle") && viewModel.phase == .ready {
                    await viewModel.startGame(appState: appState)
                }
            }
        }
    }

    // MARK: - Subviews

    private var loadingView: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text("Loading today’s puzzle…")
                .font(.subheadline)
                .foregroundStyle(SetDailyTheme.secondaryText)
        }
    }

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
                        viewModel.startOfflinePractice()
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(28)
        }
    }

    private var startStageView: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 12) {
                    HStack(spacing: 8) {
                        Text("PUZZLE #\(viewModel.puzzleNumber)")
                            .font(.caption.weight(.semibold))
                            .tracking(0.8)
                            .foregroundStyle(SetDailyTheme.secondaryText)
                        if let stats = viewModel.status?.stats {
                            DifficultyPillView(stats: stats, kind: .puzzle, title: "Puzzle #\(viewModel.puzzleNumber)")
                        }
                    }

                    // Preview trio of vector Set cards
                    HStack(spacing: 10) {
                        ForEach([1, 41, 81], id: \.self) { cardId in
                            CardFaceView(cardId: cardId, decorative: true)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(SetDailyTheme.cardBorder, lineWidth: 1)
                                )
                        }
                    }
                    .frame(maxWidth: 320)
                    .padding(.vertical, 4)

                    let resuming = viewModel.status?.me.attempted == true
                    Text(resuming ? "Pick up where you left off." : "12 cards. 6 sets. Find them all.")
                        .font(.headline)
                        .foregroundStyle(SetDailyTheme.primaryText)
                    Text(resuming ? "Your clock kept running." : "One try a day, against the clock.")
                        .font(.subheadline)
                        .foregroundStyle(SetDailyTheme.secondaryText)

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
                            Text(resuming ? "Continue Puzzle" : "Start Puzzle")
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

                if let yesterday = viewModel.status?.me.yesterday {
                    yesterdayBanner(yesterday)
                }

                if let status = viewModel.status {
                    LeaderboardSectionView(
                        title: "Today’s Leaderboard",
                        kind: .puzzle,
                        entries: Array(status.leaderboard.prefix(10)),
                        stats: status.stats,
                        currentPlayerId: appState.playerId,
                        emptyText: "No times yet — find all 6 sets to take the top spot."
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
            let mode = CardBoardLayout.presentationMode(
                for: proxy.size,
                horizontalSizeClass: horizontalSizeClass
            )
            let isWide = proxy.size.width >= 560

            switch mode {
            case .stacked(let foundSetsColumns):
                let horizontalInset: CGFloat = isWide ? 20 : 12
                let contentMaxWidth = min(max(0, proxy.size.width - horizontalInset * 2), 940)

                VStack(spacing: isWide ? 14 : 10) {
                    // Compact HUD bar
                    HStack(spacing: 12) {
                        Text(TimeFormatting.formatTime(viewModel.elapsedMs))
                            .font(.title3.weight(.semibold).monospacedDigit())
                            .foregroundStyle(SetDailyTheme.primaryText)

                        Text(viewModel.isOfflinePractice ? "Offline Practice" : "Puzzle #\(viewModel.puzzleNumber)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(SetDailyTheme.setPurple)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(SetDailyTheme.setPurple.opacity(0.12), in: Capsule())

                        Spacer()

                        HStack(spacing: 4) {
                            Text("\(viewModel.found.count)/\(ClassicPuzzleViewModel.totalSets)")
                                .font(.subheadline.weight(.bold).monospacedDigit())
                                .foregroundStyle(SetDailyTheme.primaryText)
                            Text("sets")
                                .font(.caption)
                                .foregroundStyle(SetDailyTheme.secondaryText)
                        }
                    }
                    .frame(maxWidth: contentMaxWidth)
                    .padding(.top, 6)

                    // Adaptive Card Board
                    CardBoardView(
                        cards: viewModel.cards,
                        selectedCards: viewModel.selectedCards,
                        rejectedCards: viewModel.rejectedCards,
                        completedCards: viewModel.completedCards,
                        isInteractionLocked: !viewModel.completedCards.isEmpty,
                        onCardTap: { cardId in
                            viewModel.handleCardTap(cardId, appState: appState)
                        }
                    )
                    .frame(maxWidth: contentMaxWidth, maxHeight: .infinity)

                    // 6 Canonical Found Set Slots
                    FoundSetsGridView(
                        found: viewModel.found,
                        total: ClassicPuzzleViewModel.totalSets,
                        columns: foundSetsColumns
                    )
                    .frame(maxWidth: contentMaxWidth)
                    .padding(.bottom, 10)
                }
                .padding(.horizontal, horizontalInset)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            case .sideBySide(let railWidth, let foundSetsColumns):
                let isSpacious = proxy.size.width >= 820
                let outerHPad: CGFloat = isSpacious ? 20 : 12
                let outerVPad: CGFloat = proxy.size.height >= 440 ? 12 : 6
                let isCompactRail = foundSetsColumns > 1

                HStack(alignment: .center, spacing: isSpacious ? 18 : 12) {
                    CardBoardView(
                        cards: viewModel.cards,
                        selectedCards: viewModel.selectedCards,
                        rejectedCards: viewModel.rejectedCards,
                        completedCards: viewModel.completedCards,
                        isInteractionLocked: !viewModel.completedCards.isEmpty,
                        onCardTap: { cardId in
                            viewModel.handleCardTap(cardId, appState: appState)
                        }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    // Side HUD + Found Sets rail
                    VStack(alignment: .leading, spacing: isCompactRail ? 8 : 12) {
                        VStack(alignment: .leading, spacing: isCompactRail ? 4 : 6) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(TimeFormatting.formatTime(viewModel.elapsedMs))
                                    .font((isCompactRail ? Font.headline : Font.title2).weight(.semibold).monospacedDigit())
                                    .foregroundStyle(SetDailyTheme.primaryText)

                                Spacer(minLength: 4)

                                HStack(spacing: 3) {
                                    Text("\(viewModel.found.count)/\(ClassicPuzzleViewModel.totalSets)")
                                        .font(.subheadline.weight(.bold).monospacedDigit())
                                        .foregroundStyle(SetDailyTheme.primaryText)
                                    Text("sets")
                                        .font(.caption)
                                        .foregroundStyle(SetDailyTheme.secondaryText)
                                }
                            }

                            Text(viewModel.isOfflinePractice ? "Offline Practice" : "Puzzle #\(viewModel.puzzleNumber)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(SetDailyTheme.setPurple)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3)
                                .background(SetDailyTheme.setPurple.opacity(0.12), in: Capsule())
                        }

                        Divider().opacity(0.6)

                        FoundSetsGridView(
                            found: viewModel.found,
                            total: ClassicPuzzleViewModel.totalSets,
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
                .padding(.horizontal, outerHPad)
                .padding(.vertical, outerVPad)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var finishedView: some View {
        let result = viewModel.finishedResult ?? viewModel.status?.me.result
        let streak = max(viewModel.finishedStreak, viewModel.status?.me.streak ?? 0)

        return ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 12) {
                    Text(viewModel.isOfflinePractice ? "OFFLINE PRACTICE" : "PUZZLE #\(viewModel.puzzleNumber)")
                        .font(.caption.weight(.semibold))
                        .tracking(0.8)
                        .foregroundStyle(SetDailyTheme.secondaryText)

                    if let result {
                        Text(TimeFormatting.formatTime(result.elapsedMs))
                            .font(.system(size: 52, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(SetDailyTheme.primaryText)

                        if let marks = result.marks, !marks.isEmpty {
                            MarkGridView(marks: marks, large: true)
                                .padding(.vertical, 4)
                        }

                        HStack(spacing: 32) {
                            if viewModel.isSubmitting {
                                VStack(spacing: 2) {
                                    ProgressView()
                                    Text("Submitting…")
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
                                        Image(systemName: "flame.fill")
                                            .foregroundStyle(.orange)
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
                                kind: .puzzle,
                                number: viewModel.puzzleNumber,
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
                                appState.selectedTab = .daily
                            } label: {
                                Text("Daily Deal")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                            }
                            .buttonStyle(.bordered)
                            .clipShape(Capsule())
                        }
                        .padding(.top, 4)

                        if viewModel.isOfflinePractice {
                            Button("Play Another Offline Board") {
                                viewModel.startOfflinePractice()
                            }
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(SetDailyTheme.setPurple)
                        }
                    }
                }
                .padding(20)
                .background(SetDailyTheme.surfaceBackground, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(SetDailyTheme.subtleBorder, lineWidth: 1)
                )

                if let yesterday = viewModel.status?.me.yesterday {
                    yesterdayBanner(yesterday)
                }

                if let status = viewModel.status {
                    LeaderboardSectionView(
                        title: "Puzzle #\(status.number) Leaderboard",
                        kind: .puzzle,
                        entries: Array(status.leaderboard.prefix(10)),
                        stats: status.stats,
                        currentPlayerId: appState.playerId,
                        emptyText: "No times yet.",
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

    private func yesterdayBanner(_ yesterday: YesterdayStanding) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Yesterday · Puzzle #\(yesterday.number)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(SetDailyTheme.secondaryText)
                Text("#\(yesterday.rank) of \(yesterday.total) · Top \(yesterday.percentile)%")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SetDailyTheme.primaryText)
            }
            Spacer()
            Text(TimeFormatting.formatTime(yesterday.elapsedMs))
                .font(.headline.monospacedDigit())
                .foregroundStyle(SetDailyTheme.setPurple)
        }
        .padding(14)
        .background(SetDailyTheme.surfaceBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(SetDailyTheme.subtleBorder, lineWidth: 1)
        )
    }
}

import SwiftUI

/// Practice (Timed Solo) mode with personal bests and period leaderboards.
public struct PracticeView: View {
    @Environment(AppState.self) private var appState
    private let viewModel: PracticeViewModel
    @State private var showingLeaderboard = false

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
                WordmarkToolbarItem()
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showingLeaderboard = true
                    } label: {
                        Image(systemName: "trophy")
                    }
                    .accessibilityLabel("Practice Leaderboard")

                    if viewModel.phase == .playing {
                        Button {
                            viewModel.pause()
                        } label: {
                            Image(systemName: "pause.circle")
                        }
                        .accessibilityLabel("Pause")
                    }

                    Button {
                        appState.showingArchiveSheet = true
                    } label: {
                        Image(systemName: AppTab.archiveSystemImage)
                            .environment(\.symbolVariants, .none)
                    }
                    .accessibilityLabel("Archive")

                    Button {
                        appState.showingSettingsSheet = true
                    } label: {
                        Image(systemName: AppTab.settingsSystemImage)
                            .environment(\.symbolVariants, .none)
                    }
                    .accessibilityLabel("Settings")
                }
            }
            .sheet(isPresented: $showingLeaderboard) {
                leaderboardSheet
            }
            .task {
                await viewModel.loadStats(appState: appState)
            }
        }
    }

    private var idleView: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 12) {
                    Text("TIMED SOLO PRACTICE")
                        .font(.caption.weight(.semibold))
                        .tracking(0.8)
                        .foregroundStyle(SetDailyTheme.secondaryText)

                    Text("Clear a full 81-card deck against the clock.")
                        .font(.headline)
                        .foregroundStyle(SetDailyTheme.primaryText)
                        .multilineTextAlignment(.center)

                    Text("Unpaused games qualify for Today, Weekly, and Monthly practice leaderboards.")
                        .font(.subheadline)
                        .foregroundStyle(SetDailyTheme.secondaryText)
                        .multilineTextAlignment(.center)

                    Button {
                        Task { await viewModel.startNewGame(appState: appState) }
                    } label: {
                        HStack {
                            if viewModel.isStarting {
                                ProgressView().tint(.white)
                            }
                            Text("Start Practice Game")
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

                personalBestsCard

                leaderboardPreviewCard
            }
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
            .padding(16)
        }
        .refreshable {
            await viewModel.loadStats(appState: appState)
        }
    }

    private var activePlayView: some View {
        GeometryReader { proxy in
            let isWide = proxy.size.width >= 560
            let isLandscape = proxy.size.width > proxy.size.height
            let isCompactHeight = proxy.size.height < 420
            let horizontalInset: CGFloat = isWide ? 20 : 12
            let contentMaxWidth = min(max(0, proxy.size.width - horizontalInset * 2), 980)

            VStack(spacing: isCompactHeight ? 6 : (isWide ? 12 : 10)) {
                HStack(spacing: 12) {
                    Text(TimeFormatting.formatTime(viewModel.elapsedMs))
                        .font((isCompactHeight ? Font.headline : Font.title3).weight(.semibold).monospacedDigit())
                        .foregroundStyle(SetDailyTheme.primaryText)

                    Text("Practice")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SetDailyTheme.setGreen)
                        .padding(.horizontal, 9)
                        .padding(.vertical, isCompactHeight ? 3 : 4)
                        .background(SetDailyTheme.setGreen.opacity(0.12), in: Capsule())

                    Spacer()

                    if isLandscape {
                        Button("New Deal") {
                            Task { await viewModel.startNewGame(appState: appState) }
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(SetDailyTheme.secondaryText)
                    }

                    if isCompactHeight {
                        HStack(spacing: 8) {
                            Text("\(viewModel.deal?.deck.count ?? 0) left")
                                .font(.caption.weight(.semibold).monospacedDigit())
                            Text("·")
                                .font(.caption)
                                .foregroundStyle(SetDailyTheme.secondaryText)
                            Text("\(viewModel.events.count) \(viewModel.events.count == 1 ? "set" : "sets")")
                                .font(.caption.weight(.semibold).monospacedDigit())
                        }
                    } else {
                        HStack(spacing: 12) {
                            VStack(alignment: .trailing, spacing: 0) {
                                Text("\(viewModel.deal?.deck.count ?? 0)")
                                    .font(.subheadline.weight(.bold).monospacedDigit())
                                Text("left")
                                    .font(.caption2)
                                    .foregroundStyle(SetDailyTheme.secondaryText)
                            }
                            VStack(alignment: .trailing, spacing: 0) {
                                Text("\(viewModel.events.count)")
                                    .font(.subheadline.weight(.bold).monospacedDigit())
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
                .padding(.bottom, isLandscape ? (isCompactHeight ? 6 : 10) : 0)

                if !isLandscape {
                    HStack {
                        Button("New Deal") {
                            Task { await viewModel.startNewGame(appState: appState) }
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(SetDailyTheme.secondaryText)
                    }
                    .padding(.bottom, 8)
                }
            }
            .padding(.horizontal, horizontalInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var pausedOverlayView: some View {
        VStack(spacing: 16) {
            Image(systemName: "pause.circle.fill")
                .font(.system(size: 44))
                .foregroundStyle(SetDailyTheme.setPurple)
            Text("Paused")
                .font(.title2.weight(.bold))
                .foregroundStyle(SetDailyTheme.primaryText)
            Text("Paused runs aren’t submitted to the timed leaderboard.")
                .font(.subheadline)
                .foregroundStyle(SetDailyTheme.secondaryText)
                .multilineTextAlignment(.center)
            HStack(spacing: 12) {
                Button("Resume") {
                    viewModel.resume()
                }
                .buttonStyle(.borderedProminent)
                .tint(SetDailyTheme.setPurple)
                .clipShape(Capsule())

                Button("New Deal") {
                    Task { await viewModel.startNewGame(appState: appState) }
                }
                .buttonStyle(.bordered)
                .clipShape(Capsule())
            }
        }
        .padding(28)
        .background(SetDailyTheme.surfaceBackground, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(SetDailyTheme.subtleBorder, lineWidth: 1)
        )
        .padding(24)
    }

    private var finishedView: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 12) {
                    Text("ROUND COMPLETE")
                        .font(.caption.weight(.semibold))
                        .tracking(0.8)
                        .foregroundStyle(SetDailyTheme.secondaryText)

                    Text(TimeFormatting.formatTime(viewModel.elapsedMs))
                        .font(.system(size: 52, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(SetDailyTheme.primaryText)

                    if let prev = viewModel.previousBestMs, viewModel.elapsedMs < prev {
                        Label("New Personal Best! (prev \(TimeFormatting.formatTime(prev)))", systemImage: "star.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(Color.orange.opacity(0.14), in: Capsule())
                    }

                    Text("\(viewModel.events.count) sets · \(viewModel.misses) \(viewModel.misses == 1 ? "miss" : "misses")")
                        .font(.subheadline)
                        .foregroundStyle(SetDailyTheme.secondaryText)

                    if viewModel.isSubmitting {
                        ProgressView("Saving score…")
                            .font(.caption)
                    }

                    Button {
                        Task { await viewModel.startNewGame(appState: appState) }
                    } label: {
                        Text("Play Again")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(SetDailyTheme.setPurple)
                    .clipShape(Capsule())
                    .padding(.top, 4)
                }
                .padding(20)
                .background(SetDailyTheme.surfaceBackground, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(SetDailyTheme.subtleBorder, lineWidth: 1)
                )

                personalBestsCard
            }
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
            .padding(16)
        }
    }

    private var personalBestsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Personal Bests")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(SetDailyTheme.primaryText)

            let bests = viewModel.personalBests
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                bestTile("Today", entry: bests?.daily)
                bestTile("This Week", entry: bests?.weekly)
                bestTile("This Month", entry: bests?.monthly)
                bestTile("All-Time", entry: bests?.allTime)
            }
        }
        .padding(16)
        .background(SetDailyTheme.surfaceBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(SetDailyTheme.subtleBorder, lineWidth: 1)
        )
    }

    private func bestTile(_ label: String, entry: DailyEntry?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(SetDailyTheme.secondaryText)
            Text(entry.map { TimeFormatting.formatTime($0.elapsedMs) } ?? "–")
                .font(.title3.weight(.bold).monospacedDigit())
                .foregroundStyle(SetDailyTheme.primaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(SetDailyTheme.elevatedSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var leaderboardPreviewCard: some View {
        @Bindable var vm = viewModel

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Practice Leaderboard")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SetDailyTheme.primaryText)
                Spacer()
                Button("See all") {
                    showingLeaderboard = true
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(SetDailyTheme.setPurple)
            }

            Picker("Period", selection: $vm.selectedPeriod) {
                ForEach(SoloLeaderboardPeriod.allCases, id: \.self) { period in
                    Text(period.label).tag(period)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: viewModel.selectedPeriod) { _, next in
                Task { await viewModel.loadLeaderboard(period: next, appState: appState) }
            }

            if viewModel.isLoadingLeaderboard {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            } else if viewModel.leaderboardEntries.isEmpty {
                Text("No verified times yet for \(viewModel.selectedPeriod.label.lowercased()).")
                    .font(.subheadline)
                    .foregroundStyle(SetDailyTheme.secondaryText)
                    .padding(.vertical, 6)
            } else {
                ForEach(Array(viewModel.leaderboardEntries.prefix(5).enumerated()), id: \.element.id) { idx, entry in
                    HStack {
                        Text("\(idx + 1)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(SetDailyTheme.secondaryText)
                            .frame(width: 20, alignment: .trailing)
                        Text(entry.displayName?.isEmpty == false ? entry.displayName! : "Anonymous")
                            .font(.subheadline)
                            .foregroundStyle(SetDailyTheme.primaryText)
                            .lineLimit(1)
                        Spacer()
                        Text(TimeFormatting.formatTime(entry.elapsedMs))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(SetDailyTheme.primaryText)
                    }
                    .padding(.vertical, 3)
                }
            }
        }
        .padding(16)
        .background(SetDailyTheme.surfaceBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(SetDailyTheme.subtleBorder, lineWidth: 1)
        )
    }

    private var leaderboardSheet: some View {
        @Bindable var vm = viewModel

        return NavigationStack {
            VStack(spacing: 12) {
                Picker("Period", selection: $vm.selectedPeriod) {
                    ForEach(SoloLeaderboardPeriod.allCases, id: \.self) { period in
                        Text(period.label).tag(period)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .onChange(of: viewModel.selectedPeriod) { _, next in
                    Task { await viewModel.loadLeaderboard(period: next, appState: appState) }
                }

                ScrollView {
                    LeaderboardSectionView(
                        title: "\(viewModel.selectedPeriod.label) Top 20",
                        kind: .daily,
                        entries: viewModel.leaderboardEntries,
                        stats: nil,
                        currentPlayerId: appState.playerId,
                        emptyText: "No verified times yet."
                    )
                    .padding(16)
                }
            }
            .background(SetDailyTheme.pageBackground)
            .navigationTitle("Practice Leaderboard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { showingLeaderboard = false }
                }
            }
        }
    }
}

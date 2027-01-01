import SwiftUI

/// Sizes the two Compare boards to the space between the scoreboard and the
/// controls, side by side or stacked, whichever gives the larger cards.
public struct CompareBoardLayout: Equatable {
    public static let cardSpacing: CGFloat = 4
    public static let boardSpacing: CGFloat = 16
    /// Room for the player name shown above each board when they are stacked.
    public static let captionHeight: CGFloat = 24
    /// Below this the sheet scrolls instead of shrinking the boards further.
    public static let minimumContentHeight: CGFloat = 520

    public let isStacked: Bool
    public let columns: Int
    public let cardWidth: CGFloat

    public var boardWidth: CGFloat {
        cardWidth * CGFloat(columns) + Self.cardSpacing * CGFloat(columns - 1)
    }

    public var cardHeight: CGFloat {
        cardWidth / CardFaceView.aspectRatio
    }

    public func gridHeight(cardCount: Int) -> CGFloat {
        let rows = Self.rows(cardCount: cardCount, columns: columns)
        return cardHeight * CGFloat(rows) + Self.cardSpacing * CGFloat(rows - 1)
    }

    public func boardHeight(cardCount: Int) -> CGFloat {
        gridHeight(cardCount: cardCount) + (isStacked ? Self.captionHeight : 0)
    }

    /// Height both boards take together, including the gap between stacked boards.
    public func totalHeight(cardCount: Int) -> CGFloat {
        let board = boardHeight(cardCount: cardCount)
        return isStacked ? board * 2 + Self.boardSpacing : board
    }

    /// The same arrangement with smaller cards for a board that holds more cards
    /// than the layout reserved room for, so only that board changes size.
    public func shrunk(toFit cardCount: Int, reservedFor reservedCount: Int) -> CompareBoardLayout {
        let rows = Self.rows(cardCount: cardCount, columns: columns)
        guard rows > Self.rows(cardCount: reservedCount, columns: columns) else { return self }
        let height = gridHeight(cardCount: reservedCount)
        let byHeight = (height - Self.cardSpacing * CGFloat(rows - 1)) / CGFloat(rows) * CardFaceView.aspectRatio
        return CompareBoardLayout(isStacked: isStacked, columns: columns, cardWidth: max(0, min(cardWidth, byHeight)))
    }

    public static func fitting(_ size: CGSize, cardCount: Int) -> CompareBoardLayout {
        let count = max(cardCount, 1)
        var best = CompareBoardLayout(isStacked: false, columns: 3, cardWidth: 0)
        for isStacked in [false, true] {
            for columns in [3, 4] {
                let rows = Self.rows(cardCount: count, columns: columns)
                let maxWidth = isStacked ? size.width : (size.width - boardSpacing) / 2
                let maxHeight = isStacked ? (size.height - boardSpacing) / 2 - captionHeight : size.height
                let byWidth = (maxWidth - cardSpacing * CGFloat(columns - 1)) / CGFloat(columns)
                let byHeight = (maxHeight - cardSpacing * CGFloat(rows - 1)) / CGFloat(rows) * CardFaceView.aspectRatio
                let cardWidth = max(0, min(byWidth, byHeight))
                if cardWidth > best.cardWidth {
                    best = CompareBoardLayout(isStacked: isStacked, columns: columns, cardWidth: cardWidth)
                }
            }
        }
        return best
    }

    private static func rows(cardCount: Int, columns: Int) -> Int {
        max(1, (cardCount + columns - 1) / columns)
    }
}

/// Shared frame of the Compare sheet and its skeleton: scoreboard on top,
/// controls at the bottom, and the two boards sized to what is left between.
struct CompareFrame<Header: View, Board: View, Controls: View>: View {
    let cardCount: Int
    @ViewBuilder let header: () -> Header
    @ViewBuilder let board: (_ index: Int, _ layout: CompareBoardLayout) -> Board
    @ViewBuilder let controls: () -> Controls

    /// Width the boards take together, so the scoreboard and controls line up with them on iPad.
    @State private var boardsWidth: CGFloat = 0

    private var chromeWidth: CGFloat? {
        PadDevice.isPad && boardsWidth > 0 ? max(boardsWidth, 560) : nil
    }

    /// The gap between the boards, wider on the large iPad sheet.
    private func boardGap(in size: CGSize) -> CGFloat {
        guard PadDevice.isPad else { return CompareBoardLayout.boardSpacing }
        return PadGameplayLayout.clamp((min(size.width, size.height) * 0.05).rounded(), CompareBoardLayout.boardSpacing, 40)
    }

    private func boardLayout(in size: CGSize) -> CompareBoardLayout {
        let extra = boardGap(in: size) - CompareBoardLayout.boardSpacing
        return CompareBoardLayout.fitting(
            CGSize(width: size.width - extra, height: size.height - extra), cardCount: cardCount
        )
    }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 20) {
                    header()
                        .frame(maxWidth: chromeWidth)

                    GeometryReader { area in
                        let layout = boardLayout(in: area.size)
                        let gap = boardGap(in: area.size)
                        let stack = layout.isStacked
                            ? AnyLayout(VStackLayout(spacing: gap))
                            : AnyLayout(HStackLayout(alignment: .top, spacing: gap))
                        let boardHeight = layout.boardHeight(cardCount: cardCount)
                        let width = layout.isStacked ? layout.boardWidth : layout.boardWidth * 2 + gap

                        stack {
                            board(0, layout).frame(width: layout.boardWidth, height: boardHeight, alignment: .top)
                            board(1, layout).frame(width: layout.boardWidth, height: boardHeight, alignment: .top)
                        }
                        .frame(width: area.size.width, height: area.size.height)
                        .onChange(of: width, initial: true) { _, width in
                            if PadDevice.isPad { boardsWidth = width }
                        }
                    }

                    controls()
                        .frame(maxWidth: chromeWidth)
                }
                .readableColumn(maxWidth: PadDevice.isPad ? 1280 : DailyCompareSheet.contentWidth)
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .frame(height: max(proxy.size.height, CompareBoardLayout.minimumContentHeight))
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

/// Claim-by-claim Daily Deal Replay Compare sheet (`GET /api/daily/compare`).
public struct DailyCompareSheet: View {
    static let contentWidth: CGFloat = 860
    /// Boards are always sized for a full board, so neither the deck running out
    /// nor three extra cards on one board moves or resizes the other board.
    static let fullBoardCount = 12

    public let date: String
    public let number: Int
    public let opponent: DailyEntry
    private let cache: LocalCacheStore

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.canvasClass) private var canvas

    @State private var comparison: DailyComparisonResponse?
    @State private var myBoards: [[Int]]
    @State private var theirBoards: [[Int]]
    @State private var myTiming: DailyReplayEngine.RunTiming?
    @State private var theirTiming: DailyReplayEngine.RunTiming?
    @State private var loadError: String?

    @State private var currentMs: Double = 0
    @State private var speed: Double = DailyReplayEngine.defaultSpeed
    @State private var isPlaying = true
    @State private var playbackTask: Task<Void, Never>?

    private var opponentName: String {
        guard let name = opponent.displayName, !name.isEmpty else { return "Anonymous" }
        return appState.isNameHidden(name) ? "Hidden player" : name
    }

    private var endMs: Double {
        Double(max(myTiming?.finishMs ?? 1, theirTiming?.finishMs ?? 1, 1))
    }

    public init(date: String, number: Int, opponent: DailyEntry, cache: LocalCacheStore = .shared) {
        self.date = date
        self.number = number
        self.opponent = opponent
        self.cache = cache

        let key = CacheKey.dailyCompare(date: date, playerId: opponent.playerId)
        if let cached = cache.load(DailyComparisonResponse.self, forKey: key) {
            _comparison = State(initialValue: cached)
            _myBoards = State(initialValue: DailyReplayEngine.replayBoards(seed: cached.seed, claims: cached.me.claims))
            _theirBoards = State(initialValue: DailyReplayEngine.replayBoards(seed: cached.seed, claims: cached.them.claims))
            _myTiming = State(initialValue: DailyReplayEngine.RunTiming(claims: cached.me.claims, elapsedMs: cached.me.elapsedMs))
            _theirTiming = State(initialValue: DailyReplayEngine.RunTiming(claims: cached.them.claims, elapsedMs: cached.them.elapsedMs))
        } else {
            _comparison = State(initialValue: nil)
            _myBoards = State(initialValue: [])
            _theirBoards = State(initialValue: [])
            _myTiming = State(initialValue: nil)
            _theirTiming = State(initialValue: nil)
        }
    }

    public var body: some View {
        NavigationStack {
            Group {
                if let loadError {
                    VStack(spacing: 12) {
                        Text("Couldn’t load this replay")
                            .font(.headline)
                        Text(loadError)
                            .font(.subheadline)
                            .foregroundStyle(SetDailyTheme.secondaryText)
                        Button("Try Again") {
                            Task { await loadReplay() }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(SetDailyTheme.setPurple)
                    }
                    .padding(24)
                } else if let comparison, let myTiming, let theirTiming {
                    replayContent(comparison: comparison, myTiming: myTiming, theirTiming: theirTiming)
                } else {
                    CompareSkeletonView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(SetDailyTheme.pageBackground)
            .navigationTitle("Daily Deal #\(number)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.padDismissShortcut()
                }
            }
            .task {
                if comparison != nil {
                    startPlaybackLoop()
                } else {
                    await loadReplay()
                }
            }
            .onDisappear {
                playbackTask?.cancel()
            }
        }
        .scalesTextToCanvas()
    }

    private func replayContent(
        comparison: DailyComparisonResponse,
        myTiming: DailyReplayEngine.RunTiming,
        theirTiming: DailyReplayEngine.RunTiming
    ) -> some View {
        let t = Int(currentMs)
        let flashMs = Int(DailyReplayEngine.foundFlashRealMs * speed)
        let myFrame = DailyReplayEngine.frameAt(boards: myBoards, claims: comparison.me.claims, at: t, flashMs: flashMs)
        let theirFrame = DailyReplayEngine.frameAt(boards: theirBoards, claims: comparison.them.claims, at: t, flashMs: flashMs)
        let segments = DailyReplayEngine.leadSegments(me: myTiming, them: theirTiming)

        return CompareFrame(cardCount: Self.fullBoardCount) {
            HStack {
                teamBadge(name: "You", run: comparison.me, color: SetDailyTheme.replayMe, alignment: .leading)
                Spacer()
                VStack(spacing: 2) {
                    Text("\(myFrame.sets) – \(theirFrame.sets)")
                        .font(.title.weight(.bold).monospacedDigit())
                        .foregroundStyle(SetDailyTheme.primaryText)
                    Text(TimeFormatting.formatTime(t))
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(SetDailyTheme.secondaryText)
                }
                Spacer()
                teamBadge(name: opponentName, run: comparison.them, color: SetDailyTheme.replayThem, alignment: .trailing)
            }
        } board: { index, layout in
            if index == 0 {
                miniBoard(
                    name: "You",
                    label: "Your board",
                    frame: myFrame,
                    accent: SetDailyTheme.replayMe,
                    finishedAt: t >= myTiming.finishMs ? comparison.me.elapsedMs : nil,
                    layout: layout
                )
            } else {
                miniBoard(
                    name: opponentName,
                    label: "\(opponentName)’s board",
                    frame: theirFrame,
                    accent: SetDailyTheme.replayThem,
                    finishedAt: t >= theirTiming.finishMs ? comparison.them.elapsedMs : nil,
                    layout: layout
                )
            }
        } controls: {
            VStack(spacing: 12) {
                GeometryReader { geo in
                    let width = max(1, geo.size.width)
                    ZStack(alignment: .leading) {
                        ForEach(segments) { seg in
                            let startX = CGFloat(Double(seg.from) / endMs) * width
                            let segW = CGFloat(Double(seg.to - seg.from) / endMs) * width
                            let color: Color = {
                                switch seg.leader {
                                case .me: return SetDailyTheme.replayMe
                                case .them: return SetDailyTheme.replayThem
                                case .none: return SetDailyTheme.subtleBorder
                                }
                            }()
                            Rectangle()
                                .fill(color)
                                .frame(width: max(1, segW), height: 6)
                                .offset(x: startX)
                        }
                    }
                    .frame(width: width, alignment: .leading)
                    .clipShape(Capsule())
                }
                .frame(height: 6)
                .accessibilityHidden(true)

                Slider(value: $currentMs, in: 0...endMs, onEditingChanged: { editing in
                    if editing {
                        isPlaying = false
                        playbackTask?.cancel()
                    }
                })
                .tint(SetDailyTheme.setPurple)
                .accessibilityLabel("Replay position")

                HStack {
                    Button {
                        togglePlayback()
                    } label: {
                        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                            .font(.headline)
                            .frame(width: 42, height: 42)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(SetDailyTheme.setPurple)
                    .clipShape(Circle())
                    .padShortcut(.space, inSheet: true)
                    .accessibilityLabel(isPlaying ? "Pause" : "Play")

                    Spacer()

                    Picker("Speed", selection: $speed) {
                        ForEach(DailyReplayEngine.speeds, id: \.self) { opt in
                            Text("\(Int(opt))×").tag(opt)
                        }
                    }
                    .segmentedForCanvas()
                    .frame(width: canvas == .roomy ? 190 : 150)
                }
            }
            .surface()
        }
    }

    private func teamBadge(name: String, run: DailyReplayRun, color: Color, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            HStack(spacing: 6) {
                if alignment == .leading {
                    Circle().fill(color).frame(width: 8, height: 8)
                }
                Text(name)
                    .font(.headline)
                    .foregroundStyle(SetDailyTheme.primaryText)
                    .lineLimit(1)
                if alignment == .trailing {
                    Circle().fill(color).frame(width: 8, height: 8)
                }
            }
            Text(TimeFormatting.formatTime(run.elapsedMs))
                .font(.footnote.monospacedDigit())
                .foregroundStyle(SetDailyTheme.secondaryText)
        }
    }

    private func miniBoard(
        name: String,
        label: String,
        frame: DailyReplayEngine.ReplayFrame,
        accent: Color,
        finishedAt: Int?,
        layout: CompareBoardLayout
    ) -> some View {
        let grid = layout.shrunk(toFit: frame.board.count, reservedFor: Self.fullBoardCount)
        let cols = Array(
            repeating: GridItem(.fixed(grid.cardWidth), spacing: CompareBoardLayout.cardSpacing),
            count: grid.columns
        )
        let radius: CGFloat = PadDevice.isPad ? PadGameplayLayout.clamp(grid.cardWidth * 0.08, 5, 14) : 5
        return VStack(alignment: .leading, spacing: 0) {
            if layout.isStacked {
                CompareBoardCaption(name: name, color: accent)
                    .padding(.leading, PadDevice.isPad ? max(0, (layout.boardWidth - grid.boardWidth) / 2) : 0)
            }

            ZStack {
                LazyVGrid(columns: cols, spacing: CompareBoardLayout.cardSpacing) {
                    ForEach(frame.board, id: \.self) { cardId in
                        let isHighlighted = frame.found?.contains(cardId) == true
                        CardFaceView(cardId: cardId, decorative: true)
                            .frame(width: grid.cardWidth, height: grid.cardHeight)
                            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: radius, style: .continuous)
                                    .strokeBorder(isHighlighted ? accent : SetDailyTheme.cardBorder, lineWidth: isHighlighted ? 2.5 : 0.75)
                            )
                            .opacity(frame.found != nil && !isHighlighted ? 0.45 : 1.0)
                    }
                }
                .frame(width: layout.boardWidth, height: layout.gridHeight(cardCount: Self.fullBoardCount), alignment: .top)
                .opacity(finishedAt != nil ? 0.3 : 1.0)

                if let finishedAt {
                    Text("Done · \(TimeFormatting.formatTime(finishedAt))")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(SetDailyTheme.primaryText)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }

    private func loadReplay() async {
        loadError = nil
        do {
            let data = try await appState.api.fetchDailyComparison(date: date, playerId: opponent.playerId)
            let key = CacheKey.dailyCompare(date: date, playerId: opponent.playerId)
            cache.save(data, forKey: key)
            self.comparison = data
            self.myBoards = DailyReplayEngine.replayBoards(seed: data.seed, claims: data.me.claims)
            self.theirBoards = DailyReplayEngine.replayBoards(seed: data.seed, claims: data.them.claims)
            self.myTiming = DailyReplayEngine.RunTiming(claims: data.me.claims, elapsedMs: data.me.elapsedMs)
            self.theirTiming = DailyReplayEngine.RunTiming(claims: data.them.claims, elapsedMs: data.them.elapsedMs)
            self.currentMs = 0
            self.isPlaying = true
            startPlaybackLoop()
        } catch {
            self.loadError = error.localizedDescription
        }
    }

    private func togglePlayback() {
        if isPlaying {
            isPlaying = false
            playbackTask?.cancel()
        } else {
            if currentMs >= endMs {
                currentMs = 0
            }
            isPlaying = true
            startPlaybackLoop()
        }
    }

    private func startPlaybackLoop() {
        playbackTask?.cancel()
        playbackTask = Task {
            var lastTick = Date()
            while !Task.isCancelled && isPlaying {
                try? await Task.sleep(for: .milliseconds(33))
                guard !Task.isCancelled && isPlaying else { break }
                let now = Date()
                let dtMs = now.timeIntervalSince(lastTick) * 1000.0
                lastTick = now
                let next = min(endMs, currentMs + dtMs * speed)
                currentMs = next
                if next >= endMs {
                    isPlaying = false
                }
            }
        }
    }
}

/// Names a board when the two are stacked and no longer sit under their scoreboard columns.
struct CompareBoardCaption: View {
    let name: String
    let color: Color

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(name)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(SetDailyTheme.secondaryText)
                .lineLimit(1)
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .frame(height: CompareBoardLayout.captionHeight, alignment: .top)
    }
}

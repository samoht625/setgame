import SwiftUI

/// Claim-by-claim Daily Deal Replay Compare sheet (`GET /api/daily/compare`).
public struct DailyCompareSheet: View {
    public let date: String
    public let number: Int
    public let opponent: DailyEntry
    private let cache: LocalCacheStore

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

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
        opponent.displayName?.isEmpty == false ? opponent.displayName! : "Anonymous"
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
                            .font(.caption)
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
                    Button("Done") { dismiss() }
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

        return ScrollView {
            VStack(spacing: 16) {
                // Scoreboard header
                HStack {
                    teamBadge(name: "You", run: comparison.me, color: SetDailyTheme.replayMe, alignment: .trailing)
                    Spacer()
                    VStack(spacing: 2) {
                        Text("\(myFrame.sets) – \(theirFrame.sets)")
                            .font(.title.weight(.bold).monospacedDigit())
                            .foregroundStyle(SetDailyTheme.primaryText)
                        Text(TimeFormatting.formatTime(t))
                            .font(.caption.weight(.medium).monospacedDigit())
                            .foregroundStyle(SetDailyTheme.secondaryText)
                    }
                    Spacer()
                    teamBadge(name: opponentName, run: comparison.them, color: SetDailyTheme.replayThem, alignment: .leading)
                }
                .padding(.horizontal, 8)

                // Dual mini boards
                HStack(alignment: .top, spacing: 12) {
                    miniBoard(
                        title: "Your board",
                        frame: myFrame,
                        accent: SetDailyTheme.replayMe,
                        finishedAt: t >= myTiming.finishMs ? comparison.me.elapsedMs : nil
                    )
                    miniBoard(
                        title: "\(opponentName)’s board",
                        frame: theirFrame,
                        accent: SetDailyTheme.replayThem,
                        finishedAt: t >= theirTiming.finishMs ? comparison.them.elapsedMs : nil
                    )
                }

                // Timeline & Lead Band
                VStack(spacing: 8) {
                    GeometryReader { geo in
                        let width = max(1, geo.size.width)
                        ZStack(alignment: .leading) {
                            // Lead band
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
                        .clipShape(Capsule())
                    }
                    .frame(height: 6)

                    Slider(value: $currentMs, in: 0...endMs, onEditingChanged: { editing in
                        if editing {
                            isPlaying = false
                            playbackTask?.cancel()
                        }
                    })
                    .tint(SetDailyTheme.setPurple)

                    HStack {
                        Text("0:00")
                        Spacer()
                        Text(TimeFormatting.formatTime(Int(endMs)))
                    }
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(SetDailyTheme.secondaryText)
                }
                .padding(14)
                .background(SetDailyTheme.surfaceBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                // Playback controls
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

                    Text("Same deal, replayed")
                        .font(.caption)
                        .foregroundStyle(SetDailyTheme.secondaryText)

                    Spacer()

                    Picker("Speed", selection: $speed) {
                        ForEach(DailyReplayEngine.speeds, id: \.self) { opt in
                            Text("\(Int(opt))×").tag(opt)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 150)
                }
            }
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            .padding(16)
        }
    }

    private func teamBadge(name: String, run: DailyReplayRun, color: Color, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            HStack(spacing: 5) {
                if alignment == .leading {
                    Circle().fill(color).frame(width: 8, height: 8)
                }
                Text(name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SetDailyTheme.primaryText)
                    .lineLimit(1)
                if alignment == .trailing {
                    Circle().fill(color).frame(width: 8, height: 8)
                }
            }
            Text("\(TimeFormatting.formatTime(run.elapsedMs)) · \(TimeFormatting.ordinal(run.rank))")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(SetDailyTheme.secondaryText)
        }
    }

    private func miniBoard(title: String, frame: DailyReplayEngine.ReplayFrame, accent: Color, finishedAt: Int?) -> some View {
        let cols = Array(repeating: GridItem(.flexible(), spacing: 4), count: 3)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Circle().fill(accent).frame(width: 6, height: 6)
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(SetDailyTheme.secondaryText)
                    .lineLimit(1)
            }

            ZStack {
                LazyVGrid(columns: cols, spacing: 4) {
                    ForEach(frame.board, id: \.self) { cardId in
                        let isHighlighted = frame.found?.contains(cardId) == true
                        CardFaceView(cardId: cardId, decorative: true)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .strokeBorder(isHighlighted ? accent : SetDailyTheme.cardBorder, lineWidth: isHighlighted ? 2.5 : 0.75)
                            )
                            .opacity(frame.found != nil && !isHighlighted ? 0.45 : 1.0)
                    }
                }
                .opacity(finishedAt != nil ? 0.3 : 1.0)

                if let finishedAt {
                    Text("Done · \(TimeFormatting.formatTime(finishedAt))")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(SetDailyTheme.surfaceBackground, in: Capsule())
                        .shadow(radius: 3)
                }
            }
        }
        .frame(maxWidth: .infinity)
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

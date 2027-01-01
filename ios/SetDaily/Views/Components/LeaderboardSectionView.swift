import SwiftUI

/// Leaderboard rows showing only rank, player name, and time.
/// Tapping a row opens Replay Compare when that player's run can be compared.
public struct LeaderboardRows: View {
    public let entries: [DailyEntry]
    public let currentPlayerId: String
    public let emptyText: String
    public let onCompare: ((DailyEntry) -> Void)?
    public let onEditName: (() -> Void)?

    @Environment(\.canvasClass) private var canvas
    @Environment(AppState.self) private var appState: AppState?

    public init(
        entries: [DailyEntry],
        currentPlayerId: String,
        emptyText: String = "No times yet.",
        onCompare: ((DailyEntry) -> Void)? = nil,
        onEditName: (() -> Void)? = nil
    ) {
        self.entries = entries
        self.currentPlayerId = currentPlayerId
        self.emptyText = emptyText
        self.onCompare = onCompare
        self.onEditName = onEditName
    }

    private func name(for entry: DailyEntry) -> String {
        guard let displayName = entry.displayName, !displayName.isEmpty else { return "Anonymous" }
        if entry.playerId != currentPlayerId, appState?.isNameHidden(displayName) == true { return "Hidden player" }
        return displayName
    }

    /// Another player's chosen name, which can be reported or hidden.
    private func moderatableName(for entry: DailyEntry) -> String? {
        guard let appState, entry.playerId != currentPlayerId,
              let displayName = entry.displayName, !displayName.isEmpty,
              !appState.isNameHidden(displayName) else { return nil }
        return displayName
    }

    private func isComparable(_ entry: DailyEntry) -> Bool {
        onCompare != nil && entry.playerId != currentPlayerId && entry.replay == true
    }

    private var needsName: Bool {
        onEditName != nil && entries.contains { entry in
            entry.playerId == currentPlayerId && (entry.displayName ?? "").isEmpty
        }
    }

    public var body: some View {
        if entries.isEmpty {
            Text(emptyText)
                .font(.subheadline)
                .foregroundStyle(SetDailyTheme.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 6)
                .padding(.horizontal, 10)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    Group {
                        if isComparable(entry), let onCompare {
                            Button {
                                onCompare(entry)
                            } label: {
                                row(rank: index + 1, entry: entry)
                            }
                            .buttonStyle(.plain)
                            .padHover(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .accessibilityHint("Compares this run with yours")
                        } else {
                            row(rank: index + 1, entry: entry)
                        }
                    }
                    .contextMenu {
                        if let appState, let reported = moderatableName(for: entry) {
                            Button("Report Name", systemImage: "flag", role: .destructive) {
                                Task { await appState.reportName(reported, playerId: entry.playerId) }
                            }
                            Button("Hide Name", systemImage: "eye.slash") {
                                appState.hideName(reported)
                            }
                        }
                    }
                }

                if entries.contains(where: isComparable) {
                    Text("Tap a player to compare your runs.")
                        .font(.footnote)
                        .foregroundStyle(SetDailyTheme.secondaryText)
                        .padding(.top, 10)
                        .padding(.horizontal, 10)
                }

                if needsName, let onEditName {
                    Button("Add your name", action: onEditName)
                        .secondaryActionStyle()
                        .padding(.top, 10)
                        .padding(.horizontal, 10)
                }
            }
        }
    }

    private func row(rank: Int, entry: DailyEntry) -> some View {
        let isMe = entry.playerId == currentPlayerId

        return HStack(spacing: 12) {
            Text("\(rank)")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(SetDailyTheme.secondaryText)
                .frame(width: canvas == .roomy ? 30 : 24, alignment: .trailing)

            Text(name(for: entry))
                .font(.body.weight(isMe ? .semibold : .regular))
                .foregroundStyle(SetDailyTheme.primaryText)
                .lineLimit(1)

            Spacer(minLength: 8)

            Text(TimeFormatting.formatTime(entry.elapsedMs))
                .font(.body.weight(.medium).monospacedDigit())
                .foregroundStyle(SetDailyTheme.primaryText)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 10)
        .background(
            isMe ? SetDailyTheme.setPurple.opacity(0.1) : Color.clear,
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Titled leaderboard on a plain surface. Given the day's `stats`, the heading
/// carries its rating and finisher count, as the website's leaderboard does.
public struct LeaderboardSectionView: View {
    public let title: String
    public let stats: DayTimeStats?
    public let kind: DailyKind
    public let entries: [DailyEntry]
    public let currentPlayerId: String
    public let emptyText: String
    public let onCompare: ((DailyEntry) -> Void)?
    public let onEditName: (() -> Void)?

    public init(
        title: String = "Leaderboard",
        stats: DayTimeStats? = nil,
        kind: DailyKind = .puzzle,
        entries: [DailyEntry],
        currentPlayerId: String,
        emptyText: String = "No times yet.",
        onCompare: ((DailyEntry) -> Void)? = nil,
        onEditName: (() -> Void)? = nil
    ) {
        self.title = title
        self.stats = stats
        self.kind = kind
        self.entries = entries
        self.currentPlayerId = currentPlayerId
        self.emptyText = emptyText
        self.onCompare = onCompare
        self.onEditName = onEditName
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(SetDailyTheme.primaryText)
                if let stats {
                    DifficultyPillView(stats: stats, kind: kind, title: title)
                    Spacer(minLength: 8)
                    Text(stats.finishersLabel)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(SetDailyTheme.secondaryText)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)

            LeaderboardRows(
                entries: entries,
                currentPlayerId: currentPlayerId,
                emptyText: emptyText,
                onCompare: onCompare,
                onEditName: onEditName
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(padding: 10)
    }
}

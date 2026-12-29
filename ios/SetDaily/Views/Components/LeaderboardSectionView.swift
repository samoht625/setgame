import SwiftUI

/// Daily ranked leaderboard card with Difficulty pill, inline naming, and optional Replay Compare trigger.
public struct LeaderboardSectionView: View {
    public let title: String
    public let kind: DailyKind
    public let entries: [DailyEntry]
    public let stats: DayTimeStats?
    public let currentPlayerId: String
    public let emptyText: String
    public let canCompare: Bool
    public let onCompare: ((DailyEntry) -> Void)?
    public let onEditName: (() -> Void)?

    public init(
        title: String = "Leaderboard",
        kind: DailyKind,
        entries: [DailyEntry],
        stats: DayTimeStats?,
        currentPlayerId: String,
        emptyText: String = "No times yet — be the first on the board.",
        canCompare: Bool = false,
        onCompare: ((DailyEntry) -> Void)? = nil,
        onEditName: (() -> Void)? = nil
    ) {
        self.title = title
        self.kind = kind
        self.entries = entries
        self.stats = stats
        self.currentPlayerId = currentPlayerId
        self.emptyText = emptyText
        self.canCompare = canCompare
        self.onCompare = onCompare
        self.onEditName = onEditName
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SetDailyTheme.primaryText)
                if let stats {
                    DifficultyPillView(stats: stats, kind: kind, title: title)
                }
                Spacer()
                if let stats, stats.count > 0 {
                    Text("\(stats.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(SetDailyTheme.secondaryText)
                }
            }

            if entries.isEmpty {
                Text(emptyText)
                    .font(.subheadline)
                    .foregroundStyle(SetDailyTheme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                        let isMe = entry.playerId == currentPlayerId
                        HStack(spacing: 10) {
                            Text("\(index + 1)")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(index < 3 ? SetDailyTheme.setPurple : SetDailyTheme.secondaryText)
                                .frame(width: 22, alignment: .trailing)

                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 6) {
                                    Text(entry.displayName?.isEmpty == false ? entry.displayName! : "Anonymous")
                                        .font(.subheadline.weight(isMe ? .semibold : .regular))
                                        .foregroundStyle(SetDailyTheme.primaryText)
                                        .lineLimit(1)
                                    if isMe {
                                        Text("You")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(SetDailyTheme.setPurple)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1.5)
                                            .background(SetDailyTheme.setPurple.opacity(0.12), in: Capsule())
                                    }
                                }
                                if isMe, (entry.displayName == nil || entry.displayName?.isEmpty == true), let onEditName {
                                    Button("Add your name", action: onEditName)
                                        .font(.caption)
                                        .foregroundStyle(SetDailyTheme.setPurple)
                                }
                            }

                            Spacer(minLength: 6)

                            if canCompare && !isMe && (entry.replay ?? false), let onCompare {
                                Button {
                                    onCompare(entry)
                                } label: {
                                    Label("Compare", systemImage: "play.circle")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(SetDailyTheme.setPurple)
                                }
                                .buttonStyle(.plain)
                            }

                            if let misses = entry.misses, misses > 0 {
                                Text("\(misses)m")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(SetDailyTheme.secondaryText)
                            }

                            Text(TimeFormatting.formatTime(entry.elapsedMs))
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                .foregroundStyle(SetDailyTheme.primaryText)
                                .frame(minWidth: 44, alignment: .trailing)
                        }
                        .padding(.vertical, 9)
                        .padding(.horizontal, 8)
                        .background(isMe ? SetDailyTheme.setPurple.opacity(0.08) : Color.clear, in: RoundedRectangle(cornerRadius: 8))

                        if index < entries.count - 1 {
                            Divider().opacity(0.5)
                        }
                    }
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
}

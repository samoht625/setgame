import SwiftUI

/// Easy / Medium / Hard difficulty pill matching the web DifficultyBadge.
/// Tapping opens a native sheet with finisher count, pace description, Best, Median, and Q1–Q3.
public struct DifficultyPillView: View {
    public let stats: DayTimeStats
    public let kind: DailyKind
    public let title: String?

    @State private var showingSheet = false

    public init(stats: DayTimeStats, kind: DailyKind, title: String? = nil) {
        self.stats = stats
        self.kind = kind
        self.title = title
    }

    public var body: some View {
        if let difficulty = stats.difficulty {
            Button {
                showingSheet = true
            } label: {
                HStack(spacing: 5) {
                    DifficultyMeterIcon(difficulty: difficulty)
                    Text(difficulty.label)
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(SetDailyTheme.difficultyColor(difficulty))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(SetDailyTheme.difficultyColor(difficulty).opacity(0.12))
                )
                .overlay(
                    Capsule()
                        .strokeBorder(SetDailyTheme.difficultyColor(difficulty).opacity(0.28), lineWidth: 0.75)
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(difficulty.label) difficulty, median \(TimeFormatting.formatTime(stats.medianMs))")
            .sheet(isPresented: $showingSheet) {
                DifficultyDetailSheet(stats: stats, difficulty: difficulty, kind: kind, title: title)
                    .presentationDetents([.height(275), .medium])
                    .presentationDragIndicator(.visible)
            }
        }
    }
}

public struct DifficultyMeterIcon: View {
    public let difficulty: DayDifficulty

    private var activeBars: Int {
        switch difficulty {
        case .easy: return 1
        case .medium: return 2
        case .hard: return 3
        }
    }

    public var body: some View {
        HStack(alignment: .bottom, spacing: 1.5) {
            ForEach(1...3, id: \.self) { level in
                RoundedRectangle(cornerRadius: 1)
                    .fill(level <= activeBars ? SetDailyTheme.difficultyColor(difficulty) : SetDailyTheme.difficultyColor(difficulty).opacity(0.25))
                    .frame(width: 2.5, height: CGFloat(4.0 + Double(level) * 2.5))
            }
        }
        .accessibilityHidden(true)
    }
}

private struct DifficultyDetailSheet: View {
    let stats: DayTimeStats
    let difficulty: DayDifficulty
    let kind: DailyKind
    let title: String?

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    HStack(spacing: 7) {
                        DifficultyMeterIcon(difficulty: difficulty)
                        Text(difficulty.label)
                            .font(.headline)
                            .foregroundStyle(SetDailyTheme.difficultyColor(difficulty))
                    }
                    Spacer()
                    Text("\(stats.count) \(stats.count == 1 ? "finisher" : "finishers")")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(SetDailyTheme.secondaryText)
                }

                Text(difficulty.paceDescription(for: kind))
                    .font(.subheadline)
                    .foregroundStyle(SetDailyTheme.secondaryText)

                Divider()

                VStack(spacing: 10) {
                    statRow(label: "Best", value: TimeFormatting.formatTime(stats.bestMs))
                    statRow(label: "Median", value: TimeFormatting.formatTime(stats.medianMs))
                    if let p25 = stats.p25Ms, let p75 = stats.p75Ms {
                        statRow(
                            label: "Middle half (Q1–Q3)",
                            value: "\(TimeFormatting.formatTime(p25))–\(TimeFormatting.formatTime(p75))"
                        )
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(20)
            .navigationTitle(title ?? "\(kind.displayName) Difficulty")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func statRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(SetDailyTheme.secondaryText)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(SetDailyTheme.primaryText)
        }
    }
}

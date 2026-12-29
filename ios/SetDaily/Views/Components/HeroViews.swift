import SwiftUI

/// Leading wordmark plus the Archive, How to Play, and Settings buttons shown on
/// every tab's navigation bar.
struct HomeToolbar: ToolbarContent {
    let appState: AppState

    var body: some ToolbarContent {
        WordmarkToolbarItem()
        ToolbarItemGroup(placement: .topBarTrailing) {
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
}

/// Label for the one prominent action on a screen.
struct PrimaryActionLabel: View {
    let title: String
    var systemImage: String? = nil
    var isBusy: Bool = false

    var body: some View {
        HStack(spacing: 8) {
            if isBusy {
                ProgressView().tint(.white)
            }
            if let systemImage {
                Image(systemName: systemImage)
            }
            Text(title)
        }
        .font(.headline)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 13)
    }
}

extension View {
    /// Purple full-width capsule used for the one prominent action on a screen.
    func primaryActionStyle() -> some View {
        self
            .buttonStyle(.borderedProminent)
            .tint(SetDailyTheme.setPurple)
            .clipShape(Capsule())
            .frame(maxWidth: 360)
    }

    /// Quiet text-only style for an optional second action.
    func secondaryActionStyle() -> some View {
        self
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(SetDailyTheme.setPurple)
    }
}

/// Three decorative vector cards forming a valid set.
struct SampleCardsRow: View {
    let cards: [Int]

    var body: some View {
        HStack(spacing: 12) {
            ForEach(cards, id: \.self) { cardId in
                CardFaceView(cardId: cardId, decorative: true)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(SetDailyTheme.cardBorder, lineWidth: 1)
                    )
            }
        }
        .frame(maxWidth: 340)
        .accessibilityHidden(true)
    }
}

/// One quiet line under the primary action: streak and, when known, one detail.
struct StreakFootnote: View {
    let streak: Int
    var detail: String? = nil

    var body: some View {
        if streak > 0 || detail != nil {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { items }
                VStack(spacing: 6) { items }
            }
            .font(.footnote)
            .foregroundStyle(SetDailyTheme.secondaryText)
        }
    }

    @ViewBuilder
    private var items: some View {
        if streak > 0 {
            HStack(spacing: 4) {
                Image(systemName: "flame.fill")
                    .foregroundStyle(.orange)
                Text("\(streak) day streak")
            }
            .accessibilityElement(children: .combine)
        }
        if let detail {
            Text(detail)
                .monospacedDigit()
        }
    }
}

/// Start screen shared by Classic Puzzle, Daily Deal, and Practice: a title, one
/// difficulty pill, three sample cards, one line of copy, and the primary action.
struct StartHero: View {
    let title: String
    var stats: DayTimeStats? = nil
    var kind: DailyKind = .puzzle
    let sampleCards: [Int]
    let message: String
    let actionTitle: String
    var isBusy: Bool = false
    var streak: Int = 0
    var detail: String? = nil
    let action: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            HStack(spacing: 10) {
                Text(title)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(SetDailyTheme.primaryText)
                if let stats {
                    DifficultyPillView(stats: stats, kind: kind, title: title)
                }
            }

            SampleCardsRow(cards: sampleCards)

            Text(message)
                .font(.body)
                .foregroundStyle(SetDailyTheme.secondaryText)
                .multilineTextAlignment(.center)

            VStack(spacing: 14) {
                Button(action: action) {
                    PrimaryActionLabel(title: actionTitle, isBusy: isBusy)
                }
                .primaryActionStyle()
                .disabled(isBusy)

                StreakFootnote(streak: streak, detail: detail)
            }
        }
        .padding(.vertical, 12)
    }
}

/// Top of every results screen: what was played, the time, and the result grid.
struct ResultHeader: View {
    let title: String
    let elapsedMs: Int
    var marks: String? = nil
    var largeMarks: Bool = false

    var body: some View {
        VStack(spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(SetDailyTheme.secondaryText)

            Text(TimeFormatting.formatTime(elapsedMs))
                .font(.system(size: 56, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(SetDailyTheme.primaryText)

            if let marks, !marks.isEmpty {
                MarkGridView(marks: marks, large: largeMarks)
                    .padding(.top, 6)
            }
        }
    }
}

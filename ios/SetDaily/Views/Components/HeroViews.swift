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
            .keepsPlayerTextSize()

            Button {
                appState.showingHowToPlay = true
            } label: {
                Image(systemName: "questionmark.circle")
            }
            .accessibilityLabel("How to play")
            .keepsPlayerTextSize()

            Button {
                appState.showingSettingsSheet = true
            } label: {
                Image(systemName: AppTab.settingsSystemImage)
                    .environment(\.symbolVariants, .none)
            }
            .accessibilityLabel("Settings")
            .keepsPlayerTextSize()
        }
    }
}

/// Label for the one prominent action on a screen.
struct PrimaryActionLabel: View {
    let title: String
    var systemImage: String? = nil
    var isBusy: Bool = false

    @Environment(\.canvasClass) private var canvas
    @Environment(\.padScale) private var padScale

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
        .padding(.vertical, padScale == .expansive ? 18 : (canvas == .roomy ? 16 : 13))
    }
}

/// Purple full-width capsule used for the one prominent action on a screen.
private struct PrimaryActionStyle: ViewModifier {
    @Environment(\.canvasClass) private var canvas
    @Environment(\.padScale) private var padScale

    func body(content: Content) -> some View {
        content
            .buttonStyle(.borderedProminent)
            .tint(SetDailyTheme.setPurple)
            .clipShape(Capsule())
            .frame(maxWidth: padScale == .expansive ? 480 : (canvas == .roomy ? 440 : 360))
    }
}

extension View {
    func primaryActionStyle() -> some View {
        modifier(PrimaryActionStyle())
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

    @Environment(\.canvasClass) private var canvas
    @Environment(\.padScale) private var padScale

    var body: some View {
        let radius: CGFloat = padScale.value(10, regular: 13, expansive: 16)
        HStack(spacing: padScale.value(12, regular: 14, expansive: 18)) {
            ForEach(cards, id: \.self) { cardId in
                CardFaceView(cardId: cardId, decorative: true)
                    .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .strokeBorder(SetDailyTheme.cardBorder, lineWidth: 1)
                    )
            }
        }
        .frame(maxWidth: padScale.value(canvas == .roomy ? 420 : 340, regular: 480, expansive: 600))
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

    @Environment(\.canvasClass) private var canvas
    @Environment(\.padScale) private var padScale

    var body: some View {
        VStack(spacing: padScale == .expansive ? 32 : (canvas == .roomy ? 28 : 24)) {
            HStack(spacing: 10) {
                Text(title)
                    .font(padScale == .expansive ? Font.largeTitle.weight(.bold) : TypeScale.screenTitle(on: canvas))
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
                .padShortcut(.return)
                .disabled(isBusy)

                StreakFootnote(streak: streak, detail: detail)
            }
        }
        .padding(.vertical, 12)
    }
}

/// Top of every results screen: what was played and how the day rated, the time,
/// and the result grid.
struct ResultHeader: View {
    let title: String
    var stats: DayTimeStats? = nil
    var kind: DailyKind = .puzzle
    let elapsedMs: Int
    var marks: String? = nil
    var largeMarks: Bool = false

    @Environment(\.canvasClass) private var canvas
    @Environment(\.padScale) private var padScale

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SetDailyTheme.secondaryText)
                if let stats {
                    DifficultyPillView(stats: stats, kind: kind, title: title)
                }
            }

            Text(TimeFormatting.formatTime(elapsedMs))
                .font(.system(size: padScale == .expansive ? 96 : TypeScale.resultTimeSize(on: canvas), weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(SetDailyTheme.primaryText)

            if let marks, !marks.isEmpty {
                MarkGridView(marks: marks, large: largeMarks)
                    .padding(.top, 6)
            }
        }
    }
}

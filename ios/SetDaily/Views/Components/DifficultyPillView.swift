import SwiftUI
import UIKit

/// The day's Easy / Medium / Hard rating as the website draws it (`.difficulty-pill`):
/// a neutral capsule whose three-bar meter carries the colour. This one only shows
/// the rating, for rows that are already a button; `DifficultyPillView` opens the times.
public struct DifficultyBadgeView: View {
    public let difficulty: DayDifficulty

    @Environment(\.canvasClass) private var canvas

    public init(difficulty: DayDifficulty) {
        self.difficulty = difficulty
    }

    public var body: some View {
        HStack(spacing: canvas == .roomy ? 6 : 5) {
            DifficultyMeterIcon(difficulty: difficulty)
            Text(difficulty.label)
                .font(.footnote.weight(.medium))
                .foregroundStyle(SetDailyTheme.difficultyPillText)
        }
        .padding(.leading, canvas == .roomy ? 10 : 8)
        .padding(.trailing, canvas == .roomy ? 12 : 10)
        .padding(.vertical, canvas == .roomy ? 5 : 4)
        .background(Capsule().fill(SetDailyTheme.difficultyPillFill))
        .overlay(Capsule().strokeBorder(SetDailyTheme.difficultyPillBorder, lineWidth: 1))
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(difficulty.label) difficulty")
    }
}

/// The rating beside a day's name. Tapping opens a native sheet with the finisher
/// count, pace description, Best, Median, and Q1–Q3, like the website's popover.
public struct DifficultyPillView: View {
    public let stats: DayTimeStats
    public let kind: DailyKind
    public let title: String?

    @State private var showingSheet = false

    @Environment(\.canvasClass) private var canvas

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
                DifficultyBadgeView(difficulty: difficulty)
                    .padHover(Capsule())
                    // A finger-sized target around a pill that is only a line of text tall.
                    .padding(.horizontal, 6)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, -6)
            .padding(.vertical, -10)
            .accessibilityLabel("\(difficulty.label) difficulty, median \(TimeFormatting.formatTime(stats.medianMs))")
            .modifier(DifficultyPresentation(isPresented: $showingSheet, canvas: canvas) {
                DifficultyDetailSheet(stats: stats, difficulty: difficulty, kind: kind, title: title)
            })
        }
    }
}

/// A sheet on iPhone and a popover beside the pill on iPad. In a narrow iPad
/// window the popover becomes a sheet again.
private struct DifficultyPresentation<Detail: View>: ViewModifier {
    @Binding var isPresented: Bool
    let canvas: CanvasClass
    @ViewBuilder let detail: () -> Detail

    func body(content: Content) -> some View {
        let detents: Set<PresentationDetent> = [.height(canvas == .roomy ? 330 : 275), .medium]
        if PadDevice.isPad {
            content.popover(isPresented: $isPresented) {
                detail()
                    .frame(idealWidth: 420, idealHeight: 310)
                    // Keeps the Start button from showing through the glass.
                    .presentationBackground(SetDailyTheme.surfaceBackground)
                    .presentationDetents(detents)
            }
        } else {
            content.sheet(isPresented: $isPresented) {
                detail()
                    .presentationDetents(detents)
                    .presentationDragIndicator(.visible)
            }
        }
    }
}

/// Three rising bars, as `.difficulty-meter` on the website: one lit for Easy,
/// two for Medium, three for Hard. As tall as the capitals of the text beside it,
/// whatever size that text is drawn at.
public struct DifficultyMeterIcon: View {
    public let difficulty: DayDifficulty
    public let textStyle: UIFont.TextStyle

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(difficulty: DayDifficulty, besideText textStyle: UIFont.TextStyle = .footnote) {
        self.difficulty = difficulty
        self.textStyle = textStyle
    }

    private var litBars: Int {
        switch difficulty {
        case .easy: return 1
        case .medium: return 2
        case .hard: return 3
        }
    }

    private var height: CGFloat {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
        return UIFont.preferredFont(forTextStyle: textStyle, compatibleWith: traits).capHeight * 1.05
    }

    public var body: some View {
        // The website's proportions: bars 2 wide, 1 apart, and 4, 6 and 8 tall.
        let height = height
        HStack(alignment: .bottom, spacing: height / 8) {
            ForEach(1...3, id: \.self) { level in
                RoundedRectangle(cornerRadius: height / 16)
                    .fill(level <= litBars ? SetDailyTheme.difficultyColor(difficulty) : SetDailyTheme.difficultyMeterOff)
                    .frame(width: height / 4, height: height * CGFloat(level + 1) / 4)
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
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        DifficultyMeterIcon(difficulty: difficulty, besideText: .headline)
                        Text(difficulty.label)
                            .font(.headline)
                            .foregroundStyle(SetDailyTheme.primaryText)
                    }
                    Spacer()
                    Text(stats.finishersLabel)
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
                    Button("Done") { dismiss() }.padDismissShortcut()
                }
            }
        }
        .scalesTextToCanvas()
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

import SwiftUI

/// Displays the 6 Classic Puzzle found-set slots using mini vector cards ordered
/// canonically via `SetRules.orderSetCards` (matching PR #74).
public struct FoundSetsGridView: View {
    public let found: [PuzzleClaim]
    public let total: Int
    public let columnsOverride: Int?
    public let compact: Bool

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    public init(
        found: [PuzzleClaim],
        total: Int = 6,
        columns: Int? = nil,
        compact: Bool = false
    ) {
        self.found = found
        self.total = total
        self.columnsOverride = columns
        self.compact = compact
    }

    public var body: some View {
        let columnsCount = columnsOverride ?? (horizontalSizeClass == .regular ? 3 : 2)
        let gridSpacing: CGFloat = compact ? 6 : (columnsCount == 1 ? 7 : 9)
        let cardSpacing: CGFloat = compact ? 3 : 5
        let slotPadding: CGFloat = compact ? 3 : 4
        let cardCornerRadius: CGFloat = compact ? 4 : 6
        let slotCornerRadius: CGFloat = compact ? 8 : 10
        let columns = Array(repeating: GridItem(.flexible(), spacing: gridSpacing), count: columnsCount)

        LazyVGrid(columns: columns, spacing: compact ? 6 : 8) {
            ForEach(0..<total, id: \.self) { index in
                if index < found.count {
                    let orderedCards = SetRules.orderSetCards(found[index].cards)
                    HStack(spacing: cardSpacing) {
                        ForEach(orderedCards, id: \.self) { cardId in
                            CardFaceView(cardId: cardId, decorative: true)
                                .clipShape(RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous)
                                        .strokeBorder(SetDailyTheme.cardBorder, lineWidth: 0.75)
                                )
                        }
                    }
                    .padding(slotPadding)
                    .background(
                        SetDailyTheme.surfaceBackground.opacity(0.65),
                        in: RoundedRectangle(cornerRadius: slotCornerRadius, style: .continuous)
                    )
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Set \(index + 1): \(orderedCards.map(SetRules.describeCard).joined(separator: ", "))")
                } else {
                    HStack(spacing: cardSpacing) {
                        ForEach(0..<3, id: \.self) { _ in
                            Color.clear
                                .aspectRatio(CardFaceView.aspectRatio, contentMode: .fit)
                        }
                    }
                    .padding(slotPadding)
                    .overlay(
                        RoundedRectangle(cornerRadius: slotCornerRadius, style: .continuous)
                            .strokeBorder(
                                SetDailyTheme.secondaryText.opacity(0.35),
                                style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                            )
                    )
                    .accessibilityHidden(true)
                }
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: found.count)
    }
}

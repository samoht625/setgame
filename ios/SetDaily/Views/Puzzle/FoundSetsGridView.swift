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

    private static func gridSpacing(columns: Int, compact: Bool) -> CGFloat {
        compact ? 5 : (columns == 1 ? 6 : 7)
    }

    private static func rowSpacing(compact: Bool) -> CGFloat {
        compact ? 5 : 6
    }

    private static func cardSpacing(compact: Bool) -> CGFloat {
        compact ? 2.5 : 4
    }

    private static func slotPadding(compact: Bool) -> CGFloat {
        compact ? 2.5 : 3
    }

    /// Exact height of the grid at `width`, so gameplay layouts can reserve room for it.
    public static func height(forWidth width: CGFloat, total: Int, columns: Int, compact: Bool) -> CGFloat {
        guard total > 0, columns > 0, width > 0 else { return 0 }
        let spacing = gridSpacing(columns: columns, compact: compact)
        let slotWidth = max(0, (width - spacing * CGFloat(columns - 1)) / CGFloat(columns))
        let padding = slotPadding(compact: compact)
        let cardWidth = max(0, (slotWidth - padding * 2 - cardSpacing(compact: compact) * 2) / 3)
        let slotHeight = cardWidth / CardFaceView.aspectRatio + padding * 2
        let rows = Int(ceil(Double(total) / Double(columns)))
        return slotHeight * CGFloat(rows) + rowSpacing(compact: compact) * CGFloat(rows - 1)
    }

    public var body: some View {
        let columnsCount = columnsOverride ?? (horizontalSizeClass == .regular ? 3 : 2)
        let gridSpacing = Self.gridSpacing(columns: columnsCount, compact: compact)
        let cardSpacing = Self.cardSpacing(compact: compact)
        let slotPadding = Self.slotPadding(compact: compact)
        let cardCornerRadius: CGFloat = compact ? 4 : 5
        let slotShape = RoundedRectangle(cornerRadius: compact ? 7 : 9, style: .continuous)
        let columns = Array(repeating: GridItem(.flexible(), spacing: gridSpacing), count: columnsCount)

        LazyVGrid(columns: columns, spacing: Self.rowSpacing(compact: compact)) {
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
                    .background(SetDailyTheme.surfaceBackground, in: slotShape)
                    .overlay(slotShape.strokeBorder(SetDailyTheme.foundRing.opacity(0.4), lineWidth: 1))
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
                    .background(SetDailyTheme.primaryText.opacity(0.04), in: slotShape)
                    .accessibilityHidden(true)
                }
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: found.count)
    }
}

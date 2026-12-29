import SwiftUI

/// Displays the 6 Classic Puzzle found-set slots using mini vector cards ordered
/// canonically via `SetRules.orderSetCards` (matching PR #74).
public struct FoundSetsGridView: View {
    public let found: [PuzzleClaim]
    public let total: Int

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    public init(found: [PuzzleClaim], total: Int = 6) {
        self.found = found
        self.total = total
    }

    public var body: some View {
        let columnsCount = horizontalSizeClass == .regular ? 3 : 2
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: columnsCount)

        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(0..<total, id: \.self) { index in
                if index < found.count {
                    let orderedCards = SetRules.orderSetCards(found[index].cards)
                    HStack(spacing: 5) {
                        ForEach(orderedCards, id: \.self) { cardId in
                            CardFaceView(cardId: cardId, decorative: true)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(SetDailyTheme.cardBorder, lineWidth: 0.75)
                                )
                        }
                    }
                    .padding(4)
                    .background(SetDailyTheme.surfaceBackground.opacity(0.65), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Set \(index + 1): \(orderedCards.map(SetRules.describeCard).joined(separator: ", "))")
                } else {
                    HStack(spacing: 5) {
                        ForEach(0..<3, id: \.self) { _ in
                            Color.clear
                                .aspectRatio(CardFaceView.aspectRatio, contentMode: .fit)
                        }
                    }
                    .padding(4)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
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

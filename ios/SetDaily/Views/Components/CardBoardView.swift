import SwiftUI

/// Adaptive card grid:
/// - 3 columns on standard iPhone portrait (fits up to 18 cards cleanly without awkward scrolling)
/// - 4 columns on iPhone Duo (~669x951 portrait / ~951x669 landscape) & iPad
/// - 6 columns in wide landscape
public struct CardBoardView: View {
    public let cards: [Int]
    public let selectedCards: [Int]
    public let rejectedCards: [Int]
    public let completedCards: [Int]
    public let foundCards: [Int]
    public let isInteractionLocked: Bool
    public let showPlaceholders: Bool
    public let onCardTap: (Int) -> Void

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    public init(
        cards: [Int],
        selectedCards: [Int] = [],
        rejectedCards: [Int] = [],
        completedCards: [Int] = [],
        foundCards: [Int] = [],
        isInteractionLocked: Bool = false,
        showPlaceholders: Bool = false,
        onCardTap: @escaping (Int) -> Void
    ) {
        self.cards = cards
        self.selectedCards = selectedCards
        self.rejectedCards = rejectedCards
        self.completedCards = completedCards
        self.foundCards = foundCards
        self.isInteractionLocked = isInteractionLocked
        self.showPlaceholders = showPlaceholders
        self.onCardTap = onCardTap
    }

    public static func columnCount(for size: CGSize, cardCount: Int, horizontalSizeClass: UserInterfaceSizeClass?) -> Int {
        let width = size.width
        let height = size.height
        let isLandscape = width > height

        // Wide landscape (large iPad landscape, wide desktop/split, or compact iPhone landscape)
        if isLandscape && (width >= 980 || (width >= 600 && height < 460)) {
            return 6
        }
        // iPhone Duo (~951x669 landscape / ~669x951 portrait) & iPad portrait/landscape
        if width >= 600 || horizontalSizeClass == .regular {
            return 4
        }
        // Standard iPhone portrait
        return 3
    }

    public var body: some View {
        GeometryReader { proxy in
            let displayedCount = showPlaceholders ? 12 : max(cards.count, 12)
            let cols = Self.columnCount(for: proxy.size, cardCount: displayedCount, horizontalSizeClass: horizontalSizeClass)
            let rows = max(1, Int(ceil(Double(displayedCount) / Double(cols))))
            let spacing: CGFloat = cols >= 6 ? 8 : (proxy.size.width >= 600 ? 12 : 9)

            // Cap board width so cards never grow too tall to fit inside the available height (18 cards included)
            let maxWidthFromHeight: CGFloat = {
                guard proxy.size.height > 120 else { return proxy.size.width }
                let usableHeight = proxy.size.height - CGFloat(rows - 1) * spacing
                let maxCardHeight = usableHeight / CGFloat(rows)
                let maxCardWidth = maxCardHeight * CardFaceView.aspectRatio
                return maxCardWidth * CGFloat(cols) + CGFloat(cols - 1) * spacing
            }()

            let boardWidth = min(proxy.size.width, maxWidthFromHeight, cols >= 6 ? 1120 : (cols == 4 ? 860 : 540))
            let gridItems = Array(repeating: GridItem(.flexible(), spacing: spacing), count: cols)

            LazyVGrid(columns: gridItems, spacing: spacing) {
                if showPlaceholders {
                    ForEach(0..<12, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(SetDailyTheme.surfaceBackground.opacity(0.65))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(SetDailyTheme.subtleBorder, lineWidth: 1)
                            )
                            .aspectRatio(CardFaceView.aspectRatio, contentMode: .fit)
                    }
                } else {
                    ForEach(cards, id: \.self) { cardId in
                        SetCardButton(
                            cardId: cardId,
                            highlight: highlightState(for: cardId),
                            isDisabled: isInteractionLocked,
                            onTap: { onCardTap(cardId) }
                        )
                        .transition(.asymmetric(
                            insertion: .scale(scale: 0.94).combined(with: .opacity),
                            removal: .scale(scale: 0.94).combined(with: .opacity)
                        ))
                    }
                }
            }
            .frame(width: max(0, boardWidth))
            .frame(maxWidth: .infinity, alignment: .top)
            .animation(.spring(response: 0.28, dampingFraction: 0.82), value: cards)
        }
    }

    private func highlightState(for cardId: Int) -> CardHighlightState {
        if rejectedCards.contains(cardId) { return .rejected }
        if completedCards.contains(cardId) { return .completed }
        if foundCards.contains(cardId) { return .found }
        if selectedCards.contains(cardId) { return .selected }
        return .normal
    }
}

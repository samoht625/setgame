import SwiftUI

/// Presentation arrangement for screens that pair the card board with a HUD and found-sets tray.
public enum BoardPresentationMode: Equatable, Sendable {
    /// Stacked vertical layout: HUD on top, CardBoardView centered, optional found-sets tray below.
    case stacked(foundSetsColumns: Int)
    /// Landscape side-by-side layout: CardBoardView on the left, compact HUD + tray rail on the right.
    case sideBySide(railWidth: CGFloat, foundSetsColumns: Int)
}

/// Exact computed geometry for `CardBoardView` so every card fits within the available viewport
/// without scrolling while preserving the `258:167` vector card aspect ratio.
public struct CardBoardMetrics: Equatable, Sendable {
    public let columns: Int
    public let rows: Int
    public let spacing: CGFloat
    public let cardWidth: CGFloat
    public let cardHeight: CGFloat
    public let boardWidth: CGFloat
    public let boardHeight: CGFloat
    public let cornerRadius: CGFloat
}

/// Pure, unit-testable adaptive layout calculator for folded iPhone, unfolded iPhone Duo
/// (~669×951 portrait / ~951×669 landscape), iPad mini, and dynamically resized windows.
public enum CardBoardLayout {
    public static let maxCardWidthCap: CGFloat = 280

    public static func columnCount(
        for size: CGSize,
        cardCount: Int,
        horizontalSizeClass: UserInterfaceSizeClass?
    ) -> Int {
        let width = size.width
        let height = size.height
        let isLandscape = width > height
        let useWideColumns = (width >= 520)
            || (isLandscape && width >= 440)
            || (horizontalSizeClass == .regular && width >= 480)

        guard useWideColumns else {
            // Narrow folded iPhone portrait & narrow Split View columns: 3×4 (12), 3×5 (15), 3×6 (18)
            return 3
        }

        // Unfolded iPhone Duo, iPad, and landscape: keep a compact 3-row rhythm (4×3, 5×3, 6×3)
        if cardCount <= 12 {
            return 4
        } else if cardCount <= 15 {
            return 5
        } else {
            return 6
        }
    }

    public static func presentationMode(
        for size: CGSize,
        horizontalSizeClass: UserInterfaceSizeClass?
    ) -> BoardPresentationMode {
        let isTrueLandscape = size.width > size.height * 1.15 && size.width >= 560
        if isTrueLandscape {
            let railWidth: CGFloat = size.width >= 1020 ? 264 : (size.width >= 820 ? 236 : 196)
            let foundSetsColumns = (size.height >= 440 && railWidth >= 220) ? 1 : 2
            return .sideBySide(railWidth: railWidth, foundSetsColumns: foundSetsColumns)
        }

        let foundSetsColumns = (size.width >= 540 || horizontalSizeClass == .regular) ? 3 : 2
        return .stacked(foundSetsColumns: foundSetsColumns)
    }

    public static func metrics(
        for containerSize: CGSize,
        cardCount: Int,
        horizontalSizeClass: UserInterfaceSizeClass?
    ) -> CardBoardMetrics {
        let safeWidth = max(0, containerSize.width)
        let safeHeight = max(0, containerSize.height)
        let visibleCount = max(1, cardCount)
        let layoutCount = max(visibleCount, 12)
        let cols = columnCount(for: containerSize, cardCount: layoutCount, horizontalSizeClass: horizontalSizeClass)
        let actualRows = max(1, Int(ceil(Double(visibleCount) / Double(cols))))
        let baselineRows = cols == 3 ? 4 : 3
        let layoutRows = max(actualRows, baselineRows)

        let spacing: CGFloat = {
            if safeHeight > 0 && safeHeight < 340 {
                return 6
            }
            if cols >= 6 {
                return (safeWidth >= 760 && safeHeight >= 420) ? 8 : 6
            }
            if cols == 5 {
                return (safeWidth >= 680 && safeHeight >= 420) ? 8 : 7
            }
            if cols == 4 {
                if safeWidth >= 760 && safeHeight >= 480 {
                    return 10
                }
                return safeWidth >= 560 ? 8 : 7
            }
            return 6
        }()

        let totalHSpacing = CGFloat(max(0, cols - 1)) * spacing
        let totalVSpacing = CGFloat(max(0, layoutRows - 1)) * spacing

        let maxCardWidthFromWidth = max(0, (safeWidth - totalHSpacing) / CGFloat(cols))
        let maxCardWidthFromHeight: CGFloat = {
            guard safeHeight > 40 else { return maxCardWidthFromWidth }
            let maxCardHeight = max(0, (safeHeight - totalVSpacing) / CGFloat(layoutRows))
            return maxCardHeight * CardFaceView.aspectRatio
        }()

        let rawCardWidth = min(maxCardWidthFromWidth, maxCardWidthFromHeight, maxCardWidthCap)
        // Round down to half-point to guarantee zero floating-point overflow against container bounds
        let cardWidth = max(0, floor(rawCardWidth * 2.0) / 2.0)
        let cardHeight = cardWidth / CardFaceView.aspectRatio

        let boardWidth = cardWidth > 0 ? cardWidth * CGFloat(cols) + totalHSpacing : 0
        let actualVSpacing = CGFloat(max(0, actualRows - 1)) * spacing
        let boardHeight = cardHeight > 0 ? cardHeight * CGFloat(actualRows) + actualVSpacing : 0
        let cornerRadius = min(max(cardWidth * 0.085, 8), 16)

        return CardBoardMetrics(
            columns: cols,
            rows: actualRows,
            spacing: spacing,
            cardWidth: cardWidth,
            cardHeight: cardHeight,
            boardWidth: boardWidth,
            boardHeight: boardHeight,
            cornerRadius: cornerRadius
        )
    }
}

/// Adaptive card grid:
/// - 3×4 (3×5 / 3×6) on folded iPhone portrait & narrow Split View columns
/// - 4×3 (5×3 for 15 cards, 6×3 for 18 cards) on unfolded iPhone Duo, iPad, and landscape
public struct CardBoardView: View {
    public let cards: [Int]
    public let selectedCards: [Int]
    public let rejectedCards: [Int]
    public let completedCards: [Int]
    public let foundCards: [Int]
    public let isInteractionLocked: Bool
    public let showPlaceholders: Bool
    public let onCardTap: (Int) -> Void

    /// When set, card sizing uses this container instead of the view's own bounds,
    /// so the board can be framed tightly without changing its column count.
    var layoutContainer: CGSize? = nil
    /// Geometry chosen by the iPad gameplay layout.
    var padMetrics: CardBoardMetrics? = nil
    var showsKeyHints = false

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

    public static func columnCount(
        for size: CGSize,
        cardCount: Int,
        horizontalSizeClass: UserInterfaceSizeClass?
    ) -> Int {
        CardBoardLayout.columnCount(for: size, cardCount: cardCount, horizontalSizeClass: horizontalSizeClass)
    }

    public var body: some View {
        GeometryReader { proxy in
            let displayedCount = showPlaceholders ? 12 : max(cards.count, 1)
            let metrics = padMetrics ?? CardBoardLayout.metrics(
                for: layoutContainer ?? proxy.size,
                cardCount: displayedCount,
                horizontalSizeClass: horizontalSizeClass
            )
            let gridItems = Array(
                repeating: GridItem(.fixed(metrics.cardWidth), spacing: metrics.spacing),
                count: metrics.columns
            )

            if metrics.cardWidth > 0 {
                LazyVGrid(columns: gridItems, spacing: metrics.spacing) {
                    if showPlaceholders {
                        ForEach(0..<12, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                                .fill(SetDailyTheme.surfaceBackground.opacity(0.65))
                                .overlay(
                                    RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                                        .strokeBorder(SetDailyTheme.subtleBorder, lineWidth: 1)
                                )
                                .frame(width: metrics.cardWidth, height: metrics.cardHeight)
                        }
                    } else {
                        ForEach(cards, id: \.self) { cardId in
                            cardButton(cardId, metrics: metrics)
                            .frame(width: metrics.cardWidth, height: metrics.cardHeight)
                            .transition(.asymmetric(
                                insertion: .scale(scale: 0.94).combined(with: .opacity),
                                removal: .scale(scale: 0.94).combined(with: .opacity)
                            ))
                        }
                    }
                }
                .frame(width: metrics.boardWidth, height: metrics.boardHeight)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .animation(.spring(response: 0.28, dampingFraction: 0.82), value: cards)
            }
        }
    }

    private func cardButton(_ cardId: Int, metrics: CardBoardMetrics) -> SetCardButton {
        var button = SetCardButton(
            cardId: cardId,
            highlight: highlightState(for: cardId),
            isDisabled: isInteractionLocked,
            cornerRadius: metrics.cornerRadius,
            onTap: { onCardTap(cardId) }
        )
        if padMetrics != nil {
            button.showsHover = true
            button.ringScale = PadGameplayLayout.clamp(metrics.cardWidth / 200, 1, 1.5)
            if showsKeyHints, let index = cards.firstIndex(of: cardId) {
                button.keyHint = PadCardKeys.key(at: index, columns: metrics.columns)
            }
        }
        return button
    }

    private func highlightState(for cardId: Int) -> CardHighlightState {
        if rejectedCards.contains(cardId) { return .rejected }
        if completedCards.contains(cardId) { return .completed }
        if foundCards.contains(cardId) { return .found }
        if selectedCards.contains(cardId) { return .selected }
        return .normal
    }
}

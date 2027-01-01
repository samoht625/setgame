import SwiftUI
import UIKit

/// Whether the app runs on an iPad. Every iPad-only layout and input change is
/// gated on this, so iPhone and iPhone Duo keep their own layouts.
enum PadDevice {
    static let isPad: Bool = UIDevice.current.userInterfaceIdiom == .pad

    static var name: String { isPad ? "iPad" : "iPhone" }

    /// The Haptics switch is hidden on an iPad that has nothing to vibrate.
    static func offersHaptics(isPad: Bool, supportsHaptics: Bool) -> Bool {
        !isPad || supportsHaptics
    }
}

/// How much room an iPad window gives the interface. Always `none` off iPad.
enum PadScale: Equatable, Sendable {
    /// Not an iPad, or a narrow Split View, Slide Over, or Stage Manager window.
    case none
    /// iPad mini, 11-inch iPads, and half-screen Split View on a 13-inch iPad.
    case regular
    /// 13-inch iPads and external displays.
    case expansive

    static let expansiveMinimumSide: CGFloat = 960

    static func scale(for windowSize: CGSize, isPad: Bool) -> PadScale {
        guard isPad, TypeScale.canvasClass(for: windowSize) == .roomy else { return .none }
        return min(windowSize.width, windowSize.height) >= expansiveMinimumSide ? .expansive : .regular
    }

    func value<T>(_ base: T, regular: T, expansive: T) -> T {
        switch self {
        case .none: return base
        case .regular: return regular
        case .expansive: return expansive
        }
    }
}

private struct PadScaleKey: EnvironmentKey {
    static let defaultValue: PadScale = .none
}

private struct UsesPadLayoutKey: EnvironmentKey {
    static let defaultValue = PadDevice.isPad
}

extension EnvironmentValues {
    var padScale: PadScale {
        get { self[PadScaleKey.self] }
        set { self[PadScaleKey.self] = newValue }
    }

    /// Whether gameplay and screens use the iPad layouts.
    var usesPadLayout: Bool {
        get { self[UsesPadLayoutKey.self] }
        set { self[UsesPadLayoutKey.self] = newValue }
    }
}

/// Pure geometry for the iPad gameplay screen. The grid is whichever even
/// arrangement gives the largest cards, and the clock, board, and tray are
/// placed together as one centred group.
struct PadGameplayLayout: Equatable {
    static let maxCardWidth: CGFloat = 340

    var metrics: CardBoardMetrics
    var isSideBySide = false
    var hud: CGRect = .zero
    var board: CGRect = .zero
    var tray: CGRect = .zero
    var switcher: CGRect = .zero
    var trayColumns = 3
    var compactTray = false
    /// Room kept free before the menu button for a switcher drawn on the HUD line.
    var switcherReserve: CGFloat = 0

    // MARK: Board

    static func columnChoices(for cardCount: Int) -> [Int] {
        switch cardCount {
        case ...12: return [3, 4, 6]
        case 15: return [3, 5]
        case 18: return [3, 6]
        default: return [3, 4, 5, 6]
        }
    }

    static func boardMetrics(for container: CGSize, cardCount: Int) -> CardBoardMetrics {
        let visible = max(1, cardCount)
        let layoutCount = max(visible, 12)
        let width = max(0, container.width)
        let height = max(0, container.height)

        struct Choice {
            let columns: Int
            let spacing: CGFloat
            let cardWidth: CGFloat
            let score: CGFloat
        }

        let choices: [Choice] = columnChoices(for: layoutCount).map { columns in
            let rows = rowCount(layoutCount, columns)
            let rough = fittedCardWidth(width: width, height: height, columns: columns, rows: rows, spacing: 10)
            let spacing = clamp((rough * 0.06).rounded(), 6, 18)
            let fitted = fittedCardWidth(width: width, height: height, columns: columns, rows: rows, spacing: spacing)
            let cardWidth = floor(fitted * 2) / 2
            // A two-row strip has to be clearly larger to win.
            return Choice(columns: columns, spacing: spacing, cardWidth: cardWidth, score: rows <= 2 ? cardWidth * 0.9 : cardWidth)
        }

        let best = choices.map(\.score).max() ?? 0
        let close = choices.filter { $0.score >= best * 0.96 }
        // Among near ties, take the grid shaped most like its container.
        let chosen: Choice
        if let classic = close.first(where: { $0.columns == 4 }) {
            chosen = classic
        } else if width > height * 1.2 {
            chosen = close.last { $0.score == $0.cardWidth } ?? close[0]
        } else {
            chosen = close[0]
        }

        let rows = rowCount(visible, chosen.columns)
        let cardHeight = chosen.cardWidth / CardFaceView.aspectRatio
        let boardWidth = chosen.cardWidth > 0 ? span(chosen.cardWidth, chosen.columns, chosen.spacing) : 0
        let boardHeight = cardHeight > 0 ? span(cardHeight, rows, chosen.spacing) : 0
        return CardBoardMetrics(
            columns: chosen.columns,
            rows: rows,
            spacing: chosen.spacing,
            cardWidth: chosen.cardWidth,
            cardHeight: cardHeight,
            boardWidth: boardWidth,
            boardHeight: boardHeight,
            cornerRadius: clamp(chosen.cardWidth * 0.08, 8, 24)
        )
    }

    /// Width and height held for a full board, so nothing moves as cards leave.
    static func reservedBoardSize(_ metrics: CardBoardMetrics, cardCount: Int) -> CGSize {
        guard metrics.cardWidth > 0 else { return .zero }
        let rows = rowCount(max(cardCount, 12), metrics.columns)
        return CGSize(width: metrics.boardWidth, height: span(metrics.cardHeight, rows, metrics.spacing))
    }

    // MARK: Screen

    static func hudHeight(on canvas: CanvasClass) -> CGFloat {
        canvas == .roomy ? 52 : 44
    }

    static func switcherHeight(on canvas: CanvasClass) -> CGFloat {
        44
    }

    static func iconWidth(on canvas: CanvasClass) -> CGFloat {
        canvas == .roomy ? 52 : 44
    }

    /// - Parameter windowControls: The corner taken by the iPadOS window controls,
    ///   measured from the top leading corner of `size`.
    static func make(
        size: CGSize,
        cardCount: Int,
        trayTotal: Int?,
        canvas: CanvasClass,
        windowControls: CGSize = .zero
    ) -> PadGameplayLayout {
        let short = max(0, min(size.width, size.height))
        let space = Space(
            size: size,
            marginX: clamp((short * 0.035).rounded(), 10, 40),
            marginY: clamp((short * 0.018).rounded(), 6, 20),
            gap: clamp((short * 0.024).rounded(), 10, 28),
            hud: hudHeight(on: canvas),
            switcher: CGSize(width: iconWidth(on: canvas) * 3 + 8, height: switcherHeight(on: canvas)),
            icon: iconWidth(on: canvas),
            controls: windowControls.width > 40
                ? CGSize(width: windowControls.width + 8, height: max(windowControls.height, 44))
                : .zero
        )

        var layout = stacked(space, cardCount: cardCount, trayTotal: trayTotal, canvas: canvas)
        if let trayTotal, size.width >= 560, size.width > size.height {
            var side = sideBySide(space, cardCount: cardCount, trayTotal: trayTotal, canvas: canvas)
            if side.board.minY < space.controls.height, side.board.minX < space.controls.width {
                // Start below the window controls.
                let inset = space.controls.height
                let lowered = Space(
                    size: CGSize(width: size.width, height: max(0, size.height - inset)),
                    marginX: space.marginX, marginY: space.marginY, gap: space.gap,
                    hud: space.hud, switcher: space.switcher, icon: space.icon, controls: .zero
                )
                side = sideBySide(lowered, cardCount: cardCount, trayTotal: trayTotal, canvas: canvas)
                side.hud.origin.y += inset
                side.board.origin.y += inset
                side.tray.origin.y += inset
                side.switcher.origin.y += inset
            }
            // The rail gives the found sets more room, so it wins near ties.
            if side.metrics.cardWidth * 1.08 > layout.metrics.cardWidth {
                layout = side
            }
        }
        return layout
    }

    private struct Space {
        let size: CGSize
        let marginX: CGFloat
        let marginY: CGFloat
        let gap: CGFloat
        let hud: CGFloat
        let switcher: CGSize
        let icon: CGFloat
        let controls: CGSize

        var width: CGFloat { max(0, size.width - marginX * 2) }
        var height: CGFloat { max(0, size.height - marginY * 2) }
    }

    private static func stacked(_ space: Space, cardCount: Int, trayTotal: Int?, canvas: CanvasClass) -> PadGameplayLayout {
        let isShort = space.size.height < 520
        let isLandscape = space.size.width > space.size.height * 1.1
        let inlineMinimum: CGFloat = canvas == .roomy ? 560 : 440
        let inline = (isLandscape || isShort) && space.width >= inlineMinimum
        let switcherGap = (space.gap / 2).rounded()
        let below: CGFloat = inline ? 0 : space.switcher.height + switcherGap
        let room = max(0, space.height - space.hud - space.gap - below - (trayTotal == nil ? 0 : space.gap))

        var trayColumns = space.width < 520 ? 2 : 3
        let compactTray = isShort
        var traySize = CGSize.zero
        let metrics: CardBoardMetrics

        if let trayTotal {
            if trayTotal < trayColumns { trayColumns = max(1, trayTotal) }
            let slot: (min: CGFloat, max: CGFloat) = trayColumns == 3 ? (150, 300) : (130, 260)
            let minWidth = min(space.width, slot.min * CGFloat(trayColumns))
            let maxWidth = min(space.width, slot.max * CGFloat(trayColumns))
            let minHeight = min(
                FoundSetsGridView.height(forWidth: minWidth, total: trayTotal, columns: trayColumns, compact: compactTray),
                room * 0.3
            )
            metrics = boardMetrics(for: CGSize(width: space.width, height: room - minHeight), cardCount: cardCount)
            let board = reservedBoardSize(metrics, cardCount: cardCount)
            // The tray grows into whatever height the board leaves.
            let fitting = trayWidth(fitting: room - board.height, total: trayTotal, columns: trayColumns, compact: compactTray)
            let width = max(0, min(fitting, maxWidth, max(board.width, minWidth)))
            traySize = CGSize(
                width: width,
                height: FoundSetsGridView.height(forWidth: width, total: trayTotal, columns: trayColumns, compact: compactTray)
            )
        } else {
            metrics = boardMetrics(for: CGSize(width: space.width, height: room), cardCount: cardCount)
        }

        let board = reservedBoardSize(metrics, cardCount: cardCount)
        let groupHeight = space.hud + space.gap + board.height + (trayTotal == nil ? 0 : space.gap + traySize.height) + below
        let midX = space.size.width / 2
        var y = max(space.marginY, (space.size.height - groupHeight) / 2)

        var layout = PadGameplayLayout(metrics: metrics)
        let hudWidth = min(space.width, max(board.width, traySize.width, inline ? inlineMinimum : 320))
        layout.hud = CGRect(x: midX - hudWidth / 2, y: y, width: hudWidth, height: space.hud)
        if layout.hud.minY < space.controls.height, layout.hud.minX < space.controls.width {
            let shift = min(space.controls.width - layout.hud.minX, hudWidth / 3)
            layout.hud.origin.x += shift
            layout.hud.size.width -= shift
        }
        y += space.hud + space.gap
        layout.board = CGRect(x: midX - board.width / 2, y: y, width: board.width, height: board.height)
        y += board.height

        if trayTotal != nil {
            y += space.gap
            layout.tray = CGRect(x: midX - traySize.width / 2, y: y, width: traySize.width, height: traySize.height)
            y += traySize.height
        }
        layout.trayColumns = trayColumns
        layout.compactTray = compactTray

        if inline {
            let x = layout.hud.maxX - space.icon - 2 - space.switcher.width
            layout.switcher = CGRect(origin: CGPoint(x: x, y: layout.hud.midY - space.switcher.height / 2), size: space.switcher)
            layout.switcherReserve = space.switcher.width
        } else {
            layout.switcher = CGRect(
                origin: CGPoint(x: midX - space.switcher.width / 2, y: y + switcherGap),
                size: space.switcher
            )
        }
        return layout
    }

    private static func sideBySide(_ space: Space, cardCount: Int, trayTotal: Int, canvas: CanvasClass) -> PadGameplayLayout {
        let rail = clamp((space.size.width * 0.22).rounded(), canvas == .roomy ? 230 : 200, 320)
        let gap = (space.gap * 1.25).rounded()
        let metrics = boardMetrics(for: CGSize(width: space.width - rail - gap, height: space.height), cardCount: cardCount)
        let board = reservedBoardSize(metrics, cardCount: cardCount)

        let railGap = min(space.gap, 16)
        let chrome = space.hud + space.switcher.height + railGap * 2
        let trayRoom = max(0, space.height - chrome)
        let columns = trayRoom >= 400 ? 1 : 2
        let compact = columns > 1
        let trayWidth = min(rail, trayWidth(fitting: trayRoom, total: trayTotal, columns: columns, compact: compact))
        let trayHeight = FoundSetsGridView.height(forWidth: trayWidth, total: trayTotal, columns: columns, compact: compact)
        let railHeight = min(space.height, max(board.height, chrome + trayHeight))

        let left = max(space.marginX, (space.size.width - board.width - gap - rail) / 2)
        let top = (space.size.height - board.height) / 2

        var layout = PadGameplayLayout(metrics: metrics)
        layout.isSideBySide = true
        layout.board = CGRect(origin: CGPoint(x: left, y: top), size: board)
        let railX = left + board.width + gap
        let railTop = (space.size.height - railHeight) / 2
        layout.hud = CGRect(x: railX, y: railTop, width: rail, height: space.hud)
        layout.switcher = CGRect(
            origin: CGPoint(x: railX + (rail - space.switcher.width) / 2, y: railTop + railHeight - space.switcher.height),
            size: space.switcher
        )
        let trayMidY = (layout.hud.maxY + layout.switcher.minY) / 2
        layout.tray = CGRect(x: railX + (rail - trayWidth) / 2, y: trayMidY - trayHeight / 2, width: trayWidth, height: trayHeight)
        layout.trayColumns = columns
        layout.compactTray = compact
        return layout
    }

    // MARK: Helpers

    /// The widest tray that is no taller than `height`. Tray height grows linearly with width.
    static func trayWidth(fitting height: CGFloat, total: Int, columns: Int, compact: Bool) -> CGFloat {
        let low = FoundSetsGridView.height(forWidth: 400, total: total, columns: columns, compact: compact)
        let high = FoundSetsGridView.height(forWidth: 800, total: total, columns: columns, compact: compact)
        guard high > low else { return 0 }
        return max(0, floor(400 + (height - low) * 400 / (high - low)))
    }

    private static func fittedCardWidth(width: CGFloat, height: CGFloat, columns: Int, rows: Int, spacing: CGFloat) -> CGFloat {
        let byWidth = (width - spacing * CGFloat(columns - 1)) / CGFloat(columns)
        let byHeight = (height - spacing * CGFloat(rows - 1)) / CGFloat(rows) * CardFaceView.aspectRatio
        return max(0, min(byWidth, byHeight, maxCardWidth))
    }

    private static func rowCount(_ count: Int, _ columns: Int) -> Int {
        max(1, (count + columns - 1) / columns)
    }

    private static func span(_ length: CGFloat, _ count: Int, _ spacing: CGFloat) -> CGFloat {
        length * CGFloat(count) + spacing * CGFloat(max(0, count - 1))
    }

    static func clamp(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
        min(max(value, low), high)
    }

    /// The corner the iPadOS 26 window controls cover when the app is windowed.
    static func windowControls(in proxy: GeometryProxy) -> CGSize {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            return proxy.containerCornerInsets.topLeading
        }
        #endif
        return .zero
    }
}

extension View {
    /// Places a view at a frame inside a top-leading aligned container.
    func placed(in frame: CGRect) -> some View {
        self
            .frame(width: max(0, frame.width), height: max(0, frame.height))
            .offset(x: frame.minX, y: frame.minY)
    }
}

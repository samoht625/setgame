import SwiftUI

/// A mode-specific entry in the gameplay menu, such as Leaderboard or Pause.
struct GameplayMenuAction: Identifiable {
    let title: String
    let systemImage: String
    let perform: () -> Void

    var id: String { title }
}

/// Found-sets tray shown beside or below the board during Classic Puzzle play.
struct GameplayTray {
    let found: [PuzzleClaim]
    let total: Int
}

/// Pure sizing for the focused gameplay screen.
enum FocusedGameplayLayout {
    static func hudHeight(on canvas: CanvasClass) -> CGFloat {
        canvas == .roomy ? 48 : 36
    }

    static func switcherHeight(on canvas: CanvasClass) -> CGFloat {
        canvas == .roomy ? 44 : 32
    }

    /// Width of one tappable icon in the HUD menu and the mode switcher.
    static func iconWidth(on canvas: CanvasClass) -> CGFloat {
        canvas == .roomy ? 52 : 40
    }

    static func horizontalInset(for size: CGSize) -> CGFloat {
        size.width >= 560 ? 10 : 6
    }

    static func contentWidth(for size: CGSize, hasTray: Bool) -> CGFloat {
        min(max(0, size.width - horizontalInset(for: size) * 2), hasTray ? 1160 : 1200)
    }

    static func trayWidth(for contentWidth: CGFloat) -> CGFloat {
        contentWidth >= 540 ? min(contentWidth * 0.78, 600) : contentWidth * 0.9
    }

    static func railWidth(from base: CGFloat, on canvas: CanvasClass) -> CGFloat {
        max(canvas == .roomy ? 220 : 172, base - 28)
    }

    /// Height reserved for the board, holding at least the baseline rows so the
    /// tray stays put as cards leave the board.
    static func reservedBoardHeight(_ metrics: CardBoardMetrics) -> CGFloat {
        guard metrics.cardWidth > 0 else { return 0 }
        let rows = max(metrics.rows, metrics.columns == 3 ? 4 : 3)
        return metrics.cardHeight * CGFloat(rows) + metrics.spacing * CGFloat(rows - 1)
    }

    static func setsProgress(found: Int, total: Int) -> String {
        "\(found)/\(total)"
    }

    static func dealProgress(remaining: Int, sets: Int) -> String {
        "\(remaining) left · \(sets) \(sets == 1 ? "set" : "sets")"
    }
}

/// Hides the navigation bar and tab bar while a round is active and brings them
/// back smoothly when the round ends.
private struct FocusedGameplayChrome: ViewModifier {
    let isActive: Bool
    let hidesTabBar: Bool

    func body(content: Content) -> some View {
        content
            .toolbar(isActive ? .hidden : .automatic, for: .navigationBar)
            .toolbar(isActive && hidesTabBar ? .hidden : .automatic, for: .tabBar)
            .animation(.easeInOut(duration: 0.28), value: isActive)
    }
}

extension View {
    func focusedGameplayChrome(isActive: Bool, hidesTabBar: Bool = true) -> some View {
        modifier(FocusedGameplayChrome(isActive: isActive, hidesTabBar: hidesTabBar))
    }
}

/// Active-round screen shared by every mode: one minimal HUD line, the largest
/// board that fits, an optional found-sets tray, and a quiet mode switcher.
struct FocusedGameplayView: View {
    let title: String
    let elapsedMs: Int
    let progress: String
    let progressLabel: String
    let board: CardBoardView
    let tray: GameplayTray?
    let actions: [GameplayMenuAction]
    /// Set for archived days, which are played inside the Archive sheet.
    let onExitArchive: (() -> Void)?

    @Environment(AppState.self) private var appState
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.canvasClass) private var canvas
    @Environment(\.usesPadLayout) private var usesPadLayout
    @Environment(\.gameplayTab) private var gameplayTab

    @State private var hasInteracted = false
    @State private var hapticsWarm = false
    @State private var showingLocalHelp = false
    @State private var showingLocalSettings = false
    @State private var showsKeyHints = false
    @State private var isHoveringSwitcher = false

    init(
        title: String,
        elapsedMs: Int,
        progress: String,
        progressLabel: String? = nil,
        board: CardBoardView,
        tray: GameplayTray? = nil,
        actions: [GameplayMenuAction] = [],
        onExitArchive: (() -> Void)? = nil
    ) {
        self.title = title
        self.elapsedMs = elapsedMs
        self.progress = progress
        self.progressLabel = progressLabel ?? progress
        self.board = board
        self.tray = tray
        self.actions = actions
        self.onExitArchive = onExitArchive
    }

    var body: some View {
        GeometryReader { proxy in
            let mode = CardBoardLayout.presentationMode(for: proxy.size, horizontalSizeClass: horizontalSizeClass)

            if usesPadLayout {
                padLayout(proxy)
            } else if let tray, case .sideBySide(let railWidth, let columns) = mode {
                sideBySide(size: proxy.size, tray: tray, railWidth: railWidth, columns: columns)
            } else {
                stacked(size: proxy.size, mode: mode)
            }
        }
        .padIgnoresKeyboard()
        .onAppear {
            setHapticsWarm(appState.hapticsEnabled)
        }
        .onDisappear {
            setHapticsWarm(false)
        }
        .onChange(of: appState.hapticsEnabled) { _, enabled in
            setHapticsWarm(enabled)
        }
        .sheet(isPresented: $showingLocalHelp) {
            HowToPlaySheet()
        }
        .sheet(isPresented: $showingLocalSettings) {
            SettingsView()
        }
    }

    private func setHapticsWarm(_ warm: Bool) {
        guard warm != hapticsWarm else { return }
        hapticsWarm = warm
        FeedbackEngine.shared.setGameplayActive(warm)
    }

    private var hudHeight: CGFloat {
        usesPadLayout ? PadGameplayLayout.hudHeight(on: canvas) : FocusedGameplayLayout.hudHeight(on: canvas)
    }
    private var switcherHeight: CGFloat {
        usesPadLayout ? PadGameplayLayout.switcherHeight(on: canvas) : FocusedGameplayLayout.switcherHeight(on: canvas)
    }
    private var iconWidth: CGFloat {
        usesPadLayout ? PadGameplayLayout.iconWidth(on: canvas) : FocusedGameplayLayout.iconWidth(on: canvas)
    }

    // MARK: - iPad

    /// One set of views for every arrangement, so rotating or resizing the
    /// window only moves them.
    private func padLayout(_ proxy: GeometryProxy) -> some View {
        let layout = PadGameplayLayout.make(
            size: proxy.size,
            cardCount: board.cards.count,
            trayTotal: tray?.total,
            canvas: canvas,
            windowControls: PadGameplayLayout.windowControls(in: proxy)
        )
        var cards = boardView(container: layout.board.size)
        cards.padMetrics = layout.metrics
        cards.showsKeyHints = showsKeyHints
        let isFrontmost = onExitArchive != nil
            ? !showingLocalHelp && !showingLocalSettings
            : !appState.isPresentingSheet && (gameplayTab == nil || gameplayTab == appState.selectedTab)

        return ZStack(alignment: .topLeading) {
            Color.clear

            hud(inlineSwitcher: false, compact: true, reserve: layout.switcherReserve)
                .placed(in: layout.hud)

            cards
                .placed(in: layout.board)

            if let tray {
                FoundSetsGridView(found: tray.found, total: tray.total, columns: layout.trayColumns, compact: layout.compactTray)
                    .placed(in: layout.tray)
            }

            modeSwitcher
                .placed(in: layout.switcher)

            PadCardShortcuts(
                cards: board.cards,
                columns: layout.metrics.columns,
                selected: board.selectedCards,
                isEnabled: isFrontmost && !board.isInteractionLocked,
                inSheet: onExitArchive != nil,
                onCard: { card in
                    showsKeyHints = true
                    cards.onCardTap(card)
                },
                onEscape: {
                    if board.selectedCards.isEmpty { showsKeyHints = false }
                }
            )
        }
        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
    }

    // MARK: - Layouts

    private func stacked(size: CGSize, mode: BoardPresentationMode) -> some View {
        let isWide = size.width >= 560
        let isShort = size.height < 420
        let isLandscape = size.width > size.height
        let inlineSwitcher = tray == nil && (isLandscape || isShort)
        let contentWidth = FocusedGameplayLayout.contentWidth(for: size, hasTray: tray != nil)
        let gap: CGFloat = isShort ? 6 : (isWide ? 16 : 12)
        let edge: CGFloat = isShort ? 2 : 6

        let columns: Int = {
            if case .stacked(let cols) = mode { return cols }
            return isWide ? 3 : 2
        }()
        let compactTray = isShort
        let trayWidth = FocusedGameplayLayout.trayWidth(for: contentWidth)
        let trayHeight = tray.map {
            FoundSetsGridView.height(forWidth: trayWidth, total: $0.total, columns: columns, compact: compactTray)
        } ?? 0

        let chromeHeight = hudHeight + (inlineSwitcher ? 0 : switcherHeight) + edge * 2
        let boardContainer = CGSize(
            width: contentWidth,
            height: max(0, size.height - chromeHeight - trayHeight - gap * (tray == nil ? 2 : 3))
        )
        let metrics = CardBoardLayout.metrics(
            for: boardContainer,
            cardCount: max(board.cards.count, 1),
            horizontalSizeClass: horizontalSizeClass
        )
        let boardHeight = min(boardContainer.height, FocusedGameplayLayout.reservedBoardHeight(metrics))

        return VStack(spacing: 0) {
            hud(inlineSwitcher: inlineSwitcher)
                .frame(width: contentWidth, height: hudHeight)

            Spacer(minLength: gap)

            VStack(spacing: gap) {
                boardView(container: boardContainer)
                    .frame(width: contentWidth, height: boardHeight)

                if let tray {
                    FoundSetsGridView(found: tray.found, total: tray.total, columns: columns, compact: compactTray)
                        .frame(width: trayWidth, height: trayHeight)
                }
            }

            Spacer(minLength: gap)

            if !inlineSwitcher {
                modeSwitcher
                    .frame(width: contentWidth, height: switcherHeight)
            }
        }
        .padding(.vertical, edge)
        .frame(width: size.width, height: size.height)
    }

    private func sideBySide(size: CGSize, tray: GameplayTray, railWidth base: CGFloat, columns: Int) -> some View {
        let isSpacious = size.width >= 820
        let isCompactRail = columns > 1
        let inset = FocusedGameplayLayout.horizontalInset(for: size)
        let verticalInset: CGFloat = size.height >= 440 ? 10 : 6
        let gap: CGFloat = isSpacious ? 16 : 10
        let railWidth = FocusedGameplayLayout.railWidth(from: base, on: canvas)
        let railGap: CGFloat = isCompactRail ? 6 : 12
        let availableHeight = max(0, size.height - verticalInset * 2)

        let boardContainer = CGSize(
            width: max(0, size.width - inset * 2 - gap - railWidth),
            height: availableHeight
        )
        let metrics = CardBoardLayout.metrics(
            for: boardContainer,
            cardCount: max(board.cards.count, 1),
            horizontalSizeClass: horizontalSizeClass
        )

        let trayRoom = max(0, availableHeight - hudHeight - switcherHeight - railGap * 2)
        let naturalTrayHeight = FoundSetsGridView.height(
            forWidth: railWidth, total: tray.total, columns: columns, compact: isCompactRail
        )
        let trayWidth = naturalTrayHeight > trayRoom && naturalTrayHeight > 0
            ? max(0, railWidth * trayRoom / naturalTrayHeight - 2)
            : railWidth
        let railHeight = min(
            availableHeight,
            max(
                FocusedGameplayLayout.reservedBoardHeight(metrics),
                min(naturalTrayHeight, trayRoom) + hudHeight + switcherHeight + railGap * 2
            )
        )

        return HStack(alignment: .center, spacing: gap) {
            boardView(container: boardContainer)
                .frame(width: metrics.boardWidth, height: availableHeight)

            VStack(spacing: 0) {
                hud(inlineSwitcher: false, compact: true)
                    .frame(height: hudHeight)

                Spacer(minLength: railGap)

                FoundSetsGridView(found: tray.found, total: tray.total, columns: columns, compact: isCompactRail)
                    .frame(width: trayWidth)

                Spacer(minLength: railGap)

                modeSwitcher
                    .frame(height: switcherHeight)
            }
            .frame(width: railWidth, height: railHeight)
        }
        .frame(width: size.width, height: size.height)
    }

    private func boardView(container: CGSize) -> CardBoardView {
        let onTap = board.onCardTap
        var view = CardBoardView(
            cards: board.cards,
            selectedCards: board.selectedCards,
            rejectedCards: board.rejectedCards,
            completedCards: board.completedCards,
            foundCards: board.foundCards,
            isInteractionLocked: board.isInteractionLocked,
            showPlaceholders: board.showPlaceholders,
            onCardTap: { cardId in
                if !hasInteracted {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.4)) {
                        hasInteracted = true
                    }
                }
                onTap(cardId)
            }
        )
        view.layoutContainer = container
        return view
    }

    // MARK: - HUD

    private func hud(inlineSwitcher: Bool, compact: Bool = false, reserve: CGFloat = 0) -> some View {
        HStack(spacing: compact ? 6 : 10) {
            if let onExitArchive {
                Button(action: onExitArchive) {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(SetDailyTheme.secondaryText)
                        .frame(width: iconWidth - 12, height: hudHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padHover(Circle())
                .accessibilityLabel("Stop Practice")
            }

            HStack(alignment: .firstTextBaseline, spacing: canvas == .roomy ? 12 : 8) {
                Text(TimeFormatting.formatTime(elapsedMs))
                    .font(TypeScale.hudTimer(on: canvas))
                    .foregroundStyle(SetDailyTheme.primaryText)
                    .lineLimit(1)
                    .fixedSize()
                    .accessibilityLabel("Time \(TimeFormatting.formatTime(elapsedMs))")

                Text(progress)
                    .font(TypeScale.hudProgress(on: canvas))
                    .foregroundStyle(SetDailyTheme.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .accessibilityLabel(progressLabel)
            }

            Spacer(minLength: 4)

            if inlineSwitcher {
                modeSwitcher
            }

            if reserve > 0 {
                Color.clear.frame(width: reserve, height: 1)
            }

            menu
        }
        .padding(.leading, compact || onExitArchive != nil ? 0 : 10)
        .padding(.trailing, compact ? 0 : 2)
        // The HUD line has a fixed height, so its text stops growing before it outgrows it.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var menu: some View {
        Menu {
            Section(title) {
                ForEach(actions) { action in
                    Button(action: action.perform) {
                        Label(action.title, systemImage: action.systemImage)
                    }
                }
            }

            Section {
                if onExitArchive == nil {
                    Button {
                        appState.showingArchiveSheet = true
                    } label: {
                        Label("Archive", systemImage: AppTab.archiveSystemImage)
                    }
                }
                Button {
                    if onExitArchive == nil {
                        appState.showingHowToPlay = true
                    } else {
                        showingLocalHelp = true
                    }
                } label: {
                    Label("How to Play", systemImage: "questionmark.circle")
                }
                Button {
                    if onExitArchive == nil {
                        appState.showingSettingsSheet = true
                    } else {
                        showingLocalSettings = true
                    }
                } label: {
                    Label("Settings", systemImage: AppTab.settingsSystemImage)
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.semibold))
                .foregroundStyle(SetDailyTheme.secondaryText)
                .opacity(hasInteracted ? 0.4 : 0.6)
                .frame(width: iconWidth - 4, height: hudHeight)
                .contentShape(Rectangle())
        }
        .tint(SetDailyTheme.secondaryText)
        .padHover(Circle())
        .accessibilityLabel("Game menu")
    }

    private var modeSwitcher: some View {
        HStack(spacing: 4) {
            ForEach(AppTab.allCases) { tab in
                let selected = onExitArchive == nil && appState.selectedTab == tab
                Button {
                    if onExitArchive != nil {
                        appState.showingArchiveSheet = false
                    }
                    appState.selectedTab = tab
                } label: {
                    Image(systemName: tab.systemImage(selected: selected))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(selected ? SetDailyTheme.setPurple : SetDailyTheme.secondaryText)
                        .frame(width: iconWidth, height: switcherHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padHover(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .opacity(hasInteracted && !isHoveringSwitcher ? 0.4 : 0.75)
        .onHover { if usesPadLayout { isHoveringSwitcher = $0 } }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

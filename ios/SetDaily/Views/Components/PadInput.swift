import SwiftUI
import UIKit

/// Hardware keyboard keys for the cards on the board, laid out like the grid.
enum PadCardKeys {
    private static let rows: [[Character]] = ["123456", "qwerty", "asdfgh", "zxcvbn", "uiop[]", "hjkl;'"].map(Array.init)

    /// The key for the card at `index` in a grid `columns` wide.
    static func key(at index: Int, columns: Int) -> Character? {
        guard index >= 0, columns > 0, columns <= 6 else { return nil }
        let row = index / columns
        guard row < rows.count else { return nil }
        return rows[row][index % columns]
    }
}

/// Menu bar and keyboard commands for moving around the app with a hardware keyboard.
struct PadCommands: Commands {
    let appState: AppState

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { present(\.showingSettingsSheet) }
                .keyboardShortcut(",", modifiers: .command)
        }
        CommandMenu("Game") {
            Button(AppTab.puzzle.title) { select(.puzzle) }
                .keyboardShortcut("1", modifiers: .command)
            Button(AppTab.daily.title) { select(.daily) }
                .keyboardShortcut("2", modifiers: .command)
            Button(AppTab.practice.title) { select(.practice) }
                .keyboardShortcut("3", modifiers: .command)
            Divider()
            Button("Archive") { present(\.showingArchiveSheet) }
                .keyboardShortcut("a", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .help) {
            Button("How to Play") { present(\.showingHowToPlay) }
                .keyboardShortcut("/", modifiers: .command)
        }
    }

    private func select(_ tab: AppTab) {
        let appState = appState
        Task { @MainActor in
            appState.showingArchiveSheet = false
            appState.showingSettingsSheet = false
            appState.showingHowToPlay = false
            appState.selectedTab = tab
        }
    }

    private func present(_ sheet: ReferenceWritableKeyPath<AppState, Bool>) {
        let appState = appState
        Task { @MainActor in
            guard !appState.isPresentingSheet else { return }
            appState[keyPath: sheet] = true
        }
    }
}

extension AppState {
    var isPresentingSheet: Bool {
        showingArchiveSheet || showingSettingsSheet || showingHowToPlay || showingFeedbackSheet || showingSignInSheet
    }
}

private struct GameplayTabKey: EnvironmentKey {
    static let defaultValue: AppTab? = nil
}

extension EnvironmentValues {
    /// The tab a screen lives in, so only the visible tab answers the keyboard.
    var gameplayTab: AppTab? {
        get { self[GameplayTabKey.self] }
        set { self[GameplayTabKey.self] = newValue }
    }
}

/// Adds a keyboard shortcut on iPad while the screen holding it is in front.
private struct PadShortcut: ViewModifier {
    let key: KeyEquivalent
    let modifiers: EventModifiers
    let inSheet: Bool

    @Environment(\.usesPadLayout) private var usesPadLayout
    @Environment(\.gameplayTab) private var tab
    @Environment(AppState.self) private var appState: AppState?

    private var isActive: Bool {
        guard usesPadLayout else { return false }
        if inSheet { return true }
        guard let appState else { return true }
        return !appState.isPresentingSheet && (tab == nil || tab == appState.selectedTab)
    }

    func body(content: Content) -> some View {
        content.keyboardShortcut(isActive ? KeyboardShortcut(key, modifiers: modifiers) : nil)
    }
}

extension View {
    /// Binds a hardware key to this button on iPad.
    func padShortcut(_ key: KeyEquivalent, modifiers: EventModifiers = [], inSheet: Bool = false) -> some View {
        modifier(PadShortcut(key: key, modifiers: modifiers, inSheet: inSheet))
    }

    /// Closes a sheet with Escape on iPad.
    func padDismissShortcut() -> some View {
        padShortcut(.escape, inSheet: true)
    }

    /// Pointer and Apple Pencil hover feedback for plain buttons on iPad.
    @ViewBuilder
    func padHover<S: Shape>(_ shape: S) -> some View {
        if PadDevice.isPad {
            self.contentShape(.hoverEffect, shape).hoverEffect(.highlight)
        } else {
            self
        }
    }
}

/// Invisible buttons that turn key presses into card taps.
struct PadCardShortcuts: View {
    let cards: [Int]
    let columns: Int
    let selected: [Int]
    let isEnabled: Bool
    var inSheet = false
    let onCard: (Int) -> Void
    let onEscape: () -> Void

    /// SwiftUI can run the action a shortcut button was first given, so the
    /// actions read the board from here instead of capturing it.
    private final class Latest {
        var cards: [Int] = []
        var selected: [Int] = []
        var onCard: (Int) -> Void = { _ in }
        var onEscape: () -> Void = {}
    }

    @State private var latest = Latest()

    var body: some View {
        let latest = latest
        latest.cards = cards
        latest.selected = selected
        latest.onCard = onCard
        latest.onEscape = onEscape

        return ZStack {
            ForEach(cards.indices, id: \.self) { index in
                if let key = PadCardKeys.key(at: index, columns: columns) {
                    Button("Card \(index + 1)") {
                        if latest.cards.indices.contains(index) { latest.onCard(latest.cards[index]) }
                    }
                    .keyboardShortcut(KeyEquivalent(key), modifiers: [])
                }
            }
            let clear = {
                latest.selected.forEach(latest.onCard)
                latest.onEscape()
            }
            if inSheet {
                SheetEscapeKey(isEnabled: isEnabled, action: clear)
            } else {
                Button("Clear Selection", action: clear)
                    .keyboardShortcut(.escape, modifiers: [])
            }
        }
        .disabled(!isEnabled)
        .frame(width: 0, height: 0)
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityRepresentation { Color.clear.accessibilityHidden(true) }
    }
}

/// Takes Escape ahead of the system, which would otherwise close the sheet
/// the game is played in.
private struct SheetEscapeKey: UIViewRepresentable {
    let isEnabled: Bool
    let action: () -> Void

    final class KeyView: UIView {
        var isEnabled = false
        var action: () -> Void = {}

        override var canBecomeFirstResponder: Bool { true }

        override var keyCommands: [UIKeyCommand]? {
            guard isEnabled else { return nil }
            let command = UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(escape))
            command.wantsPriorityOverSystemBehavior = true
            return [command]
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            claimKeys()
        }

        func claimKeys() {
            guard isEnabled, window != nil, !isFirstResponder else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isEnabled, self.window != nil else { return }
                self.becomeFirstResponder()
            }
        }

        @objc private func escape() { action() }
    }

    func makeUIView(context: Context) -> KeyView { KeyView() }

    func updateUIView(_ view: KeyView, context: Context) {
        view.isEnabled = isEnabled
        view.action = action
        view.claimKeys()
    }
}

/// A sheet that takes nearly the whole iPad window, for boards played or
/// replayed inside it.
@available(iOS 18.0, *)
private struct PadSheetSizing: PresentationSizing {
    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        ProposedViewSize(width: 1600, height: 1600)
    }
}

extension View {
    /// Page-sized sheet that fills most of an iPad window.
    @ViewBuilder
    func boardSheet() -> some View {
        if #available(iOS 18.0, *) {
            if PadDevice.isPad {
                self.presentationSizing(PadSheetSizing())
            } else {
                self.pageSizedSheet()
            }
        } else {
            self
        }
    }

    /// Keeps the on-screen keyboard of an alert from reflowing the screen behind it.
    @ViewBuilder
    func padIgnoresKeyboard() -> some View {
        if PadDevice.isPad {
            self.ignoresSafeArea(.keyboard)
        } else {
            self
        }
    }
}

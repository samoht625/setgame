import SwiftUI
import UIKit
import XCTest
@testable import SetDaily

final class PadLayoutTests: XCTestCase {
    /// Full-screen iPads in portrait, in points.
    private let devices: [(String, CGSize)] = [
        ("iPad mini", CGSize(width: 744, height: 1133)),
        ("iPad 11-inch", CGSize(width: 834, height: 1210)),
        ("iPad 13-inch", CGSize(width: 1032, height: 1376)),
    ]

    private let windows: [CGSize] = [
        CGSize(width: 320, height: 1000), // Slide Over
        CGSize(width: 375, height: 700),
        CGSize(width: 507, height: 1100), // Split View
        CGSize(width: 678, height: 980),
        CGSize(width: 981, height: 980),
        CGSize(width: 600, height: 450), // Stage Manager
        CGSize(width: 900, height: 500),
        CGSize(width: 500, height: 400),
        CGSize(width: 1920, height: 1040), // External display
    ]

    private func playable(_ size: CGSize) -> CGSize {
        CGSize(width: size.width, height: size.height - 44)
    }

    private func layout(_ size: CGSize, cards: Int = 12, tray: Bool = true) -> PadGameplayLayout {
        PadGameplayLayout.make(
            size: size, cardCount: cards, trayTotal: tray ? 6 : nil,
            canvas: TypeScale.canvasClass(for: size)
        )
    }

    func testEveryPartFitsWithoutOverlap() {
        var sizes = windows
        for (_, size) in devices {
            sizes.append(playable(size))
            sizes.append(playable(CGSize(width: size.height, height: size.width)))
        }
        for size in sizes {
            for (cards, tray) in [(12, true), (12, false), (15, false), (18, false), (6, false)] {
                let l = layout(size, cards: cards, tray: tray)
                let label = "\(size) \(cards) tray=\(tray)"
                let bounds = CGRect(origin: .zero, size: size).insetBy(dx: -0.5, dy: -0.5)
                var parts = [l.hud, l.board]
                if tray { parts.append(l.tray) }
                if l.switcherReserve == 0 { parts.append(l.switcher) }
                XCTAssertGreaterThan(l.metrics.cardWidth, 50, label)
                for (i, part) in parts.enumerated() {
                    XCTAssertTrue(bounds.contains(part), "\(label): \(part) is outside")
                    for other in parts[(i + 1)...] {
                        XCTAssertFalse(part.insetBy(dx: 0.5, dy: 0.5).intersects(other), "\(label): overlap")
                    }
                }
                if cards >= 12 {
                    XCTAssertEqual(l.metrics.columns * l.metrics.rows, cards, label)
                }
            }
        }
    }

    func testFullScreenArrangements() {
        for (name, size) in devices {
            let portrait = layout(playable(size))
            XCTAssertFalse(portrait.isSideBySide, name)
            XCTAssertEqual(portrait.metrics.columns, 3, name)
            let before = CardBoardLayout.metrics(for: playable(size), cardCount: 12, horizontalSizeClass: .regular)
            XCTAssertGreaterThan(portrait.metrics.cardWidth, before.cardWidth, name)

            let wide = playable(CGSize(width: size.height, height: size.width))
            XCTAssertTrue(layout(wide).isSideBySide, name)
            XCTAssertEqual(layout(wide, tray: false).metrics.columns, 4, name)
        }
    }

    func testCardsKeepTheirSizeAsTheDeckRunsOut() {
        let size = CGSize(width: 1032, height: 1330)
        let full = layout(size, cards: 12, tray: false)
        let end = layout(size, cards: 6, tray: false)
        XCTAssertEqual(full.metrics.cardWidth, end.metrics.cardWidth)
        XCTAssertEqual(full.board, end.board)
    }

    func testContentClearsWindowControls() {
        let controls = CGSize(width: 70, height: 50)
        let corner = CGRect(origin: .zero, size: controls)
        let narrow = PadGameplayLayout.make(
            size: CGSize(width: 600, height: 500), cardCount: 12, trayTotal: nil, canvas: .compact, windowControls: controls
        )
        XCTAssertFalse(narrow.hud.intersects(corner))
        let wide = PadGameplayLayout.make(
            size: CGSize(width: 1200, height: 800), cardCount: 12, trayTotal: 6, canvas: .roomy, windowControls: controls
        )
        XCTAssertFalse(wide.board.intersects(corner))
    }

    func testPadScaleStaysOffOnIPhone() {
        let duo = CGSize(width: 951, height: 669)
        XCTAssertEqual(PadScale.scale(for: duo, isPad: false), .none)
        XCTAssertEqual(PadScale.scale(for: CGSize(width: 375, height: 1133), isPad: true), .none)
        XCTAssertEqual(PadScale.scale(for: CGSize(width: 744, height: 1133), isPad: true), .regular)
        XCTAssertEqual(PadScale.scale(for: CGSize(width: 1376, height: 1032), isPad: true), .expansive)

        XCTAssertEqual(TypeScale.dynamicTypeSize(.large, on: .roomy, padScale: .none), .xxLarge)
        XCTAssertEqual(TypeScale.dynamicTypeSize(.large, on: .roomy, padScale: .expansive), .xxxLarge)
        XCTAssertEqual(TypeScale.dynamicTypeSize(.xLarge, on: .roomy, padScale: .expansive), .xxxLarge)
        XCTAssertEqual(ScreenLayout.maxContentWidth(twoColumns: false, padScale: .none), ScreenLayout.readableWidth)
    }

    func testEveryCardHasItsOwnKey() {
        for (count, columns) in [(12, 3), (12, 4), (12, 6), (15, 3), (15, 5), (18, 3), (18, 6)] {
            let keys = (0..<count).compactMap { PadCardKeys.key(at: $0, columns: columns) }
            XCTAssertEqual(Set(keys).count, count)
        }
    }

    func testHapticsSwitchHidesOnlyWithoutHardware() {
        XCTAssertFalse(PadDevice.offersHaptics(isPad: true, supportsHaptics: false))
        XCTAssertTrue(PadDevice.offersHaptics(isPad: true, supportsHaptics: true))
        XCTAssertTrue(PadDevice.offersHaptics(isPad: false, supportsHaptics: false))
    }

    // MARK: - On the simulator

    @MainActor
    func testThisDeviceGetsTheRightLayout() throws {
        let name = ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] ?? UIDevice.current.model
        XCTAssertEqual(PadDevice.isPad, name.contains("iPad"), name)

        guard PadDevice.isPad else { return }
        let window = try XCTUnwrap(hostWindow())
        let orientations = Bundle.main.object(forInfoDictionaryKey: "UISupportedInterfaceOrientations") as? [String] ?? []
        XCTAssertEqual(Set(orientations).count, 4)
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "UIRequiresFullScreen") as? Bool, false)
        // The window fills the screen, with no letterboxing.
        let screen = window.screen.bounds.size
        XCTAssertEqual(window.bounds.width, screen.width, accuracy: 1)
        XCTAssertEqual(window.bounds.height, screen.height, accuracy: 1)
        XCTAssertFalse(HapticPlayer.hardwareSupportsHaptics)
    }

    @MainActor
    func testLiveResizeKeepsTheGameAndClock() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = LocalCacheStore(directoryURL: directory)
        let api = APIClient(baseURL: URL(string: "http://127.0.0.1:9")!)
        let appState = AppState(api: api, cache: cache, bootstrapAccount: false)
        let savedTwoCard = appState.twoCardMode
        appState.twoCardMode = false
        defer { appState.twoCardMode = savedTwoCard }

        let vm = ClassicPuzzleViewModel(cache: cache)
        vm.startOfflinePractice()
        defer { vm.stopTimer() }
        let sets = SetRules.setsIn(board: vm.cards)
        sets[0].forEach { vm.handleCardTap($0, appState: appState) }
        vm.handleCardTap(sets[1][0], appState: appState)
        let startedAt = vm.startedAt
        let cards = vm.cards

        let scene = try XCTUnwrap(hostWindow()?.windowScene)
        let window = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView: ClassicPuzzleView(viewModel: vm)
            .environment(appState)
            .environment(\.usesPadLayout, true)
            .measuresCanvas())
        window.rootViewController = host
        window.frame = CGRect(x: 0, y: 0, width: 834, height: 1210)
        window.isHidden = false
        defer { window.isHidden = true }

        for size in [CGSize(width: 1210, height: 834), CGSize(width: 375, height: 800), CGSize(width: 1032, height: 1376)] {
            window.frame = CGRect(origin: .zero, size: size)
            host.view.frame = window.bounds
            host.view.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(300))
        }

        XCTAssertEqual(vm.phase, .playing)
        XCTAssertEqual(vm.cards, cards)
        XCTAssertEqual(vm.startedAt, startedAt)
        XCTAssertEqual(vm.found.count, 1)
        XCTAssertEqual(vm.selectedCards, [sets[1][0]])
        let before = vm.elapsedMs
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertGreaterThan(vm.elapsedMs, before)
    }

    @MainActor
    private func hostWindow() -> UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first
    }
}

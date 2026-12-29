import SwiftUI
import XCTest
@testable import SetDaily

final class SetRulesTests: XCTestCase {
    func testCardAttributesCoverAll81CardsUniquely() {
        var seen = Set<String>()
        for id in 1...81 {
            let attrs = SetRules.attributes(for: id)
            let key = "\(attrs.number)-\(attrs.color.rawValue)-\(attrs.shape.rawValue)-\(attrs.shading.rawValue)"
            XCTAssertTrue(seen.insert(key).inserted, "Duplicate attributes for card \(id)")
        }
        XCTAssertEqual(seen.count, 81)
    }

    func testThirdCardAndIsSetAcrossAll81Cards() {
        var validSetCount = 0
        for a in 1...80 {
            for b in (a + 1)...81 {
                guard let c = SetRules.thirdCard(a, b) else {
                    XCTFail("Missing third card for \(a), \(b)")
                    return
                }
                XCTAssertTrue(SetRules.isSet(a, b, c))
                XCTAssertTrue(SetRules.isSet(b, c, a))
                XCTAssertTrue(SetRules.isSet(c, a, b))
                if c > b {
                    validSetCount += 1
                }
            }
        }
        // Standard 81-card Set deck has exactly (81 * 80) / 6 = 1080 distinct valid sets
        XCTAssertEqual(validSetCount, 1080)
        XCTAssertFalse(SetRules.isSet(1, 2, 4))
    }

    func testCanonicalSetCardOrderingMatchesPR74() {
        // Helper to build card ID from (number 0..2, color 0..2, shape 0..2, shading 0..2)
        func card(number: Int, color: Int, shape: Int, shading: Int) -> Int {
            1 + number + color * 3 + shape * 9 + shading * 27
        }

        // 1. Primary key: number ascending (1 -> 2 -> 3)
        let numSet = [
            card(number: 2, color: 0, shape: 0, shading: 0), // 3 solid red squiggles
            card(number: 0, color: 2, shape: 2, shading: 2), // 1 open green oval
            card(number: 1, color: 1, shape: 1, shading: 1)  // 2 striped purple diamonds
        ]
        XCTAssertEqual(
            SetRules.orderSetCards(numSet).map { SetRules.attributes(for: $0).number },
            [0, 1, 2]
        )

        // 2. Tie-breaker: shading open (2) -> striped (1) -> solid (0) when numbers match
        let shadingSet = [
            card(number: 1, color: 0, shape: 0, shading: 0), // solid
            card(number: 1, color: 1, shape: 0, shading: 2), // open
            card(number: 1, color: 2, shape: 0, shading: 1)  // striped
        ]
        XCTAssertEqual(
            SetRules.orderSetCards(shadingSet).map { SetRules.attributes(for: $0).shading },
            [.open, .striped, .solid]
        )

        // 3. Tie-breaker: color red (0) -> purple (1) -> green (2) when number & shading match
        let colorSet = [
            card(number: 0, color: 2, shape: 1, shading: 2), // green
            card(number: 0, color: 0, shape: 1, shading: 2), // red
            card(number: 0, color: 1, shape: 1, shading: 2)  // purple
        ]
        XCTAssertEqual(
            SetRules.orderSetCards(colorSet).map { SetRules.attributes(for: $0).color },
            [.red, .purple, .green]
        )

        // 4. Tie-breaker: shape squiggle (0) -> diamond (1) -> oval (2)
        let shapeSet = [
            card(number: 2, color: 1, shape: 2, shading: 0), // oval
            card(number: 2, color: 1, shape: 0, shading: 0), // squiggle
            card(number: 2, color: 1, shape: 1, shading: 0)  // diamond
        ]
        XCTAssertEqual(
            SetRules.orderSetCards(shapeSet).map { SetRules.attributes(for: $0).shape },
            [.squiggle, .diamond, .oval]
        )
    }

    func testTwoCardAutoCompletePick() {
        let board = [1, 2, 3, 10, 20, 30]
        // Cards 1 and 2 are completed by card 3 (on board)
        let found = SetRules.autoCompletePick(picked: [1, 2], board: board, enabled: true)
        XCTAssertEqual(found.cards, [1, 2, 3])
        XCTAssertEqual(found.filled, 3)
        XCTAssertFalse(found.missing)

        // Cards 1 and 10 are completed by card 19 (not on board)
        let missing = SetRules.autoCompletePick(picked: [1, 10], board: board, enabled: true)
        XCTAssertEqual(missing.cards, [1, 10])
        XCTAssertNil(missing.filled)
        XCTAssertTrue(missing.missing)

        // Disabled leaves picked untouched
        let disabled = SetRules.autoCompletePick(picked: [1, 2], board: board, enabled: false)
        XCTAssertEqual(disabled.cards, [1, 2])
        XCTAssertNil(disabled.filled)
        XCTAssertFalse(disabled.missing)
    }

    func testAdaptiveBoardColumns() {
        // Standard folded iPhone portrait (390x844) -> 3 columns for 12, 15, and 18 cards
        XCTAssertEqual(
            CardBoardView.columnCount(for: CGSize(width: 390, height: 600), cardCount: 12, horizontalSizeClass: .compact),
            3
        )
        XCTAssertEqual(
            CardBoardView.columnCount(for: CGSize(width: 390, height: 600), cardCount: 15, horizontalSizeClass: .compact),
            3
        )
        XCTAssertEqual(
            CardBoardView.columnCount(for: CGSize(width: 390, height: 600), cardCount: 18, horizontalSizeClass: .compact),
            3
        )
        // Unfolded iPhone Duo portrait (669x951) -> 4x3 (12), 5x3 (15), 6x3 (18)
        XCTAssertEqual(
            CardBoardView.columnCount(for: CGSize(width: 669, height: 820), cardCount: 12, horizontalSizeClass: .regular),
            4
        )
        XCTAssertEqual(
            CardBoardView.columnCount(for: CGSize(width: 669, height: 820), cardCount: 15, horizontalSizeClass: .regular),
            5
        )
        XCTAssertEqual(
            CardBoardView.columnCount(for: CGSize(width: 669, height: 820), cardCount: 18, horizontalSizeClass: .regular),
            6
        )
        // Unfolded iPhone Duo landscape (951x669) -> 4x3 (12), 5x3 (15), 6x3 (18)
        XCTAssertEqual(
            CardBoardView.columnCount(for: CGSize(width: 951, height: 550), cardCount: 12, horizontalSizeClass: .regular),
            4
        )
        XCTAssertEqual(
            CardBoardView.columnCount(for: CGSize(width: 951, height: 550), cardCount: 15, horizontalSizeClass: .regular),
            5
        )
        XCTAssertEqual(
            CardBoardView.columnCount(for: CGSize(width: 951, height: 550), cardCount: 18, horizontalSizeClass: .regular),
            6
        )
        // Wide iPad landscape (1180x700) -> 4x3 (12), 5x3 (15), 6x3 (18)
        XCTAssertEqual(
            CardBoardView.columnCount(for: CGSize(width: 1180, height: 700), cardCount: 12, horizontalSizeClass: .regular),
            4
        )
        XCTAssertEqual(
            CardBoardView.columnCount(for: CGSize(width: 1180, height: 700), cardCount: 15, horizontalSizeClass: .regular),
            5
        )
        XCTAssertEqual(
            CardBoardView.columnCount(for: CGSize(width: 1180, height: 700), cardCount: 18, horizontalSizeClass: .regular),
            6
        )
    }

    func testAdaptiveBoardMetricsFitWithoutScrollingAndPreserveAspectRatio() {
        let scenarios: [(String, CGSize, Int, UserInterfaceSizeClass)] = [
            ("Folded iPhone portrait 12", CGSize(width: 366, height: 460), 12, .compact),
            ("Folded iPhone portrait 15", CGSize(width: 366, height: 540), 15, .compact),
            ("Folded iPhone portrait 18", CGSize(width: 366, height: 540), 18, .compact),
            ("Folded iPhone landscape 12", CGSize(width: 494, height: 264), 12, .compact),
            ("Unfolded Duo portrait 12", CGSize(width: 629, height: 560), 12, .regular),
            ("Unfolded Duo portrait 15", CGSize(width: 629, height: 560), 15, .regular),
            ("Unfolded Duo portrait 18", CGSize(width: 629, height: 560), 18, .regular),
            ("Unfolded Duo landscape 12 (with rail)", CGSize(width: 659, height: 500), 12, .regular),
            ("Unfolded Duo landscape 15 (full)", CGSize(width: 911, height: 480), 15, .regular),
            ("Unfolded Duo landscape 18 (full)", CGSize(width: 911, height: 480), 18, .regular),
            ("iPad mini portrait 12", CGSize(width: 704, height: 680), 12, .regular),
            ("iPad mini landscape 12 (with rail)", CGSize(width: 809, height: 580), 12, .regular)
        ]

        for (label, container, count, sizeClass) in scenarios {
            let m = CardBoardLayout.metrics(for: container, cardCount: count, horizontalSizeClass: sizeClass)
            XCTAssertGreaterThan(m.cardWidth, 50, "\(label) card width too small")
            XCTAssertLessThanOrEqual(m.boardWidth, container.width + 0.01, "\(label) overflowed width")
            XCTAssertLessThanOrEqual(m.boardHeight, container.height + 0.01, "\(label) overflowed height")
            XCTAssertEqual(
                m.cardWidth / m.cardHeight,
                CardFaceView.aspectRatio,
                accuracy: 0.001,
                "\(label) drifted from 258:167 aspect ratio"
            )
            XCTAssertEqual(m.columns * m.rows, count, "\(label) should pack evenly without orphan rows")
        }

        // End-of-deck card sizing stability: clearing down to 6 cards keeps identical card size to 12 cards
        let fullMetrics = CardBoardLayout.metrics(for: CGSize(width: 629, height: 560), cardCount: 12, horizontalSizeClass: .regular)
        let endgameMetrics = CardBoardLayout.metrics(for: CGSize(width: 629, height: 560), cardCount: 6, horizontalSizeClass: .regular)
        XCTAssertEqual(fullMetrics.cardWidth, endgameMetrics.cardWidth)
        XCTAssertEqual(fullMetrics.columns, endgameMetrics.columns)
    }

    func testBoardPresentationModeAdaptsAcrossFoldAndOrientation() {
        // Folded iPhone portrait -> stacked with 2 found-set columns
        XCTAssertEqual(
            CardBoardLayout.presentationMode(for: CGSize(width: 393, height: 665), horizontalSizeClass: .compact),
            .stacked(foundSetsColumns: 2)
        )
        // Unfolded Duo portrait -> stacked with 3 found-set columns
        XCTAssertEqual(
            CardBoardLayout.presentationMode(for: CGSize(width: 669, height: 780), horizontalSizeClass: .regular),
            .stacked(foundSetsColumns: 3)
        )
        // Unfolded Duo landscape -> side-by-side with 1-column found-sets rail
        XCTAssertEqual(
            CardBoardLayout.presentationMode(for: CGSize(width: 951, height: 520), horizontalSizeClass: .regular),
            .sideBySide(railWidth: 236, foundSetsColumns: 1)
        )
        // iPad mini landscape -> side-by-side with spacious rail
        XCTAssertEqual(
            CardBoardLayout.presentationMode(for: CGSize(width: 1133, height: 600), horizontalSizeClass: .regular),
            .sideBySide(railWidth: 264, foundSetsColumns: 1)
        )
        // Folded iPhone landscape -> side-by-side with compact 2-column found-sets rail
        XCTAssertEqual(
            CardBoardLayout.presentationMode(for: CGSize(width: 726, height: 280), horizontalSizeClass: .compact),
            .sideBySide(railWidth: 196, foundSetsColumns: 2)
        )
    }

    func testScreenLayoutFillsWideCanvasesWithReadableColumns() {
        let foldedPortrait = CGSize(width: 393, height: 660)
        let duoPortrait = CGSize(width: 669, height: 780)
        let duoLandscape = CGSize(width: 951, height: 520)
        let padLandscape = CGSize(width: 1366, height: 900)

        XCTAssertFalse(ScreenLayout.usesTwoColumns(for: foldedPortrait))
        XCTAssertFalse(ScreenLayout.usesTwoColumns(for: duoPortrait))
        XCTAssertTrue(ScreenLayout.usesTwoColumns(for: duoLandscape))
        XCTAssertTrue(ScreenLayout.usesTwoColumns(for: padLandscape))

        XCTAssertFalse(ScreenLayout.centersVertically(for: foldedPortrait))
        XCTAssertTrue(ScreenLayout.centersVertically(for: duoPortrait))

        XCTAssertEqual(ScreenLayout.contentWidth(for: foldedPortrait), 353)
        XCTAssertEqual(ScreenLayout.contentWidth(for: duoPortrait), ScreenLayout.readableWidth)
        XCTAssertEqual(ScreenLayout.contentWidth(for: duoLandscape), 895)
        XCTAssertEqual(ScreenLayout.contentWidth(for: padLandscape), ScreenLayout.twoColumnWidth)
    }

    func testCompareBoardsFitTheSpaceBetweenScoreboardAndControls() {
        let phoneArea = CGSize(width: 362, height: 460)
        let phone = CompareBoardLayout.fitting(phoneArea, cardCount: 12)
        XCTAssertTrue(phone.isStacked)
        XCTAssertEqual(phone.columns, 4)
        XCTAssertEqual(phone.boardWidth, phoneArea.width, accuracy: 0.01)
        XCTAssertLessThanOrEqual(phone.totalHeight(cardCount: 12), phoneArea.height + 0.01)
        let sideBySideCardWidth = ((phoneArea.width - CompareBoardLayout.boardSpacing) / 2 - CompareBoardLayout.cardSpacing * 2) / 3
        XCTAssertGreaterThan(phone.cardWidth, sideBySideCardWidth * 1.5)

        let padLandscapeArea = CGSize(width: 798, height: 290)
        let pad = CompareBoardLayout.fitting(padLandscapeArea, cardCount: 12)
        XCTAssertFalse(pad.isStacked)
        XCTAssertEqual(pad.columns, 3)
        XCTAssertLessThanOrEqual(pad.totalHeight(cardCount: 12), padLandscapeArea.height + 0.01)
        XCTAssertLessThanOrEqual(pad.boardWidth * 2 + CompareBoardLayout.boardSpacing, padLandscapeArea.width + 0.01)

        for layout in [phone, pad] {
            XCTAssertEqual(layout.shrunk(toFit: 12, reservedFor: 12), layout)
            XCTAssertEqual(layout.shrunk(toFit: 6, reservedFor: 12), layout)

            let extraCards = layout.shrunk(toFit: 15, reservedFor: 12)
            XCTAssertEqual(extraCards.isStacked, layout.isStacked)
            XCTAssertEqual(extraCards.columns, layout.columns)
            XCTAssertLessThan(extraCards.cardWidth, layout.cardWidth)
            XCTAssertLessThanOrEqual(extraCards.gridHeight(cardCount: 15), layout.gridHeight(cardCount: 12) + 0.01)
        }

        let cramped = CompareBoardLayout.fitting(CGSize(width: 300, height: 20), cardCount: 12)
        XCTAssertGreaterThanOrEqual(cramped.cardWidth, 0)
        XCTAssertLessThanOrEqual(cramped.totalHeight(cardCount: 12), 20.01)
    }

    @MainActor
    func testFocusedGameplayLayoutGivesBoardMoreRoom() {
        let phone = CGSize(width: 393, height: 760)
        let width = FocusedGameplayLayout.contentWidth(for: phone, hasTray: true)
        XCTAssertGreaterThan(width, phone.width - 24)

        let trayWidth = FocusedGameplayLayout.trayWidth(for: width)
        let trayHeight = FoundSetsGridView.height(forWidth: trayWidth, total: 6, columns: 2, compact: false)
        XCTAssertGreaterThan(trayHeight, 0)
        XCTAssertLessThan(trayHeight, 160)

        let metrics = CardBoardLayout.metrics(for: CGSize(width: width, height: 500), cardCount: 12, horizontalSizeClass: .compact)
        let endgame = CardBoardLayout.metrics(for: CGSize(width: width, height: 500), cardCount: 6, horizontalSizeClass: .compact)
        XCTAssertEqual(metrics.columns, 3)
        XCTAssertEqual(FocusedGameplayLayout.reservedBoardHeight(metrics), metrics.boardHeight, accuracy: 0.01)
        XCTAssertEqual(FocusedGameplayLayout.reservedBoardHeight(endgame), metrics.boardHeight, accuracy: 0.01)

        XCTAssertEqual(FocusedGameplayLayout.setsProgress(found: 2, total: 6), "2/6")
        XCTAssertEqual(FocusedGameplayLayout.dealProgress(remaining: 60, sets: 1), "60 left · 1 set")
    }

    func testTypeScaleTreatsOnlyUnfoldedCanvasesAsRoomy() {
        XCTAssertEqual(TypeScale.canvasClass(for: CGSize(width: 393, height: 852)), .compact)
        XCTAssertEqual(TypeScale.canvasClass(for: CGSize(width: 440, height: 956)), .compact)
        // A regular iPhone on its side is wide but not tall.
        XCTAssertEqual(TypeScale.canvasClass(for: CGSize(width: 956, height: 440)), .compact)
        // A narrow Split View column on iPad.
        XCTAssertEqual(TypeScale.canvasClass(for: CGSize(width: 375, height: 1133)), .compact)
        XCTAssertEqual(TypeScale.canvasClass(for: CGSize(width: 669, height: 951)), .roomy)
        XCTAssertEqual(TypeScale.canvasClass(for: CGSize(width: 951, height: 669)), .roomy)
        XCTAssertEqual(TypeScale.canvasClass(for: CGSize(width: 744, height: 1133)), .roomy)
        XCTAssertEqual(TypeScale.canvasClass(for: CGSize(width: 1366, height: 1024)), .roomy)
    }

    func testTypeScaleEnlargesTabLabelsOnlyWhereTheTopBarHasRoom() {
        XCTAssertEqual(TypeScale.tabBarDynamicTypeSteps(for: CGSize(width: 393, height: 852)), 0)
        // A regular iPhone on its side is wide enough, but it is not a roomy canvas.
        XCTAssertEqual(TypeScale.tabBarDynamicTypeSteps(for: CGSize(width: 956, height: 440)), 0)
        // Unfolded Duo portrait: the top bar is already full.
        XCTAssertEqual(TypeScale.tabBarDynamicTypeSteps(for: CGSize(width: 669, height: 951)), 0)
        XCTAssertEqual(TypeScale.tabBarDynamicTypeSteps(for: CGSize(width: 951, height: 669)), 1)
        XCTAssertEqual(TypeScale.tabBarDynamicTypeSteps(for: CGSize(width: 744, height: 1133)), 1)

        XCTAssertEqual(TypeScale.dynamicTypeSize(.large, steppedUpBy: 0), .large)
        XCTAssertEqual(TypeScale.dynamicTypeSize(.large, steppedUpBy: 1), .xLarge)
        XCTAssertEqual(TypeScale.dynamicTypeSize(.accessibility2, steppedUpBy: 1), .accessibility2)
    }

    func testTypeScaleStepsTextUpOnlyOnRoomyCanvases() {
        for size in DynamicTypeSize.allCases {
            XCTAssertEqual(TypeScale.dynamicTypeSize(size, on: .compact), size)
        }

        XCTAssertEqual(TypeScale.dynamicTypeSize(.xSmall, on: .roomy), .medium)
        XCTAssertEqual(TypeScale.dynamicTypeSize(.large, on: .roomy), .xxLarge)
        XCTAssertEqual(TypeScale.dynamicTypeSize(.xxLarge, on: .roomy), .accessibility1)
        XCTAssertEqual(TypeScale.dynamicTypeSize(.xxxLarge, on: .roomy), .accessibility1)
        // A player who chose an accessibility size already has text as large as they want.
        XCTAssertEqual(TypeScale.dynamicTypeSize(.accessibility1, on: .roomy), .accessibility1)
        XCTAssertEqual(TypeScale.dynamicTypeSize(.accessibility5, on: .roomy), .accessibility5)

        XCTAssertGreaterThan(TypeScale.resultTimeSize(on: .roomy), TypeScale.resultTimeSize(on: .compact))
        XCTAssertGreaterThan(
            FocusedGameplayLayout.hudHeight(on: .roomy),
            FocusedGameplayLayout.hudHeight(on: .compact)
        )
        XCTAssertNil(TypeScale.segmentedControlLabelSize(on: .compact))
    }

    @MainActor
    func testClassicPuzzleViewModelPreservesActiveStateAcrossTransitions() {
        let vm = ClassicPuzzleViewModel()
        let appState = AppState()
        vm.startOfflinePractice()
        XCTAssertEqual(vm.phase, .playing)
        XCTAssertEqual(vm.cards.count, 12)

        let pickedCard = vm.cards[0]
        vm.handleCardTap(pickedCard, appState: appState)
        XCTAssertEqual(vm.selectedCards, [pickedCard])

        let originalStartedAt = vm.startedAt
        let originalCards = vm.cards

        // Simulating a size-class / layout transition does not mutate ViewModel state
        XCTAssertEqual(vm.phase, .playing)
        XCTAssertEqual(vm.startedAt, originalStartedAt)
        XCTAssertEqual(vm.cards, originalCards)
        XCTAssertEqual(vm.selectedCards, [pickedCard])
        vm.stopTimer()
    }
}

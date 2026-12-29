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
        for a in 1...81 {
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
        // Standard iPhone portrait (390x844) -> 3 columns
        XCTAssertEqual(
            CardBoardView.columnCount(for: CGSize(width: 390, height: 600), cardCount: 18, horizontalSizeClass: .compact),
            3
        )
        // iPhone Duo portrait (669x951) -> 4 columns
        XCTAssertEqual(
            CardBoardView.columnCount(for: CGSize(width: 669, height: 820), cardCount: 12, horizontalSizeClass: .regular),
            4
        )
        // iPhone Duo landscape (951x669) -> 4 columns
        XCTAssertEqual(
            CardBoardView.columnCount(for: CGSize(width: 951, height: 550), cardCount: 12, horizontalSizeClass: .regular),
            4
        )
        // Wide landscape (1180x700) -> 6 columns
        XCTAssertEqual(
            CardBoardView.columnCount(for: CGSize(width: 1180, height: 700), cardCount: 18, horizontalSizeClass: .regular),
            6
        )
    }
}

import XCTest
@testable import SetDaily

final class SoloRngTests: XCTestCase {
    // Vectors generated directly from Ruby's app/services/solo_rng.rb
    func testIntegerSeedParityWithRubySoloRng() {
        let vectors: [(UInt32, [UInt32], [Int], [Int])] = [
            (
                0,
                [1144304738, 1416247, 958946056, 627933444, 2007157716, 2340967985, 2642484575, 2787370982],
                [44, 16, 69, 38, 76, 28, 30, 11, 37, 60, 39, 19],
                [77, 26, 61, 54, 8, 81]
            ),
            (
                1,
                [2693262067, 11749833, 2265367787, 4213581821, 4159151403, 1207330352, 2632122864, 3095568220],
                [56, 51, 45, 32, 69, 13, 75, 5, 55, 68, 78, 79],
                [53, 23, 60, 49, 74, 80]
            ),
            (
                42,
                [2581720956, 1925393290, 3661312704, 2876485805, 750819978, 2261697747, 1173505300, 2683257857],
                [21, 48, 50, 45, 57, 73, 38, 7, 42, 15, 37, 78],
                [68, 63, 12, 35, 11, 19]
            ),
            (
                123456789,
                [1107202814, 4169434471, 3372958138, 885470128, 1301683845, 3208624240, 3344635568, 1221959552],
                [65, 36, 58, 73, 44, 56, 53, 30, 41, 70, 32, 81],
                [77, 1, 11, 51, 72, 45]
            ),
            (
                2147483647,
                [1842962257, 546041740, 1654754255, 1702490205, 513796057, 4093909556, 2923511389, 4276844688],
                [20, 18, 60, 74, 52, 31, 9, 28, 55, 26, 30, 80],
                [1, 6, 40, 32, 61, 38]
            ),
            (
                2147483648,
                [3524353788, 1924613307, 3365584844, 2199219949, 3602660773, 1806097541, 3841765038, 4005884542],
                [25, 38, 71, 80, 19, 6, 35, 39, 15, 24, 11, 33],
                [26, 20, 44, 64, 28, 49]
            ),
            (
                4294967295,
                [3850105811, 813802916, 3073704848, 4054706436, 3630262831, 2315588663, 2922715533, 2042566601],
                [32, 19, 60, 36, 29, 75, 76, 38, 20, 78, 66, 59],
                [68, 81, 67, 25, 37, 42]
            )
        ]

        for (seed, expectedU32s, expectedFirst12, expectedLast6) in vectors {
            var rng = SoloRng(seed: seed)
            let actualU32s = (0..<expectedU32s.count).map { _ in rng.nextU32() }
            XCTAssertEqual(actualU32s, expectedU32s, "Mulberry32 mismatch for seed \(seed)")

            var deckRng = SoloRng(seed: seed)
            let shuffled = deckRng.shuffle(SoloRng.fullDeck())
            XCTAssertEqual(shuffled.count, 81)
            XCTAssertEqual(Array(shuffled.prefix(12)), expectedFirst12, "Deck prefix mismatch for seed \(seed)")
            XCTAssertEqual(Array(shuffled.suffix(6)), expectedLast6, "Deck suffix mismatch for seed \(seed)")
        }
    }

    func testStringSeedParityWithRubySoloRng() {
        let vectors: [(String, UInt32, [UInt32])] = [
            ("", 2166136261, [2625274932, 2119670693, 3324411561, 1770755366, 3488654967]),
            ("setdaily", 4068277296, [362477676, 3395166006, 3634585921, 3310700651, 2286549547]),
            ("2026-12-29", 1092888201, [3751137826, 3134530275, 1304513482, 3866021952, 3382750958]),
            ("daily:2026-10-25", 3381072958, [1086764280, 2115653507, 326029893, 1485228719, 4061606694])
        ]

        for (seed, expectedState, expectedU32s) in vectors {
            var rng = SoloRng(seed: seed)
            XCTAssertEqual(rng.state, expectedState, "FNV-1a state mismatch for '\(seed)'")
            let actual = (0..<expectedU32s.count).map { _ in rng.nextU32() }
            XCTAssertEqual(actual, expectedU32s, "Mulberry32 mismatch for string seed '\(seed)'")
        }
    }

    func testFromStateRoundTrip() {
        var rng = SoloRng(seed: 42 as UInt32)
        _ = rng.nextU32()
        _ = rng.nextU32()
        let saved = rng.state
        var restored = SoloRng.fromState(saved)
        XCTAssertEqual(rng.nextU32(), restored.nextU32())
        XCTAssertEqual(rng.nextU32(), restored.nextU32())
    }

    func testSoloDeal15CardAutoDealMatchesRubySimulator() {
        // Seed 22 has no sets in its first 12 cards; Ruby Simulator auto-deals 3 more cards
        let deal = SoloDeal(seed: 22 as UInt32)
        XCTAssertEqual(deal.board, [25, 73, 39, 9, 63, 20, 56, 22, 7, 81, 75, 14, 2, 55, 51])
        XCTAssertEqual(deal.deck.count, 66)
    }

    func testFullSoloDealSimulationMatchesRubySimulator() {
        var deal = SoloDeal(seed: 42 as UInt32)
        XCTAssertEqual(deal.board, [21, 48, 50, 45, 57, 73, 38, 7, 42, 15, 37, 78])
        XCTAssertEqual(deal.deck.count, 69)

        var claimCount = 0
        var firstBoards: [[Int]] = []
        while !deal.isRoundOver {
            let board = deal.board
            var found: [Int]?
            outer: for i in 0..<(board.count - 2) {
                for j in (i + 1)..<(board.count - 1) {
                    for k in (j + 1)..<board.count {
                        if SetRules.isSet(board[i], board[j], board[k]) {
                            found = [board[i], board[j], board[k]]
                            break outer
                        }
                    }
                }
            }
            guard let triple = found else {
                XCTFail("Expected a valid set on board when not round over")
                return
            }
            let result = deal.applyClaim(triple)
            guard case .success = result else {
                XCTFail("Expected claim to succeed")
                return
            }
            claimCount += 1
            if firstBoards.count < 3 {
                firstBoards.append(deal.board)
            }
        }

        XCTAssertEqual(claimCount, 25)
        XCTAssertEqual(firstBoards[0], [21, 48, 50, 45, 57, 73, 17, 69, 42, 15, 37, 77])
        XCTAssertEqual(firstBoards[1], [21, 48, 50, 45, 57, 73, 72, 4, 42, 15, 18, 77])
        XCTAssertEqual(firstBoards[2], [21, 48, 50, 9, 57, 73, 1, 4, 42, 15, 67, 77])
        XCTAssertEqual(deal.board, [70, 35, 56, 76, 2, 58])
        XCTAssertEqual(deal.deck.count, 0)
        XCTAssertTrue(deal.isRoundOver)
    }
}

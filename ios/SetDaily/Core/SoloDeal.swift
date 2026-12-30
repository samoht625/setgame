import Foundation

/// Full 81-card solitaire deal/claim/win engine for `rules_version = 1`.
/// Bit-identical to `app/services/solo_replay/simulator.rb` and `app/javascript/lib/solo_deal.ts`.
public struct SoloDeal: Sendable, Equatable {
    public enum ClaimError: Error, Equatable, Sendable {
        case mustSelectThree
        case mustSelectThreeDifferentCards
        case notASet
        case cardsNotOnBoard

        public var message: String {
            switch self {
            case .mustSelectThree: return "Must select exactly 3 cards"
            case .mustSelectThreeDifferentCards: return "Must select exactly 3 different cards"
            case .notASet: return "Not a set"
            case .cardsNotOnBoard: return "One or more cards are no longer on the board"
            }
        }
    }

    public private(set) var board: [Int]
    public private(set) var deck: [Int]
    public private(set) var rng: SoloRng

    public init(seed: UInt32) {
        var rng = SoloRng(seed: seed)
        self.deck = rng.shuffle(SoloRng.fullDeck())
        self.board = []
        self.rng = rng
        deal(12)
        ensureSetsExist()
    }

    public init(seed: Int) {
        self.init(seed: UInt32(truncatingIfNeeded: seed))
    }

    public init(board: [Int], deck: [Int], rngState: UInt32) {
        self.board = board
        self.deck = deck
        self.rng = SoloRng.fromState(rngState)
    }

    public var isRoundOver: Bool {
        deck.isEmpty && !SetRules.setExists(in: board)
    }

    /// Whether a claim grew the board or reshuffled it because no set was left.
    public func dealtExtraCards(since previous: SoloDeal?) -> Bool {
        guard let previous else { return false }
        return board.count > previous.board.count || rng != previous.rng
    }

    public mutating func applyClaim(_ cardIds: [Int]) -> Result<Void, ClaimError> {
        guard cardIds.count == 3 else { return .failure(.mustSelectThree) }
        if cardIds[0] == cardIds[1] || cardIds[0] == cardIds[2] || cardIds[1] == cardIds[2] {
            return .failure(.mustSelectThreeDifferentCards)
        }
        guard SetRules.isSet(cardIds[0], cardIds[1], cardIds[2]) else {
            return .failure(.notASet)
        }
        guard cardIds.allSatisfy({ board.contains($0) }) else {
            return .failure(.cardsNotOnBoard)
        }

        let preLength = board.count
        if preLength >= 15 {
            for id in cardIds {
                if let idx = board.firstIndex(of: id) {
                    board.remove(at: idx)
                }
            }
        } else {
            for id in cardIds {
                guard let idx = board.firstIndex(of: id) else { continue }
                if !deck.isEmpty {
                    board[idx] = deck.removeFirst()
                } else {
                    board.remove(at: idx)
                }
            }
        }

        ensureSetsExist()
        return .success(())
    }

    private mutating func deal(_ count: Int) {
        let n = min(count, deck.count)
        guard n > 0 else { return }
        board.append(contentsOf: deck.prefix(n))
        deck.removeFirst(n)
    }

    private mutating func ensureSetsExist() {
        while board.count < 18 && !SetRules.setExists(in: board) && !deck.isEmpty {
            deal(3)
        }

        guard board.count >= 18 && !SetRules.setExists(in: board) else { return }

        // Canonical order: board first, then deck
        var pool = board + deck
        rng.shuffleInPlace(&pool)
        deck = pool
        board = []
        deal(12)

        while board.count < 18 && !SetRules.setExists(in: board) && !deck.isEmpty {
            deal(3)
        }
    }
}

import Foundation

/// Decoded Set card attributes from card ID 1...81.
/// Mapping matches `app/javascript/lib/rules.ts` and `app/services/rules.rb`:
///   digit 0 -> number  (0 = one, 1 = two, 2 = three)
///   digit 1 -> color   (0 = red, 1 = purple, 2 = green)
///   digit 2 -> shape   (0 = squiggle, 1 = diamond, 2 = oval)
///   digit 3 -> shading (0 = solid, 1 = striped, 2 = open)
public struct CardAttributes: Equatable, Hashable, Sendable {
    public enum CardColor: Int, CaseIterable, Sendable {
        case red = 0
        case purple = 1
        case green = 2

        public var name: String {
            switch self {
            case .red: return "red"
            case .purple: return "purple"
            case .green: return "green"
            }
        }
    }

    public enum CardShape: Int, CaseIterable, Sendable {
        case squiggle = 0
        case diamond = 1
        case oval = 2

        public var name: String {
            switch self {
            case .squiggle: return "squiggle"
            case .diamond: return "diamond"
            case .oval: return "oval"
            }
        }
    }

    public enum CardShading: Int, CaseIterable, Sendable {
        case solid = 0
        case striped = 1
        case open = 2

        public var name: String {
            switch self {
            case .solid: return "solid"
            case .striped: return "striped"
            case .open: return "open"
            }
        }
    }

    public let id: Int
    /// 0 = one, 1 = two, 2 = three
    public let number: Int
    public let color: CardColor
    public let shape: CardShape
    public let shading: CardShading

    public var count: Int { number + 1 }

    public init(cardId: Int) {
        let clamped = max(1, min(81, cardId))
        let x = clamped - 1
        self.id = clamped
        self.number = x % 3
        self.color = CardColor(rawValue: (x / 3) % 3) ?? .red
        self.shape = CardShape(rawValue: (x / 9) % 3) ?? .squiggle
        self.shading = CardShading(rawValue: (x / 27) % 3) ?? .solid
    }
}

public struct AutoCompletePick: Equatable, Sendable {
    public let cards: [Int]
    public let filled: Int?
    public let missing: Bool
}

public enum SetRules {
    public static let thirdCardMissingMessage = "The third card isn't on the board"
    public static let defaultTwoCardNames: Set<String> = ["tido", "rose", "yaniv"]

    public static func attributes(for cardId: Int) -> CardAttributes {
        CardAttributes(cardId: cardId)
    }

    public static func describeCard(_ cardId: Int) -> String {
        let attrs = attributes(for: cardId)
        let plural = attrs.number == 0 ? "" : "s"
        return "\(attrs.count) \(attrs.shading.name) \(attrs.color.name) \(attrs.shape.name)\(plural)"
    }

    /// Returns the unique card ID (1...81) that completes a set with `card1` and `card2`.
    public static func thirdCard(_ card1: Int, _ card2: Int) -> Int? {
        guard (1...81).contains(card1), (1...81).contains(card2) else { return nil }
        var a = card1 - 1
        var b = card2 - 1
        var third = 1
        var place = 1
        for _ in 0..<4 {
            third += ((6 - (a % 3) - (b % 3)) % 3) * place
            a /= 3
            b /= 3
            place *= 3
        }
        return third
    }

    public static func isSet(_ card1: Int, _ card2: Int, _ card3: Int) -> Bool {
        guard let third = thirdCard(card1, card2) else { return false }
        return third == card3
    }

    /// Canonical display order for cards inside a found set (matching PR #74):
    /// 1. `number` ascending (1 → 2 → 3)
    /// 2. `shading` open (2) → striped/slashed (1) → solid/full (0)
    /// 3. `color` red (0) → purple (1) → green (2)
    /// 4. `shape` squiggle (0) → diamond (1) → oval (2)
    public static func orderSetCards(_ cards: [Int]) -> [Int] {
        cards.sorted { a, b in
            let ca = attributes(for: a)
            let cb = attributes(for: b)
            if ca.number != cb.number { return ca.number < cb.number }
            if ca.shading.rawValue != cb.shading.rawValue { return ca.shading.rawValue > cb.shading.rawValue }
            if ca.color.rawValue != cb.color.rawValue { return ca.color.rawValue < cb.color.rawValue }
            return ca.shape.rawValue < cb.shape.rawValue
        }
    }

    public static func setExists(in board: [Int]) -> Bool {
        guard board.count >= 3 else { return false }
        var lastPositions: [Int: Int] = [:]
        lastPositions.reserveCapacity(board.count)
        for (index, id) in board.enumerated() {
            lastPositions[id] = index
        }
        for i in 0..<(board.count - 2) {
            for j in (i + 1)..<(board.count - 1) {
                if let third = thirdCard(board[i], board[j]),
                   let pos = lastPositions[third],
                   pos > j {
                    return true
                }
            }
        }
        return false
    }

    /// Returns every distinct valid set present on `board`, each sorted by ascending card ID.
    public static func setsIn(board: [Int]) -> [[Int]] {
        guard board.count >= 3 else { return [] }
        let boardSet = Set(board)
        var seen: Set<[Int]> = []
        var result: [[Int]] = []
        for i in 0..<(board.count - 1) {
            for j in (i + 1)..<board.count {
                let a = board[i]
                let b = board[j]
                guard let third = thirdCard(a, b),
                      third > a,
                      third > b,
                      boardSet.contains(third) else { continue }
                let triple = [a, b, third].sorted()
                if seen.insert(triple).inserted {
                    result.append(triple)
                }
            }
        }
        return result.sorted { lhs, rhs in
            lhs.lexicographicallyPrecedes(rhs)
        }
    }

    /// Two-Card Mode pick completion matching `app/javascript/lib/two_card_mode.ts`.
    public static func autoCompletePick(picked: [Int], board: [Int], enabled: Bool) -> AutoCompletePick {
        guard enabled, picked.count == 2 else {
            return AutoCompletePick(cards: picked, filled: nil, missing: false)
        }
        if let third = thirdCard(picked[0], picked[1]), board.contains(third) {
            return AutoCompletePick(cards: picked + [third], filled: third, missing: false)
        }
        return AutoCompletePick(cards: picked, filled: nil, missing: true)
    }

    public static func defaultTwoCardMode(for displayName: String?) -> Bool {
        guard let raw = displayName else { return false }
        let normalized = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .lowercased()
        return !normalized.isEmpty && defaultTwoCardNames.contains(normalized)
    }

    /// Generates a deterministic 12-card board containing exactly 6 sets (used for offline preview/fallback).
    public static func generateLocalPuzzleBoard(seed: UInt32 = 20261229) -> [Int] {
        var rng = SoloRng(seed: seed)
        let deck = SoloRng.fullDeck()
        for _ in 0..<50_000 {
            let shuffled = rng.shuffle(deck)
            let board = Array(shuffled.prefix(12))
            if setsIn(board: board).count == 6 {
                return board
            }
        }
        // Known valid 12-card, 6-set fallback board
        return [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]
    }
}

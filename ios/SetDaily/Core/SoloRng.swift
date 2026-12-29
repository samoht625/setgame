import Foundation

/// Mulberry32 PRNG with integer-only Fisher–Yates shuffle.
/// Bit-identical to `app/services/solo_rng.rb` and `app/javascript/lib/seeded_shuffle.ts`.
public struct SoloRng: Sendable, Equatable {
    public private(set) var state: UInt32

    public init(seed: UInt32) {
        self.state = seed
    }

    public init(seed: Int) {
        self.state = UInt32(truncatingIfNeeded: seed)
    }

    public init(seed: UInt64) {
        self.state = UInt32(truncatingIfNeeded: seed)
    }

    /// FNV-1a 32-bit over UTF-8 bytes, matching Ruby `SoloRng#seed_to_u32`.
    public init(seed: String) {
        var h: UInt32 = 0x811c9dc5
        for byte in seed.utf8 {
            h = (h ^ UInt32(byte)) &* 0x01000193
        }
        self.state = h
    }

    public static func fromState(_ state: UInt32) -> SoloRng {
        SoloRng(seed: state)
    }

    /// Returns the next uint32 in `[0, 2^32)`.
    public mutating func nextU32() -> UInt32 {
        state = state &+ 0x6d2b79f5
        var t = state
        t = (t ^ (t >> 15)) &* (t | 1)
        t ^= t &+ ((t ^ (t >> 7)) &* (t | 61))
        return t ^ (t >> 14)
    }

    /// Returns an integer index in `[0, n)`.
    public mutating func nextIndex(_ n: Int) -> Int {
        precondition(n > 0, "n must be positive")
        return Int(nextU32() % UInt32(n))
    }

    /// Fisher–Yates shuffle in place.
    public mutating func shuffleInPlace<T>(_ array: inout [T]) {
        guard array.count > 1 else { return }
        var i = array.count - 1
        while i > 0 {
            let j = nextIndex(i + 1)
            array.swapAt(i, j)
            i -= 1
        }
    }

    /// Returns a shuffled copy of the array.
    public mutating func shuffle<T>(_ array: [T]) -> [T] {
        var copy = array
        shuffleInPlace(&copy)
        return copy
    }

    public static func fullDeck() -> [Int] {
        Array(1...81)
    }
}

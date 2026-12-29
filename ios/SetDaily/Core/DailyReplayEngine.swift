import Foundation

/// Pure replay timeline computation for Daily Deal Compare, matching `app/javascript/lib/daily_replay.ts`.
public enum DailyReplayEngine {
    public enum Side: String, Sendable {
        case me
        case them
    }

    public struct RunTiming: Sendable {
        public let times: [Int]
        public let finishMs: Int

        public init(claims: [PuzzleClaim], elapsedMs: Int) {
            self.times = claims.map(\.tMs)
            self.finishMs = max(elapsedMs, claims.last?.tMs ?? 0)
        }
    }

    public struct LeadSegment: Identifiable, Sendable {
        public let id: String
        public let from: Int
        public let to: Int
        public let leader: Side?
    }

    public struct ReplayFrame: Sendable {
        public let board: [Int]
        public let found: [Int]?
        public let sets: Int
    }

    public static let speeds: [Double] = [1, 5, 10]
    public static let defaultSpeed: Double = 5
    public static let foundFlashRealMs: Double = 450

    public static func replayBoards(seed: UInt32, claims: [PuzzleClaim]) -> [[Int]] {
        var deal = SoloDeal(seed: seed)
        var boards: [[Int]] = [deal.board]
        for claim in claims {
            guard case .success = deal.applyClaim(claim.cards) else { break }
            boards.append(deal.board)
        }
        return boards
    }

    public static func setsBy(times: [Int], at t: Int) -> Int {
        var count = 0
        while count < times.count && times[count] <= t {
            count += 1
        }
        return count
    }

    public static func leaderAt(me: RunTiming, them: RunTiming, at t: Int) -> Side? {
        let meDone = t >= me.finishMs
        let themDone = t >= them.finishMs
        if meDone && themDone {
            if me.finishMs == them.finishMs { return nil }
            return me.finishMs < them.finishMs ? .me : .them
        }
        if meDone { return .me }
        if themDone { return .them }
        let mine = setsBy(times: me.times, at: t)
        let theirs = setsBy(times: them.times, at: t)
        if mine == theirs { return nil }
        return mine > theirs ? .me : .them
    }

    public static func leadSegments(me: RunTiming, them: RunTiming) -> [LeadSegment] {
        let end = max(me.finishMs, them.finishMs)
        guard end > 0 else { return [] }
        let rawPoints = Set([0] + me.times + them.times + [me.finishMs, them.finishMs])
        let changes = rawPoints.filter { $0 >= 0 && $0 < end }.sorted()
        var segments: [LeadSegment] = []
        for (index, from) in changes.enumerated() {
            let to = index + 1 < changes.count ? changes[index + 1] : end
            let leader = leaderAt(me: me, them: them, at: from)
            if let last = segments.last, last.leader == leader {
                segments[segments.count - 1] = LeadSegment(id: last.id, from: last.from, to: to, leader: leader)
            } else {
                segments.append(LeadSegment(id: "\(from)-\(leader?.rawValue ?? "tie")", from: from, to: to, leader: leader))
            }
        }
        return segments
    }

    public static func frameAt(boards: [[Int]], claims: [PuzzleClaim], at t: Int, flashMs: Int) -> ReplayFrame {
        guard !boards.isEmpty else { return ReplayFrame(board: [], found: nil, sets: 0) }
        let claimTimes = claims.map(\.tMs)
        let sets = min(setsBy(times: claimTimes, at: t), boards.count - 1)
        if sets > 0 && t - claims[sets - 1].tMs < flashMs {
            return ReplayFrame(board: boards[sets - 1], found: claims[sets - 1].cards, sets: sets)
        }
        return ReplayFrame(board: boards[sets], found: nil, sets: sets)
    }
}

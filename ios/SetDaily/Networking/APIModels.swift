import Foundation

public enum DailyKind: String, Codable, Sendable, CaseIterable {
    case puzzle
    case daily

    public var displayName: String {
        switch self {
        case .puzzle: return "Puzzle"
        case .daily: return "Daily Deal"
        }
    }

    public var pluralName: String {
        switch self {
        case .puzzle: return "Puzzles"
        case .daily: return "Daily Deals"
        }
    }
}

public enum DayDifficulty: String, Codable, Sendable, Equatable {
    case easy
    case medium
    case hard

    public var label: String {
        switch self {
        case .easy: return "Easy"
        case .medium: return "Medium"
        case .hard: return "Hard"
        }
    }

    public func paceDescription(for kind: DailyKind) -> String {
        let games = kind.pluralName
        switch self {
        case .easy: return "Faster than most past \(games)"
        case .medium: return "Typical of past \(games)"
        case .hard: return "Slower than most past \(games)"
        }
    }
}

public struct DayTimeStats: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(count)-\(bestMs)-\(medianMs)-\(difficulty?.rawValue ?? "none")" }
    public let count: Int
    public let bestMs: Int
    public let medianMs: Int
    public let p25Ms: Int?
    public let p75Ms: Int?
    public let difficulty: DayDifficulty?

    enum CodingKeys: String, CodingKey {
        case count
        case bestMs = "best_ms"
        case medianMs = "median_ms"
        case p25Ms = "p25_ms"
        case p75Ms = "p75_ms"
        case difficulty
    }

    public init(count: Int, bestMs: Int, medianMs: Int, p25Ms: Int?, p75Ms: Int?, difficulty: DayDifficulty?) {
        self.count = count
        self.bestMs = bestMs
        self.medianMs = medianMs
        self.p25Ms = p25Ms
        self.p75Ms = p75Ms
        self.difficulty = difficulty
    }

    /// How many ranked times the day has: "1 finisher", "12 finishers".
    public var finishersLabel: String {
        "\(count) \(count == 1 ? "finisher" : "finishers")"
    }
}

public struct DailyEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(playerId)-\(completedAt ?? "")-\(elapsedMs)" }
    public let playerId: String
    public let displayName: String?
    public let elapsedMs: Int
    public let misses: Int?
    public let completedAt: String?
    public let replay: Bool?

    enum CodingKeys: String, CodingKey {
        case playerId = "player_id"
        case displayName = "display_name"
        case elapsedMs = "elapsed_ms"
        case misses
        case completedAt = "completed_at"
        case replay
    }

    public init(playerId: String, displayName: String?, elapsedMs: Int, misses: Int? = nil, completedAt: String? = nil, replay: Bool? = nil) {
        self.playerId = playerId
        self.displayName = displayName
        self.elapsedMs = elapsedMs
        self.misses = misses
        self.completedAt = completedAt
        self.replay = replay
    }
}

public struct DailyResult: Codable, Sendable, Equatable {
    public let displayName: String?
    public let elapsedMs: Int
    public let misses: Int?
    public let rank: Int?
    public let total: Int?
    public let streak: Int?
    public let marks: String?
    public let shareToken: String?
    public let replay: Bool?
    public let percentile: Int?
    public let medianMs: Int?
    public let bestMs: Int?
    public let p25Ms: Int?
    public let p75Ms: Int?

    enum CodingKeys: String, CodingKey {
        case displayName = "display_name"
        case elapsedMs = "elapsed_ms"
        case misses
        case rank
        case total
        case streak
        case marks
        case shareToken = "share_token"
        case replay
        case percentile
        case medianMs = "median_ms"
        case bestMs = "best_ms"
        case p25Ms = "p25_ms"
        case p75Ms = "p75_ms"
    }

    public init(
        displayName: String? = nil,
        elapsedMs: Int,
        misses: Int? = nil,
        rank: Int? = nil,
        total: Int? = nil,
        streak: Int? = nil,
        marks: String? = nil,
        shareToken: String? = nil,
        replay: Bool? = nil,
        percentile: Int? = nil,
        medianMs: Int? = nil,
        bestMs: Int? = nil,
        p25Ms: Int? = nil,
        p75Ms: Int? = nil
    ) {
        self.displayName = displayName
        self.elapsedMs = elapsedMs
        self.misses = misses
        self.rank = rank
        self.total = total
        self.streak = streak
        self.marks = marks
        self.shareToken = shareToken
        self.replay = replay
        self.percentile = percentile
        self.medianMs = medianMs
        self.bestMs = bestMs
        self.p25Ms = p25Ms
        self.p75Ms = p75Ms
    }
}

public struct YesterdayStanding: Codable, Sendable, Equatable {
    public let kind: DailyKind
    public let date: String
    public let number: Int
    public let elapsedMs: Int
    public let rank: Int
    public let total: Int
    public let percentile: Int
    public let medianMs: Int?
    public let bestMs: Int?
    public let p25Ms: Int?
    public let p75Ms: Int?
    public let streak: Int
    public let marks: String?
    public let shareToken: String?

    enum CodingKeys: String, CodingKey {
        case kind
        case date
        case number
        case elapsedMs = "elapsed_ms"
        case rank
        case total
        case percentile
        case medianMs = "median_ms"
        case bestMs = "best_ms"
        case p25Ms = "p25_ms"
        case p75Ms = "p75_ms"
        case streak
        case marks
        case shareToken = "share_token"
    }
}

public struct DailyMe: Codable, Sendable, Equatable {
    public let attempted: Bool
    public let resumable: Bool?
    public let streak: Int
    public let result: DailyResult?
    public let yesterday: YesterdayStanding?

    public init(attempted: Bool, resumable: Bool? = nil, streak: Int, result: DailyResult? = nil, yesterday: YesterdayStanding? = nil) {
        self.attempted = attempted
        self.resumable = resumable
        self.streak = streak
        self.result = result
        self.yesterday = yesterday
    }
}

public struct DailyStatusResponse: Codable, Sendable, Equatable {
    public let date: String
    public let number: Int
    public let nextAt: String
    public let total: Int
    public let stats: DayTimeStats?
    public let leaderboard: [DailyEntry]
    public let me: DailyMe

    enum CodingKeys: String, CodingKey {
        case date
        case number
        case nextAt = "next_at"
        case total
        case stats
        case leaderboard
        case me
    }

    public init(date: String, number: Int, nextAt: String, total: Int, stats: DayTimeStats?, leaderboard: [DailyEntry], me: DailyMe) {
        self.date = date
        self.number = number
        self.nextAt = nextAt
        self.total = total
        self.stats = stats
        self.leaderboard = leaderboard
        self.me = me
    }
}

public struct DoneResponse: Codable, Sendable, Equatable {
    public let done: Bool
}

public struct PuzzleClaim: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(cards.map(String.init).joined(separator: "-"))-\(tMs)" }
    public let cards: [Int]
    public let tMs: Int

    enum CodingKeys: String, CodingKey {
        case cards
        case tMs = "t_ms"
    }

    public init(cards: [Int], tMs: Int) {
        self.cards = cards
        self.tMs = tMs
    }
}

public struct PuzzleStartResponse: Codable, Sendable, Equatable {
    public let date: String
    public let number: Int
    public let nextAt: String
    public let gameId: String
    public let cards: [Int]
    public let startedAt: String
    public let found: [PuzzleClaim]

    enum CodingKeys: String, CodingKey {
        case date
        case number
        case nextAt = "next_at"
        case gameId = "game_id"
        case cards
        case startedAt = "started_at"
        case found
    }

    public init(date: String, number: Int, nextAt: String, gameId: String, cards: [Int], startedAt: String, found: [PuzzleClaim]) {
        self.date = date
        self.number = number
        self.nextAt = nextAt
        self.gameId = gameId
        self.cards = cards
        self.startedAt = startedAt
        self.found = found
    }
}

public struct PuzzleFinishRequest: Codable, Sendable {
    public let elapsedMs: Int
    public let claims: [PuzzleClaim]
    public let misses: Int
    public let attempts: String?
    public let displayName: String?

    enum CodingKeys: String, CodingKey {
        case elapsedMs = "elapsed_ms"
        case claims
        case misses
        case attempts
        case displayName = "display_name"
    }
}

public struct PuzzleFinishResponse: Codable, Sendable, Equatable {
    public let ok: Bool
    public let result: DailyResult?
    public let streak: Int?
}

public struct ClaimEvent: Codable, Sendable, Equatable {
    public let type: String
    public let cards: [Int]
    public let tMs: Int

    enum CodingKeys: String, CodingKey {
        case type
        case cards
        case tMs = "t_ms"
    }

    public init(cards: [Int], tMs: Int) {
        self.type = "claim"
        self.cards = cards
        self.tMs = tMs
    }
}

public struct DailyStartResponse: Codable, Sendable, Equatable {
    public let date: String
    public let number: Int
    public let nextAt: String
    public let seed: UInt32
    public let rulesVersion: Int
    public let gameId: String
    public let startedAt: String?
    public let resumed: Bool?
    public let events: [ClaimEvent]?

    enum CodingKeys: String, CodingKey {
        case date
        case number
        case nextAt = "next_at"
        case seed
        case rulesVersion = "rules_version"
        case gameId = "game_id"
        case startedAt = "started_at"
        case resumed
        case events
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        date = try container.decode(String.self, forKey: .date)
        number = try container.decode(Int.self, forKey: .number)
        nextAt = try container.decode(String.self, forKey: .nextAt)
        if let u32 = try? container.decode(UInt32.self, forKey: .seed) {
            seed = u32
        } else if let i64 = try? container.decode(Int64.self, forKey: .seed) {
            seed = UInt32(truncatingIfNeeded: i64)
        } else {
            let str = try container.decode(String.self, forKey: .seed)
            seed = UInt32(str) ?? 0
        }
        rulesVersion = try container.decodeIfPresent(Int.self, forKey: .rulesVersion) ?? 1
        gameId = try container.decode(String.self, forKey: .gameId)
        startedAt = try container.decodeIfPresent(String.self, forKey: .startedAt)
        resumed = try container.decodeIfPresent(Bool.self, forKey: .resumed)
        events = try container.decodeIfPresent([ClaimEvent].self, forKey: .events)
    }
}

public struct DailyReplayRun: Codable, Sendable, Equatable {
    public let displayName: String?
    public let elapsedMs: Int
    public let rank: Int
    public let claims: [PuzzleClaim]

    enum CodingKeys: String, CodingKey {
        case displayName = "display_name"
        case elapsedMs = "elapsed_ms"
        case rank
        case claims
    }
}

public struct DailyComparisonResponse: Codable, Sendable, Equatable {
    public let date: String
    public let number: Int
    public let seed: UInt32
    public let me: DailyReplayRun
    public let them: DailyReplayRun

    enum CodingKeys: String, CodingKey {
        case date
        case number
        case seed
        case me
        case them
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        date = try container.decode(String.self, forKey: .date)
        number = try container.decode(Int.self, forKey: .number)
        if let u32 = try? container.decode(UInt32.self, forKey: .seed) {
            seed = u32
        } else if let i64 = try? container.decode(Int64.self, forKey: .seed) {
            seed = UInt32(truncatingIfNeeded: i64)
        } else {
            let str = try container.decode(String.self, forKey: .seed)
            seed = UInt32(str) ?? 0
        }
        me = try container.decode(DailyReplayRun.self, forKey: .me)
        them = try container.decode(DailyReplayRun.self, forKey: .them)
    }
}

public struct SoloGameStartResponse: Codable, Sendable, Equatable {
    public let gameId: String
    public let seed: UInt32
    public let rulesVersion: Int

    enum CodingKeys: String, CodingKey {
        case gameId = "game_id"
        case seed
        case rulesVersion = "rules_version"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        gameId = try container.decode(String.self, forKey: .gameId)
        if let u32 = try? container.decode(UInt32.self, forKey: .seed) {
            seed = u32
        } else if let i64 = try? container.decode(Int64.self, forKey: .seed) {
            seed = UInt32(truncatingIfNeeded: i64)
        } else {
            let str = try container.decode(String.self, forKey: .seed)
            seed = UInt32(str) ?? 0
        }
        rulesVersion = try container.decodeIfPresent(Int.self, forKey: .rulesVersion) ?? 1
    }
}

public struct SoloScoreRequest: Codable, Sendable {
    public let gameId: String
    public let elapsedMs: Int
    public let events: [ClaimEvent]
    public let misses: Int?
    public let displayName: String?

    enum CodingKeys: String, CodingKey {
        case gameId = "game_id"
        case elapsedMs = "elapsed_ms"
        case events
        case misses
        case displayName = "display_name"
    }
}

public struct SoloScoreDailyMeta: Codable, Sendable, Equatable {
    public let date: String
    public let number: Int
    public let rank: Int
    public let total: Int
    public let streak: Int
}

public struct SoloScoreResponse: Codable, Sendable, Equatable {
    public let ok: Bool
    public let score: DailyEntry?
    public let previousBestMs: Int?
    public let daily: SoloScoreDailyMeta?

    enum CodingKeys: String, CodingKey {
        case ok
        case score
        case previousBestMs = "previous_best_ms"
        case daily
    }
}

public enum SoloLeaderboardPeriod: String, CaseIterable, Sendable {
    case daily
    case weekly
    case monthly

    public var label: String {
        switch self {
        case .daily: return "Today"
        case .weekly: return "This Week"
        case .monthly: return "This Month"
        }
    }
}

public struct SoloLeaderboardResponse: Codable, Sendable, Equatable {
    public let period: String
    public let entries: [DailyEntry]
}

public struct PersonalBestsResponse: Codable, Sendable, Equatable {
    public let daily: DailyEntry?
    public let weekly: DailyEntry?
    public let monthly: DailyEntry?
    public let allTime: DailyEntry?

    enum CodingKeys: String, CodingKey {
        case daily
        case weekly
        case monthly
        case allTime = "all_time"
    }
}

// MARK: - Archive

public struct ArchivePlayedEntry: Codable, Sendable, Equatable {
    public let elapsedMs: Int

    enum CodingKeys: String, CodingKey {
        case elapsedMs = "elapsed_ms"
    }
}

public struct ArchiveDaySummary: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(kind.rawValue)-\(number)" }
    public let kind: DailyKind
    public let number: Int
    public let date: String
    public let stats: DayTimeStats?
    public let playedElapsedMs: Int?

    enum CodingKeys: String, CodingKey {
        case kind
        case number
        case date
        case stats
        case playedElapsedMs = "played_elapsed_ms"
        case elapsedMs = "elapsed_ms"
        case total
        case bestMs = "best_ms"
        case medianMs = "median_ms"
        case p25Ms = "p25_ms"
        case p75Ms = "p75_ms"
        case difficulty
    }

    public init(kind: DailyKind, number: Int, date: String, stats: DayTimeStats?, playedElapsedMs: Int?) {
        self.kind = kind
        self.number = number
        self.date = date
        self.stats = stats
        self.playedElapsedMs = playedElapsedMs
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = try container.decode(DailyKind.self, forKey: .kind)
        number = try container.decode(Int.self, forKey: .number)
        date = try container.decodeIfPresent(String.self, forKey: .date) ?? ""
        playedElapsedMs = try container.decodeIfPresent(Int.self, forKey: .playedElapsedMs)
            ?? container.decodeIfPresent(Int.self, forKey: .elapsedMs)
        if let nested = try container.decodeIfPresent(DayTimeStats.self, forKey: .stats) {
            stats = nested
        } else if let count = try container.decodeIfPresent(Int.self, forKey: .total),
                  let best = try container.decodeIfPresent(Int.self, forKey: .bestMs),
                  let median = try container.decodeIfPresent(Int.self, forKey: .medianMs) {
            let p25 = try container.decodeIfPresent(Int.self, forKey: .p25Ms)
            let p75 = try container.decodeIfPresent(Int.self, forKey: .p75Ms)
            let diff = try container.decodeIfPresent(DayDifficulty.self, forKey: .difficulty)
            stats = DayTimeStats(count: count, bestMs: best, medianMs: median, p25Ms: p25, p75Ms: p75, difficulty: diff)
        } else {
            stats = nil
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(kind, forKey: .kind)
        try container.encode(number, forKey: .number)
        try container.encode(date, forKey: .date)
        try container.encodeIfPresent(stats, forKey: .stats)
        try container.encodeIfPresent(playedElapsedMs, forKey: .playedElapsedMs)
    }
}

public struct ArchiveRowItem: Codable, Sendable, Equatable, Identifiable {
    public var id: String { date }
    public let date: String
    public let puzzle: ArchiveDaySummary?
    public let daily: ArchiveDaySummary?

    public init(date: String, puzzle: ArchiveDaySummary?, daily: ArchiveDaySummary?) {
        self.date = date
        self.puzzle = puzzle
        self.daily = daily
    }
}

/// Decodes both the extended JSON archive index (`rows` / `days`) and the current
/// lightweight `{ page, puzzle: { "1": { elapsed_ms } }, daily: { ... } }` format.
public struct ArchiveIndexResponse: Codable, Sendable, Equatable {
    public let page: Int
    public let pages: Int?
    public let rows: [ArchiveRowItem]
    public let playedPuzzle: [String: ArchivePlayedEntry]
    public let playedDaily: [String: ArchivePlayedEntry]

    enum CodingKeys: String, CodingKey {
        case page
        case pages
        case totalPages = "total_pages"
        case rows
        case days
        case puzzle
        case daily
    }

    public init(
        page: Int,
        pages: Int? = nil,
        rows: [ArchiveRowItem] = [],
        playedPuzzle: [String: ArchivePlayedEntry] = [:],
        playedDaily: [String: ArchivePlayedEntry] = [:]
    ) {
        self.page = page
        self.pages = pages
        self.rows = rows
        self.playedPuzzle = playedPuzzle
        self.playedDaily = playedDaily
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        page = try container.decodeIfPresent(Int.self, forKey: .page) ?? 1
        pages = try container.decodeIfPresent(Int.self, forKey: .pages)
            ?? container.decodeIfPresent(Int.self, forKey: .totalPages)
        playedPuzzle = (try? container.decode([String: ArchivePlayedEntry].self, forKey: .puzzle)) ?? [:]
        playedDaily = (try? container.decode([String: ArchivePlayedEntry].self, forKey: .daily)) ?? [:]

        if let decodedRows = try? container.decode([ArchiveRowItem].self, forKey: .rows) {
            rows = decodedRows
        } else if let decodedDays = try? container.decode([ArchiveRowItem].self, forKey: .days) {
            rows = decodedDays
        } else {
            rows = []
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(page, forKey: .page)
        try container.encodeIfPresent(pages, forKey: .pages)
        try container.encode(rows, forKey: .rows)
        try container.encode(playedPuzzle, forKey: .puzzle)
        try container.encode(playedDaily, forKey: .daily)
    }
}

public struct ArchiveLeaderboardRow: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(rank ?? 0)-\(displayName ?? "anon")-\(elapsedMs)" }
    public let rank: Int?
    public let displayName: String?
    public let elapsedMs: Int

    enum CodingKeys: String, CodingKey {
        case rank
        case displayName = "display_name"
        case elapsedMs = "elapsed_ms"
    }

    public init(rank: Int? = nil, displayName: String? = nil, elapsedMs: Int) {
        self.rank = rank
        self.displayName = displayName
        self.elapsedMs = elapsedMs
    }
}

public struct ArchiveDayResponse: Codable, Sendable, Equatable {
    public let kind: DailyKind
    public let number: Int
    public let date: String
    public let cards: [Int]?
    public let seed: UInt32?
    public let sets: [[Int]]?
    public let leaderboard: [ArchiveLeaderboardRow]
    public let stats: DayTimeStats?
    public let total: Int?
    public let result: DailyResult?

    enum CodingKeys: String, CodingKey {
        case kind
        case number
        case date
        case cards
        case board
        case seed
        case sets
        case leaderboard
        case stats
        case distribution
        case total
        case bestMs = "best_ms"
        case medianMs = "median_ms"
        case p25Ms = "p25_ms"
        case p75Ms = "p75_ms"
        case difficulty
        case result
    }

    public init(
        kind: DailyKind,
        number: Int,
        date: String,
        cards: [Int]? = nil,
        seed: UInt32? = nil,
        sets: [[Int]]? = nil,
        leaderboard: [ArchiveLeaderboardRow] = [],
        stats: DayTimeStats? = nil,
        total: Int? = nil,
        result: DailyResult? = nil
    ) {
        self.kind = kind
        self.number = number
        self.date = date
        self.cards = cards
        self.seed = seed
        self.sets = sets
        self.leaderboard = leaderboard
        self.stats = stats
        self.total = total
        self.result = result
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = try container.decode(DailyKind.self, forKey: .kind)
        number = try container.decode(Int.self, forKey: .number)
        date = try container.decode(String.self, forKey: .date)
        cards = try container.decodeIfPresent([Int].self, forKey: .cards)
            ?? container.decodeIfPresent([Int].self, forKey: .board)
        if let u32 = try? container.decodeIfPresent(UInt32.self, forKey: .seed) {
            seed = u32
        } else if let i64 = try? container.decodeIfPresent(Int64.self, forKey: .seed) {
            seed = UInt32(truncatingIfNeeded: i64)
        } else if let str = try? container.decodeIfPresent(String.self, forKey: .seed) {
            seed = UInt32(str)
        } else {
            seed = nil
        }
        sets = try container.decodeIfPresent([[Int]].self, forKey: .sets)
        leaderboard = try container.decodeIfPresent([ArchiveLeaderboardRow].self, forKey: .leaderboard) ?? []
        total = try container.decodeIfPresent(Int.self, forKey: .total)
        result = try container.decodeIfPresent(DailyResult.self, forKey: .result)

        if let nested = try container.decodeIfPresent(DayTimeStats.self, forKey: .stats)
            ?? container.decodeIfPresent(DayTimeStats.self, forKey: .distribution) {
            stats = nested
        } else if let count = total,
                  let best = try container.decodeIfPresent(Int.self, forKey: .bestMs),
                  let median = try container.decodeIfPresent(Int.self, forKey: .medianMs) {
            let p25 = try container.decodeIfPresent(Int.self, forKey: .p25Ms)
            let p75 = try container.decodeIfPresent(Int.self, forKey: .p75Ms)
            let diff = try container.decodeIfPresent(DayDifficulty.self, forKey: .difficulty)
            stats = DayTimeStats(count: count, bestMs: best, medianMs: median, p25Ms: p25, p75Ms: p75, difficulty: diff)
        } else {
            stats = nil
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(kind, forKey: .kind)
        try container.encode(number, forKey: .number)
        try container.encode(date, forKey: .date)
        try container.encodeIfPresent(cards, forKey: .cards)
        try container.encodeIfPresent(seed, forKey: .seed)
        try container.encodeIfPresent(sets, forKey: .sets)
        try container.encode(leaderboard, forKey: .leaderboard)
        try container.encodeIfPresent(stats, forKey: .stats)
        try container.encodeIfPresent(total, forKey: .total)
        try container.encodeIfPresent(result, forKey: .result)
    }
}

// MARK: - Account, Settings, Reminders, Push Devices, Feedback

public struct ReminderPreference: Codable, Sendable, Equatable {
    public let enabled: Bool
    public let minutes: Int

    enum CodingKeys: String, CodingKey {
        case enabled
        case minutes
    }

    public init(enabled: Bool, minutes: Int = 480) {
        self.enabled = enabled
        self.minutes = minutes
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        minutes = try container.decodeIfPresent(Int.self, forKey: .minutes) ?? 480
    }
}

public struct SettingsResponse: Codable, Sendable, Equatable {
    public let twoCardMode: Bool

    enum CodingKeys: String, CodingKey {
        case twoCardMode = "two_card_mode"
    }
}

public struct MeResponse: Codable, Sendable, Equatable {
    public let signedIn: Bool
    public let email: String?
    public let playerId: String?
    public let playerKey: String?
    public let displayName: String?
    public let twoCardMode: Bool?
    public let reminder: ReminderPreference?

    private struct NestedAccount: Decodable {
        let email: String?
        let reminderEnabled: Bool?

        enum CodingKeys: String, CodingKey {
            case email
            case reminderEnabled = "reminder_enabled"
        }
    }

    private struct NestedPlayer: Decodable {
        let id: String?
        let displayName: String?
        let twoCardMode: Bool?

        enum CodingKeys: String, CodingKey {
            case id
            case displayName = "display_name"
            case twoCardMode = "two_card_mode"
        }
    }

    enum CodingKeys: String, CodingKey {
        case signedIn = "signed_in"
        case email
        case playerId = "player_id"
        case playerKey = "player_key"
        case displayName = "display_name"
        case twoCardMode = "two_card_mode"
        case reminder
        case reminderEnabled = "reminder_enabled"
        case reminderMinutes = "reminder_minutes"
        case account
        case player
    }

    public init(
        signedIn: Bool,
        email: String? = nil,
        playerId: String? = nil,
        playerKey: String? = nil,
        displayName: String? = nil,
        twoCardMode: Bool? = nil,
        reminder: ReminderPreference? = nil
    ) {
        self.signedIn = signedIn
        self.email = email
        self.playerId = playerId
        self.playerKey = playerKey
        self.displayName = displayName
        self.twoCardMode = twoCardMode
        self.reminder = reminder
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let nestedAccount = try container.decodeIfPresent(NestedAccount.self, forKey: .account)
        let nestedPlayer = try container.decodeIfPresent(NestedPlayer.self, forKey: .player)

        email = try container.decodeIfPresent(String.self, forKey: .email) ?? nestedAccount?.email
        signedIn = try container.decodeIfPresent(Bool.self, forKey: .signedIn) ?? (email != nil)
        playerId = try container.decodeIfPresent(String.self, forKey: .playerId) ?? nestedPlayer?.id
        playerKey = try container.decodeIfPresent(String.self, forKey: .playerKey)
        displayName = try container.decodeIfPresent(String.self, forKey: .displayName) ?? nestedPlayer?.displayName
        twoCardMode = try container.decodeIfPresent(Bool.self, forKey: .twoCardMode) ?? nestedPlayer?.twoCardMode
        if let nested = try container.decodeIfPresent(ReminderPreference.self, forKey: .reminder) {
            reminder = nested
        } else if let enabled = try container.decodeIfPresent(Bool.self, forKey: .reminderEnabled) ?? nestedAccount?.reminderEnabled {
            let mins = try container.decodeIfPresent(Int.self, forKey: .reminderMinutes) ?? 480
            reminder = ReminderPreference(enabled: enabled, minutes: mins)
        } else {
            reminder = nil
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(signedIn, forKey: .signedIn)
        try container.encodeIfPresent(email, forKey: .email)
        try container.encodeIfPresent(playerId, forKey: .playerId)
        try container.encodeIfPresent(playerKey, forKey: .playerKey)
        try container.encodeIfPresent(displayName, forKey: .displayName)
        try container.encodeIfPresent(twoCardMode, forKey: .twoCardMode)
        try container.encodeIfPresent(reminder, forKey: .reminder)
    }
}

public struct SignInRedeemResponse: Decodable, Sendable, Equatable {
    public let ok: Bool
    public let token: String?
    public let email: String?
    public let playerId: String?
    public let playerKey: String?
    public let displayName: String?
    public let twoCardMode: Bool?
    public let reminder: ReminderPreference?

    enum CodingKeys: String, CodingKey {
        case ok
        case token
        case accessToken = "access_token"
        case sessionToken = "session_token"
        case bearerToken = "bearer_token"
        case email
        case playerId = "player_id"
        case playerKey = "player_key"
        case displayName = "display_name"
        case twoCardMode = "two_card_mode"
        case reminder
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ok = try container.decodeIfPresent(Bool.self, forKey: .ok) ?? true
        token = try container.decodeIfPresent(String.self, forKey: .token)
            ?? container.decodeIfPresent(String.self, forKey: .accessToken)
            ?? container.decodeIfPresent(String.self, forKey: .sessionToken)
            ?? container.decodeIfPresent(String.self, forKey: .bearerToken)
        email = try container.decodeIfPresent(String.self, forKey: .email)
        playerId = try container.decodeIfPresent(String.self, forKey: .playerId)
        playerKey = try container.decodeIfPresent(String.self, forKey: .playerKey)
        displayName = try container.decodeIfPresent(String.self, forKey: .displayName)
        twoCardMode = try container.decodeIfPresent(Bool.self, forKey: .twoCardMode)
        reminder = try container.decodeIfPresent(ReminderPreference.self, forKey: .reminder)
    }
}

public struct DeviceRegistrationRequest: Codable, Sendable, Equatable {
    public let token: String
    public let platform: String
    public let environment: String
    public let pushEnabled: Bool
    public let reminderMinutes: Int
    public let timeZone: String

    enum CodingKeys: String, CodingKey {
        case token
        case platform
        case environment
        case pushEnabled = "push_enabled"
        case reminderMinutes = "reminder_minutes"
        case timeZone = "time_zone"
    }

    public init(
        token: String,
        platform: String = "ios",
        environment: String,
        pushEnabled: Bool,
        reminderMinutes: Int,
        timeZone: String
    ) {
        self.token = token
        self.platform = platform
        self.environment = environment
        self.pushEnabled = pushEnabled
        self.reminderMinutes = reminderMinutes
        self.timeZone = timeZone
    }
}

public struct DeviceUpdateRequest: Codable, Sendable, Equatable {
    public let token: String?
    public let platform: String
    public let environment: String
    public let pushEnabled: Bool
    public let reminderMinutes: Int
    public let timeZone: String

    enum CodingKeys: String, CodingKey {
        case token
        case platform
        case environment
        case pushEnabled = "push_enabled"
        case reminderMinutes = "reminder_minutes"
        case timeZone = "time_zone"
    }
}

public struct DeviceResponse: Decodable, Sendable, Equatable {
    public let id: String
    public let pushEnabled: Bool?
    public let reminderMinutes: Int?
    public let timeZone: String?

    enum CodingKeys: String, CodingKey {
        case id
        case deviceId = "device_id"
        case pushEnabled = "push_enabled"
        case reminderMinutes = "reminder_minutes"
        case timeZone = "time_zone"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let str = try? container.decode(String.self, forKey: .id) {
            id = str
        } else if let intId = try? container.decode(Int.self, forKey: .id) {
            id = String(intId)
        } else if let str = try? container.decode(String.self, forKey: .deviceId) {
            id = str
        } else if let intId = try? container.decode(Int.self, forKey: .deviceId) {
            id = String(intId)
        } else {
            id = ""
        }
        pushEnabled = try container.decodeIfPresent(Bool.self, forKey: .pushEnabled)
        reminderMinutes = try container.decodeIfPresent(Int.self, forKey: .reminderMinutes)
        timeZone = try container.decodeIfPresent(String.self, forKey: .timeZone)
    }
}

public struct FeedbackRequest: Codable, Sendable {
    public let message: String
    public let contact: String
    public let website: String
    public let path: String
    public let mode: String?

    public init(message: String, contact: String, path: String = "/ios", mode: String? = nil) {
        self.message = message
        self.contact = contact
        self.website = ""
        self.path = path
        self.mode = mode
    }
}

public struct FeedbackResponse: Codable, Sendable, Equatable {
    public let ok: Bool
    public let id: Int?
    public let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case ok
        case id
        case createdAt = "created_at"
    }
}

public struct APIErrorPayload: Codable, Sendable {
    public let error: String?
    public let message: String?
}

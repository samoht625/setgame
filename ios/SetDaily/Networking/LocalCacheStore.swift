import Foundation

/// Cache keys for Set Daily's disk + in-memory Stale-While-Revalidate store.
public enum CacheKey {
    public static let classicPuzzleStatus = "classic_puzzle_status"
    public static let classicPuzzleActiveRun = "classic_puzzle_active_run"
    public static let dailyDealStatus = "daily_deal_status"
    public static let dailyDealActiveRun = "daily_deal_active_run"
    public static let archiveIndex = "archive_index_p1"
    public static let practicePersonalBests = "practice_personal_bests"
    public static let accountProfile = "account_profile"

    public static func archiveDay(kind: DailyKind, number: Int) -> String {
        "archive_day_\(kind.rawValue)_\(number)"
    }

    public static func dailyCompare(date: String, playerId: String) -> String {
        let safeDate = sanitize(date)
        let safePlayer = sanitize(playerId)
        return "daily_compare_\(safeDate)_\(safePlayer)"
    }

    public static func practiceLeaderboard(period: SoloLeaderboardPeriod) -> String {
        "practice_leaderboard_\(period.rawValue)"
    }

    public static func sanitize(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let mapped = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        return String(mapped)
    }
}

/// Wrapper storing the cached value alongside its write timestamp.
public struct CachedEntry<Value: Codable & Sendable>: Codable, Sendable {
    public let storedAt: Date
    public let value: Value

    public init(storedAt: Date = Date(), value: Value) {
        self.storedAt = storedAt
        self.value = value
    }
}

/// Local snapshot of an in-progress Classic Puzzle run so relaunching resumes
/// straight into the 12-card board on frame 0, even while offline.
public struct CachedPuzzleRun: Codable, Sendable, Equatable {
    public let date: String
    public let number: Int
    public let nextAt: String
    public let gameId: String
    public let cards: [Int]
    public let found: [PuzzleClaim]
    public let misses: Int
    public let attempts: String
    public let startedAt: Date

    public init(
        date: String,
        number: Int,
        nextAt: String,
        gameId: String,
        cards: [Int],
        found: [PuzzleClaim],
        misses: Int,
        attempts: String,
        startedAt: Date
    ) {
        self.date = date
        self.number = number
        self.nextAt = nextAt
        self.gameId = gameId
        self.cards = cards
        self.found = found
        self.misses = misses
        self.attempts = attempts
        self.startedAt = startedAt
    }

    /// Returns false once the puzzle's Pacific day cutoff (`nextAt`) has passed.
    public func isValid(at now: Date = Date()) -> Bool {
        guard cards.count == 12 else { return false }
        if let cutoff = TimeFormatting.parseISO8601(nextAt) {
            return now < cutoff
        }
        return true
    }
}

/// Local snapshot of an in-progress Daily Deal run so relaunching resumes
/// straight into the 81-card deal on frame 0, even while offline.
public struct CachedDailyRun: Codable, Sendable, Equatable {
    public let date: String
    public let number: Int
    public let nextAt: String
    public let gameId: String
    public let seed: UInt32
    public let events: [ClaimEvent]
    public let misses: Int
    public let startedAt: Date

    public init(
        date: String,
        number: Int,
        nextAt: String,
        gameId: String,
        seed: UInt32,
        events: [ClaimEvent],
        misses: Int,
        startedAt: Date
    ) {
        self.date = date
        self.number = number
        self.nextAt = nextAt
        self.gameId = gameId
        self.seed = seed
        self.events = events
        self.misses = misses
        self.startedAt = startedAt
    }

    public func isValid(at now: Date = Date()) -> Bool {
        if let cutoff = TimeFormatting.parseISO8601(nextAt) {
            return now < cutoff
        }
        return true
    }
}

/// Cached Archive page 1 summary rows.
public struct CachedArchiveIndex: Codable, Sendable, Equatable {
    public let rows: [ArchiveRowItem]
    public let totalPages: Int?

    public init(rows: [ArchiveRowItem], totalPages: Int?) {
        self.rows = rows
        self.totalPages = totalPages
    }
}

/// Cached account and preference summary so Settings opens with live values on frame 0.
public struct CachedAccountProfile: Codable, Sendable, Equatable {
    public let playerId: String
    public let signedInEmail: String?
    public let displayName: String
    public let twoCardMode: Bool
    public let emailReminderEnabled: Bool
    public let emailReminderMinutes: Int

    public init(
        playerId: String,
        signedInEmail: String?,
        displayName: String,
        twoCardMode: Bool,
        emailReminderEnabled: Bool,
        emailReminderMinutes: Int
    ) {
        self.playerId = playerId
        self.signedInEmail = signedInEmail
        self.displayName = displayName
        self.twoCardMode = twoCardMode
        self.emailReminderEnabled = emailReminderEnabled
        self.emailReminderMinutes = emailReminderMinutes
    }
}

/// Lightweight in-memory + JSON disk cache stored in `Library/Caches/SetDailyCache`.
/// Reads are synchronous so ViewModel `init()` hydrates real data on frame 0 without spinners.
public final class LocalCacheStore: @unchecked Sendable {
    public static let shared = LocalCacheStore()

    public let directoryURL: URL

    private let lock = NSLock()
    private let writeQueue = DispatchQueue(label: "app.setdaily.local-cache-writer", qos: .utility)
    private var memoryCache: [String: Data] = [:]

    public init(directoryURL: URL? = nil) {
        if let directoryURL {
            self.directoryURL = directoryURL
        } else {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            self.directoryURL = caches.appendingPathComponent("SetDailyCache", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: self.directoryURL, withIntermediateDirectories: true)
    }

    // MARK: - Synchronous Reads (Frame-0 Hydration)

    public func load<T: Codable & Sendable>(_ type: T.Type, forKey key: String) -> T? {
        loadEntry(type, forKey: key)?.value
    }

    public func loadEntry<T: Codable & Sendable>(_ type: T.Type, forKey key: String) -> CachedEntry<T>? {
        guard let data = readRawData(forKey: key) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(CachedEntry<T>.self, from: data)
    }

    public func contains(key: String) -> Bool {
        let safeKey = CacheKey.sanitize(key)
        lock.lock()
        let inMemory = memoryCache[safeKey] != nil
        lock.unlock()
        if inMemory { return true }
        return FileManager.default.fileExists(atPath: fileURL(forSafeKey: safeKey).path)
    }

    // MARK: - Writes & Eviction

    /// Persists a value to the in-memory cache immediately and writes atomically to disk.
    /// Pass `immediately: true` for crash/relaunch-critical snapshots such as an active game board.
    public func save<T: Codable & Sendable>(
        _ value: T,
        forKey key: String,
        storedAt: Date = Date(),
        immediately: Bool = false
    ) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let entry = CachedEntry(storedAt: storedAt, value: value)
        guard let data = try? encoder.encode(entry) else { return }

        let safeKey = CacheKey.sanitize(key)
        let targetURL = fileURL(forSafeKey: safeKey)

        lock.lock()
        let unchanged = (memoryCache[safeKey] == data)
        memoryCache[safeKey] = data
        lock.unlock()

        if unchanged && FileManager.default.fileExists(atPath: targetURL.path) {
            return
        }

        if immediately {
            writeQueue.sync {
                Self.writeAtomically(data, to: targetURL, directory: self.directoryURL)
            }
        } else {
            writeQueue.async {
                Self.writeAtomically(data, to: targetURL, directory: self.directoryURL)
            }
        }
    }

    public func remove(forKey key: String) {
        let safeKey = CacheKey.sanitize(key)
        let targetURL = fileURL(forSafeKey: safeKey)

        lock.lock()
        memoryCache.removeValue(forKey: safeKey)
        lock.unlock()

        writeQueue.async {
            try? FileManager.default.removeItem(at: targetURL)
        }
    }

    public func removeAll(matchingPrefix prefix: String) {
        let safePrefix = CacheKey.sanitize(prefix)

        lock.lock()
        for key in Array(memoryCache.keys) where key.hasPrefix(safePrefix) {
            memoryCache.removeValue(forKey: key)
        }
        lock.unlock()

        let dir = self.directoryURL
        writeQueue.async {
            guard let files = try? FileManager.default.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: nil
            ) else { return }
            for file in files where file.deletingPathExtension().lastPathComponent.hasPrefix(safePrefix) {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    /// Clears all user-specific dynamic caches (used when switching accounts or signing out).
    public func clearUserScopedCaches() {
        remove(forKey: CacheKey.classicPuzzleStatus)
        remove(forKey: CacheKey.classicPuzzleActiveRun)
        remove(forKey: CacheKey.dailyDealStatus)
        remove(forKey: CacheKey.dailyDealActiveRun)
        remove(forKey: CacheKey.archiveIndex)
        remove(forKey: CacheKey.practicePersonalBests)
        remove(forKey: CacheKey.accountProfile)
        removeAll(matchingPrefix: "daily_compare_")
        removeAll(matchingPrefix: "archive_day_")
    }

    public func clearAll() {
        lock.lock()
        memoryCache.removeAll()
        lock.unlock()

        let dir = self.directoryURL
        writeQueue.sync {
            try? FileManager.default.removeItem(at: dir)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    /// Waits for all queued background disk writes to finish. Useful in unit tests.
    public func flush() {
        writeQueue.sync {}
    }

    // MARK: - Helpers

    private func readRawData(forKey key: String) -> Data? {
        let safeKey = CacheKey.sanitize(key)
        lock.lock()
        if let cached = memoryCache[safeKey] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let url = fileURL(forSafeKey: safeKey)
        guard let diskData = try? Data(contentsOf: url) else { return nil }

        lock.lock()
        if memoryCache[safeKey] == nil {
            memoryCache[safeKey] = diskData
        }
        let result = memoryCache[safeKey]
        lock.unlock()
        return result
    }

    private func fileURL(forSafeKey safeKey: String) -> URL {
        directoryURL.appendingPathComponent("\(safeKey).json", isDirectory: false)
    }

    private static func writeAtomically(_ data: Data, to url: URL, directory: URL) {
        if !FileManager.default.fileExists(atPath: directory.path) {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        try? data.write(to: url, options: .atomic)
    }
}

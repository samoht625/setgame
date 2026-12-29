import Foundation
import Observation

@Observable
@MainActor
public final class ArchiveViewModel {
    public let cache: LocalCacheStore

    public var rows: [ArchiveRowItem] = []
    public var isLoading = false
    public var isLoadingMore = false
    public var errorMessage: String?
    public var currentPage = 1
    public var totalPages: Int?

    public var hasMorePages: Bool {
        if let totalPages {
            return currentPage < totalPages
        }
        return false
    }

    private var firstPageTask: Task<Void, Never>?
    private var prefetchTask: Task<Void, Never>?
    private var inFlightDayKeys: Set<String> = []

    public init(cache: LocalCacheStore = .shared) {
        self.cache = cache
        hydrateFromCache()
    }

    /// Synchronously restores cached archive page 1 rows on frame 0.
    public func hydrateFromCache() {
        if let cached = cache.load(CachedArchiveIndex.self, forKey: CacheKey.archiveIndex),
           !cached.rows.isEmpty {
            self.rows = cached.rows
            self.totalPages = cached.totalPages
            self.currentPage = 1
        }
    }

    public func loadFirstPage(appState: AppState) async {
        if let existing = firstPageTask {
            await existing.value
            return
        }
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performLoadFirstPage(appState: appState)
        }
        firstPageTask = task
        await task.value
        firstPageTask = nil
    }

    private func performLoadFirstPage(appState: AppState) async {
        let hadRows = !rows.isEmpty
        if !hadRows {
            isLoading = true
        }
        errorMessage = nil
        defer { isLoading = false }

        do {
            let response = try await appState.api.fetchArchiveIndex(page: 1)
            let resolvedRows: [ArchiveRowItem]
            if !response.rows.isEmpty {
                resolvedRows = response.rows
            } else {
                // Fallback when talking to pre-JSON-rows /api/archive: build calendar rows from launch date
                resolvedRows = Self.buildFallbackRows(
                    playedPuzzle: response.playedPuzzle,
                    playedDaily: response.playedDaily
                )
            }

            self.currentPage = 1
            if self.totalPages != response.pages {
                self.totalPages = response.pages
            }
            if self.rows != resolvedRows {
                self.rows = resolvedRows
            }
            cache.save(
                CachedArchiveIndex(rows: resolvedRows, totalPages: response.pages),
                forKey: CacheKey.archiveIndex
            )
        } catch {
            if rows.isEmpty {
                self.errorMessage = error.localizedDescription
            }
        }
    }

    public func loadNextPage(appState: AppState) async {
        guard hasMorePages, !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let nextPage = currentPage + 1
        do {
            let response = try await appState.api.fetchArchiveIndex(page: nextPage)
            currentPage = nextPage
            totalPages = response.pages ?? totalPages
            rows.append(contentsOf: response.rows)
        } catch {
            // Ignore pagination failures quietly
        }
    }

    /// Quietly prefetches the top `rowCount` (default 5) most recent archive days with bounded
    /// low-priority concurrency, skipping any day already permanently cached on disk.
    public func prefetchRecentDays(appState: AppState, rowCount: Int = 5) {
        let targets: [(kind: DailyKind, number: Int)] = rows.prefix(rowCount).flatMap { row in
            var pairs: [(DailyKind, Int)] = []
            if let puzzle = row.puzzle {
                pairs.append((.puzzle, puzzle.number))
            }
            if let daily = row.daily {
                pairs.append((.daily, daily.number))
            }
            return pairs
        }

        let uncached = targets.filter { target in
            let key = CacheKey.archiveDay(kind: target.kind, number: target.number)
            return !cache.contains(key: key) && !inFlightDayKeys.contains(key)
        }
        guard !uncached.isEmpty else { return }

        prefetchTask?.cancel()
        let api = appState.api
        let cache = self.cache

        for target in uncached {
            inFlightDayKeys.insert(CacheKey.archiveDay(kind: target.kind, number: target.number))
        }

        prefetchTask = Task(priority: .utility) { [weak self] in
            let maxConcurrency = 2
            await withTaskGroup(of: (String, ArchiveDayResponse?).self) { group in
                var iterator = uncached.makeIterator()
                for _ in 0..<maxConcurrency {
                    guard let next = iterator.next() else { break }
                    let key = CacheKey.archiveDay(kind: next.kind, number: next.number)
                    group.addTask(priority: .utility) {
                        let fetched = try? await api.fetchArchiveDay(kind: next.kind, number: next.number)
                        return (key, fetched)
                    }
                }

                while let (key, fetched) = await group.next() {
                    if let fetched {
                        cache.save(fetched, forKey: key)
                    }
                    await MainActor.run {
                        self?.inFlightDayKeys.remove(key)
                    }
                    if !Task.isCancelled, let next = iterator.next() {
                        let nextKey = CacheKey.archiveDay(kind: next.kind, number: next.number)
                        group.addTask(priority: .utility) {
                            let nextFetched = try? await api.fetchArchiveDay(kind: next.kind, number: next.number)
                            return (nextKey, nextFetched)
                        }
                    }
                }
            }
            await MainActor.run {
                for target in uncached {
                    self?.inFlightDayKeys.remove(CacheKey.archiveDay(kind: target.kind, number: target.number))
                }
            }
        }
    }

    public func resetForAccountChange(appState: AppState) async {
        prefetchTask?.cancel()
        prefetchTask = nil
        firstPageTask?.cancel()
        firstPageTask = nil
        inFlightDayKeys.removeAll()
        rows = []
        totalPages = nil
        currentPage = 1
        await loadFirstPage(appState: appState)
    }

    /// Builds recent closed-day rows from Pacific calendar when the server returns only played maps.
    public static func buildFallbackRows(
        playedPuzzle: [String: ArchivePlayedEntry],
        playedDaily: [String: ArchivePlayedEntry],
        now: Date = Date()
    ) -> [ArchiveRowItem] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .current

        // ClassicPuzzle::LAUNCH_DATE = 2026-10-25
        var launchComponents = DateComponents()
        launchComponents.year = 2026
        launchComponents.month = 10
        launchComponents.day = 25
        guard let launchDate = calendar.date(from: launchComponents) else { return [] }

        // A day closes at 12:15 AM Pacific the following morning
        let cutoffAdjusted = now.addingTimeInterval(-15 * 60)
        let todayStart = calendar.startOfDay(for: cutoffAdjusted)
        guard let lastClosed = calendar.date(byAdding: .day, value: -1, to: todayStart) else { return [] }

        let totalDays = (calendar.dateComponents([.day], from: launchDate, to: lastClosed).day ?? -1) + 1
        guard totalDays > 0 else { return [] }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"

        let count = min(totalDays, 30)
        var result: [ArchiveRowItem] = []
        for offset in 0..<count {
            guard let date = calendar.date(byAdding: .day, value: -offset, to: lastClosed) else { continue }
            let number = totalDays - offset
            let iso = formatter.string(from: date)
            let pPlayed = playedPuzzle[String(number)]?.elapsedMs
            let dPlayed = playedDaily[String(number)]?.elapsedMs
            result.append(ArchiveRowItem(
                date: iso,
                puzzle: ArchiveDaySummary(kind: .puzzle, number: number, date: iso, stats: nil, playedElapsedMs: pPlayed),
                daily: ArchiveDaySummary(kind: .daily, number: number, date: iso, stats: nil, playedElapsedMs: dPlayed)
            ))
        }
        return result
    }
}

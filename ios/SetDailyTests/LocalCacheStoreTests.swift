import Foundation
import XCTest
@testable import SetDaily

final class LocalCacheStoreTests: XCTestCase {
    private var tempDir: URL!
    private var store: LocalCacheStore!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SetDailyCacheTests-\(UUID().uuidString)", isDirectory: true)
        store = LocalCacheStore(directoryURL: tempDir)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        store = nil
        tempDir = nil
        super.tearDown()
    }

    func testDiskAndMemoryCacheHitAcrossInstances() {
        let status = makePuzzleStatus(date: "2026-12-29", number: 66, total: 14, leaderboardCount: 2)
        store.save(status, forKey: CacheKey.classicPuzzleStatus, immediately: true)

        XCTAssertTrue(store.contains(key: CacheKey.classicPuzzleStatus))
        XCTAssertEqual(store.load(DailyStatusResponse.self, forKey: CacheKey.classicPuzzleStatus), status)

        // Fresh LocalCacheStore pointing at the same directory simulates an app relaunch (cold memory, warm disk)
        let relaunchedStore = LocalCacheStore(directoryURL: tempDir)
        XCTAssertEqual(
            relaunchedStore.load(DailyStatusResponse.self, forKey: CacheKey.classicPuzzleStatus),
            status
        )
    }

    @MainActor
    func testClassicPuzzleHydratesCachedActive12CardBoardImmediately() {
        let cards = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]
        let futureNextAt = ISO8601DateFormatter().string(from: Date().addingTimeInterval(3600))
        let run = CachedPuzzleRun(
            date: "2026-12-29",
            number: 66,
            nextAt: futureNextAt,
            gameId: "game-123",
            cards: cards,
            found: [PuzzleClaim(cards: [1, 2, 3], tMs: 4200)],
            misses: 1,
            attempts: "mh",
            startedAt: Date().addingTimeInterval(-12)
        )
        store.save(run, forKey: CacheKey.classicPuzzleActiveRun, immediately: true)

        // Simulate cold relaunch with a fresh store instance reading from disk
        let relaunchedStore = LocalCacheStore(directoryURL: tempDir)
        let vm = ClassicPuzzleViewModel(cache: relaunchedStore)
        defer { vm.stopTimer() }

        XCTAssertEqual(vm.phase, .playing)
        XCTAssertEqual(vm.cards, cards)
        XCTAssertEqual(vm.found.count, 1)
        XCTAssertEqual(vm.misses, 1)
        XCTAssertEqual(vm.gameId, "game-123")
        XCTAssertEqual(vm.puzzleNumber, 66)
    }

    @MainActor
    func testClassicPuzzleSWRBackgroundRefreshDoesNotResetActiveBoardOrSelection() {
        let cards = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]
        let futureNextAt = ISO8601DateFormatter().string(from: Date().addingTimeInterval(3600))
        let initialStart = Date().addingTimeInterval(-25)
        let run = CachedPuzzleRun(
            date: "2026-12-29",
            number: 66,
            nextAt: futureNextAt,
            gameId: "game-active",
            cards: cards,
            found: [PuzzleClaim(cards: [1, 2, 3], tMs: 3100)],
            misses: 0,
            attempts: "h",
            startedAt: initialStart
        )
        store.save(run, forKey: CacheKey.classicPuzzleActiveRun, immediately: true)

        let vm = ClassicPuzzleViewModel(cache: store)
        defer { vm.stopTimer() }

        vm.selectedCards = [4, 5]
        let capturedStartedAt = vm.startedAt

        // Background revalidation arrives with an updated leaderboard for the same date
        let updatedStatus = makePuzzleStatus(date: "2026-12-29", number: 66, total: 99, leaderboardCount: 3)
        vm.applyFetchedStatus(updatedStatus)

        XCTAssertEqual(vm.phase, .playing)
        XCTAssertEqual(vm.cards, cards)
        XCTAssertEqual(vm.selectedCards, [4, 5], "SWR refresh must never clear active card selection")
        XCTAssertEqual(vm.found.count, 1, "SWR refresh must never reset found sets")
        XCTAssertEqual(vm.startedAt, capturedStartedAt, "SWR refresh must never reset active timer")
        XCTAssertEqual(vm.status?.total, 99, "SWR refresh should silently update leaderboard/status")
    }

    @MainActor
    func testClassicPuzzleDayRolloverClearsStaleActiveRun() {
        let cards = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]
        let futureNextAt = ISO8601DateFormatter().string(from: Date().addingTimeInterval(3600))
        let run = CachedPuzzleRun(
            date: "2026-12-28",
            number: 65,
            nextAt: futureNextAt,
            gameId: "old-game",
            cards: cards,
            found: [],
            misses: 0,
            attempts: "",
            startedAt: Date().addingTimeInterval(-30)
        )
        store.save(run, forKey: CacheKey.classicPuzzleActiveRun, immediately: true)

        let vm = ClassicPuzzleViewModel(cache: store)
        defer { vm.stopTimer() }
        XCTAssertEqual(vm.phase, .playing)

        // Server returns next day's status
        let nextDayStatus = makePuzzleStatus(date: "2026-12-29", number: 66, total: 5, leaderboardCount: 1)
        vm.applyFetchedStatus(nextDayStatus)
        store.flush()

        XCTAssertEqual(vm.phase, .ready)
        XCTAssertEqual(vm.puzzleNumber, 66)
        XCTAssertEqual(vm.puzzleDate, "2026-12-29")
        XCTAssertNil(store.load(CachedPuzzleRun.self, forKey: CacheKey.classicPuzzleActiveRun))
    }

    @MainActor
    func testDailyDealHydratesCachedRunAndReplaysEventsWithoutResetOnRefresh() {
        let seed: UInt32 = 42
        let initialDeal = SoloDeal(seed: seed)
        let firstSet = SetRules.setsIn(board: initialDeal.board).first!
        let futureNextAt = ISO8601DateFormatter().string(from: Date().addingTimeInterval(3600))

        let cachedRun = CachedDailyRun(
            date: "2026-12-29",
            number: 66,
            nextAt: futureNextAt,
            gameId: "daily-42",
            seed: seed,
            events: [ClaimEvent(cards: firstSet, tMs: 2500)],
            misses: 0,
            startedAt: Date().addingTimeInterval(-15)
        )
        store.save(cachedRun, forKey: CacheKey.dailyDealActiveRun, immediately: true)

        let relaunchedStore = LocalCacheStore(directoryURL: tempDir)
        let vm = DailyDealViewModel(cache: relaunchedStore)
        defer { vm.stopTimer() }

        XCTAssertEqual(vm.phase, .playing)
        XCTAssertEqual(vm.events.count, 1)
        XCTAssertNotNil(vm.deal)
        vm.selectedCards = Array((vm.deal?.board ?? []).prefix(2))
        let expectedSelection = vm.selectedCards

        let updatedStatus = makePuzzleStatus(date: "2026-12-29", number: 66, total: 25, leaderboardCount: 2)
        vm.applyFetchedStatus(updatedStatus)

        XCTAssertEqual(vm.phase, .playing)
        XCTAssertEqual(vm.selectedCards, expectedSelection)
        XCTAssertEqual(vm.status?.total, 25)
    }

    func testImmutableArchiveDayCachesPermanentlyOnDisk() {
        let day = ArchiveDayResponse(
            kind: .puzzle,
            number: 64,
            date: "2026-12-27",
            cards: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12],
            leaderboard: [ArchiveLeaderboardRow(rank: 1, displayName: "Tido", elapsedMs: 31_200)],
            stats: DayTimeStats(count: 40, bestMs: 31_200, medianMs: 65_000, p25Ms: 48_000, p75Ms: 89_000, difficulty: .medium),
            total: 40
        )

        let key = CacheKey.archiveDay(kind: .puzzle, number: 64)
        store.save(day, forKey: key, immediately: true)

        let relaunchedStore = LocalCacheStore(directoryURL: tempDir)
        XCTAssertTrue(relaunchedStore.contains(key: key))
        let loaded = relaunchedStore.load(ArchiveDayResponse.self, forKey: key)
        XCTAssertEqual(loaded, day)
        XCTAssertEqual(loaded?.cards?.count, 12)
        XCTAssertEqual(loaded?.leaderboard.first?.displayName, "Tido")
    }

    @MainActor
    func testPracticeStartsSynchronouslyAndSwitchesCachedLeaderboardsInstantly() {
        let dailyEntries = [DailyEntry(playerId: "p1", displayName: "Alice", elapsedMs: 112_000)]
        let weeklyEntries = [DailyEntry(playerId: "p2", displayName: "Bob", elapsedMs: 98_500)]
        store.save(dailyEntries, forKey: CacheKey.practiceLeaderboard(period: .daily), immediately: true)
        store.save(weeklyEntries, forKey: CacheKey.practiceLeaderboard(period: .weekly), immediately: true)

        let vm = PracticeViewModel(cache: store)
        defer { vm.stopTimer() }

        // Frame-0 leaderboard availability with zero network call
        XCTAssertEqual(vm.leaderboardEntries, dailyEntries)
        vm.selectedPeriod = .weekly
        XCTAssertEqual(vm.leaderboardEntries, weeklyEntries)

        // 0 ms synchronous start without waiting on network
        let appState = AppState(cache: store, bootstrapAccount: false)
        vm.startNewGame(appState: appState)
        XCTAssertEqual(vm.phase, .playing)
        XCTAssertNotNil(vm.deal)
        XCTAssertEqual(vm.deal?.board.count, 12)
    }

    func testMeResponseDecodesRailsNestedPayloadAndReminderFallback() throws {
        let json = """
        {
          "signed_in": true,
          "account": {
            "id": 7,
            "email": "tido@example.com",
            "reminder_enabled": true
          },
          "player": {
            "id": "player-uuid-1",
            "display_name": "Tido",
            "two_card_mode": true
          },
          "reminder": {
            "enabled": true,
            "on_since": "2026-12-01T16:00:00Z"
          }
        }
        """
        let decoded = try JSONDecoder().decode(MeResponse.self, from: Data(json.utf8))
        XCTAssertTrue(decoded.signedIn)
        XCTAssertEqual(decoded.email, "tido@example.com")
        XCTAssertEqual(decoded.playerId, "player-uuid-1")
        XCTAssertEqual(decoded.displayName, "Tido")
        XCTAssertEqual(decoded.twoCardMode, true)
        XCTAssertEqual(decoded.reminder?.enabled, true)
        XCTAssertEqual(decoded.reminder?.minutes, 480)
    }

    // MARK: - Helpers

    private func makePuzzleStatus(date: String, number: Int, total: Int, leaderboardCount: Int) -> DailyStatusResponse {
        let entries = (0..<leaderboardCount).map { idx in
            DailyEntry(
                playerId: "p-\(idx)",
                displayName: "Player \(idx + 1)",
                elapsedMs: 30_000 + idx * 5_000
            )
        }
        return DailyStatusResponse(
            date: date,
            number: number,
            nextAt: ISO8601DateFormatter().string(from: Date().addingTimeInterval(3600)),
            total: total,
            stats: DayTimeStats(count: total, bestMs: 30_000, medianMs: 60_000, p25Ms: 45_000, p75Ms: 80_000, difficulty: .medium),
            leaderboard: entries,
            me: DailyMe(attempted: false, resumable: nil, streak: 3, result: nil, yesterday: nil)
        )
    }
}

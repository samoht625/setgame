import UIKit
import XCTest
@testable import SetDaily

final class APIDecodingTests: XCTestCase {
    private let decoder = JSONDecoder()

    func testDecodePuzzleStatusWithDifficultyAndYesterday() throws {
        let json = """
        {
          "date": "2026-12-29",
          "number": 66,
          "next_at": "2026-12-30T08:00:00Z",
          "total": 42,
          "stats": {
            "count": 42,
            "best_ms": 28400,
            "median_ms": 71200,
            "p25_ms": 52100,
            "p75_ms": 98400,
            "difficulty": "hard"
          },
          "leaderboard": [
            {
              "player_id": "p-1",
              "display_name": "Tido",
              "elapsed_ms": 28400,
              "misses": 0,
              "completed_at": "2026-12-29T16:05:10Z",
              "replay": false
            }
          ],
          "me": {
            "attempted": true,
            "streak": 5,
            "result": {
              "display_name": "Tido",
              "elapsed_ms": 28400,
              "misses": 0,
              "rank": 1,
              "total": 42,
              "streak": 5,
              "marks": "hhhhhh",
              "share_token": "tok_123",
              "replay": false
            },
            "yesterday": {
              "kind": "puzzle",
              "date": "2026-12-28",
              "number": 65,
              "elapsed_ms": 54100,
              "rank": 4,
              "total": 39,
              "percentile": 11,
              "median_ms": 68000,
              "best_ms": 31000,
              "p25_ms": 48000,
              "p75_ms": 91000,
              "streak": 4,
              "marks": "hhmhhhh",
              "share_token": "tok_prev"
            }
          }
        }
        """

        let status = try decoder.decode(DailyStatusResponse.self, from: Data(json.utf8))
        XCTAssertEqual(status.number, 66)
        XCTAssertEqual(status.stats?.difficulty, .hard)
        XCTAssertEqual(status.stats?.p25Ms, 52100)
        XCTAssertEqual(status.stats?.p75Ms, 98400)
        XCTAssertEqual(status.me.streak, 5)
        XCTAssertEqual(status.me.result?.marks, "hhhhhh")
        XCTAssertEqual(status.me.yesterday?.rank, 4)
        XCTAssertEqual(status.me.yesterday?.percentile, 11)
    }

    func testDecodeDailyComparison() throws {
        let json = """
        {
          "date": "2026-12-29",
          "number": 66,
          "seed": 42,
          "me": {
            "display_name": "You",
            "elapsed_ms": 145000,
            "rank": 2,
            "claims": [{"cards": [38, 7, 78], "t_ms": 4200}]
          },
          "them": {
            "display_name": "Rose",
            "elapsed_ms": 132000,
            "rank": 1,
            "claims": [{"cards": [38, 7, 78], "t_ms": 3100}]
          }
        }
        """

        let comparison = try decoder.decode(DailyComparisonResponse.self, from: Data(json.utf8))
        XCTAssertEqual(comparison.seed, 42)
        XCTAssertEqual(comparison.me.claims.count, 1)
        XCTAssertEqual(comparison.them.rank, 1)
    }

    func testDecodeArchiveIndexLegacyAndRichFormats() throws {
        let legacyJson = """
        {
          "page": 1,
          "puzzle": { "65": { "elapsed_ms": 54100 } },
          "daily": { "65": { "elapsed_ms": 182300 } }
        }
        """
        let legacy = try decoder.decode(ArchiveIndexResponse.self, from: Data(legacyJson.utf8))
        XCTAssertEqual(legacy.page, 1)
        XCTAssertEqual(legacy.playedPuzzle["65"]?.elapsedMs, 54100)
        XCTAssertEqual(legacy.playedDaily["65"]?.elapsedMs, 182300)

        let richJson = """
        {
          "page": 1,
          "pages": 3,
          "rows": [
            {
              "date": "2026-12-28",
              "puzzle": {
                "kind": "puzzle",
                "number": 65,
                "date": "2026-12-28",
                "played_elapsed_ms": 54100,
                "stats": {
                  "count": 39,
                  "best_ms": 31000,
                  "median_ms": 68000,
                  "p25_ms": 48000,
                  "p75_ms": 91000,
                  "difficulty": "medium"
                }
              }
            }
          ]
        }
        """
        let rich = try decoder.decode(ArchiveIndexResponse.self, from: Data(richJson.utf8))
        XCTAssertEqual(rich.pages, 3)
        XCTAssertEqual(rich.rows.count, 1)
        XCTAssertEqual(rich.rows[0].puzzle?.stats?.difficulty, .medium)
        XCTAssertEqual(rich.rows[0].puzzle?.playedElapsedMs, 54100)
    }

    /// `/api/archive?stats=1` as the server writes it: every closed day with its
    /// rating, beside the played maps the website reads.
    func testDecodeArchiveIndexWithRatings() throws {
        let json = """
        {
          "page": 1,
          "pages": 3,
          "rows": [
            {
              "date": "2026-12-28",
              "puzzle": {
                "kind": "puzzle", "number": 65, "date": "2026-12-28",
                "stats": { "count": 14, "best_ms": 28141, "median_ms": 69756, "p25_ms": 59123, "p75_ms": 85173, "difficulty": "easy" },
                "played_elapsed_ms": 117000
              },
              "daily": {
                "kind": "daily", "number": 65, "date": "2026-12-28",
                "stats": { "count": 3, "best_ms": 225722, "median_ms": 313555, "p25_ms": null, "p75_ms": null, "difficulty": "hard" },
                "played_elapsed_ms": null
              }
            },
            {
              "date": "2026-12-27",
              "puzzle": { "kind": "puzzle", "number": 64, "date": "2026-12-27", "stats": null, "played_elapsed_ms": null },
              "daily": null
            }
          ],
          "puzzle": { "65": { "elapsed_ms": 117000 } },
          "daily": {}
        }
        """
        let index = try decoder.decode(ArchiveIndexResponse.self, from: Data(json.utf8))
        XCTAssertEqual(index.pages, 3)
        XCTAssertEqual(index.rows.map(\.date), ["2026-12-28", "2026-12-27"])

        let puzzle = try XCTUnwrap(index.rows[0].puzzle)
        XCTAssertEqual(puzzle.stats?.difficulty, .easy)
        XCTAssertEqual(puzzle.stats?.finishersLabel, "14 finishers")
        XCTAssertEqual(puzzle.playedElapsedMs, 117_000)

        let daily = try XCTUnwrap(index.rows[0].daily)
        XCTAssertEqual(daily.stats?.difficulty, .hard)
        XCTAssertNil(daily.stats?.p25Ms)
        XCTAssertNil(daily.playedElapsedMs)

        XCTAssertNil(index.rows[1].puzzle?.stats, "too few finishers for a rating")
        XCTAssertNil(index.rows[1].daily)
        XCTAssertEqual(index.playedPuzzle["65"]?.elapsedMs, 117_000)
    }

    /// `/api/archive/:kind/:number?stats=1`: the player's result and the day's rating.
    func testDecodeArchiveDayWithRating() throws {
        let json = """
        {
          "kind": "daily", "number": 65, "date": "2026-12-28", "result": null,
          "stats": { "count": 1, "best_ms": 225722, "median_ms": 225722, "p25_ms": null, "p75_ms": null, "difficulty": "medium" }
        }
        """
        let day = try decoder.decode(ArchiveDayResponse.self, from: Data(json.utf8))
        XCTAssertEqual(day.stats?.difficulty, .medium)
        XCTAssertEqual(day.stats?.finishersLabel, "1 finisher")
        XCTAssertNil(day.result)

        let unrated = try decoder.decode(
            ArchiveDayResponse.self,
            from: Data(#"{"kind":"puzzle","number":3,"date":"2026-10-27","result":null,"stats":null}"#.utf8)
        )
        XCTAssertNil(unrated.stats)
    }

    func testDecodeMeSignInRedeemAndDeviceRegistration() throws {
        let meJson = """
        {
          "signed_in": true,
          "email": "player@example.com",
          "player_id": "abc-123",
          "display_name": "Tido",
          "two_card_mode": true,
          "reminder": { "enabled": true, "minutes": 480 }
        }
        """
        let me = try decoder.decode(MeResponse.self, from: Data(meJson.utf8))
        XCTAssertTrue(me.signedIn)
        XCTAssertEqual(me.email, "player@example.com")
        XCTAssertEqual(me.twoCardMode, true)
        XCTAssertEqual(me.reminder?.minutes, 480)

        let redeemJson = """
        {
          "ok": true,
          "token": "bearer_xyz",
          "email": "player@example.com",
          "player_id": "abc-123",
          "player_key": "hmac_999"
        }
        """
        let redeem = try decoder.decode(SignInRedeemResponse.self, from: Data(redeemJson.utf8))
        XCTAssertEqual(redeem.token, "bearer_xyz")
        XCTAssertEqual(redeem.playerKey, "hmac_999")

        let deviceReq = DeviceRegistrationRequest(
            token: "deadbeef",
            platform: "ios",
            environment: "sandbox",
            pushEnabled: true,
            reminderMinutes: 480,
            timeZone: "America/Los_Angeles"
        )
        let encoded = try JSONEncoder().encode(deviceReq)
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        XCTAssertEqual(obj["platform"] as? String, "ios")
        XCTAssertEqual(obj["environment"] as? String, "sandbox")
        XCTAssertEqual(obj["push_enabled"] as? Bool, true)
        XCTAssertEqual(obj["reminder_minutes"] as? Int, 480)
        XCTAssertEqual(obj["time_zone"] as? String, "America/Los_Angeles")
    }

    func testUniversalLinkAndDeepLinkTokenExtraction() {
        let pathURL = URL(string: "https://setdaily.app/signin/tok_abc123")!
        XCTAssertEqual(AppState.tokenFromURL(pathURL), "tok_abc123")

        let queryURL = URL(string: "https://setdaily.app/signin?token=tok_query456")!
        XCTAssertEqual(AppState.tokenFromURL(queryURL), "tok_query456")

        XCTAssertEqual(AppState.extractToken(from: "https://setdaily.app/signin/tok_paste789"), "tok_paste789")
        XCTAssertEqual(AppState.extractToken(from: "  raw_token_001  "), "raw_token_001")
    }

    func testThreeTabQuietSymbolsExistInSystemLibrary() {
        XCTAssertEqual(AppTab.allCases, [.puzzle, .daily, .practice])

        for tab in AppTab.allCases {
            let idleName = tab.systemImage(selected: false)
            let selectedName = tab.systemImage(selected: true)
            XCTAssertFalse(idleName.hasSuffix(".fill"), "\(tab) idle icon should be outlined")
            XCTAssertTrue(selectedName.hasSuffix(".fill"), "\(tab) selected icon should be filled")
            XCTAssertNotNil(UIImage(systemName: idleName), "Missing SF Symbol: \(idleName)")
            XCTAssertNotNil(UIImage(systemName: selectedName), "Missing SF Symbol: \(selectedName)")
        }

        XCTAssertNotNil(UIImage(systemName: AppTab.archiveSystemImage), "Missing SF Symbol: \(AppTab.archiveSystemImage)")
        XCTAssertNotNil(UIImage(systemName: AppTab.settingsSystemImage), "Missing SF Symbol: \(AppTab.settingsSystemImage)")
    }

    @MainActor
    func testIncomingURLRoutesTabsAndSheets() {
        let state = AppState()

        state.handleIncomingURL(URL(string: "setdaily://archive")!)
        XCTAssertTrue(state.showingArchiveSheet)
        XCTAssertFalse(state.showingSettingsSheet)

        state.handleIncomingURL(URL(string: "setdaily://settings")!)
        XCTAssertTrue(state.showingSettingsSheet)
        XCTAssertFalse(state.showingArchiveSheet)

        state.handleIncomingURL(URL(string: "https://setdaily.app/daily")!)
        XCTAssertEqual(state.selectedTab, .daily)
        XCTAssertFalse(state.showingArchiveSheet)
        XCTAssertFalse(state.showingSettingsSheet)

        state.handleIncomingURL(URL(string: "https://setdaily.app/archive")!)
        XCTAssertTrue(state.showingArchiveSheet)
        XCTAssertFalse(state.showingSettingsSheet)

        state.handleIncomingURL(URL(string: "https://setdaily.app/practice")!)
        XCTAssertEqual(state.selectedTab, .practice)
        XCTAssertFalse(state.showingArchiveSheet)
        XCTAssertFalse(state.showingSettingsSheet)
    }
}

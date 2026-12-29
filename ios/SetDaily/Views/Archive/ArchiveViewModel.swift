import Foundation
import Observation

@Observable
@MainActor
public final class ArchiveViewModel {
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

    public init() {}

    public func loadFirstPage(appState: AppState) async {
        isLoading = true
        errorMessage = nil
        currentPage = 1
        defer { isLoading = false }

        do {
            let response = try await appState.api.fetchArchiveIndex(page: 1)
            self.totalPages = response.pages
            if !response.rows.isEmpty {
                self.rows = response.rows
            } else {
                // Fallback when talking to pre-JSON-rows /api/archive: build calendar rows from launch date
                self.rows = Self.buildFallbackRows(
                    playedPuzzle: response.playedPuzzle,
                    playedDaily: response.playedDaily
                )
            }
        } catch {
            // Keep UI helpful even offline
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

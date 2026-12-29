import Foundation

public enum TimeFormatting {
    /// Formats milliseconds as `M:SS` (matching `DailyStanding.format_time` and `solitaire/time.ts`).
    public static func formatTime(_ ms: Int) -> String {
        let clamped = max(0, ms)
        let totalSeconds = clamped / 1000
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    /// Formats a remaining duration as `"7h 5m"` or `"42m"`, rounded up so it never shows `0m`.
    public static func formatCountdown(_ ms: Int) -> String {
        let minutes = max(1, Int(ceil(Double(max(0, ms)) / 60_000.0)))
        let hours = minutes / 60
        if hours > 0 {
            return "\(hours)h \(minutes % 60)m"
        }
        return "\(minutes)m"
    }

    /// Formats minutes after midnight (e.g. `480` -> `"8:00 AM"`).
    public static func formatMinutesOfDay(_ minutes: Int) -> String {
        let clamped = ((minutes % 1440) + 1440) % 1440
        let hour24 = clamped / 60
        let minute = clamped % 60
        let suffix = hour24 >= 12 ? "PM" : "AM"
        let hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12
        return String(format: "%d:%02d %@", hour12, minute, suffix)
    }

    /// Formats an integer rank as an English ordinal (`1st`, `2nd`, `3rd`, `4th`, `11th`, `21st`).
    public static func ordinal(_ n: Int) -> String {
        let mod100 = abs(n) % 100
        if (11...13).contains(mod100) {
            return "\(n)th"
        }
        switch abs(n) % 10 {
        case 1: return "\(n)st"
        case 2: return "\(n)nd"
        case 3: return "\(n)rd"
        default: return "\(n)th"
        }
    }

    public static func topPercent(rank: Int, total: Int, percentile: Int? = nil) -> Int? {
        guard total > 1 else { return nil }
        if let percentile { return percentile }
        return min(100, max(1, Int(ceil(Double(rank * 100) / Double(total)))))
    }

    /// Formats spoiler-free emoji share grid (9 squares per row), matching `app/javascript/lib/daily.ts`.
    public static func shareGrid(marks: String?) -> String {
        guard let marks, !marks.isEmpty else { return "" }
        let map: [Character: String] = [
            "g": "🟩",
            "y": "🟨",
            "r": "🟥",
            "h": "✅",
            "m": "❌"
        ]
        let squares = marks.compactMap { map[$0] }
        guard !squares.isEmpty else { return "" }
        var rows: [String] = []
        var idx = 0
        while idx < squares.count {
            let end = min(idx + 9, squares.count)
            rows.append(squares[idx..<end].joined())
            idx = end
        }
        return rows.joined(separator: "\n")
    }

    public static func shareText(
        kind: DailyKind,
        number: Int,
        elapsedMs: Int,
        marks: String?,
        rank: Int?,
        total: Int?,
        streak: Int?,
        shareToken: String?
    ) -> String {
        let title = kind == .puzzle ? "Set Puzzle #\(number)" : "Set Daily Deal #\(number)"
        let baseURL = kind == .puzzle ? "https://setdaily.app/" : "https://setdaily.app/daily"
        let url: String
        if let shareToken, !shareToken.isEmpty,
           let encoded = shareToken.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            url = "\(baseURL)?r=\(encoded)"
        } else {
            url = baseURL
        }

        var standingParts: [String] = []
        if let rank, let total, total > 0, rank <= total {
            standingParts.append("🏆 \(ordinal(rank)) of \(total)")
        }
        if let streak, streak >= 2 {
            standingParts.append("🔥 \(streak) days")
        }

        let lines = [
            "\(title) · \(formatTime(elapsedMs))",
            shareGrid(marks: marks),
            standingParts.joined(separator: " · "),
            url
        ].filter { !$0.isEmpty }

        return lines.joined(separator: "\n")
    }

    /// Formats ISO date `"YYYY-MM-DD"` as `"Dec 28"`.
    public static func shortDateLabel(_ isoDate: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "America/Los_Angeles")
        formatter.dateFormat = "yyyy-MM-dd"
        guard let date = formatter.date(from: isoDate) else { return isoDate }
        let out = DateFormatter()
        out.locale = Locale(identifier: "en_US")
        out.timeZone = TimeZone(identifier: "America/Los_Angeles")
        out.dateFormat = "MMM d"
        return out.string(from: date)
    }

    public static func parseISO8601(_ string: String) -> Date? {
        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFractional.date(from: string) {
            return date
        }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: string)
    }
}

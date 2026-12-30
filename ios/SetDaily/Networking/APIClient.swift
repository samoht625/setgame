import Foundation

public enum APIError: LocalizedError, Sendable {
    case invalidURL
    case httpStatus(Int, code: String?)
    case decodingFailed(Error)
    case network(Error)

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid server address."
        case .httpStatus(let status, let code):
            if let code, !code.isEmpty {
                return Self.friendlyMessage(for: code) ?? "Server error (\(status)): \(code)"
            }
            return "Server returned status \(status)."
        case .decodingFailed:
            return "Could not read response from server."
        case .network(let err):
            return err.localizedDescription
        }
    }

    public var errorCode: String? {
        if case .httpStatus(_, let code) = self { return code }
        return nil
    }

    public var statusCode: Int? {
        if case .httpStatus(let status, _) = self { return status }
        return nil
    }

    private static func friendlyMessage(for code: String) -> String? {
        switch code {
        case "already_played": return "You’ve already played today’s game."
        case "day_closed": return "Finished after 12:15 AM PT, when the day’s results were final."
        case "rate_limited": return "Too many requests. Please wait a moment and try again."
        case "invalid_email": return "Please enter a valid email address."
        case "invalid_name": return "Use up to 20 letters, numbers, spaces, _ or -, and keep it friendly."
        case "invalid_code", "invalid_token", "expired_token", "invalid_or_expired": return "That code or link has expired or is invalid."
        case "message_too_short": return "Please write at least 3 characters."
        case "message_too_long": return "Keep your note under 2,000 characters."
        case "not_signed_in": return "Sign in to sync this setting."
        default: return nil
        }
    }
}

/// Async URLSession client for Set Daily's Rails API.
/// Sends `Authorization: Bearer <token>` when signed in and persists `X-Player-Id` / `X-Player-Key` in Keychain.
public actor APIClient {
    public static let defaultBaseURL = URL(string: "https://setdaily.app")!

    public let baseURL: URL
    private let session: URLSession
    private let keychain: KeychainStore
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder

    // In-memory credential cache to avoid hitting Keychain IPC on every HTTP request.
    private var cachedPlayerId: String?
    private var cachedPlayerKey: String?
    private var cachedPlayerKeyLoaded = false
    private var cachedAuthToken: String?
    private var cachedAuthTokenLoaded = false

    // Bumped on each reset, so a reply to an earlier player's request can't bring that player back.
    private var identityGeneration = 0
    private var identityBootstrap: Task<Void, Error>?

    public static func makeOptimizedSession() -> URLSession {
        let config = URLSessionConfiguration.default
        config.httpMaximumConnectionsPerHost = 6
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 25
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpShouldUsePipelining = true
        return URLSession(configuration: config)
    }

    public init(
        baseURL: URL = APIClient.resolveBaseURL(),
        session: URLSession? = nil,
        keychain: KeychainStore = .shared
    ) {
        self.baseURL = baseURL
        self.session = session ?? Self.makeOptimizedSession()
        self.keychain = keychain
        self.decoder = JSONDecoder()
        self.encoder = JSONEncoder()
    }

    public nonisolated static func resolvePlayerIdSynchronously(keychain: KeychainStore = .shared) -> String {
        if let existing = keychain.string(for: .playerId), !existing.isEmpty {
            return existing
        }
        let fresh = UUID().uuidString.lowercased()
        keychain.set(fresh, for: .playerId)
        return fresh
    }

    public static func resolveBaseURL() -> URL {
        if let env = ProcessInfo.processInfo.environment["SETDAILY_API_BASE_URL"],
           let url = URL(string: env) {
            return url
        }
        if let stored = UserDefaults.standard.string(forKey: "setdaily_api_base_url"),
           let url = URL(string: stored) {
            return url
        }
        return defaultBaseURL
    }

    // MARK: - Credentials

    public func currentPlayerId() -> String {
        if let cached = cachedPlayerId, !cached.isEmpty {
            return cached
        }
        if let existing = keychain.string(for: .playerId), !existing.isEmpty {
            cachedPlayerId = existing
            return existing
        }
        let fresh = UUID().uuidString.lowercased()
        keychain.set(fresh, for: .playerId)
        cachedPlayerId = fresh
        return fresh
    }

    public func currentPlayerKey() -> String? {
        if !cachedPlayerKeyLoaded {
            cachedPlayerKey = keychain.string(for: .playerKey)
            cachedPlayerKeyLoaded = true
        }
        return cachedPlayerKey
    }

    public func currentAuthToken() -> String? {
        if !cachedAuthTokenLoaded {
            cachedAuthToken = keychain.string(for: .authToken)
            cachedAuthTokenLoaded = true
        }
        return cachedAuthToken
    }

    public func setAuthToken(_ token: String?) {
        keychain.set(token, for: .authToken)
        cachedAuthToken = token
        cachedAuthTokenLoaded = true
    }

    public func adoptPlayer(id: String?, key: String?) {
        if let id, !id.isEmpty, id != cachedPlayerId {
            keychain.set(id, for: .playerId)
            cachedPlayerId = id
        }
        if let key, !key.isEmpty, key != cachedPlayerKey {
            keychain.set(key, for: .playerKey)
            cachedPlayerKey = key
            cachedPlayerKeyLoaded = true
        }
    }

    public func resetAnonymousPlayer(id: String? = nil, key: String? = nil) {
        identityGeneration += 1
        keychain.delete(.authToken)
        cachedAuthToken = nil
        cachedAuthTokenLoaded = true
        let newId = (id?.isEmpty == false ? id! : UUID().uuidString.lowercased())
        keychain.set(newId, for: .playerId)
        cachedPlayerId = newId
        keychain.set(key, for: .playerKey)
        cachedPlayerKey = key
        cachedPlayerKeyLoaded = true
    }

    // MARK: - Classic Puzzle

    public func fetchPuzzleStatus() async throws -> DailyStatusResponse {
        try await request("GET", path: "/api/puzzle")
    }

    public func fetchPuzzleDone() async throws -> Bool {
        let res: DoneResponse = try await request("GET", path: "/api/puzzle/done")
        return res.done
    }

    public func startPuzzle() async throws -> PuzzleStartResponse {
        try await request("POST", path: "/api/puzzle/games")
    }

    public func reportPuzzleProgress(gameId: String, claims: [PuzzleClaim]) async {
        struct Payload: Encodable { let claims: [PuzzleClaim] }
        let encodedId = gameId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? gameId
        try? await requestNoContent("POST", path: "/api/puzzle/games/\(encodedId)/progress", body: Payload(claims: claims))
    }

    public func finishPuzzle(gameId: String, payload: PuzzleFinishRequest) async throws -> PuzzleFinishResponse {
        let encodedId = gameId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? gameId
        return try await request("POST", path: "/api/puzzle/games/\(encodedId)/finish", body: payload)
    }

    public func namePuzzleRun(gameId: String, displayName: String) async throws {
        struct Payload: Encodable {
            let game_id: String
            let display_name: String
        }
        try await requestNoContent("PATCH", path: "/api/puzzle/name", body: Payload(game_id: gameId, display_name: displayName))
    }

    // MARK: - Daily Deal

    public func fetchDailyStatus() async throws -> DailyStatusResponse {
        try await request("GET", path: "/api/daily")
    }

    public func fetchDailyDone() async throws -> Bool {
        let res: DoneResponse = try await request("GET", path: "/api/daily/done")
        return res.done
    }

    public func startDailyGame() async throws -> DailyStartResponse {
        try await request("POST", path: "/api/daily/games")
    }

    public func nameDailyScore(gameId: String, displayName: String) async throws {
        struct Payload: Encodable {
            let game_id: String
            let display_name: String
        }
        try await requestNoContent("PATCH", path: "/api/daily/name", body: Payload(game_id: gameId, display_name: displayName))
    }

    public func fetchDailyComparison(date: String, playerId: String) async throws -> DailyComparisonResponse {
        try await request(
            "GET",
            path: "/api/daily/compare",
            query: [
                URLQueryItem(name: "date", value: date),
                URLQueryItem(name: "player_id", value: playerId)
            ]
        )
    }

    // MARK: - Practice (Timed Solo) & Shared Solo Endpoints

    public func startSoloGame() async throws -> SoloGameStartResponse {
        try await request("POST", path: "/api/solo/games")
    }

    public func reportSoloProgress(gameId: String, events: [ClaimEvent]) async {
        struct Payload: Encodable {
            let sets_found: Int
            let events: [ClaimEvent]
        }
        let encodedId = gameId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? gameId
        try? await requestNoContent(
            "POST",
            path: "/api/solo/games/\(encodedId)/progress",
            body: Payload(sets_found: events.count, events: events)
        )
    }

    public func submitSoloScore(_ payload: SoloScoreRequest) async throws -> SoloScoreResponse {
        try await request("POST", path: "/api/solo/scores", body: payload)
    }

    public func fetchSoloLeaderboard(period: SoloLeaderboardPeriod, limit: Int = 20) async throws -> [DailyEntry] {
        let res: SoloLeaderboardResponse = try await request(
            "GET",
            path: "/api/solo/leaderboard",
            query: [
                URLQueryItem(name: "period", value: period.rawValue),
                URLQueryItem(name: "limit", value: String(limit))
            ]
        )
        return res.entries
    }

    public func fetchPersonalBests() async throws -> PersonalBestsResponse {
        try await request("GET", path: "/api/solo/personal_bests")
    }

    // MARK: - Archive

    /// `stats=1` asks for each closed day's rating and times, which the website
    /// reads from its pages' HTML instead.
    private static let archiveStatsQuery = URLQueryItem(name: "stats", value: "1")

    public func fetchArchiveIndex(page: Int = 1) async throws -> ArchiveIndexResponse {
        try await request(
            "GET",
            path: "/api/archive",
            query: [URLQueryItem(name: "page", value: String(page)), Self.archiveStatsQuery]
        )
    }

    public func fetchArchiveDay(kind: DailyKind, number: Int) async throws -> ArchiveDayResponse {
        try await request(
            "GET",
            path: "/api/archive/\(kind.rawValue)/\(number)",
            query: [Self.archiveStatsQuery, URLQueryItem(name: "details", value: "1")]
        )
    }

    // MARK: - Settings, Reminders & Push Devices

    public func saveTwoCardMode(_ enabled: Bool) async throws -> SettingsResponse {
        struct Payload: Encodable { let two_card_mode: Bool }
        return try await request("PATCH", path: "/api/settings", body: Payload(two_card_mode: enabled))
    }

    public func fetchEmailReminder() async throws -> ReminderPreference {
        try await request("GET", path: "/api/reminder")
    }

    public func updateEmailReminder(enabled: Bool, minutes: Int, timeZone: String = TimeZone.current.identifier) async throws -> ReminderPreference {
        struct Payload: Encodable {
            let enabled: Bool
            let minutes: Int
            let time_zone: String
        }
        return try await request("PATCH", path: "/api/reminder", body: Payload(enabled: enabled, minutes: minutes, time_zone: timeZone))
    }

    public func registerDevice(_ payload: DeviceRegistrationRequest) async throws -> DeviceResponse {
        try await request("POST", path: "/api/devices", body: payload)
    }

    public func updateDevice(id: String, payload: DeviceUpdateRequest) async throws -> DeviceResponse {
        let encodedId = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        return try await request("PATCH", path: "/api/devices/\(encodedId)", body: payload)
    }

    public func deleteDevice(id: String) async throws {
        let encodedId = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        try await requestNoContent("DELETE", path: "/api/devices/\(encodedId)")
    }

    // MARK: - Account & Sign-In

    public func requestSignIn(email: String, timeZone: String = TimeZone.current.identifier) async throws {
        struct Payload: Encodable {
            let email: String
            let time_zone: String
        }
        try await requestNoContent("POST", path: "/api/sign_in", body: Payload(email: email, time_zone: timeZone))
    }

    public func redeemSignInToken(_ token: String) async throws -> SignInRedeemResponse {
        struct Payload: Encodable { let token: String }
        let res: SignInRedeemResponse = try await request("POST", path: "/api/sign_in/redeem", body: Payload(token: token))
        if let bearer = res.token, !bearer.isEmpty {
            setAuthToken(bearer)
        }
        adoptPlayer(id: res.playerId, key: res.playerKey)
        return res
    }

    public func redeemSignInCode(email: String, code: String) async throws -> SignInRedeemResponse {
        struct Payload: Encodable {
            let email: String
            let code: String
        }
        let res: SignInRedeemResponse = try await request("POST", path: "/api/sign_in/redeem", body: Payload(email: email, code: code))
        if let bearer = res.token, !bearer.isEmpty {
            setAuthToken(bearer)
        }
        adoptPlayer(id: res.playerId, key: res.playerKey)
        return res
    }

    public func fetchMe() async throws -> MeResponse {
        try await request("GET", path: "/api/me")
    }

    public func signOut(everywhere: Bool = false) async throws {
        let query = everywhere ? [URLQueryItem(name: "everywhere", value: "1")] : []
        do {
            try await requestNoContent("DELETE", path: "/api/session", query: query)
        } catch APIError.httpStatus(404, _) {
            try await requestNoContent("DELETE", path: "/api/sign_in", query: query)
        }
        resetAnonymousPlayer()
    }

    /// Permanently deletes the signed-in account and its history.
    public func deleteAccount() async throws {
        try await requestNoContent("DELETE", path: "/api/me")
        resetAnonymousPlayer()
    }

    // MARK: - Feedback

    public func submitFeedback(_ payload: FeedbackRequest) async throws -> FeedbackResponse {
        try await request("POST", path: "/api/feedback", body: payload)
    }

    // MARK: - Low-level HTTP

    private func buildRequest(
        _ method: String,
        path: String,
        query: [URLQueryItem] = [],
        bodyData: Data? = nil
    ) throws -> URLRequest {
        guard var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false) else {
            throw APIError.invalidURL
        }
        if !query.isEmpty {
            components.queryItems = query
        }
        guard let url = components.url else {
            throw APIError.invalidURL
        }

        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 12
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(currentPlayerId(), forHTTPHeaderField: "X-Player-Id")

        if let key = currentPlayerKey(), !key.isEmpty {
            req.setValue(key, forHTTPHeaderField: "X-Player-Key")
        } else {
            req.setValue("1", forHTTPHeaderField: "X-Player-New")
        }

        if let token = currentAuthToken(), !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        if let bodyData {
            req.httpBody = bodyData
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        return req
    }

    /// The server mints a new player for every request that has no player key, so a fresh
    /// install asks for its identity once before its parallel requests go out.
    private func ensurePlayerIdentity() async throws {
        if let key = currentPlayerKey(), !key.isEmpty { return }
        if let pending = identityBootstrap {
            try await pending.value
            return
        }
        let task = Task {
            defer { self.identityBootstrap = nil }
            do {
                _ = try await self.send("GET", path: "/api/me", query: [], bodyData: nil)
            } catch APIError.httpStatus(_, _) {}
        }
        identityBootstrap = task
        try await task.value
    }

    private func send(_ method: String, path: String, query: [URLQueryItem], bodyData: Data?) async throws -> (Data, HTTPURLResponse) {
        let req = try buildRequest(method, path: path, query: query, bodyData: bodyData)
        return try await perform(req)
    }

    private func perform(_ req: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let generation = identityGeneration
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw APIError.network(error)
        }
        guard let http = response as? HTTPURLResponse else {
            throw APIError.network(URLError(.badServerResponse))
        }

        let echoedId = http.value(forHTTPHeaderField: "X-Player-Id")
        let echoedKey = http.value(forHTTPHeaderField: "X-Player-Key")
        if generation == identityGeneration, echoedId != nil || echoedKey != nil {
            adoptPlayer(id: echoedId, key: echoedKey)
        }

        guard (200...299).contains(http.statusCode) else {
            let errPayload = try? decoder.decode(APIErrorPayload.self, from: data)
            throw APIError.httpStatus(http.statusCode, code: errPayload?.error)
        }

        return (data, http)
    }

    private func request<Response: Decodable>(
        _ method: String,
        path: String,
        query: [URLQueryItem] = []
    ) async throws -> Response {
        try await ensurePlayerIdentity()
        let (data, _) = try await send(method, path: path, query: query, bodyData: nil)
        do {
            return try decoder.decode(Response.self, from: data)
        } catch {
            throw APIError.decodingFailed(error)
        }
    }

    private func request<Body: Encodable, Response: Decodable>(
        _ method: String,
        path: String,
        query: [URLQueryItem] = [],
        body: Body
    ) async throws -> Response {
        let bodyData = try encoder.encode(body)
        try await ensurePlayerIdentity()
        let (data, _) = try await send(method, path: path, query: query, bodyData: bodyData)
        do {
            return try decoder.decode(Response.self, from: data)
        } catch {
            throw APIError.decodingFailed(error)
        }
    }

    private func requestNoContent(
        _ method: String,
        path: String,
        query: [URLQueryItem] = []
    ) async throws {
        try await ensurePlayerIdentity()
        _ = try await send(method, path: path, query: query, bodyData: nil)
    }

    private func requestNoContent<Body: Encodable>(
        _ method: String,
        path: String,
        query: [URLQueryItem] = [],
        body: Body
    ) async throws {
        let bodyData = try encoder.encode(body)
        try await ensurePlayerIdentity()
        _ = try await send(method, path: path, query: query, bodyData: bodyData)
    }
}

import Foundation

actor APIMemoryCache {
    private struct Entry {
        let data: Data
        let expiresAt: Date
    }

    private var entries: [String: Entry] = [:]
    private var inflight: [String: Task<Data, Error>] = [:]
    private let maxEntries = 160

    func get(key: String) -> Data? {
        guard let item = entries[key] else { return nil }
        if Date() >= item.expiresAt {
            entries.removeValue(forKey: key)
            return nil
        }
        return item.data
    }

    func set(_ data: Data, for key: String, ttl: TimeInterval) {
        guard ttl > 0 else { return }
        if entries.count >= maxEntries {
            let now = Date()
            entries = entries.filter { $0.value.expiresAt > now }
            if entries.count >= maxEntries, let oldest = entries.min(by: { $0.value.expiresAt < $1.value.expiresAt })?.key {
                entries.removeValue(forKey: oldest)
            }
        }
        entries[key] = Entry(data: data, expiresAt: Date().addingTimeInterval(ttl))
    }

    func fetchCoalesced(
        key: String,
        ttl: TimeInterval,
        forceRefresh: Bool,
        loader: @escaping @Sendable () async throws -> Data
    ) async throws -> Data {
        if !forceRefresh, let hit = get(key: key) {
            return hit
        }
        if let existing = inflight[key] {
            return try await existing.value
        }

        let task = Task<Data, Error> {
            try await loader()
        }
        inflight[key] = task
        do {
            let data = try await task.value
            inflight.removeValue(forKey: key)
            if ttl > 0 {
                set(data, for: key, ttl: ttl)
            }
            return data
        } catch {
            inflight.removeValue(forKey: key)
            throw error
        }
    }
}

final class ManiFlixAPI {
    static let shared = ManiFlixAPI()
    private let session: URLSession
    private let decoder = JSONDecoder()
    private let memoryCache = APIMemoryCache()
    private let retryWindow = APIRetryWindow()

    nonisolated static func retryAfterSeconds(for error: Error) -> Int? {
        guard case let APIError.temporarilyUnavailable(_, deadline) = error else { return nil }
        return max(0, Int(ceil(deadline.timeIntervalSinceNow)))
    }
    private let requestTimeout: TimeInterval = 20

    private init() {
        let urlCache = URLCache(
            memoryCapacity: 64 * 1024 * 1024,
            diskCapacity: 256 * 1024 * 1024,
            diskPath: "ManiFlixAPICache"
        )
        let config = URLSessionConfiguration.default
        config.urlCache = urlCache
        config.requestCachePolicy = .useProtocolCachePolicy
        config.httpMaximumConnectionsPerHost = 12
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 40
        self.session = URLSession(configuration: config)
    }

    private var baseURL: String {
        AppPreferences.shared.normalizedBaseURL
    }

    func cleanM3U8URL(from rawM3U8: String, extraParams: [String: String] = [:]) -> URL? {
        guard var comps = URLComponents(string: "\(baseURL)/api/clean-m3u8") else { return nil }
        var items = [
            URLQueryItem(name: "url", value: rawM3U8),
            URLQueryItem(name: "sub", value: AppPreferences.shared.defaultSubtitleLang)
        ]
        for (k, v) in extraParams {
            items.append(URLQueryItem(name: k, value: v))
        }
        comps.queryItems = items
        return comps.url
    }

    private func request<T: Decodable>(
        path: String,
        method: String = "GET",
        query: [URLQueryItem] = [],
        body: [String: Any]? = nil,
        token: String? = nil,
        cacheTTL: TimeInterval = 0,
        forceRefresh: Bool = false
    ) async throws -> T {
        guard var comps = URLComponents(string: "\(baseURL)\(path)") else {
            throw APIError.invalidURL
        }
        if !query.isEmpty {
            comps.queryItems = query
        }
        guard let url = comps.url else { throw APIError.invalidURL }

        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = requestTimeout
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("ManiFlix/3.6.10", forHTTPHeaderField: "User-Agent")
        if forceRefresh {
            req.cachePolicy = .reloadIgnoringLocalCacheData
        }

        if let token = token, !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        if let body = body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }

        let retry = self.retryWindow
        let capturedSession = self.session
        let capturedReq = req
        let executeFetch: @Sendable () async throws -> Data = {
            try await retry.check(url)
            let (data, response) = try await capturedSession.data(for: capturedReq)
            guard let http = response as? HTTPURLResponse else {
                throw APIError.badStatus(0, "Không nhận được phản hồi HTTP")
            }
            guard (200..<300).contains(http.statusCode) else {
                let failure = APIError.responseError(http, data: data)
                await retry.record(failure, for: url)
                throw failure
            }
            return data
        }

        let data: Data
        if method == "GET" && body == nil && cacheTTL > 0 {
            let tokKey = (token?.isEmpty == false) ? String(token!.hashValue) : "guest"
            let key = "\(url.absoluteString)|\(tokKey)"
            data = try await memoryCache.fetchCoalesced(
                key: key,
                ttl: cacheTTL,
                forceRefresh: forceRefresh,
                loader: executeFetch
            )
        } else {
            data = try await executeFetch()
        }

        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw APIError.decodingFailed
        }
    }

    func fetchBootstrapDiscover(token: String? = nil, forceRefresh: Bool = false) async throws -> BootstrapDiscoverResponse {
        let ttl: TimeInterval = (token?.isEmpty == false) ? 20 : 60
        return try await request(
            path: "/api/bootstrap/discover",
            token: token,
            cacheTTL: ttl,
            forceRefresh: forceRefresh
        )
    }

    func fetchSecretGenres(query: String, kind: String = "genre") async throws -> [SecretMoviesPage.Filter] {
        struct Result: Decodable { let items: [SecretMoviesPage.Filter] }
        let result: Result = try await request(path: "/api/secret/filters", query: [
            URLQueryItem(name: "kind", value: kind), URLQueryItem(name: "q", value: query)
        ])
        return result.items
    }

    func fetchSecretMovies(page: Int, genre: String? = nil, country: String? = nil) async throws -> SecretMoviesPage {
        var query = [URLQueryItem(name: "page", value: String(page)), URLQueryItem(name: "filters", value: "0")]
        if let genre { query.append(URLQueryItem(name: "genre", value: genre)) }
        if let country { query.append(URLQueryItem(name: "country", value: country)) }
        return try await request(path: "/api/secret/movies", query: query)
    }

    func fetchMovies(page: Int = 1) async throws -> MoviesPageResponse {
        try await request(path: "/api/movies", query: [URLQueryItem(name: "page", value: "\(page)")], cacheTTL: 60)
    }

    func fetchCategory(type: String, page: Int = 1) async throws -> CategoryPageResponse {
        try await request(
            path: "/api/category",
            query: [
                URLQueryItem(name: "type", value: type),
                URLQueryItem(name: "page", value: "\(page)")
            ],
            cacheTTL: 60
        )
    }

    func fetchGenre(slug: String, page: Int = 1) async throws -> CategoryPageResponse {
        try await request(
            path: "/api/the-loai",
            query: [
                URLQueryItem(name: "slug", value: slug),
                URLQueryItem(name: "page", value: "\(page)")
            ],
            cacheTTL: 60
        )
    }

    func fetchCountry(slug: String, page: Int = 1) async throws -> CategoryPageResponse {
        try await request(
            path: "/api/quoc-gia",
            query: [
                URLQueryItem(name: "slug", value: slug),
                URLQueryItem(name: "page", value: "\(page)")
            ],
            cacheTTL: 60
        )
    }

    func searchMovies(query: String, page: Int = 1, forceRefresh: Bool = false) async throws -> SearchResponse {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
        let params = [URLQueryItem(name: "q", value: term), URLQueryItem(name: "page", value: String(page))]
        let source = baseURL
        for attempt in 0...1 {
            try Task.checkCancellation()
            guard source == baseURL else { throw CancellationError() }
            do {
                // Let URLSession cancel partial queries as the user types. A failed or invalid
                // search should never be replayed from the shared raw response cache.
                return try await request(path: "/api/search", query: params,
                                         forceRefresh: forceRefresh || attempt > 0)
            } catch {
                try Task.checkCancellation()
                guard attempt == 0, Self.canRetrySearch(error) else { throw error }
                try await Task.sleep(nanoseconds: 450_000_000)
            }
        }
        throw APIError.decodingFailed
    }

    private static func canRetrySearch(_ error: Error) -> Bool {
        if let network = error as? URLError {
            return [.networkConnectionLost, .timedOut, .cannotConnectToHost].contains(network.code)
        }
        guard let apiError = error as? APIError else { return false }
        switch apiError {
        case .badStatus(let status, _): return [502, 503, 504].contains(status)
        case .decodingFailed: return true
        default: return false // Includes 429 and Retry-After.
        }
    }

    func fetchMovieDetail(slug: String) async throws -> MovieDetailResponse {
        let encoded = slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug
        return try await request(path: "/api/movie/\(encoded)", cacheTTL: 180)
    }

    func fetchFranchise(slug: String) async throws -> FranchiseResponse {
        try await request(
            path: "/api/franchise",
            query: [URLQueryItem(name: "slug", value: slug)],
            forceRefresh: true
        )
    }

    func fetchAdsMarkers(slug: String, ep: String, titleHint: String = "") async throws -> AdsResponse {
        let encodedSlug = slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug
        let digitsOnly = ep.replacingOccurrences(of: "[^0-9]", with: "", options: .regularExpression)
        let cleanEp = digitsOnly.isEmpty ? (ep.isEmpty ? "1" : ep) : String(Int(digitsOnly) ?? 1)
        let encodedEp = cleanEp.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "1"
        var query: [URLQueryItem] = []
        if !titleHint.isEmpty {
            query.append(URLQueryItem(name: "title", value: titleHint))
        }
        return try await request(
            path: "/api/ads/\(encodedSlug)/\(encodedEp)",
            query: query,
            cacheTTL: 180
        )
    }

    func login(username: String, password: String) async throws -> AuthResponse {
        try await request(
            path: "/api/auth/login",
            method: "POST",
            body: ["username": username, "password": password]
        )
    }

    func register(username: String, password: String, displayName: String) async throws -> AuthResponse {
        try await request(
            path: "/api/auth/register",
            method: "POST",
            body: ["username": username, "password": password, "displayName": displayName]
        )
    }

    func fetchMe(token: String) async throws -> MeResponse {
        try await request(path: "/api/auth/me", token: token)
    }

    func fetchHistory(token: String) async throws -> HistoryResponse {
        try await request(path: "/api/user/history", token: token)
    }

    func saveHistory(
        token: String,
        slug: String,
        name: String,
        poster: String,
        episodeIndex: Int,
        episodeName: String,
        currentTime: Double,
        duration: Double
    ) async {
        struct Ack: Codable { let success: Bool? }
        let body: [String: Any] = [
            "slug": slug,
            "name": name,
            "poster": poster,
            "episodeIndex": episodeIndex,
            "episodeName": episodeName,
            "currentTime": currentTime,
            "duration": duration
        ]
        _ = try? await request(path: "/api/user/history", method: "POST", body: body, token: token) as Ack
    }

    func deleteHistory(token: String, slug: String) async {
        struct Ack: Codable { let success: Bool? }
        _ = try? await request(path: "/api/user/history/delete", method: "POST", body: ["slug": slug], token: token) as Ack
    }

    func fetchFavorites(token: String) async throws -> FavoritesResponse {
        try await request(path: "/api/user/favorites", token: token)
    }

    func toggleFavorite(token: String, movie: MovieDetail) async throws -> FavoritesResponse {
        let body: [String: Any] = [
            "slug": movie.slug,
            "name": movie.name,
            "poster": movie.poster_url ?? movie.thumb_url ?? "",
            "year": movie.year?.value ?? 0,
            "quality": movie.quality ?? "HD",
            "lang": movie.lang ?? "Vietsub"
        ]
        return try await request(path: "/api/user/favorites/toggle", method: "POST", body: body, token: token)
    }

    func toggleFavoriteItem(token: String, item: MovieItem) async throws -> FavoritesResponse {
        let body: [String: Any] = [
            "slug": item.slug,
            "name": item.name,
            "poster": item.poster_url ?? item.thumb_url ?? "",
            "year": item.year?.value ?? 0,
            "quality": item.quality ?? "HD",
            "lang": item.lang ?? "Vietsub"
        ]
        return try await request(path: "/api/user/favorites/toggle", method: "POST", body: body, token: token)
    }

    func fetchAppVersion() async throws -> AppVersionResponse {
        try await request(path: "/api/app/version")
    }

    func saveUserTheme(token: String, presetId: String, accent: String, accent2: String, bg: String, surface: String) async throws {
        struct ThemeSaveAck: Codable { let success: Bool? }
        let themeConfig: [String: Any] = [
            "presetId": presetId,
            "accent": accent,
            "accent2": accent2,
            "bg": bg,
            "surface": surface
        ]
        let body: [String: Any] = [
            "themeConfig": themeConfig,
            "presetId": presetId,
            "accent": accent,
            "accent2": accent2,
            "bg": bg,
            "surface": surface
        ]
        _ = try await request(path: "/api/user/theme", method: "POST", body: body, token: token) as ThemeSaveAck
    }

    // MARK: - Movie Community (Likes & Comments)

    func fetchMovieCommunity(slug: String, token: String? = nil) async throws -> MovieCommunityResponse {
        let encoded = slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug
        return try await request(
            path: "/api/movie/\(encoded)/community",
            token: token,
            forceRefresh: true
        )
    }

    func toggleMovieLike(slug: String, token: String? = nil) async throws -> MovieLikeResponse {
        let encoded = slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug
        return try await request(
            path: "/api/movie/\(encoded)/like",
            method: "POST",
            token: token
        )
    }

    func postMovieComment(slug: String, text: String, authorName: String? = nil, token: String? = nil) async throws -> MovieCommentSubmitResponse {
        let encoded = slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug
        var body: [String: Any] = ["text": text]
        if let authorName = authorName?.trimmingCharacters(in: .whitespacesAndNewlines), !authorName.isEmpty {
            body["authorName"] = authorName
        }
        return try await request(
            path: "/api/movie/\(encoded)/comment",
            method: "POST",
            body: body,
            token: token
        )
    }

    // MARK: - Public Announcements

    func fetchActiveAnnouncement() async throws -> ActiveAnnouncementResponse {
        try await request(path: "/api/announcements/active", forceRefresh: true)
    }

    // MARK: - Admin APIs

    func fetchAdminAnnouncements(token: String) async throws -> AdminAnnouncementsResponse {
        try await request(path: "/api/admin/announcements", token: token, forceRefresh: true)
    }

    func createAdminAnnouncement(
        token: String,
        title: String,
        message: String,
        level: String,
        linkUrl: String,
        linkLabel: String
    ) async throws -> AdminAnnouncementMutationResponse {
        let body: [String: Any] = [
            "title": title,
            "message": message,
            "level": level,
            "linkUrl": linkUrl,
            "linkLabel": linkLabel,
            "active": true,
            "deactivateOthers": true
        ]
        return try await request(path: "/api/admin/announcements", method: "POST", body: body, token: token)
    }

    func toggleAdminAnnouncement(token: String, id: String, active: Bool) async throws -> AdminAnnouncementMutationResponse {
        try await request(
            path: "/api/admin/announcements/toggle",
            method: "POST",
            body: ["id": id, "active": active],
            token: token
        )
    }

    func deleteAdminAnnouncement(token: String, id: String) async throws -> AdminActionResponse {
        let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        return try await request(path: "/api/admin/announcements/\(encoded)", method: "DELETE", token: token)
    }

    func fetchAdminUsers(token: String) async throws -> AdminUsersResponse {
        try await request(path: "/api/admin/users", token: token, forceRefresh: true)
    }

    func setAdminUserRole(token: String, username: String, isAdmin: Bool) async throws -> AdminUserMutationResponse {
        try await request(
            path: "/api/admin/users/role",
            method: "POST",
            body: ["username": username, "isAdmin": isAdmin],
            token: token
        )
    }

    func setAdminUserStatus(token: String, username: String, commentBanned: Bool? = nil, banned: Bool? = nil) async throws -> AdminUserMutationResponse {
        var body: [String: Any] = ["username": username]
        if let commentBanned = commentBanned { body["commentBanned"] = commentBanned }
        if let banned = banned { body["banned"] = banned }
        return try await request(path: "/api/admin/users/status", method: "POST", body: body, token: token)
    }

    func fetchAdminComments(token: String) async throws -> AdminCommentsResponse {
        try await request(path: "/api/admin/comments", token: token, forceRefresh: true)
    }

    func deleteAdminComment(token: String, slug: String, id: String) async throws -> AdminActionResponse {
        try await request(
            path: "/api/admin/comments",
            method: "DELETE",
            body: ["slug": slug, "id": id],
            token: token
        )
    }

    func fetchAdminMarkers(token: String) async throws -> AdminMarkersResponse {
        try await request(path: "/api/admin/markers", token: token, forceRefresh: true)
    }

    func saveAdminMarker(
        token: String,
        slug: String,
        ep: String,
        type: String,
        mode: String,
        start: Double,
        end: Double,
        label: String
    ) async throws -> AdminMarkerMutationResponse {
        let body: [String: Any] = [
            "slug": slug,
            "ep": ep,
            "type": type,
            "mode": mode,
            "start": start,
            "end": end,
            "label": label
        ]
        return try await request(path: "/api/admin/markers", method: "POST", body: body, token: token)
    }

    func deleteAdminMarker(token: String, slug: String, ep: String, id: String) async throws -> AdminActionResponse {
        try await request(
            path: "/api/admin/markers",
            method: "DELETE",
            body: ["slug": slug, "ep": ep, "id": id],
            token: token
        )
    }

    func fetchAdminReports(token: String) async throws -> AdminReportsResponse {
        try await request(path: "/api/admin/reports", token: token, forceRefresh: true)
    }

    func handleAdminReport(token: String, id: String, action: String) async throws -> AdminActionResponse {
        try await request(
            path: "/api/admin/reports/action",
            method: "POST",
            body: ["id": id, "action": action],
            token: token
        )
    }

    func scanAdminIntroSkipper(token: String, slug: String = "", title: String = "", ep: String = "1") async throws -> AdminIntroScanResponse {
        var body: [String: Any] = ["save": true]
        if !slug.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            body["slug"] = slug.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            body["title"] = title.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if !ep.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            body["ep"] = ep.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return try await request(path: "/api/admin/intro-skipper/scan", method: "POST", body: body, token: token)
    }

    func fetchAdminSystem(token: String) async throws -> AdminSystemResponse {
        try await request(path: "/api/admin/system", token: token, forceRefresh: true)
    }

    func clearAdminCache(token: String) async throws -> AdminActionResponse {
        try await request(path: "/api/admin/cache/clear", method: "POST", body: [:], token: token)
    }

    func setAdminFundBanner(token: String, enabled: Bool) async throws -> AdminFundBannerResponse {
        try await request(
            path: "/api/admin/fund-banner",
            method: "POST",
            body: ["enabled": enabled],
            token: token
        )
    }

    func fetchAdminSeasonalConfig() async throws -> AdminSeasonalConfigResponse {
        try await request(path: "/api/theme/seasonal", query: [URLQueryItem(name: "limit", value: "1")], forceRefresh: true)
    }

    func updateAdminSeasonalConfig(
        token: String,
        mode: String? = nil,
        manualSeason: String? = nil,
        christmasPalette: String? = nil,
        iconPack: String? = nil,
        customIconUrl: String? = nil,
        reset: Bool = false
    ) async throws -> AdminSeasonalConfigResponse {
        var body: [String: Any] = [:]
        if reset {
            body["reset"] = true
        } else {
            if let mode = mode { body["mode"] = mode }
            if let manualSeason = manualSeason { body["manualSeason"] = manualSeason }
            if let christmasPalette = christmasPalette { body["christmasPalette"] = christmasPalette }
            if let iconPack = iconPack { body["iconPack"] = iconPack }
            if let customIconUrl = customIconUrl { body["customIconUrl"] = customIconUrl }
        }
        return try await request(path: "/api/admin/seasonal-theme", method: "POST", body: body, token: token)
    }

    func fetchAdminMovies(token: String, query: String = "", page: Int = 1, limit: Int = 25) async throws -> AdminMoviesListResponse {
        var q: [URLQueryItem] = [
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "sort", value: "year"),
            URLQueryItem(name: "dir", value: "desc")
        ]
        let cleanQ = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanQ.isEmpty {
            q.append(URLQueryItem(name: "q", value: cleanQ))
        }
        return try await request(path: "/api/admin/movies", query: q, token: token, forceRefresh: true)
    }

    func createAdminMovie(token: String, body: [String: Any]) async throws -> AdminMovieMutationResponse {
        try await request(path: "/api/admin/movies", method: "POST", body: body, token: token)
    }

    func updateAdminMovie(token: String, slug: String, body: [String: Any]) async throws -> AdminMovieMutationResponse {
        let encoded = slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug
        return try await request(path: "/api/admin/movies/\(encoded)", method: "PUT", body: body, token: token)
    }

    func deleteAdminMovie(token: String, slug: String) async throws -> AdminMovieMutationResponse {
        let encoded = slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug
        return try await request(path: "/api/admin/movies/\(encoded)", method: "DELETE", token: token)
    }

    // MARK: - Upcoming Releases & Reminders

    func fetchUpcoming(forceRefresh: Bool = false, full: Bool = false) async throws -> UpcomingResponse {
        try await request(
            path: "/api/upcoming",
            query: full ? [URLQueryItem(name: "full", value: "1")] : [],
            cacheTTL: 60,
            forceRefresh: forceRefresh
        )
    }

    func fetchUpcomingDetail(id: String, forceRefresh: Bool = false) async throws -> UpcomingDetailResponse {
        try await request(
            path: "/api/upcoming/detail",
            query: [URLQueryItem(name: "id", value: id)],
            cacheTTL: 120,
            forceRefresh: forceRefresh
        )
    }

    func checkUpcomingReminders(items: [UpcomingReminderCheckItem]) async throws -> UpcomingReminderCheckResponse {
        let payload: [[String: Any]] = items.map { $0.asDictionary() }
        return try await request(
            path: "/api/upcoming/check-reminders",
            method: "POST",
            body: ["items": payload]
        )
    }
}

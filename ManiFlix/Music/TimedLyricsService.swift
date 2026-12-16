import Foundation

/// One anonymous request for the currently playing recording. No search fallback,
/// playlist scanning, playback URLs or persistent storage.
actor TimedLyricsService {
    static let shared = TimedLyricsService()

    struct Query: Equatable {
        let artist: String
        let title: String
        let duration: TimeInterval

        init?(artist: String, title: String, duration: TimeInterval) {
            let artist = Self.clean(artist)
            var title = Self.clean(title)
            for separator in [" - ", " – ", " — "] {
                let parts = title.components(separatedBy: separator)
                if parts.count == 2, Self.canonical(parts[0]) == Self.canonical(artist) { title = parts[1]; break }
                if parts.count == 2, Self.canonical(parts[1]) == Self.canonical(artist) { title = parts[0]; break }
            }
            guard duration.isFinite, (1...3600).contains(duration),
                  !artist.isEmpty, !title.isEmpty,
                  artist.utf8.count <= 512, title.utf8.count <= 512 else { return nil }
            self.artist = artist
            self.title = title
            self.duration = duration
        }

        private static func clean(_ value: String) -> String {
            value.precomposedStringWithCanonicalMapping
                .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        }

        private static func canonical(_ value: String) -> String {
            clean(value).folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX"))
        }

        func matches(artist: String, title: String, duration: Double) -> Bool {
            duration.isFinite && (1...3600).contains(duration) && abs(duration - self.duration) <= 2
                && Self.canonical(artist) == Self.canonical(self.artist)
                && Self.canonical(title) == Self.canonical(self.title)
        }

        var request: URLRequest? {
            var parts = URLComponents()
            parts.scheme = "https"
            parts.host = "lrclib.net"
            parts.path = "/api/get"
            parts.queryItems = [
                URLQueryItem(name: "artist_name", value: artist),
                URLQueryItem(name: "track_name", value: title),
                URLQueryItem(name: "duration", value: String(Int(duration.rounded())))
            ]
            // Form decoding on the server otherwise turns a literal '+' into a space.
            parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
            guard let url = parts.url else { return nil }
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 9)
            request.setValue("ManiFlix/3.5 (https://phim.maniakov.bond/)", forHTTPHeaderField: "User-Agent")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            return request
        }
    }

    private struct Record: Decodable {
        let trackName: String
        let artistName: String
        let duration: Double
        let instrumental: Bool
        let syncedLyrics: String?
    }

    static func decode(_ data: Data, for query: Query) -> [LRCLine] {
        guard data.count <= 2_097_152,
              let record = try? JSONDecoder().decode(Record.self, from: data),
              !record.instrumental,
              query.matches(artist: record.artistName, title: record.trackName, duration: record.duration),
              let text = record.syncedLyrics, text.utf8.count <= LRCParser.byteLimit else { return [] }
        let lines = LRCParser.parse(text).filter { $0.start < query.duration }
        return lines.contains(where: { !$0.text.isEmpty }) ? lines : []
    }

    private let session: URLSession
    private var inFlight = false
    private var nextRequest = Date.distantPast
    private var blockedUntil = Date.distantPast

    private init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForResource = 12
        session = URLSession(configuration: configuration)
    }

    func lookup(_ query: Query) async throws -> [LRCLine] {
        guard let request = query.request else { return [] }
        // Actor methods are reentrant across awaits. Serialize even rapid track changes.
        while inFlight || nextRequest > Date() {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        try Task.checkCancellation()
        guard blockedUntil <= Date() else { throw URLError(.resourceUnavailable) }
        inFlight = true
        defer {
            inFlight = false
            nextRequest = Date().addingTimeInterval(0.8)
        }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        switch http.statusCode {
        case 404:
            return []
        case 429, 503:
            let retry = http.value(forHTTPHeaderField: "Retry-After").flatMap { Double($0) }
            let wait = max(1, retry ?? (http.statusCode == 429 ? 60 : 5))
            blockedUntil = Date().addingTimeInterval(wait + Double.random(in: 0.1...0.7))
            throw URLError(.resourceUnavailable)
        case 200:
            guard http.mimeType?.lowercased() == "application/json" else {
                throw URLError(.cannotParseResponse)
            }
            try Task.checkCancellation()
            return Self.decode(data, for: query)
        default:
            throw URLError(.badServerResponse)
        }
    }
}

import Foundation

struct AppleTrack: Identifiable, Decodable {
    let id: String
    let title: String
    let artist: String
    let cover: URL?
    let page: URL
    let embeddedPlayer: URL
    let videoSearch: URL
    let duration: TimeInterval?

    var lyricsID: String { "apple:" + id }

    private enum Key: String, CodingKey {
        case kind, artistName, artworkUrl100
        case id, name, url
        case trackId, trackName, trackViewUrl, trackTimeMillis
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        let kind = try c.decode(String.self, forKey: .kind)
        let chart = kind == "songs"
        guard chart || kind == "song" else { throw URLError(.cannotParseResponse) }

        let key = chart ? try c.decode(String.self, forKey: .id) : String(try c.decode(Int64.self, forKey: .trackId))
        let label = try c.decode(String.self, forKey: chart ? .name : .trackName).trimmingCharacters(in: .whitespacesAndNewlines)
        let name = try c.decode(String.self, forKey: .artistName).trimmingCharacters(in: .whitespacesAndNewlines)
        let link = try c.decode(String.self, forKey: chart ? .url : .trackViewUrl)
        guard let number = Int64(key), number > 0, String(number) == key,
              !label.isEmpty, !name.isEmpty,
              var parts = URLComponents(string: link),
              parts.scheme == "https", parts.host == "music.apple.com",
              parts.user == nil, parts.password == nil, parts.port == nil,
              (parts.path.hasPrefix("/vn/album/") && parts.queryItems?.first(where: { $0.name == "i" })?.value == key)
                || (parts.path.hasPrefix("/vn/song/") && parts.path.hasSuffix("/" + key)),
              let page = parts.url else { throw URLError(.cannotParseResponse) }

        parts.host = "embed.music.apple.com"
        guard let embed = parts.url else { throw URLError(.badURL) }
        var youtube = URLComponents()
        youtube.scheme = "https"
        youtube.host = "www.youtube.com"
        youtube.path = "/results"
        youtube.queryItems = [URLQueryItem(name: "search_query", value: "\(label) \(name) official MV")]
        youtube.percentEncodedQuery = youtube.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let video = youtube.url else { throw URLError(.badURL) }

        id = key
        title = label
        artist = name
        self.page = page
        embeddedPlayer = embed
        videoSearch = video
        let artwork = try? c.decode(URL.self, forKey: .artworkUrl100)
        cover = artwork.flatMap { $0.scheme == "https" && $0.host?.hasSuffix(".mzstatic.com") == true ? $0 : nil }
        let millis = try? c.decode(Double.self, forKey: .trackTimeMillis)
        duration = millis.flatMap { (1000...3_600_000).contains($0) ? $0 / 1000 : nil }
    }
}

enum AppleCatalog {
    enum Failure: Error { case rateLimited, unavailable }

    // The Vietnamese RSS chart and iTunes search use different envelopes and song fields.
    private struct Row: Decodable {
        let track: AppleTrack?
        init(from decoder: Decoder) throws { track = try? AppleTrack(from: decoder) }
    }
    private struct Feed: Decodable { let results: [Row] }
    private struct Page: Decodable { let feed: Feed?; let results: [Row]? }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 30
        return URLSession(configuration: config)
    }()

    static func decode(_ data: Data, query: String = "") throws -> [AppleTrack] {
        let page = try JSONDecoder().decode(Page.self, from: data)
        guard let rows = page.feed?.results ?? page.results else { throw Failure.unavailable }
        var seen = Set<String>()
        let tracks = rows.compactMap(\.track).filter { seen.insert($0.id).inserted }
        guard rows.isEmpty || !tracks.isEmpty else { throw Failure.unavailable }
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard page.feed == nil, !term.isEmpty else { return tracks }
        func exact(_ track: AppleTrack) -> Bool {
            track.title.compare(term, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }
        return tracks.filter(exact) + tracks.filter { !exact($0) }
    }

    static func endpoint(_ query: String) throws -> URL {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if term.isEmpty {
            return URL(string: "https://rss.marketingtools.apple.com/api/v2/vn/music/most-played/100/songs.json")!
        }
        return try itunes("search", item: URLQueryItem(name: "term", value: term))
    }

    private static func itunes(_ path: String, item: URLQueryItem) throws -> URL {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = "itunes.apple.com"
        parts.path = "/" + path
        parts.queryItems = [item, URLQueryItem(name: "country", value: "VN"),
                            URLQueryItem(name: "media", value: "music"), URLQueryItem(name: "entity", value: "song"),
                            URLQueryItem(name: "limit", value: "50")]
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = parts.url else { throw URLError(.badURL) }
        return url
    }

    static func fetch(_ query: String) async throws -> [AppleTrack] {
        try await request(endpoint(query), query: query)
    }

    // RSS has no duration. Resolve only the song whose lyrics were requested.
    static func recording(_ track: AppleTrack) async throws -> AppleTrack {
        if track.duration != nil { return track }
        let url = try itunes("lookup", item: URLQueryItem(name: "id", value: track.id))
        guard let match = try await request(url, query: "").first(where: { $0.id == track.id && $0.duration != nil })
        else { throw Failure.unavailable }
        return match
    }

    private static func request(_ url: URL, query: String) async throws -> [AppleTrack] {
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse else { throw Failure.unavailable }
        if http.statusCode == 429 { throw Failure.rateLimited }
        guard http.statusCode == 200, data.count <= 2_097_152 else { throw Failure.unavailable }
        try Task.checkCancellation()
        return try decode(data, query: query)
    }

    static func artwork(_ url: URL) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              response.mimeType?.hasPrefix("image/") == true, data.count <= 4_000_000
        else { throw Failure.unavailable }
        return data
    }
}

import Foundation

struct AppleTrack: Identifiable, Decodable {
    let id: String
    let artistID: Int64?
    let collectionID: Int64?
    let discNumber: Int
    let trackNumber: Int
    let title: String
    let artist: String
    let cover: URL?
    let songSearch: URL
    let videoSearch: URL
    let duration: TimeInterval?

    var lyricsID: String { "apple:" + id }

    private enum Key: String, CodingKey {
        case kind, artistName, artistId, artworkUrl100, collectionId, discNumber, trackNumber
        case id, name, url
        case trackId, trackName, trackViewUrl, trackTimeMillis
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        artistID = try? c.decode(Int64.self, forKey: .artistId)
        collectionID = try? c.decode(Int64.self, forKey: .collectionId)
        discNumber = (try? c.decode(Int.self, forKey: .discNumber)) ?? 1
        trackNumber = (try? c.decode(Int.self, forKey: .trackNumber)) ?? 0
        let kind = try c.decode(String.self, forKey: .kind)
        let chart = kind == "songs"
        guard chart || kind == "song" else { throw URLError(.cannotParseResponse) }

        let key = chart ? try c.decode(String.self, forKey: .id) : String(try c.decode(Int64.self, forKey: .trackId))
        let label = try c.decode(String.self, forKey: chart ? .name : .trackName).trimmingCharacters(in: .whitespacesAndNewlines)
        let name = try c.decode(String.self, forKey: .artistName).trimmingCharacters(in: .whitespacesAndNewlines)
        let link = try c.decode(String.self, forKey: chart ? .url : .trackViewUrl)
        guard let number = Int64(key), number > 0, String(number) == key,
              !label.isEmpty, !name.isEmpty,
              let parts = URLComponents(string: link),
              parts.scheme == "https", parts.host == "music.apple.com",
              parts.user == nil, parts.password == nil, parts.port == nil,
              (parts.path.hasPrefix("/vn/album/") && parts.queryItems?.first(where: { $0.name == "i" })?.value == key)
                || (parts.path.hasPrefix("/vn/song/") && parts.path.hasSuffix("/" + key)) else { throw URLError(.cannotParseResponse) }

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

        videoSearch = video
        youtube.host = "music.youtube.com"
        youtube.path = "/search"
        youtube.queryItems = [URLQueryItem(name: "q", value: "\(label) \(name)")]
        youtube.percentEncodedQuery = youtube.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let song = youtube.url else { throw URLError(.badURL) }
        songSearch = song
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

    private static func itunes(_ path: String, item: URLQueryItem, entity: String = "song", limit: Int = 50) throws -> URL {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = "itunes.apple.com"
        parts.path = "/" + path
        parts.queryItems = [item, URLQueryItem(name: "country", value: "VN"),
                            URLQueryItem(name: "media", value: "music"), URLQueryItem(name: "entity", value: entity),
                            URLQueryItem(name: "limit", value: String(limit))]
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = parts.url else { throw URLError(.badURL) }
        return url
    }

    static func fetch(_ query: String) async throws -> [AppleTrack] {
        try await request(endpoint(query), query: query)
    }

    struct Release: Identifiable, Decodable {
        let collectionId: Int64
        let artistId: Int64
        let collectionName: String
        let releaseDate: String
        let trackCount: Int
        let collectionExplicitness: String?
        let artworkUrl100: URL?
        var id: Int64 { collectionId }
        var single: Bool {
            let name = collectionName.lowercased()
            return name.hasSuffix(" - single") || name.hasSuffix(" - ep")
        }
        var artwork: URL? {
            guard let url = artworkUrl100, url.scheme == "https", url.host?.hasSuffix(".mzstatic.com") == true else { return nil }
            return URL(string: url.absoluteString.replacingOccurrences(of: "100x100bb", with: "400x400bb"))
        }
    }
    private struct ReleaseRow: Decodable {
        let release: Release?
        init(from decoder: Decoder) throws { release = try? Release(from: decoder) }
    }
    private struct Discography: Decodable { let results: [ReleaseRow] }

    static func artistReleases(_ id: Int64) async throws -> [Release] {
        let url = try itunes("lookup", item: URLQueryItem(name: "id", value: String(id)), entity: "album", limit: 100)
        let data = try await payload(url)
        let rows = try JSONDecoder().decode(Discography.self, from: data).results
        var seen = Set<String>()
        return rows.compactMap(\.release).filter {
            let key = "\($0.collectionName)|\($0.releaseDate)|\($0.trackCount)|\($0.collectionExplicitness ?? "")"
            return $0.artistId == id && seen.insert(key).inserted
        }.sorted { $0.releaseDate > $1.releaseDate }
    }

    static func releaseSongs(_ id: Int64) async throws -> [AppleTrack] {
        let url = try itunes("lookup", item: URLQueryItem(name: "id", value: String(id)), limit: 200)
        return try await request(url, query: "").filter { $0.collectionID == id }
            .sorted { ($0.discNumber, $0.trackNumber) < ($1.discNumber, $1.trackNumber) }
    }

    static func artistSongs(trackID: String, artistID: Int64?) async throws -> [AppleTrack] {
        var key = artistID
        if key == nil {
            let url = try itunes("lookup", item: URLQueryItem(name: "id", value: trackID))
            let rows = try await request(url, query: "")
            key = rows.first(where: { $0.id == trackID })?.artistID
        }
        guard let key else { throw Failure.unavailable }
        let url = try itunes("lookup", item: URLQueryItem(name: "id", value: String(key)))
        return try await request(url, query: "").filter { $0.artistID == key }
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
        let data = try await payload(url)
        return try decode(data, query: query)
    }

    private static func payload(_ url: URL) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse else { throw Failure.unavailable }
        if http.statusCode == 429 { throw Failure.rateLimited }
        guard http.statusCode == 200, data.count <= 2_097_152 else { throw Failure.unavailable }
        try Task.checkCancellation()
        return data
    }

    static func playerArtwork(_ url: URL) async throws -> Data {
        let source = url.absoluteString.replacingOccurrences(of: "/100x100bb.", with: "/600x600bb.")
        if let large = URL(string: source), large != url, let data = try? await artwork(large) { return data }
        try Task.checkCancellation()
        return try await artwork(url)
    }

    static func artwork(_ url: URL) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              response.mimeType?.hasPrefix("image/") == true, data.count <= 4_000_000
        else { throw Failure.unavailable }
        return data
    }
}

struct MusicVideoIDs: Decodable {
    let songId: String?
    let videoId: String?
    let audioUrl: String?

    // Never feed a provider-supplied host or another recording to the native player.
    func audioSource(for trackID: String) -> URL? {
        guard let raw = audioUrl, let value = URLComponents(string: raw),
              value.user == nil, value.password == nil, value.port == nil, value.fragment == nil,
              (value.scheme == nil && value.host == nil) ||
                (value.scheme == "https" && value.host == "phim.maniakov.bond"),
              value.percentEncodedPath == "/api/music/audio",
              let items = value.queryItems, items.count == 1, items[0].name == "id",
              items[0].value == trackID, trackID.hasPrefix("apple:"),
              let number = Int64(trackID.dropFirst(6)), number > 0, trackID == "apple:\(number)" else { return nil }
        return URL(string: "https://phim.maniakov.bond/api/music/audio?id=apple%3A\(number)")
    }

    static func validated(_ raw: String?) -> String? {
        guard let raw, raw.utf8.count == 11, raw.utf8.allSatisfy({
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95
        }) else { return nil }
        return raw
    }

    static func watchURL(_ raw: String?, mv: Bool) -> URL? {
        guard let id = validated(raw) else { return nil }
        let host = mv ? "www.youtube.com" : "music.youtube.com"
        return URL(string: "https://\(host)/watch?v=\(id)")
    }

    static func fromLink(_ input: String) -> String? {
        guard let parts = URLComponents(string: input.trimmingCharacters(in: .whitespacesAndNewlines)),
              parts.scheme == "https", let host = parts.host?.lowercased(),
              parts.user == nil, parts.password == nil, parts.port == nil else { return nil }
        if host == "youtu.be" { return validated(String(parts.path.dropFirst())) }
        guard ["youtube.com", "www.youtube.com", "music.youtube.com", "m.youtube.com"].contains(host) else { return nil }
        if parts.path.hasPrefix("/embed/") { return validated(String(parts.path.dropFirst(7))) }
        guard parts.path == "/watch" else { return nil }
        return validated(parts.queryItems?.first(where: { $0.name == "v" })?.value)
    }

    static func lookup(_ track: AppleTrack, mv: Bool, token: String?) async -> Self? {
        var request = URLRequest(url: URL(string: "https://phim.maniakov.bond/api/music/video")!,
                                 cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if mv, let token, !token.isEmpty {
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try? JSONEncoder().encode(["id": track.lyricsID, "mode": mv ? "mv" : "song"])
        if let (data, response) = try? await URLSession.shared.data(for: request),
           (response as? HTTPURLResponse)?.statusCode == 200, data.count < 16_384,
           let ids = try? JSONDecoder().decode(Self.self, from: data) {
            return Self(songId: validated(ids.songId), videoId: validated(ids.videoId), audioUrl: ids.audioUrl)
        }
        guard !mv, !Task.isCancelled,
              let url = URL(string: "https://link.binimum.org/api/v1/resolve/apple_music/\(track.id)"),
              let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200, data.count < 65_536,
              let match = try? JSONDecoder().decode(Recording.self, from: data),
              match.apple_music == track.id else { return nil }
        return Self(songId: validated(match.youtube), videoId: nil, audioUrl: nil)
    }

    private struct Recording: Decodable {
        let apple_music: String
        let youtube: String?
    }
}

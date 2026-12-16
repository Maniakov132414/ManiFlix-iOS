import Foundation

/// Only public, unrestricted records are converted into playable tracks.
struct AudiusTrack: Identifiable, Decodable {
    let id: String
    let title: String
    let artist: String
    let cover: URL?
    let page: URL
    let stream: URL
    let vietnameseRank: Int
    let isSong: Bool

    private enum Key: String, CodingKey {
        case id, title, user, artwork, permalink, access
        case is_available, is_streamable, is_delete, is_unlisted, is_stream_gated
        case stream_conditions, allowed_api_keys, access_authorities
        case tags, duration, genre
    }
    private struct User: Decodable {
        let name: String
        let location: String?
    }
    private struct Access: Decodable { let stream: Bool }
    private struct Artwork: Decodable {
        let medium: String?
        enum CodingKeys: String, CodingKey { case medium = "480x480" }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        guard try c.decode(Bool.self, forKey: .is_available),
              try c.decode(Bool.self, forKey: .is_streamable),
              try c.decode(Access.self, forKey: .access).stream,
              try !c.decode(Bool.self, forKey: .is_delete),
              try !c.decode(Bool.self, forKey: .is_unlisted),
              try !c.decode(Bool.self, forKey: .is_stream_gated),
              try !c.contains(.stream_conditions) || c.decodeNil(forKey: .stream_conditions),
              try c.decodeIfPresent([String].self, forKey: .allowed_api_keys)?.isEmpty != false,
              try c.decodeIfPresent([String].self, forKey: .access_authorities)?.isEmpty != false
        else { throw URLError(.noPermissionsToReadFile) }

        let key = try c.decode(String.self, forKey: .id)
        let path = try c.decode(String.self, forKey: .permalink)
        let user = try c.decode(User.self, forKey: .user)
        let name = user.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = try c.decode(String.self, forKey: .title).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, key.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) }),
              !label.isEmpty, !name.isEmpty, path.hasPrefix("/"), !path.hasPrefix("//"),
              let page = URL(string: "https://audius.co" + path), page.host == "audius.co",
              let stream = URL(string: "https://api.audius.co/v1/tracks/\(key)/stream")
        else { throw URLError(.badServerResponse) }

        id = key
        title = label
        artist = name
        self.page = page
        self.stream = stream
        vietnameseRank = Self.rank(title: label, artist: name, location: user.location,
                                   tags: try? c.decode(String.self, forKey: .tags))
        let genre = (try? c.decode(String.self, forKey: .genre))?.lowercased() ?? ""
        let length = try? c.decode(Double.self, forKey: .duration)
        isSong = !["podcasts", "audiobooks", "spoken word", "comedy"].contains(genre)
            && (length.map { (45...720).contains($0) } ?? true)
        let image = try? c.decode(Artwork.self, forKey: .artwork)
        cover = image?.medium.flatMap { URL(string: $0) }.flatMap { $0.scheme == "https" ? $0 : nil }
    }

    // Audius fuzzy search returns unrelated titles such as “VSOP” for “vpop”.
    // Require independent signals; Latin text or a mention of Vietnam alone is insufficient.
    private static func rank(title: String, artist: String, location: String?, tags: String?) -> Int {
        let accents = CharacterSet(charactersIn: "\u{1EA0}"..."\u{1EF9}")
            .union(CharacterSet(charactersIn: "ơƠưƯ"))
        let titleMatch = title.precomposedStringWithCanonicalMapping.rangeOfCharacter(from: accents) != nil
        let artistMatch = artist.precomposedStringWithCanonicalMapping.rangeOfCharacter(from: accents) != nil
        let region = (location ?? "").folding(options: [.diacriticInsensitive, .caseInsensitive],
                                             locale: Locale(identifier: "vi_VN"))
            .replacingOccurrences(of: "đ", with: "d")
            .components(separatedBy: ",").map { $0.filter(\.isLetter) }
        let localArtist = !Set(region).isDisjoint(with: ["vietnam", "hanoi", "saigon", "hochiminhcity",
                                                         "hochiminh", "danang", "haiphong", "cantho"])
        let labels = [(tags ?? ""), artist, title].joined(separator: " ").lowercased()
            .replacingOccurrences(of: "v-pop", with: "vpop")
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        let localGenre = labels.contains("vpop") || labels.contains("vinahouse") || labels.contains("vietmix")
        return (titleMatch ? 8 : 0) + (localGenre ? 4 : 0) + (localArtist ? 2 : 0) + (artistMatch ? 1 : 0)
    }
}

enum AudiusCatalog {
    enum Failure: Error { case rateLimited, unavailable }

    // One restricted or incomplete record must not invalidate the rest of the page.
    private struct Row: Decodable {
        let track: AudiusTrack?
        init(from decoder: Decoder) throws { track = try? AudiusTrack(from: decoder) }
    }
    private struct Page: Decodable { let data: [Row] }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        return URLSession(configuration: config)
    }()

    static func decode(_ data: Data) throws -> [AudiusTrack] {
        let rows = try JSONDecoder().decode(Page.self, from: data).data
        var seen = Set<String>()
        return rows.compactMap(\.track).filter { seen.insert($0.id).inserted }
    }

    static func endpoint(_ query: String, popular: Bool = false) throws -> URL {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = "api.audius.co"
        parts.path = "/v1/tracks/" + (term.isEmpty ? "trending" : "search")
        var values = [URLQueryItem(name: "limit", value: "24")]
        if !term.isEmpty { values.insert(URLQueryItem(name: "query", value: term), at: 0) }
        if popular && !term.isEmpty { values.append(URLQueryItem(name: "sort_method", value: "popular")) }
        parts.queryItems = values
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = parts.url else { throw URLError(.badURL) }
        return url
    }

    static func vietnameseSongs(_ candidates: [AudiusTrack]) -> [AudiusTrack] {
        var seen = Set<String>()
        let songs = candidates.filter { $0.isSong && $0.vietnameseRank > 0 && seen.insert($0.id).inserted }
            .sorted { $0.vietnameseRank > $1.vietnameseRank }
        // Give each uploader a turn before picking a second track from the same catalog.
        var artists = Set<String>()
        var first: [AudiusTrack] = [], more: [AudiusTrack] = []
        for song in songs {
            if artists.insert(song.artist.lowercased()).inserted { first.append(song) }
            else { more.append(song) }
        }
        return Array((first + more).prefix(24))
    }

    static func vietnamese() async throws -> [AudiusTrack] {
        async let pop = fetch("vpop", popular: true)
        async let other = fetch("người", popular: true)
        let primary: [AudiusTrack]
        do { primary = try await pop }
        catch {
            try Task.checkCancellation()
            return vietnameseSongs(try await other)
        }
        let secondary = (try? await other) ?? []
        try Task.checkCancellation()
        return vietnameseSongs(primary + secondary)
    }

    static func fetch(_ query: String, popular: Bool = false) async throws -> [AudiusTrack] {
        let (data, response) = try await session.data(from: endpoint(query, popular: popular))
        guard let http = response as? HTTPURLResponse else { throw Failure.unavailable }
        if http.statusCode == 429 { throw Failure.rateLimited }
        guard http.statusCode == 200 else { throw Failure.unavailable }
        try Task.checkCancellation()
        return try decode(data)
    }

    static func artwork(_ url: URL) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              response.mimeType?.hasPrefix("image/") == true, data.count <= 4_000_000
        else { throw Failure.unavailable }
        return data
    }
}

import Foundation

extension UpcomingResponse {
    var hasMoreReleases: Bool {
        (counts?.upcoming ?? 0) > (upcoming?.count ?? 0)
            || (counts?.updating ?? 0) > (updating?.count ?? 0)
            || (counts?.available ?? 0) > (available?.count ?? 0)
    }

    var hasUsableSchedule: Bool {
        ok != false && (upcoming?.isEmpty == false || updating?.isEmpty == false || available?.isEmpty == false)
    }
}

/// Keep the last usable schedule independent of the network cache's short TTL.
/// The release calendar remains useful offline even if some titles have since moved.
actor UpcomingScheduleCache {
    static let shared = UpcomingScheduleCache()

    private struct Snapshot: Codable {
        let source: String
        let response: UpcomingResponse
    }

    private let file: URL?
    private var latest: Snapshot?

    init(directory: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first) {
        file = directory?.appendingPathComponent("maniflix-upcoming-v1.json")
    }

    func load(source: String) -> UpcomingResponse? {
        if latest == nil, let file, let data = try? Data(contentsOf: file),
           let stored = try? JSONDecoder().decode(Snapshot.self, from: data),
           stored.response.hasUsableSchedule {
            latest = stored
        }
        guard latest?.source == source else { return nil }
        return latest?.response
    }

    @discardableResult
    func save(_ response: UpcomingResponse, source: String) -> Bool {
        guard !Task.isCancelled, response.hasUsableSchedule else { return false }
        // Discover and Upcoming may refresh together and finish out of order.
        if let previous = load(source: source)?.updatedAt, let incoming = response.updatedAt,
           incoming < previous { return false }
        let next = Snapshot(source: source, response: response)
        latest = next
        guard let file, let data = try? JSONEncoder().encode(next) else { return true }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        return true
    }
}

/// Merge the release calendar with catalog results without manufacturing playback slugs.
struct FilmSearchResults {
    enum Section: Hashable { case upcoming, available }
    let upcoming: [UpcomingItem]
    let available: [MovieItem]

    func sections(first: Section) -> [Section] {
        let order: [Section] = first == .upcoming ? [.upcoming, .available] : [.available, .upcoming]
        return order.filter { $0 == .upcoming ? !upcoming.isEmpty : !available.isEmpty }
    }

    private static func normalize(_ raw: String) -> String {
        raw.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive],
                    locale: Locale(identifier: "vi_VN"))
            .replacingOccurrences(of: "đ", with: "d")
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
    }

    // During a failed or in-flight search, never show unrelated rows from the previous query.
    static func matching(_ movies: [MovieItem], query: String) -> [MovieItem] {
        let term = normalize(query)
        guard !term.isEmpty else { return [] }
        return movies.filter { movie in
            let names: [String?] = [movie.name, movie.origin_name, movie.vi_name, movie.en_name, movie.romaji_name, movie.slug]
            return names.compactMap { $0 }.contains { normalize($0).contains(term) }
        }
    }

    init(query: String, movies: [MovieItem], schedule: UpcomingResponse?, blocked: (String) -> Bool) {
        let term = Self.normalize(query)
        func allowed(_ key: String) -> Bool {
            !key.isEmpty && !key.lowercased().hasPrefix("bm-") && !blocked(key)
        }
        var slugs = Set<String>()
        var playable = movies.filter { movie in
            guard allowed(movie.slug) else { return false }
            let labels = [movie.episode_current, movie.quality].compactMap { $0?.lowercased() }
            guard !labels.contains(where: { $0.contains("trailer") || $0.contains("teaser") }) else { return false }
            return slugs.insert(movie.slug.lowercased()).inserted
        }
        var ids = Set<String>()
        var pending: [UpcomingItem] = []
        // Prefer a confirmed playback slug if an entry briefly appears in two buckets.
        let releases = (schedule?.available ?? []) + (schedule?.upcoming ?? []) + (schedule?.updating ?? [])
        for item in releases where !term.isEmpty {
            guard allowed(item.id), item.cleanAvailableSlug.map(allowed) ?? true else { continue }
            let names = [item.title, item.originTitle, item.enTitle, item.cleanAvailableSlug]
            guard names.compactMap({ $0 }).contains(where: { Self.normalize($0).contains(term) }),
                  ids.insert(item.id).inserted else { continue }
            if item.isAvailable, let slug = item.cleanAvailableSlug {
                if slugs.insert(slug.lowercased()).inserted { playable.append(item.asSeedMovie()) }
            } else {
                pending.append(item)
            }
        }
        available = playable
        upcoming = pending.filter { item in
            !slugs.contains((item.cleanAvailableSlug ?? item.id).lowercased())
        }
    }
}

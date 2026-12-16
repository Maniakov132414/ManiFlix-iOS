import Foundation

extension UpcomingResponse {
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

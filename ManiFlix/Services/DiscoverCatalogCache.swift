import Foundation

actor DiscoverCatalogCache {
    static let shared = DiscoverCatalogCache()

    struct Catalog: Codable {
        let latest: [MovieItem]
        let series: [MovieItem]
        let single: [MovieItem]
        let anime: [MovieItem]
    }

    private struct Snapshot: Codable {
        let source: String
        let savedAt: Date
        let catalog: Catalog
    }

    private var cacheFile: URL? {
        guard let bundleID = Bundle.main.bundleIdentifier,
              let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        return directory.appendingPathComponent(bundleID, isDirectory: true)
            .appendingPathComponent("discover-catalog.json")
    }

    func load(source: String) -> Catalog? {
        guard let file = cacheFile,
              let data = try? Data(contentsOf: file),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data),
              snapshot.source == source else { return nil }
        let age = Date().timeIntervalSince(snapshot.savedAt)
        guard age >= 0, age < 24 * 60 * 60 else { return nil }
        return snapshot.catalog
    }

    func save(_ catalog: Catalog, source: String) {
        guard !catalog.latest.isEmpty, let file = cacheFile else { return }
        let snapshot = Snapshot(source: source, savedAt: Date(), catalog: catalog)
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }
}

import Foundation

struct MusicCueSheet: Decodable {
    struct Credit: Decodable, Hashable { let name: String; let url: URL }
    struct Part: Decodable { let time: Double; let end: Double?; let value: String }
    struct Row: Decodable { let start: Double; let parts: [Part] }
    let rows: [Row]
    let source: String
    let credits: [Credit]

    func lines(duration: Double) -> [LRCLine] {
        guard !rows.isEmpty, rows.count <= 2000, credits.count <= 2,
              credits.allSatisfy({ $0.url.scheme == "https" }) else { return [] }
        var result: [LRCLine] = []
        for row in rows {
            guard row.start >= 0, row.start < duration, row.start >= (result.last?.start ?? 0),
                  !row.parts.isEmpty, row.parts.count <= 512 else { return [] }
            let text = row.parts.map(\.value).joined()
            let words = row.parts.map { LRCWord(start: $0.time, end: $0.end, text: $0.value) }
            if text.isEmpty { continue }
            result.append(LRCLine(id: result.count, start: row.start, text: text, words: words.count > 1 ? words : []))
        }
        return result
    }

    static func fetch(id: String, token: String?) async throws -> Self? {
        guard let token, !token.isEmpty, !id.isEmpty, let url = URL(string: "https://phim.maniakov.bond/api/music/lyrics") else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
        request.httpMethod = "POST"
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["id": id])
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              data.count <= 512_000 else { return nil }
        return try JSONDecoder().decode(Self.self, from: data)
    }
}
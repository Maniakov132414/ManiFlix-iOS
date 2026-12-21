import Foundation

struct Film: Codable, Identifiable, Hashable {
    let slug: String
    let name: String
    let origin_name: String?
    let poster_url: String?
    let thumb_url: String?
    let content: String?
    let quality: String?
    let lang: String?
    let episode_current: String?
    var id: String { slug }
    var poster: URL? { Library.image(poster_url) ?? Library.image(thumb_url) }
    var backdrop: URL? { Library.image(thumb_url) ?? poster }
    var caption: String {
        [quality, lang, episode_current].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "   •   ")
    }
}
struct Episode: Decodable {
    let name: String?
    let link_m3u8: String?
}
struct Source: Decodable {
    let server_name: String?
    let server_data: [Episode]
}
struct Detail: Decodable {
    let movie: Film
    let episodes: [Source]?
}
struct Page: Decodable {
    let items: [Film]
}
enum Library {
    static let origin = URL(string: "https://phim.maniakov.bond")!
    static func image(_ raw: String?) -> URL? {
        guard let raw, !raw.isEmpty, let url = URL(string: raw, relativeTo: origin)?.absoluteURL,
              url.scheme == "https" else { return nil }
        return url
    }
    static func stream(_ raw: String?) -> URL? {
        guard let raw, !raw.isEmpty, let url = URL(string: raw, relativeTo: origin)?.absoluteURL,
              ["http","https"].contains(url.scheme ?? ""), url.user == nil, url.password == nil else { return nil }
        var result = URLComponents(url: origin.appendingPathComponent("api/clean-m3u8"), resolvingAgainstBaseURL: true)!
        var items = [URLQueryItem(name: "url", value: url.absoluteString)]
        if url.host == origin.host, url.scheme == "https",
           ["hls-master/","ani-master/","hls-src/","clean-m3u8"].contains(where: { url.path.hasPrefix("/api/" + $0) }) {
            guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return nil }
            result = parts
            result.fragment = nil
            items = (parts.queryItems ?? []).filter { $0.name != "sub" }
        }
        if !items.contains(where: { $0.name == "ap" }) {
            items.append(URLQueryItem(name: "ap", value: "1"))
        }
        result.queryItems = items + [URLQueryItem(name: "sub", value: "vi")]
        return result.url
    }
    static func read<T: Decodable>(_ route: String, query: [URLQueryItem] = []) async throws -> T {
        var path = URLComponents(url: origin.appendingPathComponent("api/" + route), resolvingAgainstBaseURL: true)!
        if !query.isEmpty { path.queryItems = query }
        guard let url = path.url else { throw URLError(.badURL) }
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(T.self, from: data)
    }
}

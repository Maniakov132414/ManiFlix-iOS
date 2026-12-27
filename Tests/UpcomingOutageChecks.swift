import Foundation

@main
struct UpcomingOutageChecks {
    static func main() async throws {
        let root = URL(string: "https://example.test/api/upcoming")!
        let otherRoute = root.deletingLastPathComponent().appendingPathComponent("movies")
        let otherServer = URL(string: "https://another.example.test/api/upcoming")!
        let now = Date(timeIntervalSince1970: 0)
        func failure(_ code: Int, _ body: String, after header: String? = nil) -> APIError {
            let fields = header.map { ["Retry-After": $0] }
            let http = HTTPURLResponse(url: root, statusCode: code, httpVersion: nil, headerFields: fields)!
            return APIError.responseError(http, data: Data(body.utf8), now: now)
        }
        let outage = failure(521, #"{"title":"origin_down","retry_after":120,"ray_id":"private"}"#)
        precondition(!outage.localizedDescription.contains("private"))
        precondition(!failure(502, "<html>proxy</html>").localizedDescription.contains("html"))
        precondition(!failure(403, #"{"error":"<div>challenge</div>"}"#).localizedDescription.contains("div"))
        precondition(failure(400, #"{"error":"Invalid code"}"#).localizedDescription == "Invalid code")
        let window = APIRetryWindow()
        await window.record(outage, for: root)
        try await window.check(otherServer, now: now)
        do {
            try await window.check(otherRoute, now: now.addingTimeInterval(119))
            fatalError("Other API calls must respect a 521 backoff")
        } catch APIError.temporarilyUnavailable(521, _) {}
        try await window.check(root, now: now.addingTimeInterval(120))
        for value in ["30", "Thu, 01 Jan 1970 00:00:30 GMT"] {
            let limited = failure(429, #"{"retry_after":120}"#, after: value)
            await window.record(limited, for: root)
            try await window.check(otherRoute, now: now)
            do {
                try await window.check(root, now: now.addingTimeInterval(29))
                fatalError("429 retry was too early")
            } catch APIError.temporarilyUnavailable(429, _) {}
            try await window.check(root, now: now.addingTimeInterval(30))
        }

        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        let cache = UpcomingScheduleCache(directory: temp)
        for json in [
            #"{"ok":true,"updatedAt":2,"upcoming":[{"id":"abc","title":"Example"}]}"#,
            #"{"ok":false,"updatedAt":3,"upcoming":[{"id":"xyz","title":"Error"}]}"#,
            #"{"ok":true,"updatedAt":3,"upcoming":[]}"#,
            #"{"ok":true,"updatedAt":1,"upcoming":[{"id":"old","title":"Older"}]}"#
        ] {
            let response = try JSONDecoder().decode(UpcomingResponse.self, from: Data(json.utf8))
            await cache.save(response, source: root.absoluteString)
        }
        let reopened = UpcomingScheduleCache(directory: temp)
        let different = await reopened.load(source: otherServer.absoluteString)
        precondition(different == nil)
        let saved = await reopened.load(source: root.absoluteString)
        precondition(saved?.upcoming?.first?.id == "abc" && saved?.updatedAt == 2)
        let scheduleJSON = #"""
        {"ok":true, "counts":{"upcoming":11,"updating":1},
         "upcoming":[{"id":"a","title":"Đường Hầm","originTitle":"Tunnel 2","enTitle":"The Passage"},
                     {"id":"b","title":"Tunnel Hidden"},
                     {"id":"bm-secret","title":"Tunnel Private"},
                     {"id":"c","title":"Tunnel Duplicate"},
                     {"id":"d","title":"Tunnel Blocked","availableSlug":"blocked"},
                     {"id":"e","title":"Tunnel Private","availableSlug":"BM-private"},
                     {"id":"f","title":"Tunnel Cached","availableSlug":"tunnel"}],
         "updating":[{"id":"u","title":"Tunnel West"}],
         "available":[{"id":"c","title":"Tunnel Now","lifecycle":"available","availableSlug":"tunnel"},
                      {"id":"g","title":"Tunnel East","lifecycle":"available","availableSlug":"east"}]}
        """#
        let schedule = try JSONDecoder().decode(UpcomingResponse.self, from: Data(scheduleJSON.utf8))
        let moviesJSON = #"""
        [{"slug":"tunnel","name":"Tunnel"},{"slug":"tunnel","name":"Duplicate"},
         {"slug":"east-preview","name":"Tunnel Preview","episode_current":"Trailer"},
         {"slug":"blocked","name":"Tunnel Hidden"},{"slug":"BM-hidden","name":"Private"}]
        """#
        let movies = try JSONDecoder().decode([MovieItem].self, from: Data(moviesJSON.utf8))
        func search(_ query: String, _ items: [MovieItem], _ releases: UpcomingResponse?) -> FilmSearchResults {
            FilmSearchResults(query: query, movies: items, schedule: releases,
                              blocked: { $0 == "b" || $0 == "blocked" })
        }
        precondition(schedule.hasMoreReleases && saved?.hasMoreReleases == false)
        let matches = search("tunNEL", movies, schedule)
        precondition(matches.sections(first: .available) == [.available, .upcoming])
        precondition(matches.sections(first: .upcoming) == [.upcoming, .available])
        precondition(matches.upcoming.map(\.id) == ["a", "u"])
        precondition(matches.available.map(\.slug) == ["tunnel", "east"])
        precondition(search("duong-ham", [], schedule).upcoming.first?.id == "a")
        precondition(search("passage", [], schedule).sections(first: .available) == [.upcoming])
        precondition(search("tunnel", movies, nil).sections(first: .upcoming) == [.available])
        precondition(search("unknown", [], schedule).sections(first: .upcoming).isEmpty)
        func catalog(_ raw: String) throws -> SearchResponse {
            try JSONDecoder().decode(SearchResponse.self, from: Data(raw.utf8))
        }
        let mixed = try catalog(#"""
        {"items":[{"name":"Lừa đảo ở Tokyo","slug":"lua-dao-o-tokyo","_id":134,"origin_name":"Tokyo Swindlers"},
                  null,{"name":"bad","slug":"broken","sub_langs":{}},{"name":"Taxi Tokyo","slug":"taxi","_id":"b"}],
         "totalItems":"4"}
        """#)
        let valid = mixed.items ?? []
        precondition(valid.map(\.slug) == ["lua-dao-o-tokyo", "taxi"] && mixed.totalItems == 4)
        for term in ["Lừa đảo ở tokyo", "lua dao o tokyo", "Tokyo Swindlers"] {
            precondition(FilmSearchResults.matching(valid, query: term).map(\.slug) == ["lua-dao-o-tokyo"])
        }
        precondition(FilmSearchResults.matching(valid, query: "Tokyo").count == 2)
        precondition(FilmSearchResults.matching(valid, query: "Osaka").isEmpty)
        precondition((try? catalog(#"{"items":[]}"#))?.items?.count == 0)
        precondition((try? catalog(#"{"items":[null,{"slug":""}]}"#)) == nil)
        precondition((try? catalog(#"{"error":"offline"}"#)) == nil)
        print("HTTP errors, Retry-After, offline calendar and bidirectional search passed")
    }
}

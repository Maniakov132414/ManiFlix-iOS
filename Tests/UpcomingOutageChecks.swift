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
        print("HTTP errors, Retry-After, cache isolation and offline calendar passed")
    }
}

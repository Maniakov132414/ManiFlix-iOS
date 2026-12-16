import XCTest
@testable import ManiFlix

final class AudiusCatalogTests: XCTestCase {
    private var publicTrack: [String: Any] {
        [
            "id": "abc123", "title": "Song", "user": ["name": "Artist"],
            "permalink": "/artist/song", "is_available": true, "is_streamable": true,
            "access": ["stream": true], "is_delete": false, "is_unlisted": false,
            "is_stream_gated": false, "stream_conditions": NSNull(),
            "artwork": ["480x480": "https://example.com/a.jpg", "mirrors": ["a", "b"]]
        ]
    }

    private func decode(_ rows: [[String: Any]]) throws -> [AudiusTrack] {
        try AudiusCatalog.decode(JSONSerialization.data(withJSONObject: ["data": rows]))
    }

    func testIdentityAndLinks() throws {
        var track = publicTrack
        track["access_authorities"] = [String]()
        track["allowed_api_keys"] = NSNull()
        let result = try decode([[:], track, track])
        XCTAssertEqual(result.count, 1)
        let row = try XCTUnwrap(result.first)
        XCTAssertEqual(row.artist, "Artist")
        XCTAssertEqual(row.cover?.absoluteString, "https://example.com/a.jpg")
        XCTAssertEqual(row.stream.absoluteString, "https://api.audius.co/v1/tracks/abc123/stream")
        XCTAssertEqual(row.page.absoluteString, "https://audius.co/artist/song")
    }

    func testRejectEachRestriction() throws {
        let blocked: [String: Any] = [
            "is_available": false, "is_streamable": false, "access": ["stream": false],
            "is_delete": true, "is_unlisted": true, "is_stream_gated": true,
            "stream_conditions": ["follow": true], "allowed_api_keys": ["someKey"],
            "access_authorities": ["someone"], "id": "../secret", "permalink": "//wrong.site"
        ]
        for (key, value) in blocked {
            var item = publicTrack
            item[key] = value
            XCTAssertTrue(try decode([item]).isEmpty, key)
        }
        var missing = publicTrack
        missing["access"] = nil
        XCTAssertTrue(try decode([missing]).isEmpty)
    }

    func testQueryEncoding() throws {
        XCTAssertEqual(try AudiusCatalog.endpoint(" ").absoluteString,
                       "https://api.audius.co/v1/tracks/trending?limit=24")
        let query = "Việt + R&B"
        let url = try AudiusCatalog.endpoint(" \(query) ")
        XCTAssertEqual(url.path, "/v1/tracks/search")
        XCTAssertEqual(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value, query)
        XCTAssertTrue(url.absoluteString.contains("%2B"))
    }
    func testVietnameseShelf() throws {
        var viet = publicTrack
        viet["title"] = "Người đi qua"
        var other = publicTrack
        other["id"] = "other1"
        other["title"] = "VSOP"
        var long = viet
        long["id"] = "long2"
        long["duration"] = 7200
        let songs = AudiusCatalog.vietnameseSongs(try decode([other, long, viet, viet]))
        XCTAssertEqual(songs.map(\.id), ["abc123"])
    }
}

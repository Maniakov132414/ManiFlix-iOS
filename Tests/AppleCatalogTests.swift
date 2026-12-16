import XCTest
@testable import ManiFlix

final class AppleCatalogTests: XCTestCase {
    private let artist = "Sơn Tùng M-TP & Tyga"
    private let link = "https://music.apple.com/vn/album/come-my-way/6770896821?i=6770896822&uo=4"

    private var chartSong: [String: Any] {
        ["id": "6770896822", "kind": "songs", "name": "Come My Way", "artistName": artist,
         "artworkUrl100": "https://is1-ssl.mzstatic.com/image/thumb/example.jpg", "url": link]
    }

    private var searchSong: [String: Any] {
        ["trackId": 6770896822, "kind": "song", "trackName": "Come My Way",
         "artistName": artist, "trackViewUrl": link, "trackTimeMillis": 192864]
    }

    func testChartAndSearchLinks() throws {
        let chart = try JSONSerialization.data(withJSONObject: ["feed": ["results": [[:], chartSong, chartSong]]])
        let tracks = try AppleCatalog.decode(chart)
        XCTAssertEqual(tracks.count, 1)
        let song = try XCTUnwrap(tracks.first)
        XCTAssertEqual(song.lyricsID, "apple:6770896822")
        XCTAssertEqual(song.cover?.host, "is1-ssl.mzstatic.com")
        XCTAssertNil(song.duration)
        XCTAssertEqual(song.songSearch.host, "music.youtube.com")
        XCTAssertEqual(URLComponents(url: song.songSearch, resolvingAgainstBaseURL: false)?.queryItems?.first?.value,
                       "Come My Way Sơn Tùng M-TP & Tyga")
        XCTAssertEqual(song.videoSearch.host, "www.youtube.com")
        let query = URLComponents(url: song.videoSearch, resolvingAgainstBaseURL: false)?.queryItems?.first
        XCTAssertEqual(query?.name, "search_query")
        XCTAssertEqual(query?.value, "Come My Way Sơn Tùng M-TP & Tyga official MV")
        let search = try JSONSerialization.data(withJSONObject: ["results": [searchSong]])
        let match = try XCTUnwrap(AppleCatalog.decode(search).first)
        XCTAssertEqual(match.id, song.id)
        XCTAssertEqual(match.duration, 192.864)
        XCTAssertEqual(match.artist, artist)
    }

    func testExactTitleFirstAndInvalidRowsIgnored() throws {
        var remix = searchSong
        remix["trackId"] = 123
        remix["trackName"] = "Come My Way Remix"
        remix["trackViewUrl"] = "https://music.apple.com/vn/song/123"
        var invalid = searchSong
        invalid["trackViewUrl"] = "https://music.apple.com.example/vn/song/6770896822"
        var mismatch = searchSong
        mismatch["trackId"] = 555
        let rows = [remix, invalid, mismatch, searchSong]
        let search = try JSONSerialization.data(withJSONObject: ["results": rows])
        XCTAssertEqual(try AppleCatalog.decode(search, query: "come my way").map(\.id), ["6770896822", "123"])
        XCTAssertEqual(try AppleCatalog.decode(search).map(\.id), ["123", "6770896822"])
    }

    func testYouTubeLinksAndSeparateSources() throws {
        let key = "12345678_-A"
        XCTAssertEqual(MusicVideoIDs.fromLink("https://youtu.be/\(key)?si=abc"), key)
        XCTAssertEqual(MusicVideoIDs.fromLink(" https://music.youtube.com/watch?v=\(key)&list=abc "), key)
        XCTAssertEqual(MusicVideoIDs.fromLink("https://www.youtube.com/embed/\(key)"), key)
        XCTAssertNil(MusicVideoIDs.fromLink("https://youtube.com/shorts/\(key)"))
        XCTAssertNil(MusicVideoIDs.fromLink("https://youtube.com.example/watch?v=\(key)"))
        XCTAssertNil(MusicVideoIDs.fromLink("https://youtu.be/invalid"))
        XCTAssertNil(MusicVideoIDs.watchURL(nil, mv: true))
        XCTAssertNil(MusicVideoIDs.watchURL("invalid", mv: false))
        XCTAssertEqual(MusicVideoIDs.watchURL(key, mv: false)?.absoluteString, "https://music.youtube.com/watch?v=\(key)")
        XCTAssertEqual(MusicVideoIDs.watchURL(key, mv: true)?.absoluteString, "https://www.youtube.com/watch?v=\(key)")
        XCTAssertNil(MusicVideoIDs.validated("abc'1234567"))
        let json = try JSONSerialization.data(withJSONObject: ["videoId": key])
        let ids = try JSONDecoder().decode(MusicVideoIDs.self, from: json)
        XCTAssertNil(ids.songId)
        XCTAssertEqual(ids.videoId, key)
    }

    func testNativeAudioRequiresSameOriginAndExactRecording() throws {
        let path = "/api/music/audio?id=apple%3A123"
        let expected = "https://phim.maniakov.bond" + path
        func source(_ raw: String) throws -> URL? {
            let data = try JSONSerialization.data(withJSONObject: ["audioUrl": raw])
            return try JSONDecoder().decode(MusicVideoIDs.self, from: data).audioSource(for: "apple:123")
        }
        XCTAssertEqual(try source(path)?.absoluteString, expected)
        XCTAssertEqual(try source(expected)?.absoluteString, expected)
        for invalid in ["https://example.org" + path, "http://phim.maniakov.bond" + path,
                        "https://user@phim.maniakov.bond" + path, "//phim.maniakov.bond" + path,
                        path + "4", path + "&id=apple:123", "/api/music/video?id=apple%3A123",
                        "https://music.youtube.com/watch?v=12345678901", "file:///tmp/a.mp3"] {
            XCTAssertNil(try source(invalid))
        }
        let external = MusicVideoIDs(songId: "12345678901", videoId: "abc12345678", audioUrl: nil)
        XCTAssertNil(external.audioSource(for: "apple:123"))
    }

    func testQueryEncoding() throws {
        XCTAssertEqual(try AppleCatalog.endpoint(" ").absoluteString,
                       "https://rss.marketingtools.apple.com/api/v2/vn/music/most-played/100/songs.json")
        let query = "Việt + R&B"
        let url = try AppleCatalog.endpoint(" \(query) ")
        XCTAssertEqual(url.host, "itunes.apple.com")
        XCTAssertEqual(url.path, "/search")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        XCTAssertEqual(items?.first?.value, query)
        XCTAssertEqual(items?.first { $0.name == "country" }?.value, "VN")
        XCTAssertEqual(items?.first { $0.name == "entity" }?.value, "song")
        XCTAssertTrue(url.absoluteString.contains("%2B"))
    }
}

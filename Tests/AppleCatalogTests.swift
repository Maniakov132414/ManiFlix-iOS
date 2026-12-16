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
        XCTAssertEqual(song.page.absoluteString, link)
        XCTAssertEqual(song.embeddedPlayer.host, "embed.music.apple.com")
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

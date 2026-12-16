import XCTest
@testable import ManiFlix

final class TimedLyricsServiceTests: XCTestCase {
    func testIdentity() throws {
        let q = try XCTUnwrap(TimedLyricsService.Query(artist:"Đông + Tây",title:"Bài thử",duration:182))
        XCTAssertTrue(q.request?.url?.absoluteString.contains("%2B") == true)
        XCTAssertTrue(q.matches(artist:"đông + tây", title:"bài thử", duration:180))
        XCTAssertFalse(q.matches(artist:"Đông + Tây", title:"Bài thử (remix)", duration:182))
        XCTAssertFalse(q.matches(artist:"Đông + Tây", title:"Bài thử", duration:185))
        XCTAssertFalse(q.matches(artist:"Khác", title:"Bài thử", duration:182))
    }
    func testInstrumentalAndMissingTiming() throws {
        let q = try XCTUnwrap(TimedLyricsService.Query(artist:"A",title:"T",duration:180))
        func decode(_ instrumental: Bool, _ lyric: String) throws -> [LRCLine] {
            let data = try JSONSerialization.data(withJSONObject: ["trackName":"T","artistName":"A","duration":180,"instrumental":instrumental,"syncedLyrics":lyric] as [String:Any])
            return TimedLyricsService.decode(data, for:q)
        }
        XCTAssertTrue(try decode(true, "[00:01.00]Example").isEmpty)
        XCTAssertTrue(try decode(false, "Missing times").isEmpty)
        XCTAssertEqual(try decode(false, "[00:01.00]Example").first?.text,"Example")
    }
    func testUploaderPrefixRequiresArtistMatch() {
        XCTAssertEqual(TimedLyricsService.Query(artist: "A", title: "A - Sample", duration: 180)?.title, "Sample")
        XCTAssertEqual(TimedLyricsService.Query(artist: "B", title: "A - Sample", duration: 180)?.title, "A - Sample")
    }
}

import XCTest
@testable import ManiFlix

final class LRCParserTests: XCTestCase {
    func testHeadersRepeatAndOffset() throws {
        let input = "\u{FEFF}[ar:Tên]\r\n[01:00.123][00:03.5]Chữ Việt\r\n[00:06.05]Text\r\n[offset:+125]"
        let lines = try LRCParser.parse(data: Data(input.utf8))
        XCTAssertEqual(lines.map(\.start), [3.375, 5.925, 59.998])
        XCTAssertEqual(lines.map(\.text), ["Chữ Việt", "Text", "Chữ Việt"])
        XCTAssertEqual(Set(lines.map(\.id)).count, 3)
    }

    func testWordTimesAreAbsoluteAndSpacesArePreserved() throws {
        let raw = "[offset:-250]\n[00:01]<00:01.10>Một <00:01.75>hai<00:02>"
        let line = try XCTUnwrap(LRCParser.parse(raw).first)
        XCTAssertEqual(line.start, 1.25)
        XCTAssertEqual(line.text, "Một hai")
        XCTAssertEqual(line.words.map(\.start), [1.35, 2])
        XCTAssertNil(line.activeWord(at: 1.34))
        XCTAssertEqual(line.activeWord(at: 1.35), 0)
        XCTAssertEqual(line.activeWord(at: 2), 1)
        XCTAssertNil(line.activeWord(at: 2.25))
    }

    func testUnreliableWordTimesFallBackToPlainText() {
        let lines = LRCParser.parse("""
            [00:01]<00:02>A<00:01>B
            [00:03]<00:03>C<00:05>D
            [00:04]E
            [00:05][00:06]<00:05>F<00:05.50>G
            [00:07]<00:07>H<00:78>I
            """)
        XCTAssertEqual(lines.map(\.text), ["AB", "CD", "E", "FG", "FG", "HI"])
        XCTAssertTrue(lines.allSatisfy { $0.words.isEmpty })
    }

    func testSilenceAndSeekBackwards() {
        let lines = LRCParser.parse("[00:03]A\n[00:06]\n[00:10]B")
        XCTAssertNil(LRCParser.activeIndex(in: lines, at: 2))
        XCTAssertEqual(LRCParser.activeIndex(in: lines, at: 11), 2)
        XCTAssertEqual(LRCParser.activeIndex(in: lines, at: 6), 1)
        XCTAssertEqual(lines[1].text, "")
        XCTAssertEqual(LRCParser.activeIndex(in: lines, at: 3), 0)
        XCTAssertNil(LRCParser.activeIndex(in: lines, at: .nan))
    }

    func testEncodingValidationAndClamping() throws {
        let utf16 = try XCTUnwrap("[offset:2000]\n[00:01.2]Tiếng".data(using: .utf16))
        XCTAssertEqual(try LRCParser.parse(data: utf16).first?.start, 0)
        XCTAssertThrowsError(try LRCParser.parse(data: Data("[00:91]bad\nnot timed\n[00:01]".utf8)))
        XCTAssertThrowsError(try LRCParser.parse(data: Data([0xff, 0x00, 0xff])))
        XCTAssertThrowsError(try LRCParser.parse(data: Data(count: LRCParser.byteLimit + 1)))
    }
}

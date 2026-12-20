import XCTest

final class TVRemoteTests: XCTestCase {
    private func capture(_ name: String) {
        let photo = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        photo.name = name
        photo.lifetime = .keepAlways
        add(photo)
    }

    func testOpenAndSave() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-verifyPlayback"]
        app.launch()
        let remote = XCUIRemote.shared
        let posters = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'poster-'"))
        XCTAssertTrue(posters.firstMatch.waitForExistence(timeout: 45))
        remote.press(.down)
        remote.press(.right)
        sleep(4)
        capture("Catalog")
        remote.press(.select)
        let save = app.buttons["save-film"]
        XCTAssertTrue(save.waitForExistence(timeout: 12))
        sleep(8)
        capture("Detail")
        let play = app.buttons["play-first"]
        XCTAssertTrue(play.waitForExistence(timeout: 15))
        if play.hasFocus { remote.press(.right) }
        XCTAssertTrue(save.hasFocus)
        remote.press(.select)
        XCTAssertTrue(app.buttons["remove-saved"].waitForExistence(timeout: 5))
        remote.press(.select)
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        let episodes = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'episode-'"))
        if episodes.firstMatch.exists {
            let originalY = save.frame.minY
            for _ in 0..<3 {
                remote.press(.down)
                if episodes.allElementsBoundByIndex.contains(where: { $0.hasFocus }) { break }
            }
            XCTAssertTrue(episodes.allElementsBoundByIndex.contains(where: { $0.hasFocus }))
            remote.press(.right)
            sleep(1)
            capture("Episodes")
            XCTAssertEqual(save.frame.minY, originalY, accuracy: 7)
            remote.press(.select)
            let result = app.descendants(matching: .any).matching(
                NSPredicate(format: "identifier == 'video-playing' OR identifier BEGINSWITH 'player-error-'")
            ).firstMatch
            XCTAssertTrue(result.waitForExistence(timeout: 50))
            XCTAssertEqual(result.identifier, "video-playing")
            remote.press(.menu)
            XCTAssertTrue(result.waitForNonExistence(timeout: 10))
            XCTAssertTrue(save.waitForExistence(timeout: 10))
            // AVKit dismisses asynchronously. Wait until focus is back on the detail screen.
            for _ in 0..<6 {
                sleep(1)
                if app.buttons.allElementsBoundByIndex.contains(where: { $0.hasFocus }) { break }
            }
        }
        remote.press(.menu)
        XCTAssertTrue(posters.firstMatch.waitForExistence(timeout: 10))
    }
}

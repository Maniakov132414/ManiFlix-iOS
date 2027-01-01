import XCTest

final class TVRemoteTests: XCTestCase {
    private func capture(_ name: String) {
        let photo = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        photo.name = name
        photo.lifetime = .keepAlways
        add(photo)
    }

    func testMusicBrowseOnly() {
        let app = XCUIApplication()
        app.launchArguments += ["-verifyMusic"]
        app.launch()
        let songs = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'song-'"))
        XCTAssertTrue(songs.firstMatch.waitForExistence(timeout: 45))
        XCUIRemote.shared.press(.down)
        XCUIRemote.shared.press(.right)
        XCTAssertEqual(app.state, .runningForeground)
        capture("MusicBrowse")
    }

    func testMusicAndMiniPlayer() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-verifyMusic"]
        app.launch()
        let songs = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'song-'"))
        XCTAssertTrue(songs.firstMatch.waitForExistence(timeout: 45))
        sleep(3)
        capture("Music")
        let remote = XCUIRemote.shared
        for _ in 0..<4 {
            if songs.allElementsBoundByIndex.contains(where: { $0.hasFocus }) { break }
            remote.press(.down)
        }
        XCTAssertTrue(songs.allElementsBoundByIndex.contains(where: { $0.hasFocus }))
        remote.press(.select)
        XCTAssertTrue(app.buttons["toggle-song"].waitForExistence(timeout: 12))
        let playback = app.descendants(matching: .any).matching(identifier: "playing-song").firstMatch
        let started = playback.waitForExistence(timeout: 45)
        capture("NowPlaying")
        XCTAssertTrue(started, "Audio clock did not start")
        let cinema = app.buttons["cinema-mode"]
        XCTAssertTrue(cinema.exists)
        remote.press(.up)
        for _ in 0..<6 {
            if cinema.hasFocus { break }
            remote.press(app.buttons["collapse-song"].hasFocus ? .left : .right)
        }
        XCTAssertTrue(cinema.hasFocus)
        remote.press(.select)
        sleep(5)
        capture("Cinema")
        XCTAssertFalse(app.buttons["collapse-song"].exists)
        remote.press(.menu)
        XCTAssertTrue(app.buttons["collapse-song"].waitForExistence(timeout:8), "Menu did not leave idle Cinema")
        sleep(1)
        remote.press(.menu)
        XCTAssertTrue(app.buttons["mini-song"].waitForExistence(timeout: 10), "Player did not collapse after leaving Cinema")
        capture("MiniPlayer")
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
            XCTAssertTrue(result.waitForExistence(timeout: 50), "AVKit never reported a frame or an error")
            XCTAssertEqual(result.identifier, "video-playing")
            // Let the initial AVKit transport controls hide before sending Back.
            sleep(7)
            remote.press(.menu)
            if !result.waitForNonExistence(timeout: 3) {
                // An open AVKit controls overlay consumes Back before the player does.
                remote.press(.menu)
            }
            XCTAssertTrue(result.waitForNonExistence(timeout: 10), "Back did not close the video")
            XCTAssertTrue(save.waitForExistence(timeout: 10), "Detail screen not restored after playback")
            // AVKit dismisses asynchronously. Wait until focus is back on the detail screen.
            for _ in 0..<6 {
                sleep(1)
                if app.buttons.allElementsBoundByIndex.contains(where: { $0.hasFocus }) { break }
            }
        }
        remote.press(.menu)
        XCTAssertTrue(posters.firstMatch.waitForExistence(timeout: 10), "Back did not restore the catalog")
    }
}

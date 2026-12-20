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
        XCTAssertTrue(save.hasFocus)
        remote.press(.select)
        XCTAssertTrue(app.buttons["remove-saved"].waitForExistence(timeout: 5))
        remote.press(.select)
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        remote.press(.menu)
        XCTAssertTrue(posters.firstMatch.waitForExistence(timeout: 10))
    }
}

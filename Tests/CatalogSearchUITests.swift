import XCTest

final class CatalogSearchUITests: XCTestCase {
    func testSearchTab() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-pref.hasCompletedLanguageSetup", "YES"]
        app.launch()
        let tab = app.tabBars.buttons.matching(NSPredicate(format: "label IN %@", ["Tìm kiếm", "Search"])).firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 20))
        tab.tap()
        let field = app.textFields["catalog-query"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        XCTAssertTrue(field.isHittable)
        field.tap()
        field.typeText("Tokyo")
        XCTAssertEqual(field.value as? String, "Tokyo")
        let cards = app.descendants(matching: .any)
        let results = cards.matching(NSPredicate(format: "identifier BEGINSWITH 'catalog-film-'"))
        XCTAssertTrue(results.firstMatch.waitForExistence(timeout: 50))
        field.typeText(" Swindlers")
        XCTAssertTrue(cards["catalog-film-lua-dao-o-tokyo"].firstMatch.waitForExistence(timeout: 50))
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "Search"
        shot.lifetime = .keepAlways
        add(shot)
        app.buttons["clear-query"].tap()
        XCTAssertFalse(app.buttons["clear-query"].exists)
        XCTAssertTrue(field.isHittable)
    }
}

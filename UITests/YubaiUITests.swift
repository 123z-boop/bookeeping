import XCTest

final class YubaiUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }
    func testManualEntryIsEditableAndOnlySavedOnConfirmation() throws {
        let app = XCUIApplication(); app.launchArguments = ["--uitesting"]; app.launch()
        let newEntry = app.buttons["newEntry"]; XCTAssertTrue(newEntry.waitForExistence(timeout: 15)); newEntry.tap()
        let amount = app.textFields["amountInput"]; XCTAssertTrue(amount.waitForExistence(timeout: 5)); amount.tap(); amount.typeText("25.50")
        let title = app.descendants(matching: .any).matching(identifier: "entryTitle").firstMatch
        title.tap(); title.typeText("Lunch test")
        if app.buttons["收起键盘"].exists { app.buttons["收起键盘"].tap() }
        attach("02-确认编辑页", app)
        let save = app.buttons["saveEntry"]; XCTAssertTrue(save.isEnabled); save.tap()
        XCTAssertTrue(app.staticTexts["Lunch test"].waitForExistence(timeout: 8))
        app.staticTexts["Lunch test"].firstMatch.tap()
        XCTAssertTrue(app.textFields["amountInput"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["amountInput"].value as? String, "25.50")
        app.buttons["关闭"].tap()
        newEntry.tap(); XCTAssertTrue(app.textFields["amountInput"].waitForExistence(timeout: 5)); app.buttons["取消"].tap()
        XCTAssertTrue(app.staticTexts["Lunch test"].waitForExistence(timeout: 5))
    }
    func testRealVisionReceiptRecognition() throws {
        let app = XCUIApplication(); app.launchArguments = ["--uitesting", "--intent-smoke"]; app.launch()
        let amount = app.textFields["amountInput"]
        XCTAssertTrue(amount.waitForExistence(timeout: 20))
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "9.91"), object: amount)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 30), .completed)
        XCTAssertEqual(app.textFields["merchantInput"].value as? String, "美团")
        attach("03-截图自动预填", app)
        app.buttons["取消"].tap()
        XCTAssertTrue(app.buttons["newEntry"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["0.00"].firstMatch.waitForExistence(timeout: 5))
    }
    func testOverviewSearchAndTabScreenshots() throws {
        let app = XCUIApplication(); app.launchArguments = ["--uitesting", "--preview-seed"]; app.launch()
        XCTAssertTrue(app.staticTexts["午间的家常饭"].waitForExistence(timeout: 20))
        attach("01-总览", app)
        app.tabBars.buttons["账本"].tap(); attach("04-独立账本", app)
        app.tabBars.buttons["搜索"].tap()
        let search = app.textFields["searchField"]; XCTAssertTrue(search.waitForExistence(timeout: 5)); app.buttons["买水"].tap()
        XCTAssertTrue(app.staticTexts["桶装水"].waitForExistence(timeout: 8)); attach("05-模糊搜索", app)
        app.tabBars.buttons["统计"].tap(); attach("06-统计", app)
    }
    private func attach(_ name: String, _ app: XCUIApplication) {
        // Let the native tab/sheet transition finish before recording a preview.
        Thread.sleep(forTimeInterval: 0.6)
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
}

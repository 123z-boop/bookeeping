import XCTest

final class YubaiUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }
    private func launch(_ extra: [String] = [], store: String = UUID().uuidString) -> XCUIApplication {
        let app = XCUIApplication(); app.launchArguments = ["--uitesting", "--test-store=" + store] + extra; app.launch(); return app
    }
    private func enter(_ app: XCUIApplication, amount: String, title: String) {
        let field = app.textFields["amountInput"]; XCTAssertTrue(field.waitForExistence(timeout: 8)); field.tap(); field.typeText(amount)
        let name = app.textFields["entryTitle"]; name.tap(); name.typeText(title)
        if app.buttons["收起键盘"].exists { app.buttons["收起键盘"].tap() }
    }
    func testManualEntryEditingAndVisibleDeletion() throws {
        let app = launch()
        let newEntry = app.buttons["newEntry"]; XCTAssertTrue(newEntry.waitForExistence(timeout: 15)); newEntry.tap()
        enter(app, amount: "25.50", title: "Lunch test")
        XCTAssertFalse(app.staticTexts["支付渠道"].exists)
        XCTAssertTrue(app.buttons["saveEntry"].isHittable)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "entryNote").firstMatch.isHittable)
        attach("02-确认编辑页", app)
        app.buttons["saveEntry"].tap()
        let saved = app.staticTexts["Lunch test"]; XCTAssertTrue(saved.waitForExistence(timeout: 8)); saved.firstMatch.tap()
        XCTAssertEqual(app.textFields["amountInput"].value as? String, "25.50")
        let remove = app.buttons["deleteEntry"]; XCTAssertTrue(remove.isHittable); remove.tap()
        app.alerts.buttons["删除账目"].tap()
        XCTAssertTrue(app.buttons["newEntry"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["Lunch test"].exists)
    }
    func testClosingDraftPreservesEditsAfterRelaunch() throws {
        let store = UUID().uuidString
        let app = launch(store: store)
        XCTAssertTrue(app.buttons["newEntry"].waitForExistence(timeout: 15)); app.buttons["newEntry"].tap()
        enter(app, amount: "18.80", title: "Keep this draft")
        app.buttons["closeEditor"].tap()
        XCTAssertTrue(app.staticTexts["还有 1 笔草稿"].waitForExistence(timeout: 8))
        app.terminate(); app.launch()
        let drafts = app.staticTexts["还有 1 笔草稿"]; XCTAssertTrue(drafts.waitForExistence(timeout: 15)); drafts.tap()
        let retained = app.staticTexts["Keep this draft"]; XCTAssertTrue(retained.waitForExistence(timeout: 8)); retained.tap()
        XCTAssertEqual(app.textFields["amountInput"].value as? String, "18.80")
        XCTAssertEqual(app.textFields["entryTitle"].value as? String, "Keep this draft")
        app.buttons["saveEntry"].tap()
        XCTAssertTrue(app.staticTexts["Keep this draft"].waitForExistence(timeout: 8))
    }
    func testHistoricalSaveIsVisibleAndDuplicateCanBeConfirmed() throws {
        let store = UUID().uuidString
        let app = launch(["--historic-smoke"], store: store)
        XCTAssertTrue(app.buttons["saveEntry"].waitForExistence(timeout: 15)); app.buttons["saveEntry"].tap()
        let saved = app.staticTexts["Historic water"]; XCTAssertTrue(saved.waitForExistence(timeout: 8)); XCTAssertTrue(saved.firstMatch.isHittable)
        app.terminate(); app.launch()
        XCTAssertTrue(app.buttons["saveEntry"].waitForExistence(timeout: 15)); app.buttons["saveEntry"].tap()
        XCTAssertTrue(app.alerts["可能是重复账目"].waitForExistence(timeout: 5)); app.alerts.buttons["仍然新增"].tap()
        XCTAssertTrue(app.staticTexts["2 笔记录"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", "Historic water")).count, 2)
        attach("07-跨月和重复账目", app)
    }
    func testMissingShortcutImageGivesUsefulMessage() throws {
        let app = launch(["--missing-image-smoke"])
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 15))
        XCTAssertTrue(app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "缺少付款截图")).firstMatch.exists)
    }
    func testRealVisionReceiptRecognition() throws {
        let app = launch(["--intent-smoke"])
        let amount = app.textFields["amountInput"]; XCTAssertTrue(amount.waitForExistence(timeout: 20))
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "9.91"), object: amount)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 30), .completed)
        attach("03-截图自动预填", app)
        app.buttons["商户及原始信息"].tap()
        XCTAssertTrue(app.textFields["merchantInput"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["merchantInput"].value as? String, "美团")
        app.buttons["closeEditor"].tap()
        XCTAssertTrue(app.staticTexts["还有 1 笔草稿"].waitForExistence(timeout: 8))
    }
    func testOverviewSearchAndTabScreenshots() throws {
        let app = launch(["--preview-seed"])
        XCTAssertTrue(app.staticTexts["午间的家常饭"].waitForExistence(timeout: 20))
        attach("01-总览", app)
        app.tabBars.buttons["账本"].tap(); attach("04-独立账本", app)
        app.tabBars.buttons["搜索"].tap()
        XCTAssertTrue(app.textFields["searchField"].waitForExistence(timeout: 5)); app.buttons["买水"].tap()
        XCTAssertTrue(app.staticTexts["桶装水"].waitForExistence(timeout: 8)); attach("05-模糊搜索", app)
        app.tabBars.buttons["统计"].tap(); attach("06-统计", app)
    }
    private func attach(_ name: String, _ app: XCUIApplication) {
        Thread.sleep(forTimeInterval: 0.6)
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
}

import XCTest

final class YubaiUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }
    private func launch(_ extra: [String] = [], store: String = UUID().uuidString) -> XCUIApplication {
        let app = XCUIApplication(); app.launchArguments = ["--uitesting", "--test-store=" + store] + extra; app.launch(); return app
    }
    func testDefaultLedgerChangeUpdatesWidgetData() throws {
        let app = launch(["--widget-default-smoke"])
        XCTAssertTrue(app.navigationBars["全部账目"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Widget synthetic expense"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }
    func testDailySectionsDeletionUndoAndSearch() throws {
        let app = launch(["--day-grouping-smoke"])
        XCTAssertTrue(app.navigationBars["全部账目"].waitForExistence(timeout: 20))
        let today = app.staticTexts["dayHeader-entries-2026-12-06"], yesterday = app.staticTexts["dayHeader-entries-2026-12-05"]
        XCTAssertTrue(today.waitForExistence(timeout: 5)); XCTAssertEqual(today.label, "2026年12月6日消费")
        XCTAssertTrue(yesterday.exists)
        XCTAssertLessThan(today.frame.minY, app.buttons["entryRow-day-dinner"].frame.minY)
        XCTAssertLessThan(app.buttons["entryRow-day-lunch"].frame.minY, yesterday.frame.minY)
        attach("11-每日消费分组", app)
        swipeDelete(app.buttons["entryRow-day-water"], in: app)
        XCTAssertFalse(yesterday.exists)
        app.buttons["undoDelete"].tap(); XCTAssertTrue(yesterday.waitForExistence(timeout: 5))
        app.buttons["entryRow-day-lunch"].tap()
        XCTAssertTrue(app.textFields["amountInput"].waitForExistence(timeout: 5)); XCTAssertEqual(app.textFields["amountInput"].value as? String, "12.00")
        app.buttons["closeEditor"].tap()
        app.tabBars.buttons["搜索"].tap()
        let field = app.textFields["searchField"]; XCTAssertTrue(field.waitForExistence(timeout: 5)); field.tap(); field.typeText("Day\n")
        let found = app.staticTexts["dayHeader-search-2026-12-06"]; reveal(found, in: app)
        XCTAssertTrue(app.staticTexts["dayHeader-search-2026-12-05"].exists)
        attach("12-搜索日期分组", app)
    }
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<5 { if element.exists && element.isHittable { return }; app.swipeUp() }
        XCTAssertTrue(element.exists && element.isHittable)
    }
    private func enter(_ app: XCUIApplication, amount: String, title: String) {
        let field = app.textFields["amountInput"]; XCTAssertTrue(field.waitForExistence(timeout: 8)); field.tap(); field.typeText(amount)
        let name = app.textFields["entryTitle"]; name.tap(); name.typeText(title)
        if app.buttons["收起键盘"].exists { app.buttons["收起键盘"].tap() }
    }
    private func replaceText(_ field: XCUIElement, with text: String) {
        let previous = field.value as? String ?? ""
        // A centered tap in a trailing-aligned field can put the caret before its value.
        field.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -1, dy: 0)).tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previous.count) + text)
        XCTAssertEqual(field.value as? String, text)
    }
    private func firstEntry(_ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "entryRow-")).firstMatch
    }
    private func firstDraft(_ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "draftRow-")).firstMatch
    }
    private func swipeDelete(_ row: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(row.waitForExistence(timeout: 8)); row.swipeLeft()
        let remove = app.buttons["删除"].firstMatch
        if remove.waitForExistence(timeout: 2) { remove.tap() }
        // A full swipe is also allowed to execute deletion directly.
        XCTAssertTrue(app.buttons["undoDelete"].waitForExistence(timeout: 8))
    }
    func testDraftRetentionDefaultAndCustomCleanup() throws {
        let app = launch(["--draft-retention-smoke"])
        XCTAssertTrue(app.navigationBars["保留的草稿"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.staticTexts["Expired draft"].exists)
        XCTAssertTrue(app.staticTexts["Recent draft"].exists); XCTAssertTrue(app.staticTexts["Fresh draft"].exists)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["设置"].tap(); app.buttons["draftRetentionSettings"].tap()
        XCTAssertTrue(app.navigationBars["草稿自动清理"].waitForExistence(timeout: 5))
        let custom = app.buttons.matching(NSPredicate(format: "label == %@", "自定义天数")).firstMatch
        XCTAssertTrue(custom.waitForExistence(timeout: 5)); custom.tap()
        let days = app.textFields["draftRetentionDaysInput"]; XCTAssertTrue(days.waitForExistence(timeout: 5))
        attach("09-草稿自动清理", app)
        replaceText(days, with: "0")
        let disabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == false"), object: app.buttons["saveDraftRetention"])
        XCTAssertEqual(XCTWaiter.wait(for: [disabled], timeout: 3), .completed)
        replaceText(days, with: "1"); app.buttons["saveDraftRetention"].tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 5)); app.buttons["完成"].tap()
        let drafts = app.buttons["openDrafts"]; reveal(drafts, in: app); drafts.tap()
        XCTAssertTrue(app.navigationBars["保留的草稿"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Fresh draft"].exists); XCTAssertFalse(app.staticTexts["Recent draft"].exists)
        app.terminate(); app.launch()
        XCTAssertTrue(app.buttons["newEntry"].waitForExistence(timeout: 15))
        app.buttons["设置"].tap(); app.buttons["draftRetentionSettings"].tap()
        let restored = app.textFields["draftRetentionDaysInput"]; XCTAssertTrue(restored.waitForExistence(timeout: 5))
        XCTAssertEqual(restored.value as? String, "1")
    }
    func testManualEntrySwipeDeletionAndUndo() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["newEntry"].waitForExistence(timeout: 15)); app.buttons["newEntry"].tap()
        enter(app, amount: "25.50", title: "Lunch test")
        let lunch = app.buttons["categoryOption-lunch"]
        XCTAssertTrue(lunch.isHittable); lunch.tap(); XCTAssertTrue(lunch.isSelected)
        XCTAssertFalse(app.staticTexts["支付渠道"].exists)
        XCTAssertTrue(app.buttons["saveEntry"].isHittable)
        let note = app.descendants(matching: .any).matching(identifier: "entryNote").firstMatch
        let photo = app.buttons["receiptPicker"]
        XCTAssertTrue(app.textFields["merchantInput"].isHittable)
        XCTAssertTrue(photo.isHittable); XCTAssertTrue(note.isHittable)
        XCTAssertLessThan(app.textFields["entryTitle"].frame.maxY, photo.frame.minY)
        XCTAssertLessThan(photo.frame.maxY, note.frame.minY)
        attach("02-确认编辑页", app)
        app.buttons["saveEntry"].tap()
        let saved = app.staticTexts["Lunch test"]; XCTAssertTrue(saved.waitForExistence(timeout: 8)); saved.firstMatch.tap()
        XCTAssertEqual(app.textFields["amountInput"].value as? String, "25.50")
        XCTAssertTrue(app.buttons["categoryOption-lunch"].isSelected)
        XCTAssertFalse(app.buttons["deleteEntry"].exists); app.buttons["closeEditor"].tap()
        swipeDelete(firstEntry(app), in: app)
        XCTAssertFalse(app.staticTexts["Lunch test"].exists)
        app.buttons["undoDelete"].tap()
        XCTAssertTrue(app.staticTexts["Lunch test"].waitForExistence(timeout: 8))
        app.tabBars.buttons["搜索"].tap()
        XCTAssertTrue(app.textFields["searchField"].waitForExistence(timeout: 5))
        app.textFields["searchField"].tap(); app.textFields["searchField"].typeText("Lunch test\n")
        let row = firstEntry(app); reveal(row, in: app)
        swipeDelete(row, in: app)
        XCTAssertTrue(app.staticTexts["还没找到这笔账"].waitForExistence(timeout: 8))
    }
    func testDraftReopensRepeatedlyWithoutRelaunch() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["newEntry"].waitForExistence(timeout: 15)); app.buttons["newEntry"].tap()
        enter(app, amount: "18.80", title: "Repeated draft")
        app.buttons["closeEditor"].tap()
        let drafts = app.buttons["openDrafts"]; reveal(drafts, in: app); drafts.tap()
        XCTAssertTrue(app.navigationBars["保留的草稿"].waitForExistence(timeout: 5))
        for _ in 0..<3 {
            let row = firstDraft(app); XCTAssertTrue(row.waitForExistence(timeout: 8)); row.tap()
            XCTAssertTrue(app.textFields["amountInput"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.textFields["amountInput"].value as? String, "18.80")
            XCTAssertEqual(app.textFields["entryTitle"].value as? String, "Repeated draft")
            app.buttons["closeEditor"].tap()
            XCTAssertTrue(app.navigationBars["保留的草稿"].waitForExistence(timeout: 5))
        }
        firstDraft(app).tap(); XCTAssertTrue(app.buttons["saveEntry"].waitForExistence(timeout: 5)); app.buttons["saveEntry"].tap()
        let returned = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.navigationBars["保留的草稿"])
        XCTAssertEqual(XCTWaiter.wait(for: [returned], timeout: 5), .completed)
        XCTAssertTrue(app.staticTexts["Repeated draft"].waitForExistence(timeout: 8))
    }
    func testClosingDraftPreservesEditsAfterRelaunch() throws {
        let store = UUID().uuidString, app = launch(store: store)
        XCTAssertTrue(app.buttons["newEntry"].waitForExistence(timeout: 15)); app.buttons["newEntry"].tap()
        enter(app, amount: "18.80", title: "Keep this draft"); app.buttons["closeEditor"].tap()
        let drafts = app.buttons["openDrafts"]; reveal(drafts, in: app)
        app.terminate(); app.launch()
        XCTAssertTrue(app.buttons["newEntry"].waitForExistence(timeout: 15)); reveal(drafts, in: app); drafts.tap()
        XCTAssertTrue(app.navigationBars["保留的草稿"].waitForExistence(timeout: 5))
        let row = firstDraft(app); XCTAssertTrue(row.waitForExistence(timeout: 8)); row.tap()
        XCTAssertTrue(app.textFields["amountInput"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["amountInput"].value as? String, "18.80")
        XCTAssertEqual(app.textFields["entryTitle"].value as? String, "Keep this draft")
        app.buttons["saveEntry"].tap()
        XCTAssertTrue(app.staticTexts["Keep this draft"].waitForExistence(timeout: 8))
    }
    func testCategoryBudgetCreationOverlapEditingAndRemoval() throws {
        let app = launch(["--month-overview-smoke"])
        XCTAssertTrue(app.staticTexts["9 笔记录"].waitForExistence(timeout: 20))
        let add = app.buttons["addCategoryBudget"]
        let save = app.buttons["saveCategoryBudget"]
        let amount = app.textFields["categoryBudgetAmount"]
        let name = app.textFields["categoryBudgetName"]
        func budget(_ title: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@", "categoryBudgetRow-", title)).firstMatch
        }
        XCTAssertTrue(add.isHittable)
        add.tap()
        XCTAssertTrue(app.buttons["selectMeals"].waitForExistence(timeout: 5))
        XCTAssertFalse(save.isEnabled)
        app.buttons["selectMeals"].tap()
        for key in ["breakfast", "lunch", "dinner", "latenight"] {
            XCTAssertTrue(app.buttons["budgetOption-" + key].isSelected)
        }
        XCTAssertEqual(name.value as? String, "饮食")
        amount.tap(); amount.typeText("900")
        if app.buttons["budgetKeyboardDone"].exists { app.buttons["budgetKeyboardDone"].tap() }
        attach("17-饮食预算分类设置", app)
        save.tap()
        let food = budget("饮食")
        XCTAssertTrue(food.waitForExistence(timeout: 8))
        XCTAssertEqual(food.value as? String, "剩余 ¥833.60")
        add.tap()
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        app.buttons["budgetOption-lunch"].tap()
        name.tap(); name.typeText("Lunch")
        amount.tap(); amount.typeText("200"); save.tap()
        let lunch = budget("Lunch")
        XCTAssertTrue(lunch.waitForExistence(timeout: 8))
        XCTAssertEqual(lunch.value as? String, "剩余 ¥171.10")
        XCTAssertEqual(food.value as? String, "剩余 ¥833.60")
        XCTAssertTrue(app.staticTexts["141.40"].exists)
        attach("18-总览分类预算余额", app)
        food.tap()
        let breakfast = app.buttons["budgetOption-breakfast"]
        XCTAssertTrue(breakfast.waitForExistence(timeout: 5))
        breakfast.tap(); save.tap()
        XCTAssertTrue(food.waitForExistence(timeout: 8))
        XCTAssertEqual(food.value as? String, "剩余 ¥848.10")
        lunch.tap()
        let remove = app.buttons["removeCategoryBudget"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5)); remove.tap()
        app.buttons["仅删除这个月"].tap()
        XCTAssertTrue(food.waitForExistence(timeout: 8))
        XCTAssertFalse(lunch.exists)
        XCTAssertTrue(app.staticTexts["9 笔记录"].exists)
    }
    func testOverviewShowsEntireSelectedMonthWithoutOpeningAllEntries() throws {
        let app = launch(["--month-overview-smoke"])
        let count = app.staticTexts["9 笔记录"]
        XCTAssertTrue(count.waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["月度账单"].exists)
        XCTAssertTrue(app.buttons["上个月"].isHittable)
        let last = app.buttons["entryRow-monthly-8"]
        reveal(last, in: app)
        XCTAssertTrue(app.staticTexts["dayHeader-overview-2026-12-01"].exists)
        XCTAssertFalse(app.buttons["entryRow-monthly-9"].exists)
        XCTAssertFalse(app.navigationBars["全部账目"].exists)
        attach("15-总览直达月初账单", app)
        last.tap()
        XCTAssertTrue(app.textFields["amountInput"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["amountInput"].value as? String, "8.00")
        app.buttons["closeEditor"].tap()
        let previous = app.buttons["上个月"]
        for _ in 0..<5 { if previous.isHittable { break }; app.swipeDown() }
        XCTAssertTrue(previous.isHittable); previous.tap()
        XCTAssertTrue(app.staticTexts["1 笔记录"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["entryRow-monthly-9"].waitForExistence(timeout: 5))
        XCTAssertFalse(last.exists)
        previous.tap()
        XCTAssertTrue(app.staticTexts["0 笔记录"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["这个月还没有账单"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["entryRow-monthly-9"].exists)
        app.buttons["下个月"].tap()
        XCTAssertTrue(app.staticTexts["1 笔记录"].waitForExistence(timeout: 5))
        app.buttons["下个月"].tap()
        XCTAssertTrue(count.waitForExistence(timeout: 5))
        attach("16-总览月度账单", app)
    }
    func testAllEntriesUseNativeSwipeDeletion() throws {
        let app = launch(["--preview-seed"])
        XCTAssertTrue(app.buttons["newEntry"].waitForExistence(timeout: 20))
        let all = app.buttons["allEntries"]; reveal(all, in: app); all.tap()
        XCTAssertTrue(app.navigationBars["全部账目"].waitForExistence(timeout: 5))
        let row = firstEntry(app); XCTAssertTrue(row.waitForExistence(timeout: 8))
        let identifier = row.identifier
        row.swipeLeft()
        let remove = app.buttons["删除"].firstMatch
        if remove.waitForExistence(timeout: 2) { attach("08-左滑删除", app); remove.tap() }
        XCTAssertTrue(app.buttons["undoDelete"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons[identifier].exists)
    }
    func testHistoricalSaveIsVisibleAndDuplicateCanBeConfirmed() throws {
        let app = launch(["--historic-smoke"])
        XCTAssertTrue(app.buttons["saveEntry"].waitForExistence(timeout: 15)); app.buttons["saveEntry"].tap()
        // The editor can still expose the title while its dismissal is in progress.
        let day = app.staticTexts["dayHeader-overview-2026-10-26"]
        XCTAssertTrue(day.waitForExistence(timeout: 8))
        let row = firstEntry(app)
        let visible = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in row.exists && row.isHittable }, object: row)
        XCTAssertEqual(XCTWaiter.wait(for: [visible], timeout: 8), .completed)
        XCTAssertTrue(app.staticTexts["Historic water"].exists)
        row.tap()
        XCTAssertTrue(app.textFields["amountInput"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["amountInput"].value as? String, "20.00")
        XCTAssertEqual(app.textFields["entryTitle"].value as? String, "Historic water")
        app.buttons["closeEditor"].tap()
        XCTAssertTrue(day.waitForExistence(timeout: 5))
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
    func testPaymentSummaryOCRAndOneTapCategorySelection() throws {
        let app = launch(["--payment-summary-smoke"]), amount = app.textFields["amountInput"]
        XCTAssertTrue(amount.waitForExistence(timeout: 20))
        let recognized = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "12.88"), object: amount)
        XCTAssertEqual(XCTWaiter.wait(for: [recognized], timeout: 30), .completed)
        XCTAssertEqual(app.textFields["merchantInput"].value as? String, "示例平台商户")
        let lunch = app.buttons["categoryOption-lunch"]
        XCTAssertTrue(lunch.isHittable); lunch.tap(); XCTAssertTrue(lunch.isSelected)
        XCTAssertTrue(app.buttons["categoryOption-other"].isHittable)
        attach("10-支付成功页与直接分类", app)
        app.buttons["saveEntry"].tap()
        let saved = app.staticTexts["示例平台商户"]; XCTAssertTrue(saved.waitForExistence(timeout: 8)); saved.firstMatch.tap()
        XCTAssertTrue(app.buttons["categoryOption-lunch"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["categoryOption-lunch"].isSelected)
    }
    func testRealVisionReceiptRecognition() throws {
        let app = launch(["--intent-smoke"]), amount = app.textFields["amountInput"]
        XCTAssertTrue(amount.waitForExistence(timeout: 20))
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "9.91"), object: amount)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 30), .completed)
        attach("03-截图自动预填", app)
        XCTAssertTrue(app.textFields["merchantInput"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["receiptPicker"].isHittable)
        XCTAssertEqual(app.textFields["merchantInput"].value as? String, "美团")
        app.buttons["closeEditor"].tap()
        let drafts = app.buttons["openDrafts"]; reveal(drafts, in: app); drafts.tap()
        XCTAssertTrue(app.navigationBars["保留的草稿"].waitForExistence(timeout: 5))
        XCTAssertTrue(firstDraft(app).waitForExistence(timeout: 5)); firstDraft(app).tap()
        XCTAssertTrue(amount.waitForExistence(timeout: 8)); XCTAssertEqual(amount.value as? String, "9.91")
        app.buttons["closeEditor"].tap(); firstDraft(app).tap()
        XCTAssertTrue(amount.waitForExistence(timeout: 8)); XCTAssertEqual(amount.value as? String, "9.91")
    }
    func testEnglishBlueSummaryKeepsActualTotalAndCleanMerchantAfterSave() throws {
        let app = launch(["--english-summary-smoke", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"])
        let amount = app.textFields["amountInput"]
        XCTAssertTrue(amount.waitForExistence(timeout: 20))
        let recognized = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "9.31"), object: amount)
        XCTAssertEqual(XCTWaiter.wait(for: [recognized], timeout: 30), .completed)
        XCTAssertEqual(app.textFields["merchantInput"].value as? String, "美团")
        XCTAssertFalse(app.staticTexts["未找到明确的付款成功状态，请核对。"].exists)
        let note = app.descendants(matching: .any).matching(identifier: "entryNote").firstMatch
        XCTAssertTrue((note.value as? String ?? "").contains("0.02"))
        attach("14-英文支付成功页实付与优惠", app)
        app.buttons["saveEntry"].tap()
        let saved = app.staticTexts["美团"]; XCTAssertTrue(saved.waitForExistence(timeout: 8)); saved.firstMatch.tap()
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        XCTAssertEqual(amount.value as? String, "9.31")
        XCTAssertEqual(app.textFields["merchantInput"].value as? String, "美团")
    }
    func testEnglishSystemReceiptKeepsChineseProductAndMerchant() throws {
        let app = launch(["--english-receipt-smoke", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"])
        let amount = app.textFields["amountInput"]
        XCTAssertTrue(amount.waitForExistence(timeout: 20))
        let recognized = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "9.93"), object: amount)
        XCTAssertEqual(XCTWaiter.wait(for: [recognized], timeout: 30), .completed)
        XCTAssertEqual(app.textFields["entryTitle"].value as? String, "某食尚餐厅（示例店）")
        XCTAssertEqual(app.textFields["merchantInput"].value as? String, "美团")
        XCTAssertTrue(app.buttons["categoryOption-lunch"].isSelected)
        XCTAssertFalse(app.staticTexts["未找到明确的付款成功状态，请核对。"].exists)
        XCTAssertTrue(app.buttons["saveEntry"].isEnabled)
        attach("13-英文系统账单中文预填", app)
        app.buttons["saveEntry"].tap()
        let saved = app.staticTexts["某食尚餐厅（示例店）"]
        XCTAssertTrue(saved.waitForExistence(timeout: 8)); saved.firstMatch.tap()
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["merchantInput"].value as? String, "美团")
        XCTAssertEqual(app.textFields["entryTitle"].value as? String, "某食尚餐厅（示例店）")
    }
    func testLargeLedgerScrollingPerformance() throws {
        let app = launch(["--stress-seed"])
        XCTAssertTrue(app.navigationBars["全部账目"].waitForExistence(timeout: 45))
        let list = app.descendants(matching: .any).matching(identifier: "entriesList").firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 10))
        let options = XCTMeasureOptions(); options.iterationCount = 3
        measure(metrics: [XCTOSSignpostMetric.scrollDecelerationMetric, XCTMemoryMetric(application: app)], options: options) {
            list.swipeUp(velocity: .fast); list.swipeUp(velocity: .fast); list.swipeDown(velocity: .fast)
        }
        // UIKit can report partially clipped prefetch cells as hittable; tap an actual
        // entry button entirely between the navigation bar and tab bar.
        let lowerEdge = app.frame.maxY - 120
        let visible = list.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "entryRow-")).allElementsBoundByIndex.first {
            let frame = $0.frame
            return frame.minY >= 180 && frame.maxY <= lowerEdge && $0.isHittable
        }
        XCTAssertNotNil(visible); visible?.tap()
        XCTAssertTrue(app.textFields["amountInput"].waitForExistence(timeout: 5))
    }
    func testOverviewSearchAndTabScreenshots() throws {
        let app = launch(["--preview-seed"])
        XCTAssertTrue(app.buttons["newEntry"].waitForExistence(timeout: 20)); attach("01-总览", app)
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

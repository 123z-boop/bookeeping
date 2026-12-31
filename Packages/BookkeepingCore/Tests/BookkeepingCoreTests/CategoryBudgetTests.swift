import XCTest
@testable import BookkeepingCore

final class CategoryBudgetTests: XCTestCase {
    private let date = BookCalendar.date("2026-12-10 12:00:00")!
    private let meals = CategoryBudget(name: "饮食", amount: 90000, categoryIDs: ["breakfast", "lunch", "dinner", "latenight"])
    private let lunch = CategoryBudget(name: "午饭", amount: 20000, categoryIDs: ["lunch"])

    func testOverlappingBudgetsDeductLunchOncePerBudgetAndOnceOverall() {
        let ledger = Ledger(id: "a", name: "日常", monthlyBudget: 300000)
        let entries = [
            Entry(ledgerID: "a", amount: 2000, paidAt: date, categoryID: "lunch"),
            Entry(ledgerID: "a", amount: 500, paidAt: date, categoryID: "breakfast"),
            Entry(ledgerID: "a", kind: .refund, amount: 100, paidAt: date, categoryID: "lunch"),
            Entry(ledgerID: "a", kind: .income, amount: 40000, paidAt: date, categoryID: "lunch"),
            Entry(ledgerID: "a", kind: .transfer, amount: 2000, paidAt: date, categoryID: "breakfast"),
            Entry(ledgerID: "a", amount: 300, paidAt: date, categoryID: "transport"),
            Entry(ledgerID: "b", amount: 7500, paidAt: date, categoryID: "lunch"),
            Entry(ledgerID: "a", amount: 9900, paidAt: BookCalendar.monthEnd(date), categoryID: "lunch")
        ]
        var snapshot = BookkeepingSnapshot(ledgers: [ledger], entries: entries, categories: LedgerCategory.defaults,
                                           drafts: [], budgets: [], defaultLedgerID: "a")
        snapshot.categoryPlans = [meals, lunch].map {
            CategoryBudgetPlan(ledgerID: "a", month: "2026-12", budget: $0, recurring: true)
        }
        let result = LedgerPresentation(snapshot: snapshot, ledgerID: "a", month: date, now: date)
        XCTAssertEqual(result.categoryBudgets.map(\.remaining), [87600, 18100])
        XCTAssertEqual(result.summary.spent, 2700)
        XCTAssertEqual(result.summary.remaining, 297300)
        XCTAssertEqual(result.expenseTotal, 2800)
    }

    private func projection(_ repository: BookkeepingRepository, _ when: String) async throws -> LedgerPresentation {
        let snapshot = try await repository.snapshot()
        return LedgerPresentation(snapshot: snapshot, ledgerID: snapshot.defaultLedgerID, month: BookCalendar.date(when + "-01 00:00:00")!)
    }

    func testMonthlyOverrideKeepsEarlierMonthsAndResumesAfterNewYear() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("ledger.sqlite")
        let store = try BookkeepingRepository(url: url)
        let ledger = try await store.defaultLedgerID()
        let id = try await store.saveCategoryBudget(ledgerID: ledger, month: "2026-11", budget: meals, recurring: true)
        try await store.saveCategoryBudget(id: id, ledgerID: ledger, month: "2026-12", budget: lunch, recurring: false)
        try await store.saveEntry(Entry(ledgerID: ledger, amount: 22300, paidAt: date, categoryID: "lunch"))
        let reopened = try BookkeepingRepository(url: url)
        let october = try await projection(reopened, "2026-10")
        let november = try await projection(reopened, "2026-11")
        let december = try await projection(reopened, "2026-12")
        let january = try await projection(reopened, "2027-01")
        XCTAssertTrue(october.categoryBudgets.isEmpty)
        XCTAssertEqual(november.categoryBudgets.first?.budget, meals)
        XCTAssertEqual(december.categoryBudgets.first?.budget, lunch)
        XCTAssertEqual(december.categoryBudgets.first?.remaining, -2300)
        XCTAssertEqual(january.categoryBudgets.first?.remaining, 90000)
        XCTAssertEqual(january.categoryBudgets.first?.id, id)
        XCTAssertNil(december.summary.budget)
    }

    func testDeletionScopesLeaveEntriesAndEarlierMonthsIntact() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = try BookkeepingRepository(url: dir.appendingPathComponent("ledger.sqlite"))
        let ledger = try await store.defaultLedgerID()
        let id = try await store.saveCategoryBudget(ledgerID: ledger, month: "2026-11", budget: meals, recurring: true)
        try await store.saveCategoryBudget(id: id, ledgerID: ledger, month: "2027-02", budget: lunch, recurring: true)
        try await store.saveEntry(Entry(ledgerID: ledger, amount: 2500, paidAt: date, categoryID: "lunch"))
        try await store.deleteCategoryBudget(id: id, ledgerID: ledger, month: "2026-12", includingFuture: false)
        let december = try await projection(store, "2026-12")
        XCTAssertTrue(december.categoryBudgets.isEmpty)
        XCTAssertEqual(december.summary.spent, 2500)
        let january = try await projection(store, "2027-01")
        XCTAssertEqual(january.categoryBudgets.first?.budget, meals)
        try await store.deleteCategoryBudget(id: id, ledgerID: ledger, month: "2027-01", includingFuture: true)
        let february = try await projection(store, "2027-02")
        let november = try await projection(store, "2026-11")
        XCTAssertTrue(february.categoryBudgets.isEmpty)
        XCTAssertEqual(november.categoryBudgets.first?.budget, meals)
    }

    func testCustomCategoryBackupRoundTripAndLegacyImport() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = try BookkeepingRepository(url: dir.appendingPathComponent("ledger.sqlite"))
        let ledger = try await store.defaultLedgerID()
        let category = LedgerCategory(name: "瑜伽")
        try await store.saveCategory(category)
        try await store.saveEntry(Entry(ledgerID: ledger, amount: 1688, paidAt: date, categoryID: category.id))
        let old = try await store.exportBackup()
        let plan = CategoryBudget(name: " 运动 ", amount: 10000, categoryIDs: [category.id])
        try await store.saveCategoryBudget(ledgerID: ledger, month: "2026-12", budget: plan, recurring: false)
        let backup = try await store.exportBackup()
        try await store.restoreBackup(old)
        let previous = try await projection(store, "2026-12")
        XCTAssertTrue(previous.categoryBudgets.isEmpty)
        XCTAssertEqual(previous.summary.spent, 1688)
        try await store.restoreBackup(backup)
        let restored = try await projection(store, "2026-12")
        XCTAssertEqual(restored.categoryBudgets.first?.budget.name, "运动")
        XCTAssertEqual(restored.categoryBudgets.first?.remaining, 8312)
        let next = try await projection(store, "2027-01")
        XCTAssertTrue(next.categoryBudgets.isEmpty)
        var bad = try JSONDecoder().decode(BackupFile.self, from: backup)
        bad.categories.removeAll { $0.id == category.id }
        do { try await store.restoreBackup(JSONEncoder().encode(bad)); XCTFail("Invalid backup accepted") }
        catch BookkeepingError.invalidBackup {}
        let after = try await projection(store, "2026-12")
        XCTAssertEqual(after.categoryBudgets, restored.categoryBudgets)
    }

    func testEditingDeletingAndRestoringOneEntryRecalculatesBothBalances() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = try BookkeepingRepository(url: dir.appendingPathComponent("ledger.sqlite"))
        let ledger = try await store.defaultLedgerID()
        for budget in [meals, lunch] {
            try await store.saveCategoryBudget(ledgerID: ledger, month: "2026-12", budget: budget, recurring: true)
        }
        var item = Entry(ledgerID: ledger, amount: 2000, paidAt: date, categoryID: "lunch")
        try await store.saveEntry(item)
        let original = try await projection(store, "2026-12")
        XCTAssertEqual(original.categoryBudgets.map(\.remaining), [88000, 18000])
        item.categoryID = "dinner"; item.amount = 2500
        try await store.saveEntry(item)
        let edited = try await projection(store, "2026-12")
        XCTAssertEqual(edited.categoryBudgets.map(\.remaining), [87500, 20000])
        try await store.deleteEntry(id: item.id)
        let removed = try await projection(store, "2026-12")
        XCTAssertEqual(removed.categoryBudgets.map(\.remaining), [90000, 20000])
        try await store.saveEntry(item, allowDuplicate: true)
        let restored = try await projection(store, "2026-12")
        XCTAssertEqual(restored.categoryBudgets, edited.categoryBudgets)
    }
}

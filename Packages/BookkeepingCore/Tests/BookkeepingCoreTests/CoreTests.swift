import XCTest
import CSQLite
@testable import BookkeepingCore

final class CoreTests: XCTestCase {
    private func blueSummary(total: String? = "¥9.31", coupon: String = "Coupon") -> [RecognizedLine] {
        var lines: [RecognizedLine] = [
            .init(text: "16:32", y: 0.97), .init(text: "Payment Successful", x: 0.3, y: 0.91),
            .init(text: "Done", x: 0.88, y: 0.92),
            .init(text: "美团", x: 0.05, y: 0.79, height: 0.013), .init(text: "¥9.33", x: 0.84, y: 0.79, height: 0.013),
            .init(text: coupon, x: 0.05, y: 0.76, height: 0.013), .init(text: "- ¥0.02", x: 0.84, y: 0.76, height: 0.013),
            .init(text: "Payment method", x: 0.05, y: 0.735), .init(text: "MYbank Debit Card(0000)", x: 0.53, y: 0.735),
            .init(text: "+10 支付宝积分", x: 0.25, y: 0.68), .init(text: "Translate", x: 0.05, y: 0.41)
        ]
        if let total { lines.append(.init(text: total, x: 0.37, y: 0.85, height: 0.037)) }
        return lines
    }
    func testEnglishBlueSummaryUsesHeadlineTotalInsteadOfNegativeCoupon() {
        let captured = BookCalendar.date("2026-12-08 16:32:00")!
        let result = PaymentParser.parse(lines: blueSummary(), capturedAt: captured)
        XCTAssertEqual(result.amount, 931); XCTAssertEqual(result.merchant, "美团")
        XCTAssertEqual(result.title, ""); XCTAssertEqual(result.paidAt, captured)
        XCTAssertEqual(result.channel, "支付宝"); XCTAssertTrue(result.note.contains("0.02"))
        XCTAssertTrue(result.warnings.contains { $0.contains("支付时间") })
        XCTAssertFalse(result.warnings.contains { $0.contains("相近金额") })
    }
    func testEnglishBlueSummaryHandlesSplitCurrencyDecimalAndCouponRows() {
        var lines = blueSummary(total: "9 . 3 1")
        lines.append(.init(text: "¥", x: 0.32, y: 0.85, height: 0.025))
        // Simulate a separate line for the coupon value and a separate merchant amount.
        for index in lines.indices {
            if lines[index].text == "- ¥0.02" { lines[index].y = 0.745 }
            if lines[index].text == "¥9.33" { lines[index].y = 0.775 }
        }
        let result = PaymentParser.parse(lines: lines)
        XCTAssertEqual(result.amount, 931); XCTAssertEqual(result.merchant, "美团")
        XCTAssertTrue(result.note.contains("优惠"))
    }
    func testEnglishBlueSummaryRecognizesCouponAndVoucherAliases() {
        for label in ["Coupon", "COUPON", "Coupons", "Voucher", "Vouchers", "Discount", "优惠券"] {
            let result = PaymentParser.parse(lines: blueSummary(coupon: label))
            XCTAssertEqual(result.amount, 931, label); XCTAssertEqual(result.merchant, "美团", label)
        }
    }
    func testMissingOrUnreadableHeadlineDoesNotUseOrderAmountOrCoupon() {
        for total in ([nil, "¥9.3I"] as [String?]) {
            let result = PaymentParser.parse(lines: blueSummary(total: total))
            XCTAssertNil(result.amount); XCTAssertEqual(result.merchant, "美团")
            XCTAssertTrue(result.warnings.contains { $0.contains("实付金额") })
        }
        let couponOnly = PaymentParser.parse(lines: rows(["Transaction Details", "美团", "Transaction successful", "Coupon -0.02"]))
        XCTAssertNil(couponOnly.amount)
    }
    func testSmallActualPaymentAndUnknownNegativeDetailKeepHeadlinePriority() {
        let small = PaymentParser.parse(lines: blueSummary(total: "¥0.02"))
        XCTAssertEqual(small.amount, 2); XCTAssertEqual(small.merchant, "美团")
        let unknown = PaymentParser.parse(lines: blueSummary(coupon: "Adjustment"))
        XCTAssertEqual(unknown.amount, 931); XCTAssertEqual(unknown.merchant, "美团")
    }
    func testEnglishAlipayLabelsPreferChineseProductAndIgnoreTranslateOverlay() {
        let result = PaymentParser.parse(lines: rows([
            "Transaction Details", "View all", "美团", "Translate", "-9.93", "Transaction successful",
            "Payment time 2026-12-08 11:30:26", "Payment method MYbank Debit Card(0000)",
            "Item description 某食尚餐厅（示例店） –美团App–261208111003000013000000000000",
            "94", "Bonus", "立即领取10积分", "Full name of payee 某平台公司", "More",
            "Bill Management", "Transactions Category Leisure", "Labels Please select.", "Notes Add"
        ]), capturedAt: BookCalendar.date("2026-12-08 12:08:00")!)
        XCTAssertEqual(result.amount, 993); XCTAssertEqual(result.merchant, "美团")
        XCTAssertEqual(result.title, "某食尚餐厅（示例店）"); XCTAssertEqual(result.channel, "支付宝")
        XCTAssertEqual(result.categoryID, "lunch")
        XCTAssertEqual(BookCalendar.format(result.paidAt, "yyyy-MM-dd HH:mm:ss"), "2026-12-08 11:30:26")
        XCTAssertEqual(result.paymentMethod, "MYbank Debit Card(0000)")
        XCTAssertTrue(result.note.contains("某平台公司")); XCTAssertTrue(result.note.contains("美团App"))
        XCTAssertTrue(result.originalText.contains("Translate")); XCTAssertTrue(result.originalText.contains("Item description"))
        XCTAssertTrue(result.warnings.isEmpty, result.warnings.joined(separator: "; "))
    }
    func testEnglishSplitColumnLabelsDoNotBecomeValuesOrProduct() {
        var lines = rows(["Transaction Details", "美团", "Translate", "-9.93", "Transaction successful"])
        for (index, parts) in [
            [("Payment", 0.05), ("2026-12-08 11:30:26", 0.4)], [("time", 0.05)],
            [("Payment", 0.05), ("MYbank Debit Card(0000)", 0.4)], [("method", 0.05)],
            [("Item description", 0.05), ("某食尚餐厅（示例店） –美团App–", 0.4)],
            [("261208111003000013000000000000", 0.4)], [("94", 0.4)],
            [("Bonus", 0.05), ("立即领取10积分", 0.4)],
            [("Full name of", 0.05), ("某平台公司", 0.4)], [("payee", 0.05)],
            [("More", 0.05)], [("Notes", 0.05), ("Add", 0.4)]
        ].enumerated() {
            for (text, x) in parts { lines.append(.init(text: text, x: x, y: 0.70 - Double(index) * 0.035)) }
        }
        let result = PaymentParser.parse(lines: lines)
        XCTAssertEqual(result.title, "某食尚餐厅（示例店）"); XCTAssertEqual(result.merchant, "美团")
        XCTAssertEqual(result.paymentMethod, "MYbank Debit Card(0000)")
        XCTAssertEqual(BookCalendar.format(result.paidAt, "HH:mm:ss"), "11:30:26")
        XCTAssertTrue(result.note.contains("收款方：某平台公司"))
        XCTAssertFalse(result.title.contains("payee")); XCTAssertTrue(result.warnings.isEmpty)
    }
    func testKnownEnglishBrandUsesChineseAndUnknownProductKeepsOriginal() {
        let brand = PaymentParser.parse(lines: rows(["Transaction Details", "Meituan", "Translate", "-9.93", "TRANSACTION SUCCESSFUL", "Payment time 2026-12-08 11:30:26"]))
        XCTAssertEqual(brand.merchant, "美团"); XCTAssertEqual(brand.title, "")
        XCTAssertEqual(brand.categoryID, "lunch"); XCTAssertTrue(brand.warnings.isEmpty)
        let product = PaymentParser.parse(lines: rows(["Transaction Details", "Meituan", "-9.93", "Transaction successful", "Payment time 2026-12-08 11:30:26", "Item description Example sandwich", "Notes Add"]))
        XCTAssertEqual(product.title, "Example sandwich"); XCTAssertEqual(product.merchant, "美团")
        XCTAssertTrue(product.warnings.contains { $0.contains("商品名称为英文") })
        let noMerchant = PaymentParser.parse(lines: rows(["Transaction Details", "View all", "Translate", "-9.93", "Transaction successful"]))
        XCTAssertEqual(noMerchant.merchant, ""); XCTAssertEqual(noMerchant.title, "")
        let realStore = PaymentParser.parse(lines: rows(["Transaction Details", "某某小商品便利店", "Translate", "-9.93", "Transaction successful", "Payment time 2026-12-08 11:30:26"]))
        XCTAssertEqual(realStore.merchant, "某某小商品便利店")
    }
    func testEnglishPaymentStatesAndExplicitActualAmount() {
        let failed = PaymentParser.parse(lines: rows(["Bill details", "Meituan", "-9.93", "Payment failed", "Payment time 2026-12-08 11:30:26"]))
        XCTAssertTrue(failed.warnings.contains { $0.contains("未成功完成") })
        let refunded = PaymentParser.parse(lines: rows(["Bill details", "Meituan", "9.93", "Refund successful", "Transaction time 2026-12-08 11:30:26"]))
        XCTAssertEqual(refunded.kind, .refund); XCTAssertEqual(refunded.amount, 993)
        XCTAssertTrue(refunded.warnings.isEmpty)
        let actual = PaymentParser.parse(lines: rows(["Bill details", "Meituan", "Payment successful", "Order amount 12.90", "Discount -0.02", "Actual payment 12.88", "Payment time 2026-12-08 11:30:26", "Bonus", "1.47"]))
        XCTAssertEqual(actual.amount, 1288); XCTAssertEqual(actual.merchant, "美团")
    }
    func testDayGroupsUseBeijingPaymentDayAndKeepEveryEntryKind() {
        let late = Entry(id: "late", ledgerID: "a", amount: 100, paidAt: BookCalendar.date("2026-12-05 23:59:59")!, createdAt: Date(timeIntervalSince1970: 1))
        let midnight = Entry(id: "midnight", ledgerID: "a", amount: 200, paidAt: late.paidAt.addingTimeInterval(1))
        let income = Entry(id: "income", ledgerID: "a", kind: .income, amount: 300, paidAt: midnight.paidAt.addingTimeInterval(60))
        let refund = Entry(id: "refund", ledgerID: "a", kind: .refund, amount: 50, paidAt: income.paidAt.addingTimeInterval(60))
        let transfer = Entry(id: "transfer", ledgerID: "a", kind: .transfer, amount: 500, paidAt: refund.paidAt.addingTimeInterval(60))
        let groups = EntryTimeline.groupedByDay([late, midnight, income, refund, transfer])
        XCTAssertEqual(groups.map(\.id), ["2026-12-06", "2026-12-05"])
        XCTAssertEqual(groups[0].title, "2026年12月6日消费")
        XCTAssertEqual(groups[0].entries.map(\.id), ["transfer", "refund", "income", "midnight"])
        XCTAssertEqual(groups[1].entries.map(\.id), ["late"])
        XCTAssertEqual(groups.flatMap(\.entries).count, 5)
        XCTAssertTrue(EntryTimeline.groupedByDay([]).isEmpty)
        let newYear = Entry(ledgerID: "a", amount: 100, paidAt: BookCalendar.date("2027-01-01 00:00:00")!)
        XCTAssertEqual(EntryTimeline.groupedByDay([newYear, late]).map(\.id), ["2027-01-01", "2026-12-05"])
    }
    func testMonthlyOverviewSeparatesHistoricalEntriesAndPreservesSearchPriority() {
        let now = BookCalendar.date("2026-12-06 12:00:00")!
        let historical = Entry(id: "old", ledgerID: "a", amount: 2000, paidAt: BookCalendar.date("2026-10-26 12:00:00")!, createdAt: now)
        let today = Entry(id: "today", ledgerID: "a", amount: 900, paidAt: now, createdAt: now.addingTimeInterval(-1))
        let oldAgain = Entry(id: "oldAgain", ledgerID: "a", amount: 500, paidAt: historical.paidAt.addingTimeInterval(60), createdAt: now.addingTimeInterval(-2))
        let elsewhere = Entry(ledgerID: "b", amount: 99900, paidAt: now)
        let snapshot = BookkeepingSnapshot(ledgers: [Ledger(id: "a", name: "Daily", monthlyBudget: 10000)], entries: [today, oldAgain, historical, elsewhere], categories: LedgerCategory.defaults, drafts: [], budgets: [], defaultLedgerID: "a")
        let presentation = LedgerPresentation(snapshot: snapshot, ledgerID: "a", month: now, now: now)
        XCTAssertEqual(presentation.monthDayGroups.map(\.id), ["2026-12-06"])
        XCTAssertEqual(presentation.monthEntries.map(\.id), ["today"])
        XCTAssertEqual(presentation.dayGroups.map(\.id), ["2026-12-06", "2026-10-26"])
        XCTAssertEqual(presentation.dayGroups[1].entries.map(\.id), ["oldAgain", "old"])
        XCTAssertEqual(presentation.summary.spent, 900)
        let searchGroups = EntryTimeline.groupedByDay([historical, today, oldAgain], order: .preserveInput)
        XCTAssertEqual(searchGroups[0].entries.map(\.id), ["old", "oldAgain"])
        XCTAssertEqual(searchGroups.flatMap(\.entries).count, 3)
    }
    func testMonthlyOverviewShowsEveryPaymentAcrossDaysAndYearBoundary() {
        let start = BookCalendar.date("2026-12-01 00:00:00")!
        let end = BookCalendar.date("2027-01-01 00:00:00")!
        let kinds: [EntryKind] = [.expense, .refund, .income, .transfer]
        var entries: [Entry] = []
        for i in 0..<12 {
            entries.append(Entry(id: "item-\(i)", ledgerID: "a", kind: kinds[i % 4], amount: 100,
                                 paidAt: start.addingTimeInterval(Double(i) * 3600),
                                 createdAt: end.addingTimeInterval(-Double(i))))
        }
        entries.append(Entry(id: "last", ledgerID: "a", amount: 250, paidAt: end.addingTimeInterval(-1)))
        entries.append(Entry(id: "before", ledgerID: "a", amount: 750, paidAt: start.addingTimeInterval(-1)))
        entries.append(Entry(id: "after", ledgerID: "a", amount: 550, paidAt: end))
        entries.append(Entry(id: "other", ledgerID: "b", amount: 350, paidAt: start))
        let snapshot = BookkeepingSnapshot(ledgers: [Ledger(id: "a", name: "Daily"), Ledger(id: "b", name: "Travel")],
                                           entries: entries, categories: LedgerCategory.defaults, drafts: [], budgets: [], defaultLedgerID: "a")
        let december = LedgerPresentation(snapshot: snapshot, ledgerID: "a", month: start)
        XCTAssertEqual(december.monthDayGroups.map(\.id), ["2026-12-31", "2026-12-01"])
        XCTAssertEqual(december.monthDayGroups.flatMap(\.entries).map(\.id), ["last"] + (0..<12).reversed().map { "item-\($0)" })
        XCTAssertEqual(december.monthEntries.count, 13)
        XCTAssertEqual(december.summary.spent, 250)
        XCTAssertEqual(december.summary.income, 300)
        XCTAssertEqual(december.dayGroups.flatMap(\.entries).count, 15)
        XCTAssertEqual(LedgerPresentation(snapshot: snapshot, ledgerID: "a", month: end).monthEntries.map(\.id), ["after"])
        XCTAssertEqual(LedgerPresentation(snapshot: snapshot, ledgerID: "b", month: start).monthEntries.map(\.id), ["other"])
        let empty = LedgerPresentation(snapshot: snapshot, ledgerID: "b", month: end)
        XCTAssertTrue(empty.monthDayGroups.isEmpty)
        XCTAssertTrue(empty.monthEntries.isEmpty)
        XCTAssertFalse(empty.dayGroups.isEmpty)
    }
    func testMonthlyOverviewFollowsDateEditDeletionAndUndo() {
        let first = BookCalendar.date("2026-12-01 00:00:00")!, previous = first.addingTimeInterval(-1)
        var entry = Entry(id: "edited", ledgerID: "a", amount: 900, paidAt: first)
        var snapshot = BookkeepingSnapshot(ledgers: [Ledger(id: "a", name: "Daily")], entries: [entry],
                                           categories: LedgerCategory.defaults, drafts: [], budgets: [], defaultLedgerID: "a")
        func month(_ date: Date) -> LedgerPresentation { LedgerPresentation(snapshot: snapshot, ledgerID: "a", month: date) }
        XCTAssertEqual(month(first).monthDayGroups.first?.entries, [entry])
        entry.paidAt = previous
        snapshot.entries = [entry]
        XCTAssertTrue(month(first).monthDayGroups.isEmpty)
        XCTAssertEqual(month(previous).monthDayGroups.first?.entries, [entry])
        snapshot.entries.removeAll()
        XCTAssertTrue(month(previous).monthDayGroups.isEmpty)
        XCTAssertEqual(month(previous).summary.spent, 0)
        snapshot.entries.append(entry)
        XCTAssertEqual(month(previous).monthEntries, [entry])
        XCTAssertEqual(month(previous).summary.spent, 900)
    }
    func testDayGroupsMoveAfterDateEditAndDisappearAfterLastDeletion() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try BookkeepingRepository(url: directory.appendingPathComponent("test.sqlite"))
        let ledger = try await repository.defaultLedgerID()
        var entry = Entry(ledgerID: ledger, amount: 100, paidAt: BookCalendar.date("2026-12-06 12:00:00")!)
        try await repository.saveEntry(entry)
        var snapshot = try await repository.snapshot()
        XCTAssertEqual(EntryTimeline.groupedByDay(snapshot.entries).map(\.id), ["2026-12-06"])
        entry.paidAt = BookCalendar.date("2026-12-05 12:00:00")!
        try await repository.saveEntry(entry)
        snapshot = try await repository.snapshot()
        XCTAssertEqual(EntryTimeline.groupedByDay(snapshot.entries).map(\.id), ["2026-12-05"])
        try await repository.deleteEntry(id: entry.id)
        snapshot = try await repository.snapshot(); XCTAssertTrue(EntryTimeline.groupedByDay(snapshot.entries).isEmpty)
        try await repository.saveEntry(entry)
        snapshot = try await repository.snapshot()
        XCTAssertEqual(EntryTimeline.groupedByDay(snapshot.entries).first?.entries.first?.id, entry.id)
    }
    func testDraftRetentionDefaultsCustomPersistenceAndBackupRestore() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("test.sqlite"), repository = try BookkeepingRepository(url: url)
        let initial = try await repository.draftRetentionDays(); XCTAssertEqual(initial, 3)
        try await repository.setDraftRetentionDays(10)
        let reopened = try BookkeepingRepository(url: url)
        let custom = try await reopened.draftRetentionDays(); XCTAssertEqual(custom, 10)
        for invalid in [0, -1, 366] {
            do { try await repository.setDraftRetentionDays(invalid); XCTFail("Invalid retention accepted") }
            catch BookkeepingError.invalidDraftRetention {} catch { throw error }
        }
        let ledger = try await repository.defaultLedgerID(), now = BookCalendar.date("2026-12-04 12:00:00")!
        let draft = Draft(entry: Entry(ledgerID: ledger, amount: 2000), createdAt: now.addingTimeInterval(-7 * 86_400))
        try await repository.saveDraft(draft)
        let before = try await repository.purgeExpiredDrafts(now: now); XCTAssertTrue(before.isEmpty)
        try await repository.setDraftRetentionDays(3)
        let after = try await repository.purgeExpiredDrafts(now: now); XCTAssertEqual(after.map(\.id), [draft.id])
        try await repository.setDraftRetentionDays(10)
        let backup = try await repository.exportBackup(); try await repository.restoreBackup(backup)
        let retained = try await repository.draftRetentionDays(); XCTAssertEqual(retained, 10)
    }
    func testExpiredDraftCleanupBoundaryActiveDraftAndSavedEntries() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try BookkeepingRepository(url: directory.appendingPathComponent("test.sqlite"))
        let ledger = try await repository.defaultLedgerID(), now = BookCalendar.date("2026-12-04 12:00:00")!
        let cutoff = now.addingTimeInterval(-3 * 86_400)
        func draft(_ age: Date, paidAt: Date? = nil) -> Draft {
            Draft(entry: Entry(ledgerID: ledger, amount: 2000, paidAt: paidAt ?? now), imageFilename: UUID().uuidString + ".image", createdAt: age)
        }
        let old = draft(cutoff.addingTimeInterval(-1)), boundary = draft(cutoff), recent = draft(cutoff.addingTimeInterval(1))
        let active = draft(cutoff.addingTimeInterval(-86_400)), historical = draft(now, paidAt: now.addingTimeInterval(-90 * 86_400)), confirmed = draft(cutoff)
        for item in [old, boundary, recent, active, historical, confirmed] { try await repository.saveDraft(item) }
        try await repository.saveEntry(confirmed.entry, draftID: confirmed.id)
        let expired = try await repository.purgeExpiredDrafts(now: now, excludingIDs: [active.id])
        XCTAssertEqual(Set(expired.map(\.id)), [old.id, boundary.id])
        XCTAssertEqual(Set(expired.compactMap(\.imageFilename)), [old.imageFilename!, boundary.imageFilename!])
        let snapshot = try await repository.snapshot()
        XCTAssertEqual(Set(snapshot.drafts.map(\.id)), [recent.id, active.id, historical.id])
        XCTAssertEqual(snapshot.entries.map(\.id), [confirmed.entry.id])
        XCTAssertEqual(BudgetSummary(ledgerID: ledger, budget: 10000, entries: snapshot.entries, date: now).spent, 2000)
        try await repository.saveDraft(old)
        let resurrected = try await repository.draft(id: old.id); XCTAssertNil(resurrected)
        let afterClosing = try await repository.purgeExpiredDrafts(now: now)
        XCTAssertEqual(afterClosing.map(\.id), [active.id])
    }
    func testPresentationKeepsBudgetsAndChartsConsistentAcrossSelections() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try BookkeepingRepository(url: directory.appendingPathComponent("test.sqlite"))
        let ledger = try await repository.defaultLedgerID(), other = Ledger(name: "Travel", monthlyBudget: 20000)
        let now = BookCalendar.date("2026-12-03 12:00:00")!
        try await repository.saveLedger(other)
        try await repository.saveBudget(ledgerID: ledger, month: "2026-12", amount: 10000, recurring: true)
        let items = [Entry(ledgerID: ledger, amount: 2000, paidAt: now, categoryID: "daily"), Entry(ledgerID: ledger, kind: .refund, amount: 500, paidAt: now), Entry(ledgerID: ledger, kind: .income, amount: 3000, paidAt: now), Entry(ledgerID: ledger, amount: 900, paidAt: BookCalendar.date("2026-10-26 12:00:00")!, categoryID: "lunch"), Entry(ledgerID: other.id, amount: 600, paidAt: now, categoryID: "transport")]
        for item in items { try await repository.saveEntry(item) }
        let snapshot = try await repository.snapshot()
        let current = LedgerPresentation(snapshot: snapshot, ledgerID: ledger, month: now, now: now)
        XCTAssertEqual(current.recentEntries.count, 4); XCTAssertEqual(current.monthEntries.count, 3)
        XCTAssertEqual(current.summary.spent, 1500); XCTAssertEqual(current.summary.remaining, 8500)
        XCTAssertEqual(current.expenseTotal, 2000); XCTAssertEqual(current.categoryTotals.first?.category.id, "daily")
        XCTAssertEqual(current.dailyExpenses.first { $0.day == 3 }?.amount, 20)
        XCTAssertEqual(current.currentSummaries[other.id]?.remaining, 19400)
        let historical = LedgerPresentation(snapshot: snapshot, ledgerID: ledger, month: items[3].paidAt, now: now)
        XCTAssertEqual(historical.summary.spent, 900); XCTAssertEqual(historical.categoryTotals.first?.category.id, "lunch")
        let travel = LedgerPresentation(snapshot: snapshot, ledgerID: other.id, month: now, now: now)
        XCTAssertEqual(travel.recentEntries.count, 1); XCTAssertEqual(travel.summary.spent, 600)
    }
    func testSnapshotCacheSeesLocalAndExternalWrites() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("test.sqlite"), repository = try BookkeepingRepository(url: url)
        let initial = try await repository.snapshot(), id = initial.defaultLedgerID
        let repeated = try await repository.snapshot(); XCTAssertEqual(initial, repeated)
        let draft = Draft(entry: Entry(ledgerID: id, amount: 1200))
        try await repository.saveDraft(draft)
        let withDraft = try await repository.snapshot(); XCTAssertEqual(withDraft.drafts.count, 1)
        let external = try BookkeepingRepository(url: url)
        try await external.saveEntry(draft.entry, draftID: draft.id)
        let after = try await repository.snapshot(); XCTAssertEqual(after.entries.count, 1); XCTAssertTrue(after.drafts.isEmpty)
        let other = Ledger(name: "Another ledger"); try await external.saveLedger(other); try await external.setDefaultLedger(other.id)
        let newDefault = try await repository.snapshot(); XCTAssertEqual(newDefault.defaultLedgerID, other.id)
        try await repository.deleteEntry(id: draft.entry.id)
        let deleted = try await repository.snapshot(); XCTAssertTrue(deleted.entries.isEmpty)
        let backup = try await external.exportBackup(); try await repository.restoreBackup(backup)
        let restored = try await repository.snapshot(); XCTAssertEqual(restored.defaultLedgerID, other.id)
    }
    func testLargeLedgerProjectionAndCachedReads() async throws {
        let now = BookCalendar.date("2026-12-03 12:00:00")!
        let entries = (0..<10000).map { _ in Entry(ledgerID: "a", amount: 100, paidAt: now, categoryID: "daily") }
        let snapshot = BookkeepingSnapshot(ledgers: [Ledger(id: "a", name: "Test", monthlyBudget: 2_000_000)], entries: entries, categories: LedgerCategory.defaults, drafts: [], budgets: [], defaultLedgerID: "a")
        let start = Date(), result = LedgerPresentation(snapshot: snapshot, ledgerID: "a", month: now, now: now)
        XCTAssertEqual(result.summary.spent, 1_000_000); XCTAssertEqual(result.categoryTotals.first?.amount, 1_000_000)
        XCTAssertLessThan(Date().timeIntervalSince(start), 2)
        print("PERF projection_10000_seconds=\(Date().timeIntervalSince(start))")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try BookkeepingRepository(url: directory.appendingPathComponent("test.sqlite"))
        let data = try JSONEncoder().encode(BackupFile(version: 1, exportedAt: now, ledgers: snapshot.ledgers, categories: snapshot.categories, entries: entries, budgets: [], defaultLedgerID: "a"))
        try await repository.restoreBackup(data); _ = try await repository.snapshot()
        let readStart = Date()
        for _ in 0..<20 { let cached = try await repository.snapshot(); XCTAssertEqual(cached.entries.count, 10000) }
        let duration = Date().timeIntervalSince(readStart)
        XCTAssertLessThan(duration, 1); print("PERF cached_snapshot_20_reads_seconds=\(duration)")
    }
    func testHistoricalEntriesAreRecentWithoutChangingMonthlyBudget() {
        let now = BookCalendar.date("2026-12-03 13:00:00")!
        let old = Entry(ledgerID: "a", amount: 2000, paidAt: BookCalendar.date("2026-10-26 17:13:05")!, createdAt: now)
        let current = Entry(ledgerID: "a", amount: 991, paidAt: now, createdAt: now.addingTimeInterval(-60))
        let elsewhere = Entry(ledgerID: "b", amount: 100, createdAt: now.addingTimeInterval(1))
        XCTAssertEqual(EntryTimeline.recent([current, elsewhere, old], ledgerID: "a").map(\.id), [old.id, current.id])
        XCTAssertEqual(BudgetSummary(ledgerID: "a", budget: 10000, entries: [old, current], date: now).spent, 991)
    }
    func testDraftEditsPersistAndOldDraftsRemainReadable() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try BookkeepingRepository(url: directory.appendingPathComponent("test.sqlite"))
        let ledger = try await repository.defaultLedgerID()
        let draft = Draft(entry: Entry(ledgerID: ledger, amount: 2000, title: "Edited purpose", note: "Two bottles"), needsRecognition: true, editedFields: ["title", "note"])
        try await repository.saveDraft(draft)
        let reopened = try await repository.draft(id: draft.id)
        XCTAssertEqual(reopened?.entry.title, "Edited purpose"); XCTAssertEqual(reopened?.editedFields, ["title", "note"]); XCTAssertEqual(reopened?.needsRecognition, true)
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(draft)) as? [String: Any])
        legacy.removeValue(forKey: "editedFields")
        let decoded = try JSONDecoder().decode(Draft.self, from: JSONSerialization.data(withJSONObject: legacy))
        XCTAssertNil(decoded.editedFields); XCTAssertEqual(decoded.entry.note, "Two bottles")
        try await repository.deleteDraft(id: draft.id)
        try await repository.saveDraft(draft)
        let discarded = try await repository.draft(id: draft.id); XCTAssertNil(discarded)
    }
    func testConfirmedDuplicatesSurviveBackupAndIndependentDeletion() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try BookkeepingRepository(url: directory.appendingPathComponent("test.sqlite"))
        let ledger = try await repository.defaultLedgerID()
        let first = Entry(ledgerID: ledger, amount: 2000, channel: "微信", transactionID: "ORDER-SAME")
        let second = Entry(ledgerID: ledger, amount: 2000, channel: "微信", transactionID: "ORDER-SAME")
        try await repository.saveEntry(first)
        do { try await repository.saveEntry(second); XCTFail("Unconfirmed duplicate accepted") } catch BookkeepingError.duplicate {} catch { throw error }
        try await repository.saveEntry(second, allowDuplicate: true)
        let backup = try await repository.exportBackup(); try await repository.restoreBackup(backup)
        let restored = try await repository.snapshot(); XCTAssertEqual(restored.entries.count, 2)
        try await repository.deleteEntry(id: first.id)
        let third = Entry(ledgerID: ledger, amount: 2000, channel: "微信", transactionID: "ORDER-SAME")
        let duplicate = try await repository.duplicateEntryID(for: third); XCTAssertEqual(duplicate, second.id)
        try await repository.deleteEntry(id: second.id)
        try await repository.saveEntry(third)
        let final = try await repository.snapshot(); XCTAssertEqual(final.entries.map(\.id), [third.id])
    }
    func testLegacyUniqueTransactionIndexMigratesWithoutLosingData() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("legacy.sqlite")
        var database: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &database), SQLITE_OK)
        let legacySQL = "CREATE TABLE transaction_keys (key TEXT PRIMARY KEY, entry_id TEXT NOT NULL); INSERT INTO transaction_keys VALUES('微信:LEGACY:expense','legacy-entry');"
        XCTAssertEqual(sqlite3_exec(database, legacySQL, nil, nil, nil), SQLITE_OK); sqlite3_close(database)
        let repository = try BookkeepingRepository(url: url)
        let ledger = try await repository.defaultLedgerID()
        let incoming = Entry(ledgerID: ledger, amount: 100, channel: "微信", transactionID: "LEGACY")
        let duplicate = try await repository.duplicateEntryID(for: incoming); XCTAssertEqual(duplicate, "legacy-entry")
        try await repository.saveEntry(incoming, allowDuplicate: true)
        let current = try await repository.snapshot(); XCTAssertEqual(current.entries.first?.id, incoming.id)
    }
    func rows(_ strings: [String]) -> [RecognizedLine] {
        strings.enumerated().map { .init(text: $0.element, x: 0.1, y: 0.95 - Double($0.offset) * 0.04, height: $0.element.hasPrefix("-") && $0.element.count < 10 ? 0.045 : 0.02) }
    }
    func testWechatReceipt() {
        let result = PaymentParser.parse(lines: rows(["账单", "宁波某副食店", "-20.00", "当前状态 支付成功", "支付时间 2026年10月26日 17:13:05", "商品 桶装水", "商户全称 宁波某副食店", "收单机构 某支付机构", "支付方式 零钱通", "交易单号 450000000000001", "商户单号 TEST001"]))
        XCTAssertEqual(result.amount, 2000); XCTAssertEqual(result.channel, "微信"); XCTAssertEqual(result.title, "桶装水"); XCTAssertEqual(result.categoryID, "daily"); XCTAssertEqual(BookCalendar.format(result.paidAt, "yyyy-MM-dd HH:mm:ss"), "2026-10-26 17:13:05")
    }
    func testAlipayUsesActualAmountInsteadOfOrderOrDiscount() {
        let result = PaymentParser.parse(lines: rows(["账单详情", "美团", "-9.91", "交易成功", "订单金额 9.92", "网商银行福利金抵扣 -0.01", "支付时间 2026-12-03 10:40:40", "付款方式 网商银行储蓄卡(0000)", "商品说明 某食尚餐厅（示例店）-美团App-200000000000000000", "支付奖励", "收款方全称 某平台公司", "更多"]))
        XCTAssertEqual(result.amount, 991); XCTAssertEqual(result.channel, "支付宝"); XCTAssertEqual(result.merchant, "美团"); XCTAssertTrue(result.title.contains("食尚餐厅")); XCTAssertEqual(result.categoryID, "breakfast"); XCTAssertTrue(result.note.contains("9.92"))
    }
    func testPaymentSuccessSummaryUsesVisibleAmountAndMerchantWithoutInventingDetails() {
        let captured = BookCalendar.date("2026-12-04 11:30:00")!
        let lines: [RecognizedLine] = [
            .init(text: "11:30 配送中 11:43送达", y: 0.96), .init(text: "支付成功", y: 0.88),
            .init(text: "¥12.88", y: 0.79, height: 0.05),
            .init(text: "拼多多平台商户", x: 0.05, y: 0.71), .init(text: "¥12.90", x: 0.8, y: 0.71),
            .init(text: "网商银行福利金抵扣", x: 0.05, y: 0.66), .init(text: "-¥0.02", x: 0.8, y: 0.66),
            .init(text: "付款方式 网商银行储蓄卡(0000)", y: 0.61), .init(text: "支付有礼", y: 0.52),
            .init(text: "1.47元 到店支付立减红包", y: 0.43, height: 0.12), .init(text: "+10 支付宝积分", y: 0.3)
        ]
        let result = PaymentParser.parse(lines: lines, capturedAt: captured)
        XCTAssertEqual(result.amount, 1288); XCTAssertEqual(result.merchant, "拼多多平台商户")
        XCTAssertEqual(result.channel, "支付宝"); XCTAssertEqual(result.categoryID, "other")
        XCTAssertEqual(result.title, ""); XCTAssertEqual(result.transactionID, ""); XCTAssertEqual(result.paidAt, captured)
        XCTAssertTrue(result.note.contains("0.02")); XCTAssertFalse(result.note.contains("1.47"))
        XCTAssertTrue(result.warnings.contains { $0.contains("支付时间") }); XCTAssertTrue(result.warnings.contains { $0.contains("商品明细") })
    }
    func testSuccessPageSupportsSplitMerchantAmountRowsAndIgnoresStatusBar() {
        let result = PaymentParser.parse(lines: rows(["11:30 配送中 11:43送达", "支付成功", "¥12.88", "某平台商户", "¥12.90", "福利金抵扣 -¥0.02", "付款方式 银行卡", "支付有礼", "8.88元红包"]))
        XCTAssertEqual(result.amount, 1288); XCTAssertEqual(result.merchant, "某平台商户"); XCTAssertEqual(result.categoryID, "other")
        let missing = PaymentParser.parse(lines: rows(["11:30 配送中 11:43送达", "支付成功", "¥12.88", "付款方式 银行卡", "支付有礼", "8.88元红包"]))
        XCTAssertEqual(missing.amount, 1288); XCTAssertTrue(missing.merchant.isEmpty)
    }
    func testSplitColumnsAndFailedPayment() {
        let result = PaymentParser.parse(lines: [.init(text: "支付金额", x: 0.1, y: 0.8), .init(text: "¥28.50", x: 0.5, y: 0.8), .init(text: "支付失败", y: 0.7)])
        XCTAssertEqual(result.amount, 2850); XCTAssertTrue(result.warnings.contains { $0.contains("未成功") }); XCTAssertTrue(result.warnings.contains { $0.contains("时间") })
    }
    func testMoneyAndEndOfMonthBudget() {
        XCTAssertEqual(Money.parse("9.91"), 991); XCTAssertEqual(Money.parse("1,234.56"), 123456); XCTAssertNil(Money.parse("9.999")); XCTAssertNil(Money.parse("-20")); XCTAssertEqual(Money.text(991), "9.91")
        let date = BookCalendar.date("2026-12-31 23:30:00")!
        let entries = [Entry(ledgerID: "a", amount: 9000, paidAt: date), Entry(ledgerID: "a", kind: .refund, amount: 1000, paidAt: date), Entry(ledgerID: "b", amount: 99999, paidAt: date), Entry(ledgerID: "a", kind: .income, amount: 20000, paidAt: date)]
        let budget = BudgetSummary(ledgerID: "a", budget: 10000, entries: entries, date: date)
        XCTAssertEqual(budget.spent, 8000); XCTAssertEqual(budget.dailyAvailable, 2000); XCTAssertEqual(budget.daysRemaining, 1)
        XCTAssertEqual(BudgetSummary(ledgerID: "a", budget: 100, entries: entries, date: date).dailyAvailable, 0)
        XCTAssertNil(BudgetSummary(ledgerID: "a", budget: nil, entries: [], date: date).dailyAvailable)
    }
    func testSemanticLocalSearchAndMonthFilters() {
        let now = BookCalendar.date("2026-12-03 13:00:00")!
        let entries = [Entry(ledgerID: "a", amount: 2000, paidAt: BookCalendar.date("2026-11-26 17:00:00")!, title: "桶装水", merchant: "某副食店", categoryID: "daily"), Entry(ledgerID: "a", amount: 991, paidAt: now, title: "食堂套餐", merchant: "美团", categoryID: "breakfast")]
        XCTAssertEqual(LocalSearch.search("买水", entries: entries, categories: LedgerCategory.defaults, now: now).count, 1)
        XCTAssertEqual(LocalSearch.search("上个月二十块左右", entries: entries, categories: LedgerCategory.defaults, now: now).first?.entry.title, "桶装水")
        XCTAssertEqual(LocalSearch.search("最近外卖", entries: entries, categories: LedgerCategory.defaults, now: now).first?.entry.title, "食堂套餐")
        XCTAssertTrue(LocalSearch.search("上个月吃饭", entries: entries, categories: LedgerCategory.defaults, now: now).isEmpty)
        XCTAssertEqual(LocalSearch.search("二十五块以下", entries: entries, categories: LedgerCategory.defaults, now: now).count, 2)
    }
    func testDraftDoesNotCountUntilSavedAndCannotSaveTwice() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try BookkeepingRepository(url: directory.appendingPathComponent("test.sqlite"))
        let id = try await repository.defaultLedgerID()
        let draft = Draft(entry: Entry(ledgerID: id, amount: 2000))
        try await repository.saveDraft(draft)
        let before = try await repository.snapshot(); XCTAssertEqual(before.entries.count, 0); XCTAssertEqual(before.drafts.count, 1)
        try await repository.saveEntry(draft.entry, draftID: draft.id)
        let after = try await repository.snapshot(); XCTAssertEqual(after.entries.count, 1); XCTAssertEqual(after.drafts.count, 0)
        do { try await repository.saveEntry(draft.entry, draftID: draft.id); XCTFail("Duplicate save succeeded") } catch {}
        let csv = try await repository.exportCSV(); XCTAssertTrue(csv.contains("20.00"))
        let backup = try await repository.exportBackup(); try await repository.deleteEntry(id: draft.entry.id); try await repository.restoreBackup(backup)
        let restored = try await repository.snapshot(); XCTAssertEqual(restored.entries.count, 1)
        do { try await repository.restoreBackup(Data("{}".utf8)); XCTFail("Invalid backup accepted") } catch {}
        let unchanged = try await repository.snapshot(); XCTAssertEqual(unchanged.entries.count, 1)
    }
    func testTransactionDuplicateAndCSVFormulaEscape() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try BookkeepingRepository(url: directory.appendingPathComponent("test.sqlite"))
        let ledger = try await repository.defaultLedgerID()
        try await repository.saveEntry(Entry(ledgerID: ledger, amount: 100, title: "=danger", channel: "微信", transactionID: "ORDER1"))
        do { try await repository.saveEntry(Entry(ledgerID: ledger, amount: 100, channel: "微信", transactionID: "ORDER1")); XCTFail("Duplicate accepted") } catch {}
        let csv = try await repository.exportCSV(); XCTAssertTrue(csv.contains("'=danger"))
    }
    func testTenThousandEntrySearch() {
        let entries = (0..<10_000).map { Entry(ledgerID: "a", amount: Int64($0 + 1), title: $0 % 100 == 0 ? "桶装水" : "日常购物") }
        let start = Date(); let results = LocalSearch.search("买水", entries: entries, categories: LedgerCategory.defaults)
        XCTAssertEqual(results.count, 100); XCTAssertLessThan(Date().timeIntervalSince(start), 2.0)
    }
    func testTenThousandEntryBudgetAndMonthBoundary() {
        let date = BookCalendar.date("2026-12-03 12:00:00")!
        var entries = (0..<10_000).map { _ in Entry(ledgerID: "a", amount: 100, paidAt: date) }
        entries.append(Entry(ledgerID: "a", amount: 9999, paidAt: BookCalendar.date("2026-11-30 23:59:59")!))
        entries.append(Entry(ledgerID: "a", amount: 9999, paidAt: BookCalendar.date("2027-01-01 00:00:00")!))
        let start = Date()
        let summary = BudgetSummary(ledgerID: "a", budget: 2_000_000, entries: entries, date: date)
        XCTAssertEqual(summary.spent, 1_000_000)
        XCTAssertEqual(summary.remaining, 1_000_000)
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.3)
    }
}

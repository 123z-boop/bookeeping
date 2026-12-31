import SwiftUI
import WidgetKit
import BookkeepingCore

struct EditorSession: Identifiable {
    let id = UUID().uuidString
    var draft: Draft
    var isExisting = false
    var draftID: String { draft.id }
}
enum OverviewRoute: Hashable { case drafts, entries, shortcut }

@MainActor final class AppModel: ObservableObject {
    @Published var snapshot: BookkeepingSnapshot?
    @Published var selectedLedgerID = "" { didSet { if oldValue != selectedLedgerID { scheduleProjection() } } }
    @Published var month = Date() { didSet { if BookCalendar.monthKey(oldValue) != BookCalendar.monthKey(month) { scheduleProjection() } } }
    @Published var tab = 0
    @Published var overviewPath: [OverviewRoute] = []
    @Published var editor: EditorSession?
    @Published var openingDraftID: String?
    @Published var error: String?
    @Published var toast: String?
    @Published var undoEntry: Entry?
    @Published var savedEntryID: String?
    @Published var loading = true
    @Published var revision = 0
    @Published private(set) var draftRetentionDays = 3
    @Published private(set) var presentation = LedgerPresentation(snapshot: nil, ledgerID: "", month: Date())
    private var didBootstrap = false
    private var toastTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    private var refreshRequested = false
    private var projectionTask: Task<Void, Never>?
    private var lastCurrentMonth = BookCalendar.monthKey(Date())
    private var lastDay = ""

    var ledgers: [Ledger] { snapshot?.ledgers ?? [] }
    var categories: [LedgerCategory] { snapshot?.categories ?? LedgerCategory.defaults }
    var entries: [Entry] { snapshot?.entries ?? [] }
    var selectedLedger: Ledger? { ledgers.first { $0.id == selectedLedgerID } ?? ledgers.first { !$0.archived } }
    var monthEntries: [Entry] { presentation.monthEntries }
    var summary: BudgetSummary { presentation.summary }
    var drafts: [Draft] { snapshot?.drafts ?? [] }
    func category(_ id: String) -> LedgerCategory { categories.first { $0.id == id } ?? LedgerCategory.defaults.last! }
    func summary(for ledger: Ledger?, at date: Date = Date()) -> BudgetSummary {
        presentation.currentSummaries[ledger?.id ?? ""] ?? BudgetSummary(ledgerID: "", budget: nil, entries: [], date: date)
    }
    private func scheduleProjection() {
        projectionTask?.cancel()
        let source = snapshot, ledger = selectedLedger?.id ?? "", date = month
        projectionTask = Task {
            let value = await Task.detached(priority: .userInitiated) { LedgerPresentation(snapshot: source, ledgerID: ledger, month: date) }.value
            guard !Task.isCancelled else { return }
            if presentation != value { presentation = value }
        }
    }
    func bootstrap() async {
        guard !didBootstrap else { return }; didBootstrap = true
        await refresh()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--preview-seed"), entries.isEmpty { await seedPreview() }
        if ProcessInfo.processInfo.arguments.contains("--stress-seed"), entries.isEmpty { await PreviewReceipt.seedStress(model: self) }
        if ProcessInfo.processInfo.arguments.contains("--recognition-smoke") { await importImage(PreviewReceipt.data()) }
        if ProcessInfo.processInfo.arguments.contains("--payment-summary-smoke") { await importImage(PreviewReceipt.paymentSummaryData()) }
        if ProcessInfo.processInfo.arguments.contains("--english-receipt-smoke") { await importImage(PreviewReceipt.englishReceiptData()) }
        if ProcessInfo.processInfo.arguments.contains("--english-summary-smoke") { await importImage(PreviewReceipt.englishPaymentSummaryData()) }
        if ProcessInfo.processInfo.arguments.contains("--intent-smoke") { await PreviewReceipt.openThroughIntent(model: self) }
        if ProcessInfo.processInfo.arguments.contains("--historic-smoke") { await PreviewReceipt.openHistoric(model: self) }
        if ProcessInfo.processInfo.arguments.contains("--missing-image-smoke") { await PreviewReceipt.missingImage(model: self) }
        if ProcessInfo.processInfo.arguments.contains("--widget-default-smoke") { await PreviewReceipt.checkDefaultWidget(model: self) }
        if ProcessInfo.processInfo.arguments.contains("--draft-retention-smoke") { await PreviewReceipt.seedDraftRetention(model: self) }
        if ProcessInfo.processInfo.arguments.contains("--day-grouping-smoke") { await PreviewReceipt.seedDayGroups(model: self) }
        if ProcessInfo.processInfo.arguments.contains("--month-overview-smoke") { await PreviewReceipt.seedMonthOverview(model: self) }
        #endif
        await consumePendingDraft()
    }
    func refresh() async {
        refreshRequested = true
        if let refreshTask { await refreshTask.value; return }
        let task = Task {
            repeat {
                refreshRequested = false
                await loadSnapshot()
            } while refreshRequested
        }
        refreshTask = task
        await task.value
        refreshTask = nil
    }
    private func loadSnapshot() async {
        do {
            let repository = try await Task.detached { try Persistence.repository() }.value
            var excluded = Set<String>()
            if let editor, !editor.isExisting { excluded.insert(editor.draftID) }
            let expired = try await repository.purgeExpiredDrafts(excludingIDs: excluded)
            if !expired.isEmpty {
                await Task.detached(priority: .utility) { expired.forEach { AppStoragePaths.removeImage($0.imageFilename) } }.value
            }
            let retentionDays = try await repository.draftRetentionDays()
            if draftRetentionDays != retentionDays { draftRetentionDays = retentionDays }
            let current = try await repository.snapshot()
            let newMonth = BookCalendar.monthKey(Date()), day = BookCalendar.format(Date(), "yyyy-MM-dd")
            let previous = snapshot
            let dataChanged = previous?.entries != current.entries || previous?.ledgers != current.ledgers ||
                previous?.categories != current.categories || previous?.budgets != current.budgets ||
                previous?.categoryPlans != current.categoryPlans || previous?.defaultLedgerID != current.defaultLedgerID
            if newMonth != lastCurrentMonth {
                if BookCalendar.monthKey(month) == lastCurrentMonth { month = Date() }
                lastCurrentMonth = newMonth
            }
            if previous != current { snapshot = current }
            if !current.ledgers.contains(where: { $0.id == selectedLedgerID && !$0.archived }) { selectedLedgerID = current.defaultLedgerID }
            if dataChanged || lastDay != day {
                revision += 1
                scheduleProjection()
                await projectionTask?.value
                await writeWidget(current)
            }
            lastDay = day
        } catch { self.error = error.localizedDescription }
        loading = false
    }
    func perform(_ action: (BookkeepingRepository) async throws -> Void) async -> Bool {
        do { try await action(Persistence.repository()); await refresh(); return true }
        catch { self.error = error.localizedDescription; return false }
    }
    func newEntry() async {
        guard editor == nil else { return }
        do {
            let id = UUID().uuidString
            let ledger = try await Persistence.repository().defaultLedgerID()
            let draft = Draft(id: id, entry: Entry(ledgerID: selectedLedger?.id ?? ledger, amount: 0, sourceDraftID: id))
            try await Persistence.repository().saveDraft(draft)
            await refresh()
            editor = .init(draft: draft)
        } catch { self.error = error.localizedDescription }
    }
    func importImage(_ data: Data) async {
        do {
            guard data.count <= 20 * 1024 * 1024 else { throw PaymentOCR.RecognitionError.tooLarge }
            let repository = try Persistence.repository(), id = UUID().uuidString
            let filename = try await Task.detached { try AppStoragePaths.writeImage(data, id: id) }.value
            let entry = Entry(ledgerID: try await repository.defaultLedgerID(), amount: 0, sourceDraftID: id)
            let draft = Draft(id: id, entry: entry, imageFilename: filename, needsRecognition: true)
            do { try await repository.saveDraft(draft) } catch { AppStoragePaths.removeImage(filename); throw error }
            await refresh()
            editor = .init(draft: draft)
        } catch { self.error = error.localizedDescription }
    }
    func edit(_ entry: Entry) { editor = .init(draft: Draft(id: "edit-" + entry.id, entry: entry), isExisting: true) }
    func closeEditor() { editor = nil }
    func finishSaving(_ entry: Entry, isExisting: Bool) async {
        let changesMonth = BookCalendar.monthKey(entry.paidAt) != BookCalendar.monthKey(month)
        let movedFromOverview = tab == 0 && overviewPath.isEmpty && (changesMonth || entry.ledgerID != selectedLedgerID)
        let reveal = !isExisting || movedFromOverview
        if reveal {
            if selectedLedgerID != entry.ledgerID { selectedLedgerID = entry.ledgerID }
            if changesMonth { month = entry.paidAt }
        }
        await refresh()
        if reveal {
            await projectionTask?.value
            savedEntryID = entry.id
            overviewPath = []
            tab = 0
        }
        showToast(isExisting ? "修改已保存" : "已保存到" + BookCalendar.format(entry.paidAt, "yyyy年M月"))
        editor = nil
    }
    func showToast(_ message: String, undo: Entry? = nil) {
        toastTask?.cancel(); toast = message; undoEntry = undo
        toastTask = Task {
            try? await Task.sleep(for: .seconds(undo == nil ? 3 : 6))
            if !Task.isCancelled { toast = nil; undoEntry = nil }
        }
    }
    func delete(_ entry: Entry) async {
        if await perform({ try await $0.deleteEntry(id: entry.id) }) { showToast("已删除这笔账", undo: entry) }
    }
    func undoDelete() async {
        guard let entry = undoEntry else { return }
        if await perform({ try await $0.saveEntry(entry, allowDuplicate: true) }) { showToast("已恢复账目") }
    }
    func discard(_ draft: Draft) async {
        if await perform({ try await $0.deleteDraft(id: draft.id) }) { AppStoragePaths.removeImage(draft.imageFilename) }
    }
    func consumePendingDraft() async { if let id = DraftHandoff.consume() { await openDraft(id) } }
    func openDraft(_ id: String) async {
        guard openingDraftID == nil, editor?.draftID != id else { return }
        openingDraftID = id
        defer { openingDraftID = nil }
        await refresh()
        do {
            guard let draft = try await Persistence.repository().draft(id: id) else { error = "这张草稿已保存或已删除。"; await refresh(); return }
            editor = .init(draft: draft)
        } catch { self.error = error.localizedDescription }
    }
    func open(_ url: URL) async {
        guard url.scheme == "yubai" else { return }
        if url.host == "overview" {
            await refresh()
            let requested = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "ledger" })?.value
            selectedLedgerID = ledgers.first(where: { $0.id == requested && !$0.archived })?.id ?? snapshot?.defaultLedgerID ?? selectedLedgerID
            month = Date(); overviewPath = []; tab = 0; return
        }
        guard url.host == "draft", let id = url.pathComponents.dropFirst().first, UUID(uuidString: id) != nil else { error = "记账链接无效。"; return }
        await openDraft(id)
    }
    private func writeWidget(_ snapshot: BookkeepingSnapshot) async {
        await WidgetPublisher.shared.publish(snapshot)
    }
    private func seedPreview() async {
        _ = await perform { repository in
            let id = try await repository.defaultLedgerID()
            try await repository.saveBudget(ledgerID: id, month: BookCalendar.monthKey(Date()), amount: 300000, recurring: true)
            let now = Date()
            let items: [(Int64, String, String, String, String)] = [(2800, "午间的家常饭", "小巷食堂", "lunch", "微信"), (1800, "一杯拿铁", "街角咖啡", "snacks", "支付宝"), (2000, "桶装水", "生活便利店", "daily", "微信"), (600, "地铁通勤", "城市轨道交通", "transport", "云闪付")]
            for (index, item) in items.enumerated() { try await repository.saveEntry(Entry(ledgerID: id, amount: item.0, paidAt: now.addingTimeInterval(-Double(index) * 3600), title: item.1, merchant: item.2, categoryID: item.3, channel: item.4)) }
        }
    }
}

private actor WidgetPublisher {
    static let shared = WidgetPublisher()
    private var previous: WidgetSnapshot?
    func publish(_ snapshot: BookkeepingSnapshot) {
        guard let ledger = snapshot.ledgers.first(where: { $0.id == snapshot.defaultLedgerID }) else { return }
        let now = Date(), month = BookCalendar.monthKey(now)
        let amount = snapshot.budgets.first { $0.ledgerID == ledger.id && $0.month == month }?.amount ?? ledger.monthlyBudget
        let budget = BudgetSummary(ledgerID: ledger.id, budget: amount, entries: snapshot.entries, date: now)
        let latest = snapshot.entries.first { $0.ledgerID == ledger.id }
        let value = WidgetSnapshot(ledgerName: ledger.name, ledgerID: ledger.id, budget: budget.budget, recurringBudget: ledger.monthlyBudget, spent: budget.spent, remaining: budget.remaining, latestTitle: latest?.displayTitle, latestAmount: latest?.amount, month: month)
        var comparable = value
        if let previous { comparable.updatedAt = previous.updatedAt; if comparable == previous { return } }
        do {
            try JSONEncoder().encode(value).write(to: AppStoragePaths.widget, options: .atomic)
            previous = value
            WidgetCenter.shared.reloadTimelines(ofKind: "YubaiBudget")
        } catch { /* The ledger remains the source of truth; retry on the next data change. */ }
    }
}

import SwiftUI
import WidgetKit
import BookkeepingCore

struct EditorSession: Identifiable {
    var draft: Draft
    var isExisting: Bool = false
    var id: String { draft.id }
}

@MainActor final class AppModel: ObservableObject {
    @Published var snapshot: BookkeepingSnapshot?
    @Published var selectedLedgerID = ""
    @Published var month = Date()
    @Published var tab = 0
    @Published var editor: EditorSession?
    @Published var error: String?
    @Published var toast: String?
    @Published var savedEntryID: String?
    @Published var overviewRootID = UUID()
    @Published var loading = true
    @Published var revision = 0
    private var didBootstrap = false
    private var toastTask: Task<Void, Never>?
    private var lastCurrentMonth = BookCalendar.monthKey(Date())

    var ledgers: [Ledger] { snapshot?.ledgers ?? [] }
    var categories: [LedgerCategory] { snapshot?.categories ?? LedgerCategory.defaults }
    var entries: [Entry] { snapshot?.entries ?? [] }
    var recentEntries: [Entry] { EntryTimeline.recent(entries, ledgerID: selectedLedger?.id ?? "") }
    var selectedLedger: Ledger? { ledgers.first { $0.id == selectedLedgerID } ?? ledgers.first { !$0.archived } }
    var monthEntries: [Entry] {
        let ledgerID = selectedLedger?.id
        let start = BookCalendar.monthStart(month), end = BookCalendar.monthEnd(month)
        return entries.filter { $0.ledgerID == ledgerID && $0.paidAt >= start && $0.paidAt < end }
    }
    var summary: BudgetSummary { summary(for: selectedLedger, at: month) }
    var drafts: [Draft] { snapshot?.drafts ?? [] }
    func category(_ id: String) -> LedgerCategory { categories.first { $0.id == id } ?? LedgerCategory.defaults.last! }
    func summary(for ledger: Ledger?, at date: Date = Date()) -> BudgetSummary {
        let override = snapshot?.budgets.first { $0.ledgerID == ledger?.id && $0.month == BookCalendar.monthKey(date) }?.amount
        let effectiveDate = BookCalendar.monthKey(date) == BookCalendar.monthKey(Date()) ? Date() : date
        return .init(ledgerID: ledger?.id ?? "", budget: override ?? ledger?.monthlyBudget, entries: entries, date: effectiveDate)
    }
    func bootstrap() async {
        guard !didBootstrap else { return }; didBootstrap = true
        await refresh()
        if ProcessInfo.processInfo.arguments.contains("--preview-seed"), entries.isEmpty { await seedPreview(); await refresh() }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--recognition-smoke") { await importImage(PreviewReceipt.data()) }
        if ProcessInfo.processInfo.arguments.contains("--intent-smoke") { await PreviewReceipt.openThroughIntent(model: self) }
        if ProcessInfo.processInfo.arguments.contains("--historic-smoke") { await PreviewReceipt.openHistoric(model: self) }
        if ProcessInfo.processInfo.arguments.contains("--missing-image-smoke") { await PreviewReceipt.missingImage(model: self) }
        #endif
        await consumePendingDraft()
    }
    func refresh() async {
        do {
            let repository = try Persistence.repository()
            let current = try await repository.snapshot()
            let newMonth = BookCalendar.monthKey(Date())
            if newMonth != lastCurrentMonth {
                if BookCalendar.monthKey(month) == lastCurrentMonth { month = Date() }
                lastCurrentMonth = newMonth
            }
            snapshot = current
            revision += 1
            if !current.ledgers.contains(where: { $0.id == selectedLedgerID }) { selectedLedgerID = current.defaultLedgerID }
            writeWidget(current)
        } catch { self.error = error.localizedDescription }
        loading = false
    }
    func perform(_ action: (BookkeepingRepository) async throws -> Void) async -> Bool {
        do { try await action(Persistence.repository()); await refresh(); return true }
        catch { self.error = error.localizedDescription; return false }
    }
    func newEntry() async {
        do {
            let id = UUID().uuidString
            let ledger: String
            if let selected = selectedLedger?.id { ledger = selected }
            else { ledger = try await Persistence.repository().defaultLedgerID() }
            let draft = Draft(id: id, entry: Entry(ledgerID: ledger, amount: 0, sourceDraftID: id))
            try await Persistence.repository().saveDraft(draft)
            editor = .init(draft: draft)
            await refresh()
        } catch { self.error = error.localizedDescription }
    }
    func importImage(_ data: Data) async {
        do {
            guard data.count <= 20 * 1024 * 1024 else { throw PaymentOCR.RecognitionError.tooLarge }
            let repository = try Persistence.repository()
            let id = UUID().uuidString
            let filename = try AppStoragePaths.writeImage(data, id: id)
            let entry = Entry(ledgerID: try await repository.defaultLedgerID(), amount: 0, sourceDraftID: id)
            let draft = Draft(id: id, entry: entry, imageFilename: filename, needsRecognition: true)
            try await repository.saveDraft(draft)
            editor = .init(draft: draft); await refresh()
        } catch { self.error = error.localizedDescription }
    }
    func edit(_ entry: Entry) { editor = .init(draft: Draft(id: "edit-" + entry.id, entry: entry), isExisting: true) }
    func showToast(_ message: String) {
        toastTask?.cancel(); toast = message
        toastTask = Task { try? await Task.sleep(for: .seconds(3)); if !Task.isCancelled { toast = nil } }
    }
    func consumePendingDraft() async { if let id = DraftHandoff.consume() { await openDraft(id) } }
    func openDraft(_ id: String) async {
        guard UUID(uuidString: id) != nil, editor?.id != id else { return }
        await refresh()
        do {
            guard let draft = try await Persistence.repository().draft(id: id) else { error = "这张草稿已保存或已删除。"; return }
            editor = .init(draft: draft)
        } catch { self.error = error.localizedDescription }
    }
    func open(_ url: URL) async {
        guard url.scheme == "yubai" else { return }
        if url.host == "overview" {
            await refresh()
            let requested = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "ledger" })?.value
            selectedLedgerID = ledgers.first(where: { $0.id == requested && !$0.archived })?.id ?? snapshot?.defaultLedgerID ?? selectedLedgerID
            month = Date(); tab = 0; return
        }
        guard url.host == "draft", let id = url.pathComponents.dropFirst().first, UUID(uuidString: id) != nil else { error = "记账链接无效。"; return }
        await openDraft(id)
    }
    private func writeWidget(_ snapshot: BookkeepingSnapshot) {
        guard let ledger = snapshot.ledgers.first(where: { $0.id == snapshot.defaultLedgerID }) else { return }
        let budget = summary(for: ledger)
        let latest = snapshot.entries.first { $0.ledgerID == ledger.id }
        let value = WidgetSnapshot(ledgerName: ledger.name, ledgerID: ledger.id, budget: budget.budget, recurringBudget: ledger.monthlyBudget, spent: budget.spent, remaining: budget.remaining, latestTitle: latest?.displayTitle, latestAmount: latest?.amount, month: BookCalendar.monthKey(Date()))
        do { try JSONEncoder().encode(value).write(to: AppStoragePaths.widget, options: .atomic); WidgetCenter.shared.reloadTimelines(ofKind: "YubaiBudget") } catch { /* The main ledger remains the source of truth. */ }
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

import Foundation

final class DateFormats: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: DateFormatter] = [:]
    func string(_ date: Date, format: String) -> String {
        lock.lock(); defer { lock.unlock() }
        let formatter: DateFormatter
        if let cached = values[format] { formatter = cached }
        else {
            formatter = DateFormatter(); formatter.locale = Locale(identifier: "zh_CN"); formatter.timeZone = BookCalendar.calendar.timeZone; formatter.dateFormat = format
            values[format] = formatter
        }
        return formatter.string(from: date)
    }
}

public struct CategoryTotal: Identifiable, Equatable, Sendable {
    public let category: LedgerCategory
    public let amount: Int64
    public var id: String { category.id }
}
public struct DailyExpense: Identifiable, Equatable, Sendable {
    public let day: Int
    public let amount: Double
    public var id: Int { day }
}

/// Build after data/selection changes, away from SwiftUI's rendering path.
public struct LedgerPresentation: Equatable, Sendable {
    public let recentEntries: [Entry]
    public let monthEntries: [Entry]
    public let summary: BudgetSummary
    public let currentSummaries: [String: BudgetSummary]
    public let categoryTotals: [CategoryTotal]
    public let dailyExpenses: [DailyExpense]
    public let expenseTotal: Int64
    public init(snapshot: BookkeepingSnapshot?, ledgerID: String, month: Date, now: Date = Date()) {
        let entries = snapshot?.entries ?? []
        recentEntries = EntryTimeline.recent(entries, ledgerID: ledgerID)
        let start = BookCalendar.monthStart(month), end = BookCalendar.monthEnd(month)
        let monthly = recentEntries.filter { $0.paidAt >= start && $0.paidAt < end }
        monthEntries = monthly
        let monthKey = BookCalendar.monthKey(month), currentKey = BookCalendar.monthKey(now)
        let ledger = snapshot?.ledgers.first { $0.id == ledgerID }
        let override = snapshot?.budgets.first { $0.ledgerID == ledgerID && $0.month == monthKey }?.amount
        summary = BudgetSummary(ledgerID: ledgerID, budget: override ?? ledger?.monthlyBudget, entries: monthly, date: monthKey == currentKey ? now : month)
        let grouped = Dictionary(grouping: entries, by: \.ledgerID)
        currentSummaries = Dictionary(uniqueKeysWithValues: (snapshot?.ledgers ?? []).map { book in
            let budget = snapshot?.budgets.first { $0.ledgerID == book.id && $0.month == currentKey }?.amount ?? book.monthlyBudget
            return (book.id, BudgetSummary(ledgerID: book.id, budget: budget, entries: grouped[book.id] ?? [], date: now))
        })
        var amounts: [String: Int64] = [:], days: [Int: Int64] = [:], total: Int64 = 0
        for entry in monthly where entry.kind == .expense {
            amounts[entry.categoryID, default: 0] += entry.amount
            days[BookCalendar.calendar.component(.day, from: entry.paidAt), default: 0] += entry.amount
            total += entry.amount
        }
        expenseTotal = total
        categoryTotals = (snapshot?.categories ?? []).compactMap { category in
            guard let amount = amounts[category.id], amount > 0 else { return nil }
            return CategoryTotal(category: category, amount: amount)
        }.sorted { $0.amount == $1.amount ? $0.id < $1.id : $0.amount > $1.amount }
        dailyExpenses = (1...BookCalendar.calendar.range(of: .day, in: .month, for: month)!.count).map { DailyExpense(day: $0, amount: Double(days[$0] ?? 0) / 100) }
    }
}

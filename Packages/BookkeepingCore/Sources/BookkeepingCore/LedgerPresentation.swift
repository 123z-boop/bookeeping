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

public struct EntryDayGroup: Identifiable, Equatable, Sendable {
    public let date: Date
    public let entries: [Entry]
    public let id: String
    public let title: String
    public init(date: Date, entries: [Entry]) {
        self.date = date; self.entries = entries
        id = BookCalendar.format(date, "yyyy-MM-dd")
        title = BookCalendar.format(date, "yyyy年M月d日") + "消费"
    }
}

public enum EntryDayOrder: Sendable { case newestDateFirst, preserveInput }

extension EntryTimeline {
    /// Uses the payment day in Beijing time. The input may instead be ranked by recency or relevance.
    public static func groupedByDay(_ entries: [Entry], order: EntryDayOrder = .newestDateFirst) -> [EntryDayGroup] {
        var buckets: [Date: [Entry]] = [:], days: [Date] = []
        for entry in entries {
            let day = BookCalendar.calendar.startOfDay(for: entry.paidAt)
            if buckets[day] == nil { days.append(day) }
            buckets[day, default: []].append(entry)
        }
        if case .newestDateFirst = order { days.sort(by: >) }
        return days.map { day in
            var values = buckets[day]!
            if case .newestDateFirst = order {
                values.sort { $0.paidAt == $1.paidAt ? ($0.createdAt == $1.createdAt ? $0.id < $1.id : $0.createdAt > $1.createdAt) : $0.paidAt > $1.paidAt }
            }
            return EntryDayGroup(date: day, entries: values)
        }
    }
}

/// Build after data/selection changes, away from SwiftUI's rendering path.
public struct LedgerPresentation: Equatable, Sendable {
    public let recentEntries: [Entry]
    public let monthDayGroups: [EntryDayGroup]
    public let dayGroups: [EntryDayGroup]
    public let monthEntries: [Entry]
    public let summary: BudgetSummary
    public let currentSummaries: [String: BudgetSummary]
    public let categoryTotals: [CategoryTotal]
    public let categoryNet: [String: Int64]
    public let categoryBudgets: [CategoryBudgetBalance]
    public let dailyExpenses: [DailyExpense]
    public let expenseTotal: Int64
    public init(snapshot: BookkeepingSnapshot?, ledgerID: String, month: Date, now: Date = Date()) {
        let entries = snapshot?.entries ?? []
        recentEntries = EntryTimeline.recent(entries, ledgerID: ledgerID)
        dayGroups = EntryTimeline.groupedByDay(recentEntries)
        let start = BookCalendar.monthStart(month), end = BookCalendar.monthEnd(month)
        // Reuse the sorted payment days so overview, counts and totals have the same scope.
        monthDayGroups = dayGroups.filter { $0.date >= start && $0.date < end }
        let monthly = monthDayGroups.flatMap(\.entries)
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
        // Keep the expense chart gross. Each budget reads the same net amounts independently.
        var net = amounts
        for entry in monthly where entry.kind == .refund {
            net[entry.categoryID, default: 0] -= entry.amount
        }
        categoryNet = net
        categoryBudgets = (snapshot?.categoryPlans ?? []).filter { $0.ledgerID == ledgerID }.compactMap {
            CategoryBudgetBalance(plan: $0, month: monthKey, amounts: net)
        }
        categoryTotals = (snapshot?.categories ?? []).compactMap { category in
            guard let amount = amounts[category.id], amount > 0 else { return nil }
            return CategoryTotal(category: category, amount: amount)
        }.sorted { $0.amount == $1.amount ? $0.id < $1.id : $0.amount > $1.amount }
        dailyExpenses = (1...BookCalendar.calendar.range(of: .day, in: .month, for: month)!.count).map { DailyExpense(day: $0, amount: Double(days[$0] ?? 0) / 100) }
    }
}

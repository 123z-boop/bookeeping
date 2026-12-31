import Foundation

public enum EntryKind: String, Codable, CaseIterable, Sendable {
    case expense, income, refund, transfer
    public var title: String {
        switch self { case .expense: return "支出"; case .income: return "收入"; case .refund: return "退款"; case .transfer: return "转账" }
    }
}

public struct LedgerCategory: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var symbol: String
    public var tint: String
    public init(id: String = UUID().uuidString, name: String, symbol: String = "square.grid.2x2", tint: String = "sage") {
        self.id = id; self.name = name; self.symbol = symbol; self.tint = tint
    }
    public static let defaults: [LedgerCategory] = [
        .init(id: "breakfast", name: "早饭", symbol: "sunrise", tint: "amber"),
        .init(id: "lunch", name: "午饭", symbol: "sun.max", tint: "amber"),
        .init(id: "dinner", name: "晚饭", symbol: "moon", tint: "amber"),
        .init(id: "latenight", name: "夜宵", symbol: "moon.stars", tint: "amber"),
        .init(id: "snacks", name: "零食饮品", symbol: "cup.and.saucer", tint: "rose"),
        .init(id: "daily", name: "日用购物", symbol: "bag", tint: "sage"),
        .init(id: "transport", name: "交通出行", symbol: "tram", tint: "blue"),
        .init(id: "fun", name: "休闲娱乐", symbol: "sparkles", tint: "lavender"),
        .init(id: "health", name: "医疗健康", symbol: "cross.case", tint: "rose"),
        .init(id: "housing", name: "居住缴费", symbol: "house", tint: "blue"),
        .init(id: "education", name: "学习成长", symbol: "book", tint: "lavender"),
        .init(id: "other", name: "其他", symbol: "ellipsis", tint: "sage")
    ]
}

public struct Ledger: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var symbol: String
    public var monthlyBudget: Int64?
    public var archived: Bool
    public var createdAt: Date
    public init(id: String = UUID().uuidString, name: String, symbol: String = "book.closed", monthlyBudget: Int64? = nil, archived: Bool = false, createdAt: Date = Date()) {
        self.id = id; self.name = name; self.symbol = symbol; self.monthlyBudget = monthlyBudget; self.archived = archived; self.createdAt = createdAt
    }
}

public struct Entry: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var ledgerID: String
    public var kind: EntryKind
    public var amount: Int64
    public var paidAt: Date
    public var title: String
    public var merchant: String
    public var categoryID: String
    public var channel: String
    public var paymentMethod: String
    public var note: String
    public var originalText: String
    public var transactionID: String
    public var sourceDraftID: String?
    public var createdAt: Date
    public init(id: String = UUID().uuidString, ledgerID: String, kind: EntryKind = .expense, amount: Int64, paidAt: Date = Date(), title: String = "", merchant: String = "", categoryID: String = "other", channel: String = "其他", paymentMethod: String = "", note: String = "", originalText: String = "", transactionID: String = "", sourceDraftID: String? = nil, createdAt: Date = Date()) {
        self.id = id; self.ledgerID = ledgerID; self.kind = kind; self.amount = amount; self.paidAt = paidAt; self.title = title; self.merchant = merchant; self.categoryID = categoryID; self.channel = channel; self.paymentMethod = paymentMethod; self.note = note; self.originalText = originalText; self.transactionID = transactionID; self.sourceDraftID = sourceDraftID; self.createdAt = createdAt
    }
    public var displayTitle: String { !title.isEmpty ? title : (!merchant.isEmpty ? merchant : kind.title) }
}

public struct Draft: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var entry: Entry
    public var imageFilename: String?
    public var needsRecognition: Bool
    public var warnings: [String]
    public var createdAt: Date
    public var editedFields: [String]?
    public init(id: String = UUID().uuidString, entry: Entry, imageFilename: String? = nil, needsRecognition: Bool = false, warnings: [String] = [], createdAt: Date = Date(), editedFields: [String]? = nil) {
        self.id = id; self.entry = entry; self.imageFilename = imageFilename; self.needsRecognition = needsRecognition; self.warnings = warnings; self.createdAt = createdAt; self.editedFields = editedFields
    }
}

public enum EntryTimeline {
    public static func recent(_ entries: [Entry], ledgerID: String) -> [Entry] {
        entries.filter { $0.ledgerID == ledgerID }.sorted { $0.createdAt == $1.createdAt ? $0.id < $1.id : $0.createdAt > $1.createdAt }
    }
}

public struct MonthBudget: Codable, Equatable, Sendable {
    public var ledgerID: String
    public var month: String
    public var amount: Int64
    public init(ledgerID: String, month: String, amount: Int64) { self.ledgerID = ledgerID; self.month = month; self.amount = amount }
}

public struct BookkeepingSnapshot: Equatable, Sendable {
    public var ledgers: [Ledger]
    public var entries: [Entry]
    public var categories: [LedgerCategory]
    public var drafts: [Draft]
    public var budgets: [MonthBudget]
    public var defaultLedgerID: String
    public var categoryPlans: [CategoryBudgetPlan] = []
}

public struct WidgetSnapshot: Codable, Equatable, Sendable {
    public var ledgerName: String
    public var ledgerID: String
    public var budget: Int64?
    public var recurringBudget: Int64?
    public var spent: Int64
    public var remaining: Int64?
    public var latestTitle: String?
    public var latestAmount: Int64?
    public var month: String
    public var updatedAt: Date
    public init(ledgerName: String, ledgerID: String, budget: Int64?, recurringBudget: Int64? = nil, spent: Int64, remaining: Int64?, latestTitle: String?, latestAmount: Int64?, month: String, updatedAt: Date = Date()) {
        self.ledgerName = ledgerName; self.ledgerID = ledgerID; self.budget = budget; self.recurringBudget = recurringBudget; self.spent = spent; self.remaining = remaining; self.latestTitle = latestTitle; self.latestAmount = latestAmount; self.month = month; self.updatedAt = updatedAt
    }
    public static var empty: WidgetSnapshot { .init(ledgerName: "日常生活", ledgerID: "", budget: nil, spent: 0, remaining: nil, latestTitle: nil, latestAmount: nil, month: BookCalendar.monthKey(Date())) }
}

public enum Money {
    public static let maximum: Int64 = 99_999_999_999
    public static func parse(_ text: String) -> Int64? {
        let normalized = text.replacingOccurrences(of: "，", with: "").replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "￥", with: "").replacingOccurrences(of: "¥", with: "").replacingOccurrences(of: "元", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.range(of: #"^\d{1,9}(\.\d{1,2})?$"#, options: .regularExpression) != nil,
              let value = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        let cents = NSDecimalNumber(decimal: value * 100).int64Value
        return cents <= maximum ? cents : nil
    }
    public static func text(_ cents: Int64) -> String {
        let negative = cents < 0 ? "−" : ""
        let value = cents.magnitude
        return "\(negative)\(value / 100).\(String(format: "%02llu", value % 100))"
    }
    public static func currency(_ cents: Int64) -> String { "¥" + text(cents) }
}

public enum BookCalendar {
    public static let calendar: Calendar = { var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!; calendar.locale = Locale(identifier: "zh_CN"); return calendar }()
    private static let formats = DateFormats()
    public static func monthKey(_ date: Date) -> String { let parts = calendar.dateComponents([.year, .month], from: date); return String(format: "%04d-%02d", parts.year!, parts.month!) }
    public static func monthStart(_ date: Date) -> Date { calendar.dateInterval(of: .month, for: date)!.start }
    public static func monthEnd(_ date: Date) -> Date { calendar.dateInterval(of: .month, for: date)!.end }
    public static func daysRemaining(_ date: Date) -> Int { calendar.range(of: .day, in: .month, for: date)!.count - calendar.component(.day, from: date) + 1 }
    public static func date(_ string: String, format: String = "yyyy-MM-dd HH:mm:ss") -> Date? {
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = calendar.timeZone; formatter.dateFormat = format; formatter.isLenient = false; return formatter.date(from: string)
    }
    public static func format(_ date: Date, _ format: String = "MM月dd日 HH:mm") -> String {
        formats.string(date, format: format)
    }
}

public struct BudgetSummary: Equatable, Sendable {
    public let budget: Int64?
    public let spent: Int64
    public let income: Int64
    public let remaining: Int64?
    public let dailyAvailable: Int64?
    public let daysRemaining: Int
    public init(ledgerID: String, budget: Int64?, entries: [Entry], date: Date) {
        let start = BookCalendar.monthStart(date), end = BookCalendar.monthEnd(date)
        let monthly = entries.filter { $0.ledgerID == ledgerID && $0.paidAt >= start && $0.paidAt < end }
        let totalSpent = monthly.reduce(Int64(0)) { total, entry in total + (entry.kind == .expense ? entry.amount : entry.kind == .refund ? -entry.amount : 0) }
        spent = totalSpent
        income = monthly.filter { $0.kind == .income }.reduce(0) { $0 + $1.amount }
        let remainingValue = budget.map { $0 - totalSpent }
        let days = BookCalendar.daysRemaining(date)
        self.budget = budget; remaining = remainingValue; daysRemaining = days
        dailyAvailable = remainingValue.map { max(0, $0) / Int64(days) }
    }
}

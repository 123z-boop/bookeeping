import Foundation
import NaturalLanguage

public struct SearchResult: Identifiable, Sendable {
    public var entry: Entry
    public var reasons: [String]
    public var score: Int
    public var id: String { entry.id }
}

public enum LocalSearch {
    public static func search(_ query: String, entries: [Entry], categories: [LedgerCategory], now: Date = Date()) -> [SearchResult] {
        let clean = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if clean.isEmpty { return entries.sorted { $0.paidAt > $1.paidAt }.map { .init(entry: $0, reasons: [], score: 0) } }
        let calendar = BookCalendar.calendar
        var start: Date?, end: Date?, timeReason: String?
        var remaining = clean
        let dateFilters: [(String, () -> (Date, Date))] = [
            ("上个月", { let date = calendar.date(byAdding: .month, value: -1, to: now)!; return (BookCalendar.monthStart(date), BookCalendar.monthEnd(date)) }),
            ("上月", { let date = calendar.date(byAdding: .month, value: -1, to: now)!; return (BookCalendar.monthStart(date), BookCalendar.monthEnd(date)) }),
            ("这个月", { (BookCalendar.monthStart(now), BookCalendar.monthEnd(now)) }),
            ("本月", { (BookCalendar.monthStart(now), BookCalendar.monthEnd(now)) }),
            ("昨天", { let date = calendar.date(byAdding: .day, value: -1, to: now)!; return (calendar.startOfDay(for: date), calendar.startOfDay(for: now)) }),
            ("今天", { (calendar.startOfDay(for: now), calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!) }),
            ("最近", { (calendar.date(byAdding: .day, value: -30, to: now)!, now.addingTimeInterval(1)) }),
            ("上周", { var weekly = calendar; weekly.firstWeekday = 2; let date = weekly.date(byAdding: .weekOfYear, value: -1, to: now)!; let interval = weekly.dateInterval(of: .weekOfYear, for: date)!; return (interval.start, interval.end) })
        ]
        for (word, interval) in dateFilters where remaining.contains(word) { (start, end) = interval(); timeReason = word; remaining = remaining.replacingOccurrences(of: word, with: " "); break }
        var minimum: Int64?, maximum: Int64?, amountReason: String?
        if let chineseRegex = try? NSRegularExpression(pattern: "[零〇一二两三四五六七八九十百千]+(?=[块元])") {
            let found = chineseRegex.matches(in: remaining, range: NSRange(remaining.startIndex..., in: remaining))
            for match in found.reversed() {
                if let range = Range(match.range, in: remaining), let value = chineseNumber(String(remaining[range])) { remaining.replaceSubrange(range, with: String(value)) }
            }
        }
        let amountPattern = #"(\d+(?:\.\d{1,2})?)\s*(元|块)(左右|附近|以内|以下|以上)?"#
        if let regex = try? NSRegularExpression(pattern: amountPattern), let match = regex.firstMatch(in: remaining, range: NSRange(remaining.startIndex..., in: remaining)), let fullRange = Range(match.range, in: remaining), let numberRange = Range(match.range(at: 1), in: remaining), let cents = Money.parse(String(remaining[numberRange])) {
            let text = String(remaining[fullRange]); amountReason = text
            if text.contains("左右") || text.contains("附近") { minimum = max(0, cents * 8 / 10); maximum = cents * 12 / 10 }
            else if text.contains("以内") || text.contains("以下") { maximum = cents }
            else if text.contains("以上") { minimum = cents }
            else { minimum = cents; maximum = cents }
            remaining.removeSubrange(fullRange)
        }
        let groups: [(words: [String], terms: [String], categoryIDs: Set<String>)] = [
            (["买水", "喝水", "饮用水", "桶装水", "矿泉水"], ["桶装水", "饮用水", "矿泉水", "瓶装水", "买水"], []),
            (["吃饭", "餐饮", "饭钱", "三餐"], ["餐厅", "餐馆", "食堂", "吃饭"], ["breakfast", "lunch", "dinner", "latenight"]),
            (["早餐", "早饭", "早上吃的"], ["早餐", "早饭"], ["breakfast"]),
            (["午餐", "午饭", "中饭", "中午吃的"], ["午餐", "午饭", "中饭"], ["lunch"]),
            (["晚餐", "晚饭", "晚上吃的"], ["晚餐", "晚饭"], ["dinner"]),
            (["外卖", "点餐"], ["美团", "饿了么", "外卖", "点餐"], []),
            (["喝的", "饮料", "饮品"], ["饮料", "饮品", "奶茶", "咖啡", "果茶", "桶装水", "矿泉水"], ["snacks"]),
            (["出行", "车费", "交通"], ["打车", "地铁", "公交", "滴滴", "高铁", "停车"], ["transport"]),
            (["娱乐", "玩的"], ["电影", "游戏", "门票", "娱乐"], ["fun"])
        ]
        var selected: [(terms: [String], ids: Set<String>, reason: String)] = []
        for group in groups {
            if let word = group.words.first(where: { remaining.contains($0) }) {
                selected.append((group.terms, group.categoryIDs, word))
                for word in group.words { remaining = remaining.replacingOccurrences(of: word, with: " ") }
            }
        }
        for filler in ["那笔", "那家", "帮我找", "找一下", "我", "花了", "消费", "账单", "记录", "的", "买了", "有关", "查找", "搜索"] { remaining = remaining.replacingOccurrences(of: filler, with: " ") }
        let tokenizer = NLTokenizer(unit: .word); tokenizer.string = remaining
        var tokens: [String] = []
        tokenizer.enumerateTokens(in: remaining.startIndex..<remaining.endIndex) { range, _ in let token = String(remaining[range]).trimmingCharacters(in: .whitespacesAndNewlines); if !token.isEmpty { tokens.append(token) }; return true }
        let categoryNames = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0.name) })
        return entries.compactMap { entry -> SearchResult? in
            if let start, entry.paidAt < start { return nil }; if let end, entry.paidAt >= end { return nil }
            if let minimum, entry.amount < minimum { return nil }; if let maximum, entry.amount > maximum { return nil }
            let text = [entry.title, entry.merchant, entry.note, entry.originalText, entry.channel, entry.paymentMethod, categoryNames[entry.categoryID] ?? ""].joined(separator: " ").lowercased()
            var reasons: [String] = []; var score = 0
            for group in selected {
                guard group.ids.contains(entry.categoryID) || group.terms.contains(where: { text.contains($0) }) else { return nil }
                reasons.append(group.reason); score += 5
            }
            for token in tokens {
                guard text.contains(token) else { return nil }
                score += entry.displayTitle.lowercased().contains(token) ? 10 : 2
            }
            if !tokens.isEmpty { reasons.append("用途 / 商户 / 备注") }
            if let timeReason { reasons.append(timeReason) }; if let amountReason { reasons.append(amountReason) }
            return .init(entry: entry, reasons: reasons, score: score)
        }.sorted { $0.score == $1.score ? $0.entry.paidAt > $1.entry.paidAt : $0.score > $1.score }
    }
    private static func chineseNumber(_ text: String) -> Int? {
        let digits: [Character: Int] = ["零": 0, "〇": 0, "一": 1, "二": 2, "两": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9]
        let units: [Character: Int] = ["十": 10, "百": 100, "千": 1000]
        var total = 0; var current = 0
        for character in text {
            if let value = digits[character] { current = value }
            else if let unit = units[character] { total += max(1, current) * unit; current = 0 }
            else { return nil }
        }
        return total + current
    }
}

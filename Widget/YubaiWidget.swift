import SwiftUI
import WidgetKit
import BookkeepingCore

private struct BudgetTimelineEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

private struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> BudgetTimelineEntry { .init(date: Date(), snapshot: .empty) }
    func getSnapshot(in context: Context, completion: @escaping (BudgetTimelineEntry) -> Void) { completion(.init(date: Date(), snapshot: read())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<BudgetTimelineEntry>) -> Void) {
        let snapshot = read(); let now = Date(); var entries = [BudgetTimelineEntry(date: now, snapshot: snapshot)]
        for day in 1...3 {
            if let date = BookCalendar.calendar.date(byAdding: .day, value: day, to: BookCalendar.calendar.startOfDay(for: now)) { entries.append(.init(date: date, snapshot: snapshot)) }
        }
        completion(Timeline(entries: entries, policy: .after(BookCalendar.calendar.date(byAdding: .day, value: 1, to: now)!)))
    }
    private func read() -> WidgetSnapshot {
        guard let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.zboop.yubai"), let data = try? Data(contentsOf: root.appendingPathComponent("Yubai/widget.json")), let value = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else { return .empty }
        return value
    }
}

private struct BudgetWidgetView: View {
    let entry: BudgetTimelineEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme
    private let sage = Color(red: 0.35, green: 0.47, blue: 0.38)
    private var isCurrentMonth: Bool { entry.snapshot.month == BookCalendar.monthKey(entry.date) }
    private var remaining: Int64? { isCurrentMonth ? entry.snapshot.remaining : entry.snapshot.recurringBudget }
    private var spent: Int64 { isCurrentMonth ? entry.snapshot.spent : 0 }
    private var daily: Int64? { remaining.map { max(0, $0) / Int64(BookCalendar.daysRemaining(entry.date)) } }
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack { Label("余白", systemImage: "leaf").font(.system(size: 11, weight: .medium)); Spacer(); Text(entry.snapshot.ledgerName).font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1) }.foregroundStyle(sage)
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 7) { Text("日均还可花").font(.system(size: 10)).foregroundStyle(.secondary); Text(daily.map(Money.currency) ?? "未设置预算").font(.system(size: family == .systemSmall ? 25 : 29, weight: .light, design: .rounded)).minimumScaleFactor(0.55).lineLimit(1); Text("含今天 · 剩 \(BookCalendar.daysRemaining(entry.date)) 天").font(.system(size: 9)).foregroundStyle(.secondary) }
                if family == .systemMedium { Spacer(); VStack(alignment: .trailing, spacing: 8) { Text("本月支出").font(.system(size: 10)).foregroundStyle(.secondary); Text(Money.currency(spent)).font(.system(size: 20, weight: .medium, design: .rounded)); Text("剩余 " + (remaining.map(Money.currency) ?? "—")).font(.system(size: 10)).foregroundStyle(sage) } }
            }
            Spacer(minLength: 0)
            if family == .systemMedium, let title = entry.snapshot.latestTitle { HStack { Text("最近 · " + title).lineLimit(1); Spacer(); Text(entry.snapshot.latestAmount.map(Money.currency) ?? "") }.font(.system(size: 9)).foregroundStyle(.secondary) }
            else { Text(entry.snapshot.budget == nil ? "打开余白，开始记录" : "更新 " + BookCalendar.format(entry.snapshot.updatedAt, "HH:mm")).font(.system(size: 8)).foregroundStyle(.secondary) }
        }.padding(16).widgetURL(URL(string: "yubai://overview?ledger=\(entry.snapshot.ledgerID)"))
            .containerBackground(colorScheme == .dark ? Color(red: 0.1, green: 0.13, blue: 0.11) : Color(red: 0.97, green: 0.96, blue: 0.93), for: .widget)
    }
}

@main struct YubaiWidget: Widget {
    let kind = "YubaiBudget"
    var body: some WidgetConfiguration { StaticConfiguration(kind: kind, provider: Provider()) { entry in BudgetWidgetView(entry: entry) }.configurationDisplayName("余白预算").description("看看月度余额，以及今天还能从容花多少。").supportedFamilies([.systemSmall, .systemMedium]).contentMarginsDisabled() }
}

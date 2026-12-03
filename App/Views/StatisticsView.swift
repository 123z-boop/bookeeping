import SwiftUI
import Charts
import BookkeepingCore

struct StatisticsView: View {
    @EnvironmentObject private var model: AppModel
    private var expenses: [Entry] { model.monthEntries.filter { $0.kind == .expense } }
    private var totals: [(category: LedgerCategory, amount: Int64)] {
        var amounts: [String: Int64] = [:]
        for entry in expenses { amounts[entry.categoryID, default: 0] += entry.amount }
        return model.categories.map { ($0, amounts[$0.id] ?? 0) }.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }
    }
    private var daily: [(day: Int, amount: Double)] {
        let calendar = BookCalendar.calendar
        let count = calendar.range(of: .day, in: .month, for: model.month)!.count
        var amounts: [Int: Int64] = [:]
        for entry in expenses { amounts[calendar.component(.day, from: entry.paidAt), default: 0] += entry.amount }
        return (1...count).map { ($0, Double(amounts[$0] ?? 0) / 100) }
    }
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 22) {
            HStack { Text(model.selectedLedger?.name ?? "日常生活"); Spacer(); Text(BookCalendar.format(model.month, "yyyy年M月")) }.font(.caption).foregroundStyle(.secondary)
            PaperCard { HStack { VStack(alignment: .leading, spacing: 10) { Text("本月净支出").font(.caption).foregroundStyle(.secondary); Text(Money.currency(model.summary.spent)).font(.system(size: 30, weight: .light, design: .rounded)) }; Spacer(); VStack(alignment: .trailing, spacing: 10) { Text("记录笔数").font(.caption).foregroundStyle(.secondary); Text("\(model.monthEntries.count)").font(.system(size: 30, weight: .light, design: .rounded)) } } }
            SectionLabel(title: "花销的形状", caption: "支出分类")
            PaperCard {
                if totals.isEmpty { EmptyNote(symbol: "chart.pie", title: "日常正在慢慢成形", message: "记下消费后，就能看见各类花销的比例。") }
                else {
                    Chart(totals, id: \.category.id) { item in SectorMark(angle: .value("支出", Double(item.amount)), innerRadius: .ratio(0.73), angularInset: 3).cornerRadius(4).foregroundStyle(Palette.tint(item.category.tint)) }.frame(height: 190).chartLegend(.hidden).chartBackground { _ in VStack(spacing: 6) { Text("支出合计").font(.caption).foregroundStyle(.secondary); Text(Money.currency(expenses.reduce(0) { $0 + $1.amount })).font(.system(size: 22, weight: .medium, design: .rounded)) } }
                    VStack(spacing: 15) { ForEach(totals, id: \.category.id) { item in HStack { CategoryBadge(category: item.category, size: 30); Text(item.category.name).font(.subheadline); Spacer(); Text(Money.currency(item.amount)).font(.system(size: 14, weight: .medium, design: .rounded)).monospacedDigit() } } }.padding(.top, 14)
                }
            }
            SectionLabel(title: "每一天的节奏", caption: "每日支出 · 元")
            PaperCard { Chart(daily, id: \.day) { item in BarMark(x: .value("日期", item.day), y: .value("支出", item.amount)).foregroundStyle(Palette.sage.gradient).cornerRadius(3) }.frame(height: 160).chartXAxis { AxisMarks(values: [1, 5, 10, 15, 20, 25, 30]) }.chartYAxis { AxisMarks(position: .leading) } }
            Text("退款从净支出中扣除；分类与每日图表展示原始支出，收入和转账不计入。")
                .font(.caption2).foregroundStyle(.secondary).lineSpacing(4)
        }.padding(22) }.background(Palette.paper).navigationTitle("生活账单")
    }
}

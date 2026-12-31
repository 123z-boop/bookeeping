import SwiftUI
import BookkeepingCore

struct CategoryBudgetContext: Identifiable {
    let id = UUID()
    let ledger: Ledger
    let month: Date
    let balance: CategoryBudgetBalance?
    let net: [String: Int64]
}

struct OverviewBudgetCard: View {
    @EnvironmentObject private var model: AppModel
    @State private var editing: CategoryBudgetContext?
    private var balances: [CategoryBudgetBalance] { model.presentation.categoryBudgets }
    private var daily: String {
        if BookCalendar.monthKey(model.month) == BookCalendar.monthKey(Date()) {
            guard let amount = model.summary.dailyAvailable else { return "总预算可在上方设置" }
            return "日均可花 \(Money.currency(amount)) · 含今天 \(model.summary.daysRemaining) 天"
        }
        let days = BookCalendar.calendar.range(of: .day, in: .month, for: model.month)!.count
        return "日均净支出 " + Money.currency(model.summary.spent / Int64(days))
    }
    private func open(_ balance: CategoryBudgetBalance?) {
        guard let ledger = model.selectedLedger else { return }
        editing = CategoryBudgetContext(ledger: ledger, month: model.month, balance: balance, net: model.presentation.categoryNet)
    }

    var body: some View {
        PaperCard(inset: 16) {
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("剩余额度").font(.caption).foregroundStyle(.secondary)
                        Text(model.summary.remaining.map(Money.currency) ?? "待设置")
                            .font(.system(size: 23, weight: .medium, design: .rounded))
                            .foregroundStyle((model.summary.remaining ?? 0) < 0 ? Color.red : Color.primary)
                            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.58)
                        Text(daily).font(.caption2).foregroundStyle(.secondary).minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 0)
                    Button { open(nil) } label: {
                        Label("分类预算", systemImage: "plus").font(.subheadline.weight(.medium))
                            .padding(.horizontal, 13).frame(minHeight: 44)
                            .foregroundStyle(Palette.sage).background(Palette.sage.opacity(0.1), in: Capsule())
                    }.buttonStyle(LiftButton()).accessibilityLabel("新建分类预算").accessibilityIdentifier("addCategoryBudget")
                }
                if !balances.isEmpty { budgetStrip }
            }
        }
        .sheet(item: $editing) { context in
            CategoryBudgetEditor(context: context).environmentObject(model)
        }
    }

    private var budgetStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(balances) { balance in
                        Button { open(balance) } label: {
                            BudgetTile(balance: balance)
                        }
                        .buttonStyle(LiftButton())
                        .accessibilityLabel(balance.budget.name)
                        .accessibilityValue((balance.remaining < 0 ? "超出 " : "剩余 ") + Money.currency(abs(balance.remaining)))
                        .accessibilityHint("点按修改分类预算")
                        .accessibilityIdentifier("categoryBudgetRow-" + balance.id)
                        .containerRelativeFrame(.horizontal) { width, _ in
                            if balances.count == 1 { return width }
                            return max(138, (width - (balances.count > 2 ? 32 : 10)) / 2)
                        }
                    }
                }.scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .onChange(of: balances.count) { old, new in
                if new > old, editing?.balance == nil, editing != nil, let last = balances.last {
                    proxy.scrollTo(last.id, anchor: .trailing)
                }
            }
        }
    }
}

private struct BudgetTile: View {
    let balance: CategoryBudgetBalance
    private var excess: Bool { balance.remaining < 0 }
    private var accent: Color { excess ? Palette.tint("rose") : Palette.sage }
    private var progress: Double { max(0, min(1, Double(balance.spent) / Double(balance.budget.amount))) }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 4) {
                Text(balance.budget.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(excess ? "超出" : "剩余").font(.caption2)
                Text(Money.currency(abs(balance.remaining))).font(.system(size: 19, weight: .semibold, design: .rounded))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.55)
            }.foregroundStyle(accent)
            ProgressView(value: progress).tint(accent)
            Text("净支出 \(Money.text(balance.spent)) / \(Money.text(balance.budget.amount))")
                .font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.65)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(accent.opacity(0.075), in: RoundedRectangle(cornerRadius: 16))
    }
}

import SwiftUI
import BookkeepingCore

struct LedgersView: View {
    @EnvironmentObject private var model: AppModel
    @State private var editing: Ledger?
    @State private var adding = false
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 18) {
            Text("不同的生活，分开记录。").font(.subheadline).foregroundStyle(.secondary).padding(.bottom, 6)
            ForEach(model.ledgers.sorted { !$0.archived && $1.archived }) { ledger in
                PaperCard {
                    VStack(alignment: .leading, spacing: 19) {
                        HStack { Image(systemName: ledger.symbol).font(.system(size: 23, weight: .light)).foregroundStyle(Palette.sage).frame(width: 44, height: 44).background(Palette.sage.opacity(0.09), in: RoundedRectangle(cornerRadius: 14)); VStack(alignment: .leading, spacing: 5) { Text(ledger.name).font(.headline); Text(ledger.archived ? "已归档" : ledger.id == model.snapshot?.defaultLedgerID ? "默认入账账本" : "独立统计与预算").font(.caption).foregroundStyle(.secondary) }; Spacer(); Button { editing = ledger } label: { Image(systemName: "ellipsis").frame(width: 38, height: 38) }.accessibilityLabel("编辑\(ledger.name)") }
                        let summary = model.summary(for: ledger)
                        HStack { VStack(alignment: .leading, spacing: 6) { Text("本月支出").font(.caption).foregroundStyle(.secondary); Text(Money.currency(summary.spent)).font(.system(size: 24, weight: .medium, design: .rounded)) }; Spacer(); VStack(alignment: .trailing, spacing: 6) { Text("剩余额度").font(.caption).foregroundStyle(.secondary); Text(summary.remaining.map(Money.currency) ?? "未设置预算").font(.system(size: 16, weight: .medium, design: .rounded)).foregroundStyle(Palette.sage) } }
                        if !ledger.archived {
                            HStack { Button("查看账目") { model.selectedLedgerID = ledger.id; model.month = Date(); model.tab = 0 }.font(.caption.weight(.semibold)); Spacer(); if ledger.id != model.snapshot?.defaultLedgerID { Button("设为默认") { Task { _ = await model.perform { try await $0.setDefaultLedger(ledger.id) } } }.font(.caption) } }
                        }
                    }
                }.opacity(ledger.archived ? 0.6 : 1)
            }
        }.padding(22) }.background(Palette.paper).navigationTitle("我的账本")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("创建账本") } }
            .sheet(isPresented: $adding) { LedgerEditor(ledger: nil).environmentObject(model) }
            .sheet(item: $editing) { ledger in LedgerEditor(ledger: ledger).environmentObject(model) }
    }
}

struct LedgerEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let ledger: Ledger?
    @State private var name = ""
    @State private var symbol = "book.closed"
    @State private var budget = ""
    @State private var archived = false
    @State private var issue: String?
    private let symbols = ["book.closed", "leaf", "house", "airplane", "heart", "graduationcap", "gift", "cup.and.saucer"]
    var body: some View {
        NavigationStack {
            Form {
                Section("账本名称") { TextField("例如：日常生活、旅行计划", text: $name).accessibilityIdentifier("ledgerName") }
                Section("图标") { LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4)) { ForEach(symbols, id: \.self) { item in Button { symbol = item } label: { Image(systemName: item).font(.title3).frame(maxWidth: .infinity).padding(13).background(symbol == item ? Palette.sage.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: 12)) }.buttonStyle(.plain) } } }
                Section { TextField("可选，每月预算金额", text: $budget).keyboardType(.decimalPad); if ledger != nil { Toggle("归档账本", isOn: $archived).disabled(ledger?.id == model.snapshot?.defaultLedgerID) } } header: { Text("月预算") } footer: { Text("各账本独立计算。新月份沿用预算设置，不结转余额；已单独设置的月份预算不受影响。") }
            }.scrollContentBackground(.hidden).background(Palette.paper).navigationTitle(ledger == nil ? "新建账本" : "编辑账本").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("保存") { Task { await save() } }.fontWeight(.semibold).disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) } }
                .onAppear { if let ledger { name = ledger.name; symbol = ledger.symbol; budget = ledger.monthlyBudget.map(Money.text) ?? ""; archived = ledger.archived } }
                .alert("无法保存", isPresented: Binding(get: { issue != nil }, set: { if !$0 { issue = nil } })) { Button("知道了") {} } message: { Text(issue ?? "") }
        }
    }
    private func save() async {
        var value = ledger ?? Ledger(name: name)
        value.name = name.trimmingCharacters(in: .whitespacesAndNewlines); value.symbol = symbol; value.archived = archived
        if budget.isEmpty { value.monthlyBudget = nil }
        else { guard let amount = Money.parse(budget), amount > 0 else { issue = "请输入有效的月预算金额。"; return }; value.monthlyBudget = amount }
        do { try await Persistence.repository().saveLedger(value); await model.refresh(); dismiss() } catch { issue = error.localizedDescription }
    }
}

struct BudgetEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var amount = ""
    @State private var recurring = true
    @State private var issue: String?
    var body: some View {
        NavigationStack {
            Form {
                Section { HStack { Text("账本"); Spacer(); Text(model.selectedLedger?.name ?? "").foregroundStyle(.secondary) }; HStack { Text("月份"); Spacer(); Text(BookCalendar.format(model.month, "yyyy年M月")).foregroundStyle(.secondary) } }
                Section { HStack { Text("¥").foregroundStyle(.secondary); TextField("输入本月预算", text: $amount).keyboardType(.decimalPad).font(.title2).accessibilityIdentifier("budgetAmount") }; Toggle("以后月份沿用这个额度", isOn: $recurring) } footer: { Text("剩余额度 = 月预算 − 本月支出 + 本月退款。日均额度按包含今天的剩余天数计算。") }
            }.scrollContentBackground(.hidden).background(Palette.paper).navigationTitle("设置月预算").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("保存") { Task { guard let value = Money.parse(amount), value > 0, let id = model.selectedLedger?.id else { issue = "请输入有效金额。"; return }; do { try await Persistence.repository().saveBudget(ledgerID: id, month: BookCalendar.monthKey(model.month), amount: value, recurring: recurring); await model.refresh(); dismiss() } catch { issue = error.localizedDescription } } }.fontWeight(.semibold) } }
                .onAppear { amount = model.summary.budget.map(Money.text) ?? "" }
                .alert("无法保存", isPresented: Binding(get: { issue != nil }, set: { if !$0 { issue = nil } })) { Button("知道了") {} } message: { Text(issue ?? "") }
        }.presentationDetents([.medium, .large])
    }
}

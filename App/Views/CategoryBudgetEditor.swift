import SwiftUI
import BookkeepingCore

struct CategoryBudgetEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Field?
    @State private var name: String
    @State private var amount: String
    @State private var selected: Set<String>
    @State private var recurring: Bool
    @State private var saving = false
    @State private var deleting = false
    @State private var issue: String?
    private enum Field: Hashable { case name, amount }
    let context: CategoryBudgetContext
    private var month: String { BookCalendar.monthKey(context.month) }
    private var monthLabel: String { BookCalendar.format(context.month, "yyyy年M月") }
    private var mealIDs: Set<String> {
        Set(["breakfast", "lunch", "dinner", "latenight"]).intersection(model.categories.map(\.id))
    }
    private var input: CategoryBudget {
        CategoryBudget(name: name, amount: Money.parse(amount) ?? 0, categoryIDs: selected)
    }
    private var valid: Bool { !input.name.isEmpty && input.amount > 0 && !selected.isEmpty }

    init(context: CategoryBudgetContext) {
        self.context = context
        let prior = context.balance
        _name = State(initialValue: prior?.budget.name ?? "")
        _amount = State(initialValue: prior.map { Money.text($0.budget.amount) } ?? "")
        _selected = State(initialValue: prior?.budget.categoryIDs ?? [])
        _recurring = State(initialValue: prior?.recurring ?? true)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Label(context.ledger.name, systemImage: context.ledger.symbol).lineLimit(1)
                        Spacer()
                        Text(monthLabel)
                    }.font(.subheadline).foregroundStyle(.secondary)
                    budgetFields
                    categorySelector
                    Text("同一分类可计入多项预算。账本总支出只计算一次。退款按退款月份和分类返还额度。")
                        .font(.caption).foregroundStyle(.secondary).lineSpacing(3)
                }.padding(.horizontal, 20).padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Palette.paper)
            .navigationTitle(context.balance == nil ? "新建分类预算" : "编辑分类预算")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.disabled(saving) }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if context.balance != nil {
                        Button { focused = nil; deleting = true } label: { Image(systemName: "trash") }
                            .foregroundStyle(.red).disabled(saving).accessibilityLabel("删除分类预算")
                            .accessibilityIdentifier("removeCategoryBudget")
                    }
                    Button("保存") { Task { await save() } }
                        .fontWeight(.semibold).disabled(!valid || saving).accessibilityIdentifier("saveCategoryBudget")
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") { focused = nil }.accessibilityIdentifier("budgetKeyboardDone")
                }
            }
            .confirmationDialog("删除「\(context.balance?.budget.name ?? "")」预算？", isPresented: $deleting, titleVisibility: .visible) {
                Button("仅删除这个月", role: .destructive) { Task { await remove(includingFuture: false) } }
                Button("删除这个月及以后", role: .destructive) { Task { await remove(includingFuture: true) } }
                Button("取消", role: .cancel) {}
            } message: { Text("所选月份为\(monthLabel)。已记的账单和其他预算将保留。") }
            .alert("无法更新预算", isPresented: Binding(get: { issue != nil }, set: { if !$0 { issue = nil } })) {
                Button("知道了") {}
            } message: { Text(issue ?? "") }
        }.interactiveDismissDisabled(saving)
    }

    private var budgetFields: some View {
        let net = input.netSpent(in: context.net)
        let left = input.amount - net
        return PaperCard(inset: 16) {
            VStack(alignment: .leading, spacing: 12) {
                TextField("预算名称，例如饮食、出行", text: $name)
                    .font(.headline).focused($focused, equals: .name).submitLabel(.next)
                    .onSubmit { focused = .amount }.accessibilityIdentifier("categoryBudgetName")
                Divider()
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("¥").font(.title3).foregroundStyle(.secondary)
                    TextField("每月额度", text: $amount).keyboardType(.decimalPad)
                        .font(.system(size: 28, weight: .medium, design: .rounded))
                        .focused($focused, equals: .amount).accessibilityIdentifier("categoryBudgetAmount")
                }
                HStack {
                    Text("净支出 " + Money.currency(net))
                    Spacer()
                    if input.amount > 0 {
                        Text((left < 0 ? "超出 " : "剩余 ") + Money.currency(abs(left)))
                            .foregroundStyle(left < 0 ? Palette.tint("rose") : Palette.sage).fontWeight(.semibold)
                    } else if !amount.isEmpty {
                        Text("请输入有效金额").foregroundStyle(.red)
                    }
                }.font(.caption).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                Picker("生效范围", selection: $recurring) {
                    Text("仅所选月").tag(false)
                    Text("从该月起每月").tag(true)
                }.pickerStyle(.segmented)
                Text(recurring ? "按月重置额度，保留之前月份和以后单独设置的预算。" : "只修改\(monthLabel)，其他月份保持原有设置。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
    private var categorySelector: some View {
        PaperCard(inset: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("计入分类").font(.subheadline.weight(.medium))
                    Text("\(selected.count) 项").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    if mealIDs.count == 4 {
                        Button("三餐和夜宵") {
                            focused = nil
                            selected = mealIDs
                            if input.name.isEmpty { name = "饮食" }
                        }.font(.caption.weight(.medium)).accessibilityIdentifier("selectMeals")
                    }
                    if !selected.isEmpty {
                        Button("清空") { selected.removeAll() }.font(.caption).foregroundStyle(.secondary)
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 8)], spacing: 8) {
                    ForEach(model.categories) { category in categoryButton(category) }
                }
            }
        }
    }
    private func categoryButton(_ category: LedgerCategory) -> some View {
        let active = selected.contains(category.id)
        let tint = Palette.tint(category.tint)
        let value = Money.currency(context.net[category.id, default: 0])
        return Button {
            focused = nil
            if active { selected.remove(category.id) } else { selected.insert(category.id) }
        } label: {
            VStack(spacing: 6) {
                HStack(spacing: 4) {
                    Image(systemName: active ? "checkmark.circle.fill" : category.symbol)
                    Text(category.name).lineLimit(1).minimumScaleFactor(0.7)
                }.font(.system(size: 13, weight: .medium))
                Text(value).font(.caption2).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
            }
            .padding(.horizontal, 4).frame(maxWidth: .infinity, minHeight: 56)
            .foregroundStyle(active ? Color.white : tint)
            .background(active ? tint : tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 13))
        }.buttonStyle(LiftButton()).accessibilityLabel(category.name).accessibilityValue(value)
            .accessibilityIdentifier("budgetOption-" + category.id)
            .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func save() async {
        guard valid, !saving else { return }
        saving = true
        defer { saving = false }
        do {
            try await Persistence.repository().saveCategoryBudget(id: context.balance?.id, ledgerID: context.ledger.id,
                                                                 month: month, budget: input, recurring: recurring)
            await model.refresh()
            dismiss()
        } catch { issue = error.localizedDescription }
    }
    private func remove(includingFuture: Bool) async {
        guard let prior = context.balance, !saving else { return }
        saving = true
        defer { saving = false }
        do {
            try await Persistence.repository().deleteCategoryBudget(id: prior.id, ledgerID: context.ledger.id,
                                                                   month: month, includingFuture: includingFuture)
            await model.refresh()
            dismiss()
        } catch { issue = error.localizedDescription }
    }
}

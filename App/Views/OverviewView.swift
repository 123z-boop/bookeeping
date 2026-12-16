import SwiftUI
import PhotosUI
import BookkeepingCore

struct OverviewView: View {
    @EnvironmentObject private var model: AppModel
    @State private var budgetSheet = false
    @State private var settingsSheet = false
    @State private var photo: PhotosPickerItem?
    var body: some View {
        VStack(spacing: 0) {
            heading.padding(.horizontal, 22).padding(.top, 8).padding(.bottom, 10)
            ScrollViewReader { proxy in
                List {
                    Section {
                        VStack(spacing: 18) {
                            monthPicker
                            spendingCard
                            dailyCard
                            quickActions
                            if !model.drafts.isEmpty {
                                Button { model.overviewPath.append(.drafts) } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: "tray").foregroundStyle(Palette.sage)
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text("还有 \(model.drafts.count) 笔草稿").font(.subheadline.weight(.medium))
                                            Text("继续补充，确认后保存").font(.caption).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                                    }.padding(16).background(Palette.card, in: RoundedRectangle(cornerRadius: 18))
                                }.buttonStyle(.plain).accessibilityIdentifier("openDrafts")
                            }
                        }
                    }.listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 0, trailing: 0)).listRowBackground(Color.clear).listRowSeparator(.hidden)
                    Section {
                        VStack(alignment: .leading, spacing: 7) {
                            HStack {
                                SectionLabel(title: "月度账单", caption: "\(model.monthEntries.count) 笔记录")
                                Button("所有月份") { model.overviewPath.append(.entries) }.font(.caption).buttonStyle(.borderless).accessibilityIdentifier("allEntries")
                            }
                            Text(BookCalendar.format(model.month, "yyyy年M月") + " · 左滑删除").font(.caption2).foregroundStyle(.secondary)
                        }.textCase(nil).padding(.bottom, 4)
                            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0)).listRowBackground(Color.clear).listRowSeparator(.hidden)
                    }
                    if model.monthEntries.isEmpty {
                        Section { EmptyNote(symbol: "leaf", title: "这个月还没有账单", message: "可以切换月份，或点击「记一笔」添加账单。").listRowBackground(Palette.card) }
                    } else {
                        EntryDaySections(groups: model.presentation.monthDayGroups, context: "overview")
                    }
                    Text("每一笔，都为更从容的生活。\n所有账目与识别均在本机处理。")
                        .font(.system(size: 11)).foregroundStyle(.secondary).lineSpacing(5).frame(maxWidth: .infinity).padding(.vertical, 12).listRowBackground(Color.clear).listRowSeparator(.hidden)
                }.listStyle(.insetGrouped).listSectionSpacing(16).contentMargins(.top, 0, for: .scrollContent).scrollContentBackground(.hidden).accessibilityIdentifier("overviewList")
                    .task(id: model.savedEntryID) {
                        guard let id = model.savedEntryID else { return }
                        proxy.scrollTo(id, anchor: .center)
                        model.savedEntryID = nil
                    }
            }
        }.background(Palette.paper.ignoresSafeArea()).navigationBarHidden(true)
            .sheet(isPresented: $budgetSheet) { BudgetEditor().environmentObject(model) }
            .sheet(isPresented: $settingsSheet) { NavigationStack { SettingsView() }.environmentObject(model) }
            .onChange(of: photo) { _, value in Task { do { if let data = try await value?.loadTransferable(type: Data.self) { await model.importImage(data) } } catch { model.error = error.localizedDescription }; photo = nil } }
    }
    private var heading: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) { HStack(spacing: 8) { Image(systemName: "leaf").foregroundStyle(Palette.sage).font(.system(size: 23, weight: .light)); Text("余白").font(.system(size: 31, weight: .semibold, design: .serif)).tracking(3) }; Text("把日子记清楚，把余地留给自己。").font(.system(size: 11)).foregroundStyle(.secondary) }
            Spacer()
            Button { settingsSheet = true } label: { Image(systemName: "slider.horizontal.3").font(.system(size: 17)).foregroundStyle(.primary).frame(width: 44, height: 44).background(Palette.card, in: Circle()) }.accessibilityLabel("设置")
        }
    }
    private var monthPicker: some View {
        HStack {
            Menu {
                ForEach(model.ledgers.filter { !$0.archived }) { ledger in Button { model.selectedLedgerID = ledger.id } label: { Label(ledger.name, systemImage: ledger.id == model.selectedLedgerID ? "checkmark.circle.fill" : ledger.symbol) } }
            } label: { HStack(spacing: 7) { Text(model.selectedLedger?.name ?? "日常生活").font(.system(size: 13, weight: .medium)); Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)) }.foregroundStyle(.primary) }
            Spacer()
            Button { shiftMonth(-1) } label: { Image(systemName: "chevron.left").font(.caption).frame(width: 30, height: 32) }.accessibilityLabel("上个月")
            Text(BookCalendar.format(model.month, "yyyy年M月")).font(.system(size: 12)).monospacedDigit()
            Button { shiftMonth(1) } label: { Image(systemName: "chevron.right").font(.caption).frame(width: 30, height: 32) }.accessibilityLabel("下个月")
        }.buttonStyle(.borderless).foregroundStyle(.secondary).padding(.top, 5)
    }
    private func shiftMonth(_ value: Int) { if let date = BookCalendar.calendar.date(byAdding: .month, value: value, to: model.month) { model.month = date } }
    private var spendingCard: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack { Text("本月净支出").font(.system(size: 13)).foregroundStyle(.white.opacity(0.72)); Spacer(); Image(systemName: "leaf.circle").font(.system(size: 26, weight: .ultraLight)).foregroundStyle(.white.opacity(0.65)) }
            HStack(alignment: .firstTextBaseline, spacing: 6) { Text("¥").font(.system(size: 22, weight: .light)); Text(Money.text(model.summary.spent)).font(.system(size: 46, weight: .light, design: .rounded)).minimumScaleFactor(0.6).lineLimit(1).monospacedDigit() }
            VStack(spacing: 11) {
                GeometryReader { geometry in ZStack(alignment: .leading) { Capsule().fill(.white.opacity(0.15)); Capsule().fill(Color(red: 0.79, green: 0.85, blue: 0.68)).frame(width: geometry.size.width * progress) } }.frame(height: 4)
                HStack { Text(model.summary.budget.map { "月预算 " + Money.currency($0) } ?? "设置预算，让每一天更有余地"); Spacer(); Button { budgetSheet = true } label: { Image(systemName: "square.and.pencil") }.accessibilityLabel("设置预算") }.font(.system(size: 11)).foregroundStyle(.white.opacity(0.78))
            }
        }.foregroundStyle(.white).padding(25).background(Color(red: 0.16, green: 0.23, blue: 0.19), in: RoundedRectangle(cornerRadius: 28))
    }
    private var progress: CGFloat { guard let budget = model.summary.budget, budget > 0 else { return 0 }; return CGFloat(min(1, max(0, Double(model.summary.spent) / Double(budget)))) }
    private var isCurrentMonth: Bool { BookCalendar.monthKey(model.month) == BookCalendar.monthKey(Date()) }
    private var daysInMonth: Int { BookCalendar.calendar.range(of: .day, in: .month, for: model.month)!.count }
    private var dailyTitle: String { isCurrentMonth ? "日均还可花" : "日均净支出" }
    private var dailyAmount: String { isCurrentMonth ? (model.summary.dailyAvailable.map(Money.currency) ?? "—") : Money.currency(model.summary.spent / Int64(daysInMonth)) }
    private var dailyCaption: String { isCurrentMonth ? "含今天，还剩 \(model.summary.daysRemaining) 天" : "按该月全部 \(daysInMonth) 天计算" }
    private var dailyCard: some View {
        PaperCard {
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 10) { Label("剩余额度", systemImage: "circle.dotted").font(.system(size: 11)).foregroundStyle(.secondary); Text(model.summary.remaining.map(Money.currency) ?? "待设置").font(.system(size: 25, weight: .medium, design: .rounded)).minimumScaleFactor(0.6).lineLimit(1); Text((model.summary.remaining ?? 0) < 0 ? "本月已超出预算" : "给未来留一点空间").font(.system(size: 10)).foregroundStyle((model.summary.remaining ?? 0) < 0 ? .red : .secondary) }
                Spacer(minLength: 0)
                Rectangle().fill(.primary.opacity(0.07)).frame(width: 1, height: 74)
                VStack(alignment: .leading, spacing: 10) { Label(dailyTitle, systemImage: "sun.horizon").font(.system(size: 11)).foregroundStyle(.secondary); Text(dailyAmount).font(.system(size: 25, weight: .medium, design: .rounded)).foregroundStyle(Palette.sage).minimumScaleFactor(0.6).lineLimit(1); Text(dailyCaption).font(.system(size: 10)).foregroundStyle(.secondary) }
            }
        }
    }
    private var quickActions: some View {
        HStack(spacing: 10) {
            Button { Task { await model.newEntry() } } label: { actionLabel("记一笔", "plus", prominent: true) }.accessibilityIdentifier("newEntry")
            PhotosPicker(selection: $photo, matching: .images) { actionLabel("识别截图", "viewfinder") }
            Button { model.overviewPath.append(.shortcut) } label: { actionLabel("控制中心", "switch.2") }.accessibilityIdentifier("shortcutGuide")
        }.buttonStyle(LiftButton())
    }
    private func actionLabel(_ text: String, _ symbol: String, prominent: Bool = false) -> some View {
        VStack(spacing: 9) { Image(systemName: symbol).font(.system(size: 20, weight: .medium)); Text(text).font(.system(size: 11, weight: .medium)) }.frame(maxWidth: .infinity).padding(.vertical, 19).foregroundStyle(prominent ? Color.white : .primary).background(prominent ? Palette.sage : Palette.card, in: RoundedRectangle(cornerRadius: 20))
    }
}

struct EntriesListView: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        List { EntryDaySections(groups: model.presentation.dayGroups, context: "entries") }
            .listStyle(.insetGrouped).scrollContentBackground(.hidden).background(Palette.paper).navigationTitle("全部账目").toolbar(.visible, for: .navigationBar).accessibilityIdentifier("entriesList")
            .overlay { if model.presentation.dayGroups.isEmpty { EmptyNote(symbol: "tray", title: "还没有记录", message: "保存一笔账目后，它会出现在这里。") } }
    }
}

struct DraftsView: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        List {
            ForEach(model.drafts) { draft in
                Button { Task { await model.openDraft(draft.id) } } label: {
                    HStack(spacing: 12) {
                        Image(systemName: draft.needsRecognition ? "viewfinder" : "doc.text").foregroundStyle(Palette.sage)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(draft.entry.displayTitle == draft.entry.kind.title ? "待补充的账单" : draft.entry.displayTitle).foregroundStyle(.primary)
                            Text(BookCalendar.format(draft.createdAt)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if model.openingDraftID == draft.id { ProgressView() }
                        else if draft.entry.amount > 0 { Text(Money.currency(draft.entry.amount)).foregroundStyle(.primary) }
                    }.contentShape(Rectangle()).padding(.vertical, 5)
                }.buttonStyle(.plain).accessibilityIdentifier("draftRow-" + draft.id).listRowBackground(Palette.card)
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button("丢弃", role: .destructive) { Task { await model.discard(draft) } }.tint(.red)
                    }
            }
        }.listStyle(.insetGrouped).scrollContentBackground(.hidden).background(Palette.paper).navigationTitle("保留的草稿").toolbar(.visible, for: .navigationBar)
            .overlay { if model.drafts.isEmpty { EmptyNote(symbol: "tray", title: "没有待处理的草稿", message: "关闭确认页后，草稿会保留在这里。") } }
    }
}

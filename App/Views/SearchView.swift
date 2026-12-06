import SwiftUI
import BookkeepingCore

struct SearchView: View {
    @EnvironmentObject private var model: AppModel
    @State private var query = ""
    @State private var allLedgers = true
    @State private var categoryFilter = ""
    @State private var channelFilter = ""
    @State private var results: [SearchResult] = []
    @State private var dayGroups: [EntryDayGroup] = []
    @State private var reasonsByID: [String: [String]] = [:]
    @State private var searching = false
    private var searchKey: String { query + "|" + String(allLedgers) + "|" + categoryFilter + "|" + channelFilter + "|" + String(model.revision) + "|" + model.selectedLedgerID }
    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 16) {
                    Text("记不清店名，也能找回那一笔。").font(.subheadline).foregroundStyle(.secondary)
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(Palette.sage)
                        TextField("例如：上个月吃饭、买水、二十块左右", text: $query).font(.system(size: 14)).submitLabel(.search).accessibilityIdentifier("searchField")
                        if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) } }
                    }.padding(16).background(Palette.card, in: RoundedRectangle(cornerRadius: 17))
                    filters
                    if query.isEmpty {
                        Text("试试这样搜").font(.caption).foregroundStyle(.secondary)
                        HStack { ForEach(["最近外卖", "买水", "本月交通"], id: \.self) { example in Button(example) { query = example }.font(.caption).padding(.horizontal, 13).padding(.vertical, 9).background(Palette.sage.opacity(0.08), in: Capsule()) } }.buttonStyle(.borderless)
                    }
                }
            }.listRowInsets(EdgeInsets(top: 10, leading: 0, bottom: 0, trailing: 0)).listRowBackground(Color.clear).listRowSeparator(.hidden)
            Section {
                SectionLabel(title: query.isEmpty ? "全部记录" : "找到 \(results.count) 笔", caption: "左滑删除").textCase(nil)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0)).listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            if searching || results.isEmpty { Section {
                if searching { ProgressView().frame(maxWidth: .infinity).padding().listRowBackground(Palette.card) }
                else if results.isEmpty { EmptyNote(symbol: "magnifyingglass", title: "还没找到这笔账", message: "换个用途、商户关键词，或放宽筛选范围。").listRowBackground(Palette.card) }
            } } else { EntryDaySections(groups: dayGroups, context: "search", reasonsByID: reasonsByID) }
        }.listStyle(.insetGrouped).listSectionSpacing(18).scrollDismissesKeyboard(.interactively).scrollContentBackground(.hidden).background(Palette.paper).navigationTitle("找一笔账").accessibilityIdentifier("searchList")
            .task(id: searchKey) { await search() }
    }
    private var filters: some View {
        HStack(spacing: 10) {
            Menu { Button("所有账本") { allLedgers = true }; Button("当前账本") { allLedgers = false } } label: { chip(allLedgers ? "所有账本" : "当前账本") }
            Menu { Button("所有分类") { categoryFilter = "" }; ForEach(model.categories) { category in Button(category.name) { categoryFilter = category.id } } } label: { chip(categoryFilter.isEmpty ? "所有分类" : model.category(categoryFilter).name) }
            Menu { Button("所有渠道") { channelFilter = "" }; ForEach(["微信", "支付宝", "云闪付", "Apple Pay", "现金", "其他"], id: \.self) { channel in Button(channel) { channelFilter = channel } } } label: { chip(channelFilter.isEmpty ? "所有渠道" : channelFilter) }
        }
    }
    private func chip(_ text: String) -> some View { HStack(spacing: 5) { Text(text); Image(systemName: "chevron.down").font(.system(size: 8)) }.font(.system(size: 11)).foregroundStyle(.secondary).padding(.horizontal, 11).padding(.vertical, 9).background(Palette.card, in: Capsule()) }
    private func search() async {
        searching = true
        do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
        let entries = model.entries, categories = model.categories, text = query
        let ledger = model.selectedLedger?.id, all = allLedgers, category = categoryFilter, channel = channelFilter
        let found = await Task.detached(priority: .userInitiated) {
            let filtered = entries.filter { (all || $0.ledgerID == ledger) && (category.isEmpty || $0.categoryID == category) && (channel.isEmpty || $0.channel == channel) }
            let matches = LocalSearch.search(text, entries: filtered, categories: categories)
            return (matches, EntryTimeline.groupedByDay(matches.map(\.entry), order: .preserveInput), Dictionary(uniqueKeysWithValues: matches.map { ($0.id, $0.reasons) }))
        }.value
        guard !Task.isCancelled else { return }; results = found.0; dayGroups = found.1; reasonsByID = found.2; searching = false
    }
}

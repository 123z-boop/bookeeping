import SwiftUI
import BookkeepingCore

struct SearchView: View {
    @EnvironmentObject private var model: AppModel
    @State private var query = ""
    @State private var allLedgers = true
    @State private var categoryFilter = ""
    @State private var channelFilter = ""
    @State private var results: [SearchResult] = []
    @State private var searching = false
    private var searchKey: String { query + "|" + String(allLedgers) + "|" + categoryFilter + "|" + channelFilter + "|" + String(model.entries.count) + "|" + String(model.entries.first?.amount ?? 0) + "|" + (model.entries.first?.title ?? "") }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("记不清店名，也能找回那一笔。").font(.subheadline).foregroundStyle(.secondary)
                HStack { Image(systemName: "magnifyingglass").foregroundStyle(Palette.sage); TextField("例如：上个月吃饭、买水、二十块左右", text: $query).font(.system(size: 14)).submitLabel(.search).accessibilityIdentifier("searchField"); if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) } } }.padding(16).background(Palette.card, in: RoundedRectangle(cornerRadius: 17))
                filters
                if query.isEmpty {
                    Text("试试这样搜").font(.caption).foregroundStyle(.secondary)
                    HStack { ForEach(["最近外卖", "买水", "本月交通"], id: \.self) { example in Button(example) { query = example }.font(.caption).padding(.horizontal, 13).padding(.vertical, 9).background(Palette.sage.opacity(0.08), in: Capsule()) } }
                }
                SectionLabel(title: query.isEmpty ? "全部记录" : "找到 \(results.count) 笔", caption: "本机搜索")
                if searching { ProgressView().frame(maxWidth: .infinity).padding() }
                else if results.isEmpty { PaperCard { EmptyNote(symbol: "magnifyingglass", title: "还没找到这笔账", message: "换个用途、商户关键词，或放宽筛选范围。") } }
                else { LazyVStack(spacing: 12) { ForEach(results) { result in Button { model.edit(result.entry) } label: { PaperCard { VStack(alignment: .leading, spacing: 5) { EntryRow(entry: result.entry, category: model.category(result.entry.categoryID), showDate: true); if !result.reasons.isEmpty { Text("匹配：" + result.reasons.joined(separator: " · ")).font(.system(size: 10)).foregroundStyle(Palette.sage).padding(.leading, 57) } } } }.buttonStyle(.plain) } } }
            }.padding(22)
        }.background(Palette.paper).navigationTitle("找一笔账")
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
        do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
        let filtered = model.entries.filter { (allLedgers || $0.ledgerID == model.selectedLedger?.id) && (categoryFilter.isEmpty || $0.categoryID == categoryFilter) && (channelFilter.isEmpty || $0.channel == channelFilter) }
        let categories = model.categories; let text = query
        let found = await Task.detached(priority: .userInitiated) { LocalSearch.search(text, entries: filtered, categories: categories) }.value
        guard !Task.isCancelled else { return }; results = found; searching = false
    }
}

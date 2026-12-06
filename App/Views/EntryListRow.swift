import SwiftUI
import BookkeepingCore

struct EntryListRow: View {
    @EnvironmentObject private var model: AppModel
    let entry: Entry
    var reasons: [String] = []
    var body: some View {
        Button { model.edit(entry) } label: {
            VStack(alignment: .leading, spacing: 5) {
                EntryRow(entry: entry, category: model.category(entry.categoryID), showDate: true)
                if !reasons.isEmpty { Text("匹配：" + reasons.joined(separator: " · ")).font(.caption2).foregroundStyle(Palette.sage).padding(.leading, 57) }
            }
        }.buttonStyle(.plain).accessibilityIdentifier("entryRow-" + entry.id)
            .listRowBackground(Palette.card)
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                Button(role: .destructive) { Task { await model.delete(entry) } } label: { Label("删除", systemImage: "trash") }.tint(.red)
            }
    }
}

struct EntryDaySections: View {
    let groups: [EntryDayGroup]
    let context: String
    var reasonsByID: [String: [String]] = [:]
    var body: some View {
        ForEach(groups) { group in
            Section {
                ForEach(group.entries) { entry in EntryListRow(entry: entry, reasons: reasonsByID[entry.id] ?? []) }
            } header: {
                Text(group.title).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.sage)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Palette.sage.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                    .frame(maxWidth: .infinity, alignment: .leading).textCase(nil)
                    .accessibilityIdentifier("dayHeader-" + context + "-" + group.id)
            }
        }
    }
}

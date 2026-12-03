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

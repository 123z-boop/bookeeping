import SwiftUI

@main struct YubaiApp: App {
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("appearance") private var appearance = "system"
    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(model).tint(Palette.sage)
                .preferredColorScheme(appearance == "dark" ? .dark : appearance == "light" ? .light : nil)
                .task { await model.bootstrap() }
                .onOpenURL { url in Task { await model.open(url) } }
                .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await model.refresh(); await model.consumePendingDraft() } } }
                .onReceive(NotificationCenter.default.publisher(for: DraftHandoff.notification)) { _ in Task { await model.consumePendingDraft() } }
                .fullScreenCover(item: $model.editor, onDismiss: { Task { await model.refresh() } }) { session in EntryEditor(session: session).id(session.id).environmentObject(model) }
                .alert("请留意", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) { Button("知道了") { model.error = nil } } message: { Text(model.error ?? "") }
                .tint(Palette.sage)
                .environment(\.locale, Locale(identifier: "zh_CN"))
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        TabView(selection: $model.tab) {
            NavigationStack { OverviewView() }.id(model.overviewRootID).tabItem { Label("总览", systemImage: "square.grid.2x2") }.tag(0)
            NavigationStack { LedgersView() }.tabItem { Label("账本", systemImage: "book.closed") }.tag(1)
            NavigationStack { SearchView() }.tabItem { Label("搜索", systemImage: "magnifyingglass") }.tag(2)
            NavigationStack { StatisticsView() }.tabItem { Label("统计", systemImage: "chart.bar.xaxis") }.tag(3)
        }.overlay { if model.loading { ProgressView("正在打开账本…").padding(28).background(Palette.card, in: RoundedRectangle(cornerRadius: 20)) } }
        .overlay(alignment: .top) { if let message = model.toast { Label(message, systemImage: "checkmark.circle.fill").font(.subheadline).padding(14).background(.regularMaterial, in: Capsule()).shadow(color: .black.opacity(0.08), radius: 10, y: 4).padding(.top, 8).allowsHitTesting(false) } }
    }
}

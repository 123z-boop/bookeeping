import SwiftUI
import UniformTypeIdentifiers
import BookkeepingCore

struct ExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json, .commaSeparatedText] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("appearance") private var appearance = "system"
    @State private var exportDocument = ExportDocument(data: Data())
    @State private var exportType: UTType = .json
    @State private var exportName = "余白备份"
    @State private var exporting = false
    @State private var importing = false
    @State private var restoreData: Data?
    @State private var confirmRestore = false
    var body: some View {
        List {
            Section { HStack(spacing: 15) { Image(systemName: "leaf.circle").font(.system(size: 43, weight: .ultraLight)).foregroundStyle(Palette.sage); VStack(alignment: .leading, spacing: 5) { Text("余白记账").font(.title3.weight(.semibold)); Text("把余地，留给生活。").font(.caption).foregroundStyle(.secondary) } }.padding(.vertical, 8) }.listRowBackground(Palette.card)
            Section("常用设置") {
                NavigationLink { ShortcutGuideView() } label: { Label("控制中心记账", systemImage: "switch.2") }
                NavigationLink { CategoriesView() } label: { Label("记账分类", systemImage: "square.grid.2x2") }
                NavigationLink { DraftRetentionSettingsView() } label: {
                    HStack { Label("草稿自动清理", systemImage: "clock.arrow.circlepath"); Spacer(); Text("\(model.draftRetentionDays) 天").foregroundStyle(.secondary) }
                }.accessibilityIdentifier("draftRetentionSettings")
                Picker(selection: $appearance) { Text("跟随系统").tag("system"); Text("浅色").tag("light"); Text("深色").tag("dark") } label: { Label("外观", systemImage: "circle.lefthalf.filled") }
            }.listRowBackground(Palette.card)
            Section {
                Button { Task { await export(backup: true) } } label: { Label("导出完整备份", systemImage: "externaldrive") }
                Button { Task { await export(backup: false) } } label: { Label("导出账目 CSV", systemImage: "tablecells") }
                Button { importing = true } label: { Label("从备份恢复", systemImage: "arrow.counterclockwise") }
            } header: { Text("数据由你保管") } footer: { Text("备份包含已保存账目、账本、分类和预算。截图和未保存草稿不包含在备份中。建议定期导出到你信任的位置。") }.listRowBackground(Palette.card)
            Section("桌面小组件") {
                Label("显示默认入账账本的预算", systemImage: "rectangle.split.2x1").font(.subheadline)
                Text(AppStoragePaths.hasSharedContainer ? "已启用共享数据。保存账目后会请求更新，具体刷新时间由 iOS 安排。" : "当前安装未提供小组件共享空间，主 App 可正常使用。若小组件不显示账目，请按随包签名说明保留共享权限。").font(.caption).foregroundStyle(.secondary)
            }.listRowBackground(Palette.card)
            Section { Text("识别与搜索均在手机本地进行，不上传截图或账目。金额按分精确保存，预算按北京时间自然月计算。商品描述不完整时，请在确认页补充用途或备注。").font(.caption).foregroundStyle(.secondary).lineSpacing(5); HStack { Text("版本"); Spacer(); Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.1.0").foregroundStyle(.secondary) } }.listRowBackground(Palette.card)
        }.scrollContentBackground(.hidden).background(Palette.paper).navigationTitle("设置").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
            .fileExporter(isPresented: $exporting, document: exportDocument, contentType: exportType, defaultFilename: exportName) { result in if case .failure(let error) = result { model.error = error.localizedDescription } }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                Task {
                    do {
                        let url = try result.get(); let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
                        let data = try Data(contentsOf: url)
                        guard data.count <= 50 * 1024 * 1024 else { throw BookkeepingError.invalidBackup }
                        _ = try JSONDecoder().decode(BackupFile.self, from: data)
                        restoreData = data; confirmRestore = true
                    } catch { model.error = error.localizedDescription }
                }
            }
            .confirmationDialog("恢复备份将替换当前所有账本和账目，未保存草稿也会移除。建议先导出当前备份。", isPresented: $confirmRestore, titleVisibility: .visible) {
                Button("确认替换并恢复", role: .destructive) { Task { guard let data = restoreData else { return }; let images = model.drafts.compactMap(\.imageFilename); if await model.perform({ try await $0.restoreBackup(data) }) { images.forEach { AppStoragePaths.removeImage($0) } }; restoreData = nil } }
                Button("取消", role: .cancel) { restoreData = nil }
            }
    }
    private func export(backup: Bool) async {
        do {
            let repository = try Persistence.repository()
            if backup { exportDocument = ExportDocument(data: try await repository.exportBackup()); exportType = .json; exportName = "余白备份-" + BookCalendar.format(Date(), "yyyyMMdd") }
            else { exportDocument = ExportDocument(data: Data(try await repository.exportCSV().utf8)); exportType = .commaSeparatedText; exportName = "余白账目-" + BookCalendar.format(Date(), "yyyyMMdd") }
            exporting = true
        } catch { model.error = error.localizedDescription }
    }
}

struct DraftRetentionSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var selection = 3
    @State private var customDays = ""
    @State private var saving = false
    private var days: Int? { selection == -1 ? Int(customDays) : selection }
    private var valid: Bool { days.map { (1...365).contains($0) } ?? false }
    var body: some View {
        Form {
            Section {
                Picker("保留期限", selection: $selection) {
                    Text("3 天（默认）").tag(3)
                    Text("7 天").tag(7)
                    Text("30 天").tag(30)
                    Text("自定义天数").tag(-1)
                }.pickerStyle(.inline).accessibilityIdentifier("draftRetentionPicker")
                if selection == -1 {
                    HStack { Text("保留天数"); TextField("1–365", text: $customDays).keyboardType(.numberPad).multilineTextAlignment(.trailing).accessibilityIdentifier("draftRetentionDaysInput"); Text("天").foregroundStyle(.secondary) }
                }
            } header: { Text("未确认的草稿保留多久") } footer: {
                Text("从草稿创建时间开始计算，每天按 24 小时计算。保存后立即按新期限清理已有草稿及其截图；已保存账目不受影响。正在编辑的草稿会暂时保留。")
            }
            Section {
                Text("打开 App、回到前台及使用过程中会自动检查到期草稿。App 关闭时，iOS 不保证在到期时刻执行，届时会在下次打开时清理。").font(.footnote).foregroundStyle(.secondary)
            }
        }.scrollContentBackground(.hidden).background(Palette.paper).navigationTitle("草稿自动清理").navigationBarTitleDisplayMode(.inline).disabled(saving)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { Task {
                        guard let days, valid else { return }; saving = true
                        if await model.perform({ try await $0.setDraftRetentionDays(days) }) { model.showToast("草稿保留期限已更新"); dismiss() }
                        saving = false
                    } }.disabled(!valid || saving).accessibilityIdentifier("saveDraftRetention")
                }
            }
            .onAppear { let days = model.draftRetentionDays; selection = [3, 7, 30].contains(days) ? days : -1; customDays = String(days) }
    }
}

struct CategoriesView: View {
    @EnvironmentObject private var model: AppModel
    @State private var adding = false
    @State private var editing: LedgerCategory?
    var body: some View {
        List { ForEach(model.categories) { category in Button { editing = category } label: { HStack(spacing: 13) { CategoryBadge(category: category, size: 36); Text(category.name).foregroundStyle(.primary); Spacer(); Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary) } }.listRowBackground(Palette.card) } }
            .scrollContentBackground(.hidden).background(Palette.paper).navigationTitle("记账分类")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("创建分类") } }
            .sheet(isPresented: $adding) { CategoryEditor(category: nil).environmentObject(model) }
            .sheet(item: $editing) { category in CategoryEditor(category: category).environmentObject(model) }
    }
}

struct CategoryEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var category: LedgerCategory?
    @State private var name = ""
    @State private var symbol = "tag"
    @State private var tint = "sage"
    var body: some View {
        NavigationStack { Form {
            Section("分类名称") { TextField("例如：健身、宠物、礼物", text: $name) }
            Section("图标") { LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4)) { ForEach(["tag", "fork.knife", "cup.and.saucer", "bag", "tram", "heart", "pawprint", "gift", "dumbbell", "book", "airplane", "sparkles"], id: \.self) { item in Button { symbol = item } label: { Image(systemName: item).frame(maxWidth: .infinity).padding(14).background(symbol == item ? Palette.sage.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: 12)) }.buttonStyle(.plain) } } }
            Section("颜色") { HStack { ForEach(["sage", "amber", "rose", "blue", "lavender"], id: \.self) { item in Button { tint = item } label: { Circle().fill(Palette.tint(item)).frame(width: 34, height: 34).overlay { if tint == item { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white) } }.frame(maxWidth: .infinity) }.buttonStyle(.plain) } } }
        }.scrollContentBackground(.hidden).background(Palette.paper).navigationTitle(category == nil ? "新建分类" : "编辑分类").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("保存") { Task { let value = LedgerCategory(id: category?.id ?? UUID().uuidString, name: name.trimmingCharacters(in: .whitespacesAndNewlines), symbol: symbol, tint: tint); if await model.perform({ try await $0.saveCategory(value) }) { dismiss() } } }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) } }
            .onAppear { if let category { name = category.name; symbol = category.symbol; tint = category.tint } }
        }.presentationDetents([.medium, .large])
    }
}

struct ShortcutGuideView: View {
    private let steps: [(String, String)] = [
        ("创建「余白记账」快捷指令", "在系统快捷指令 App 点 +，按下面顺序添加动作。"),
        ("隐藏控制中心", "添加「显示控制中心」动作，将操作改为「隐藏」。iOS 18.1 及以上支持。"),
        ("等待 1 秒", "添加「等待」动作，设置为 1 秒，让控制中心完全收起。"),
        ("截屏：这一步不能省略", "单独添加系统「截屏」动作。它需要位于等待之后、创建草稿之前。"),
        ("创建付款截图草稿", "搜索「余白记账」，添加此动作。点「付款截图」参数，明确选择上一步的「截屏」变量，不能留在「选取」。新版会自行打开确认页，删除原来的「打开 URL」动作。"),
        ("加入控制中心", "下拉控制中心，长按空白区域 → 添加控制 → 快捷指令 → 选择刚创建的「余白记账」。")
    ]
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 22) {
            PaperCard { VStack(alignment: .leading, spacing: 13) { Image(systemName: "viewfinder").font(.system(size: 34, weight: .light)).foregroundStyle(Palette.sage); Text("付款之后，轻点一下。").font(.title3.weight(.semibold)); Text("停留在完整的付款详情页，点击控制中心的记账按钮。余白会提取信息，你补充商品细节，再保存。").font(.subheadline).foregroundStyle(.secondary).lineSpacing(5) } }
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in HStack(alignment: .top, spacing: 14) { Text(String(index + 1)).font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(Palette.sage).frame(width: 30, height: 30).background(Palette.sage.opacity(0.1), in: Circle()); VStack(alignment: .leading, spacing: 8) { Text(step.0).font(.subheadline.weight(.semibold)); Text(step.1).font(.subheadline).foregroundStyle(.secondary).lineSpacing(4) } } }
            PaperCard { VStack(alignment: .leading, spacing: 10) { Label("首次使用", systemImage: "info.circle").font(.subheadline.weight(.medium)); Text("先打开一次余白完成初始化。首次运行快捷指令时，请允许系统询问的必要操作。建议先用一张历史付款详情测试，不需要专门消费。").font(.caption).foregroundStyle(.secondary).lineSpacing(4); Text("如果截到了控制中心，可把等待时间调整为 1.5–2 秒。也可以在首页选择「识别截图」导入已有图片。").font(.caption).foregroundStyle(.secondary).lineSpacing(4) } }
        }.padding(22) }.background(Palette.paper).navigationTitle("控制中心记账").navigationBarTitleDisplayMode(.inline).toolbar(.visible, for: .navigationBar)
    }
}

import SwiftUI
import PhotosUI
import BookkeepingCore

struct EntryEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let session: EditorSession
    @State private var entry: Entry
    @State private var amount: String
    @State private var imageFilename: String?
    @State private var warnings: [String]
    @State private var needsRecognition: Bool
    @State private var recognizing = false
    @State private var saving = false
    @State private var finished = false
    @State private var issue: String?
    @State private var touched: Set<Field> = []
    @State private var originalExpanded = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var persistTask: Task<Void, Never>?
    @State private var confirmDelete = false
    @State private var confirmSimilar = false
    enum Field: Hashable { case amount, title, merchant, date, category, channel, method, note, kind, ledger }
    init(session: EditorSession) {
        self.session = session
        _entry = State(initialValue: session.draft.entry)
        _amount = State(initialValue: session.draft.entry.amount > 0 ? Money.text(session.draft.entry.amount) : "")
        _imageFilename = State(initialValue: session.draft.imageFilename)
        _warnings = State(initialValue: session.draft.warnings)
        _needsRecognition = State(initialValue: session.draft.needsRecognition)
    }
    private func binding<Value>(_ key: WritableKeyPath<Entry, Value>, _ field: Field) -> Binding<Value> {
        Binding(get: { entry[keyPath: key] }, set: { entry[keyPath: key] = $0; touched.insert(field) })
    }
    var body: some View {
        NavigationStack {
            Form {
                amountSection
                if recognizing { Section { HStack(spacing: 12) { ProgressView(); VStack(alignment: .leading, spacing: 4) { Text("正在本机识别付款截图").font(.subheadline); Text("你可以先填写用途，已修改的内容会保留。").font(.caption).foregroundStyle(.secondary) } } }.listRowBackground(Palette.card) }
                if !warnings.isEmpty { Section { VStack(alignment: .leading, spacing: 8) { ForEach(warnings, id: \.self) { warning in Label(warning, systemImage: "info.circle").font(.caption).foregroundStyle(.secondary) } } }.listRowBackground(Palette.card) }
                detailSection
                paymentSection
                noteSection
                originalSection
                if session.isExisting { Section { Button("删除这笔账", role: .destructive) { confirmDelete = true }.frame(maxWidth: .infinity) }.listRowBackground(Palette.card) }
            }.scrollContentBackground(.hidden).background(Palette.paper)
                .navigationTitle(session.isExisting ? "账目详情" : "确认这一笔").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(session.isExisting ? "关闭" : "取消") { Task { await cancel() } }.disabled(saving) }; ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("收起键盘") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) } } }
                .safeAreaInset(edge: .bottom) { saveBar }
                .task(id: imageFilename) { if needsRecognition { await recognize() } }
                .onChange(of: entry) { _, _ in queuePersist() }
                .onChange(of: amount) { _, value in entry.amount = Money.parse(value) ?? 0; queuePersist() }
                .onChange(of: selectedPhoto) { _, value in Task { do { if let data = try await value?.loadTransferable(type: Data.self) { guard data.count <= 20 * 1024 * 1024 else { throw PaymentOCR.RecognitionError.tooLarge }; AppStoragePaths.removeImage(imageFilename); imageFilename = try AppStoragePaths.writeImage(data, id: UUID().uuidString); needsRecognition = true; touched.removeAll(); queuePersist() } } catch { issue = error.localizedDescription }; selectedPhoto = nil } }
                .onDisappear { persistTask?.cancel() }
                .interactiveDismissDisabled(saving)
                .alert("无法保存", isPresented: Binding(get: { issue != nil }, set: { if !$0 { issue = nil } })) { Button("知道了") {} } message: { Text(issue ?? "") }
                .confirmationDialog("删除后将重新计算预算，确定删除？", isPresented: $confirmDelete, titleVisibility: .visible) { Button("删除账目", role: .destructive) { Task { if await model.perform({ try await $0.deleteEntry(id: entry.id) }) { finished = true; dismiss() } } } }
                .confirmationDialog("发现时间、商户和金额相近的账目，请确认不是重复记录。", isPresented: $confirmSimilar, titleVisibility: .visible) { Button("确认是另一笔，继续保存") { Task { await save(allowSimilar: true) } }; Button("返回核对", role: .cancel) {} }
        }
    }
    private var amountSection: some View {
        Section {
            Picker("收支类型", selection: binding(\.kind, .kind)) { ForEach(EntryKind.allCases, id: \.self) { kind in Text(kind.title).tag(kind) } }.pickerStyle(.segmented).padding(.bottom, 15)
            HStack(alignment: .firstTextBaseline, spacing: 8) { Text("¥").font(.system(size: 26, weight: .light)).foregroundStyle(.secondary); TextField("0.00", text: Binding(get: { amount }, set: { amount = $0; touched.insert(.amount) })).keyboardType(.decimalPad).font(.system(size: 45, weight: .light, design: .rounded)).monospacedDigit().accessibilityIdentifier("amountInput") }.padding(.bottom, 8)
            Text("先核对实付金额，再给这笔消费一个名字。").font(.caption).foregroundStyle(.secondary)
        }.listRowBackground(Palette.card)
    }
    private var detailSection: some View {
        Section("这一笔，花在哪里") {
            TextField("用途名称，例如：午饭、桶装水、生活用品", text: binding(\.title, .title), axis: .vertical).lineLimit(1...3).accessibilityIdentifier("entryTitle")
            TextField("商户名称", text: binding(\.merchant, .merchant)).accessibilityIdentifier("merchantInput")
            Picker("分类", selection: binding(\.categoryID, .category)) { ForEach(model.categories) { category in Label(category.name, systemImage: category.symbol).tag(category.id) } }
            Picker("账本", selection: binding(\.ledgerID, .ledger)) { ForEach(model.ledgers.filter { !$0.archived || $0.id == entry.ledgerID }) { ledger in Text(ledger.name).tag(ledger.id) } }
            DatePicker("支付时间", selection: binding(\.paidAt, .date), displayedComponents: [.date, .hourAndMinute]).environment(\.timeZone, BookCalendar.calendar.timeZone)
        }.listRowBackground(Palette.card)
    }
    private var paymentSection: some View {
        Section("付款信息") {
            Picker("支付渠道", selection: binding(\.channel, .channel)) { ForEach(["微信", "支付宝", "云闪付", "Apple Pay", "银行卡", "现金", "其他"], id: \.self) { Text($0).tag($0) } }
            TextField("付款方式，例如：零钱通、银行卡尾号", text: binding(\.paymentMethod, .method))
        }.listRowBackground(Palette.card)
    }
    private var noteSection: some View {
        Section { TextField("补充商品、规格、数量或其他细节…", text: binding(\.note, .note), axis: .vertical).lineLimit(3...8).accessibilityIdentifier("entryNote") } header: { Text("备注") } footer: { Text("你补充的用途和备注会参与搜索，方便以后用模糊描述找到。") }.listRowBackground(Palette.card)
    }
    private var originalSection: some View {
        Section {
            PhotosPicker(selection: $selectedPhoto, matching: .images) { Label(imageFilename == nil ? "选择付款截图" : "更换付款截图", systemImage: "photo") }.disabled(recognizing || saving)
            if imageFilename != nil || !entry.originalText.isEmpty {
                DisclosureGroup("对照原始信息", isExpanded: $originalExpanded) {
                    if let filename = imageFilename, let url = AppStoragePaths.imageURL(filename), let image = UIImage(contentsOfFile: url.path) { Image(uiImage: image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 12)).padding(.vertical, 8) }
                    if !entry.originalText.isEmpty { Text(entry.originalText).font(.system(size: 11)).foregroundStyle(.secondary).textSelection(.enabled).padding(.vertical, 7) }
                }
            }
        }.listRowBackground(Palette.card)
    }
    private var saveBar: some View {
        VStack(spacing: 8) { Button { Task { await save() } } label: { HStack(spacing: 8) { if saving { ProgressView().tint(.white) }; Text(saving ? "正在保存…" : session.isExisting ? "保存修改" : "保存这笔账") } }.buttonStyle(PrimaryButton()).disabled(saving || recognizing || (Money.parse(amount) ?? 0) <= 0).opacity((Money.parse(amount) ?? 0) > 0 ? 1 : 0.55).accessibilityIdentifier("saveEntry"); Text("保存前不会计入支出和预算").font(.system(size: 10)).foregroundStyle(.secondary) }.padding(.horizontal, 22).padding(.top, 13).padding(.bottom, 8).background(.ultraThinMaterial)
    }
    private func queuePersist() {
        guard !session.isExisting && !finished && !saving else { return }
        persistTask?.cancel()
        let draft = Draft(id: session.id, entry: entry, imageFilename: imageFilename, needsRecognition: needsRecognition, warnings: warnings, createdAt: session.draft.createdAt)
        persistTask = Task { do { try await Task.sleep(for: .milliseconds(300)); guard !Task.isCancelled else { return }; try await Persistence.repository().saveDraft(draft) } catch {} }
    }
    private func recognize() async {
        guard let filename = imageFilename, let url = AppStoragePaths.imageURL(filename) else { return }
        recognizing = true
        do {
            let data = try await Task.detached { try Data(contentsOf: url) }.value
            let result = try await PaymentOCR.recognize(data: data, capturedAt: session.draft.createdAt)
            guard !Task.isCancelled && !finished else { recognizing = false; return }
            if !touched.contains(.amount), let value = result.amount { amount = Money.text(value); entry.amount = value }
            if !touched.contains(.title) { entry.title = result.title }
            if !touched.contains(.merchant) { entry.merchant = result.merchant }
            if !touched.contains(.date) { entry.paidAt = result.paidAt }
            if !touched.contains(.category) { entry.categoryID = result.categoryID }
            if !touched.contains(.channel) { entry.channel = result.channel }
            if !touched.contains(.method) { entry.paymentMethod = result.paymentMethod }
            if !touched.contains(.note) { entry.note = result.note }
            if !touched.contains(.kind) { entry.kind = result.kind }
            entry.originalText = result.originalText; entry.transactionID = result.transactionID; warnings = result.warnings
        } catch { warnings = [error.localizedDescription, "你仍然可以手动填写并保存。"] }
        needsRecognition = false; recognizing = false; queuePersist()
    }
    private func cancel() async {
        finished = true; persistTask?.cancel()
        if !session.isExisting {
            do { try await Persistence.repository().deleteDraft(id: session.id); AppStoragePaths.removeImage(imageFilename) } catch { issue = error.localizedDescription; finished = false; return }
        }
        await model.refresh(); dismiss()
    }
    private func save(allowSimilar: Bool = false) async {
        guard !saving && !finished else { return }
        guard let value = Money.parse(amount), value > 0 else { issue = "请输入有效的实付金额。"; return }
        entry.amount = value
        if !session.isExisting && !allowSimilar && !entry.merchant.isEmpty && model.entries.contains(where: { $0.id != entry.id && $0.kind == entry.kind && $0.amount == value && $0.merchant == entry.merchant && abs($0.paidAt.timeIntervalSince(entry.paidAt)) < 120 }) { confirmSimilar = true; return }
        saving = true; persistTask?.cancel()
        do {
            try await Persistence.repository().saveEntry(entry, draftID: session.isExisting ? nil : session.id)
            finished = true; AppStoragePaths.removeImage(imageFilename); await model.refresh(); dismiss()
        } catch { issue = error.localizedDescription }
        saving = false
    }
}

import SwiftUI
import PhotosUI
import BookkeepingCore

struct EntryEditor: View {
    @EnvironmentObject private var model: AppModel
    let session: EditorSession
    @State private var entry: Entry
    @State private var amount: String
    @State private var imageFilename: String?
    @State private var warnings: [String]
    @State private var needsRecognition: Bool
    @State private var recognizing = false
    @State private var saving = false
    @State private var finished = false
    @State private var touched: Set<Field>
    @State private var originalExpanded = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var persistTask: Task<Void, Never>?
    @State private var notice: Notice?
    enum Field: String, Hashable { case amount, title, merchant, date, category, note, kind, ledger }
    enum Notice: Identifiable {
        case error(String), duplicate, discard
        var id: String { switch self { case .error: return "error"; case .duplicate: return "duplicate"; case .discard: return "discard" } }
    }
    init(session: EditorSession) {
        self.session = session
        _entry = State(initialValue: session.draft.entry)
        _amount = State(initialValue: session.draft.entry.amount > 0 ? Money.text(session.draft.entry.amount) : "")
        _imageFilename = State(initialValue: session.draft.imageFilename)
        _warnings = State(initialValue: session.draft.warnings)
        _needsRecognition = State(initialValue: session.draft.needsRecognition)
        _touched = State(initialValue: Set((session.draft.editedFields ?? []).compactMap(Field.init(rawValue:))))
    }
    private func binding<Value>(_ key: WritableKeyPath<Entry, Value>, _ field: Field) -> Binding<Value> {
        Binding(get: { entry[keyPath: key] }, set: { entry[keyPath: key] = $0; touched.insert(field) })
    }
    private var draft: Draft {
        Draft(id: session.draftID, entry: entry, imageFilename: imageFilename, needsRecognition: needsRecognition, warnings: warnings, createdAt: session.draft.createdAt, editedFields: touched.map(\.rawValue))
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    amountCard
                    detailsCard
                    sourceCard
                    noteCard
                    if recognizing { HStack(spacing: 10) { ProgressView(); Text("正在识别，已修改的内容会保留").font(.caption).foregroundStyle(.secondary) }.frame(maxWidth: .infinity, alignment: .leading) }
                    if !warnings.isEmpty { VStack(alignment: .leading, spacing: 5) { ForEach(warnings, id: \.self) { Label($0, systemImage: "info.circle").font(.caption).foregroundStyle(.secondary) } }.frame(maxWidth: .infinity, alignment: .leading) }
                    if imageFilename != nil || !entry.originalText.isEmpty { originalCard }
                }.padding(.horizontal, 20).padding(.vertical, 12)
            }.scrollDismissesKeyboard(.interactively).background(Palette.paper)
                .navigationTitle(session.isExisting ? "账目详情" : "确认这一笔").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("关闭") { Task { await close() } }.disabled(saving).accessibilityIdentifier("closeEditor") }
                    ToolbarItem(placement: .topBarTrailing) {
                        if !session.isExisting { Menu { Button("丢弃草稿", role: .destructive) { notice = .discard } } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("草稿操作") }
                    }
                    ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("收起键盘") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) } }
                }
                .safeAreaInset(edge: .bottom) { saveBar }
                .task(id: imageFilename) { if needsRecognition { await recognize() } }
                .onChange(of: entry) { _, _ in queuePersist() }
                .onChange(of: amount) { _, value in entry.amount = Money.parse(value) ?? 0; queuePersist() }
                .onChange(of: selectedPhoto) { _, value in Task { await replacePhoto(value) } }
                .onDisappear { persistTask?.cancel() }
                .interactiveDismissDisabled(!session.isExisting || saving)
                .alert(item: $notice) { value in
                    switch value {
                    case .error(let text): return Alert(title: Text("请留意"), message: Text(text), dismissButton: .default(Text("知道了")))
                    case .duplicate: return Alert(title: Text("可能是重复账目"), message: Text("发现交易单号相同，或时间、商户、金额相近的记录。如果确实是另一笔消费，可以继续新增。"), primaryButton: .default(Text("仍然新增")) { Task { await save(allowDuplicate: true) } }, secondaryButton: .cancel(Text("返回核对")))
                    case .discard: return Alert(title: Text("丢弃这张草稿？"), message: Text("草稿和未保存的内容将被删除。点关闭可以保留它。"), primaryButton: .destructive(Text("丢弃草稿")) { Task { await discard() } }, secondaryButton: .cancel())
                    }
                }
        }
    }
    private var amountCard: some View {
        PaperCard(inset: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Picker("收支类型", selection: binding(\.kind, .kind)) { ForEach(EntryKind.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("¥").font(.title2).foregroundStyle(.secondary)
                    TextField("0.00", text: Binding(get: { amount }, set: { amount = $0; touched.insert(.amount) })).keyboardType(.decimalPad).font(.system(size: 36, weight: .medium, design: .rounded)).monospacedDigit().accessibilityIdentifier("amountInput")
                }.padding(.vertical, 2)
                Divider().opacity(0.4)
                TextField("商品名称，例如午饭、桶装水", text: binding(\.title, .title)).font(.system(size: 17, weight: .medium)).accessibilityIdentifier("entryTitle")
            }
        }
    }
    private var detailsCard: some View {
        PaperCard(inset: 16) {
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    Text("分类").fontWeight(.medium)
                    Spacer(minLength: 0)
                    Picker("账本", selection: binding(\.ledgerID, .ledger)) { ForEach(model.ledgers.filter { !$0.archived || $0.id == entry.ledgerID }) { Text($0.name).tag($0.id) } }.labelsHidden().accessibilityLabel("账本")
                }.font(.subheadline)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                    ForEach(model.categories) { category in
                        let selected = entry.categoryID == category.id
                        Button { entry.categoryID = category.id; touched.insert(.category) } label: {
                            VStack(spacing: 3) {
                                Image(systemName: category.symbol).font(.system(size: 15, weight: .medium))
                                Text(category.name).font(.system(size: 11, weight: selected ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.75)
                            }.frame(maxWidth: .infinity, minHeight: 44)
                                .foregroundStyle(selected ? Color.white : Palette.tint(category.tint))
                                .background(selected ? Palette.tint(category.tint) : Palette.tint(category.tint).opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                        }.buttonStyle(LiftButton()).accessibilityLabel(category.name)
                            .accessibilityIdentifier("categoryOption-" + category.id)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }.accessibilityElement(children: .contain).accessibilityLabel("记账分类")
                Divider().opacity(0.4)
                DatePicker("时间", selection: binding(\.paidAt, .date), displayedComponents: [.date, .hourAndMinute]).font(.subheadline).environment(\.timeZone, BookCalendar.calendar.timeZone)
            }
        }
    }
    private var sourceCard: some View {
        PaperCard(inset: 16) {
            VStack(alignment: .leading, spacing: 12) {
                TextField("商户名称", text: binding(\.merchant, .merchant)).font(.subheadline).accessibilityIdentifier("merchantInput")
                Divider().opacity(0.4)
                PhotosPicker(selection: $selectedPhoto, matching: .images) { Label(imageFilename == nil ? "选择付款截图" : "更换付款截图", systemImage: "photo").frame(maxWidth: .infinity, alignment: .leading) }.font(.subheadline).disabled(recognizing || saving).accessibilityIdentifier("receiptPicker")
            }
        }
    }
    private var noteCard: some View {
        PaperCard(inset: 16) {
            TextField("备注：商品、规格、数量等细节", text: binding(\.note, .note), axis: .vertical).lineLimit(2...4).font(.subheadline).accessibilityIdentifier("entryNote")
        }
    }
    private var originalCard: some View {
        PaperCard(inset: 16) {
            DisclosureGroup("原始截图与识别内容", isExpanded: $originalExpanded) {
                if originalExpanded {
                VStack(alignment: .leading, spacing: 14) {
                    if let filename = imageFilename { ReceiptImageView(filename: filename) }
                    if !entry.originalText.isEmpty { Text(entry.originalText).font(.caption2).foregroundStyle(.secondary).textSelection(.enabled) }
                }.padding(.top, 12)
                }
            }.font(.subheadline)
        }
    }
    private var saveBar: some View {
        VStack(spacing: 7) {
            Button { Task { await save() } } label: { HStack(spacing: 8) { if saving { ProgressView().tint(.white) }; Text(saving ? "正在保存…" : session.isExisting ? "保存修改" : "保存这笔账") } }.buttonStyle(PrimaryButton()).disabled(saving || recognizing || (Money.parse(amount) ?? 0) <= 0).opacity((Money.parse(amount) ?? 0) > 0 ? 1 : 0.55).accessibilityIdentifier("saveEntry")
            Text(session.isExisting ? "修改后，支出和预算会同步更新" : "关闭会保留草稿，保存后才计入收支").font(.system(size: 11)).foregroundStyle(.secondary)
        }.padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 8).background(.ultraThinMaterial)
    }
    private func queuePersist() {
        guard !session.isExisting && !finished && !saving else { return }
        persistTask?.cancel()
        let value = draft
        persistTask = Task { do { try await Task.sleep(for: .milliseconds(300)); guard !Task.isCancelled else { return }; try await Persistence.repository().saveDraft(value) } catch {} }
    }
    private func replacePhoto(_ item: PhotosPickerItem?) async {
        defer { selectedPhoto = nil }
        do {
            guard let data = try await item?.loadTransferable(type: Data.self) else { return }
            guard data.count <= 20 * 1024 * 1024 else { throw PaymentOCR.RecognitionError.tooLarge }
            let previous = imageFilename
            let imageID = UUID().uuidString
            let filename = try await Task.detached { try AppStoragePaths.writeImage(data, id: imageID) }.value
            entry.transactionID = ""; entry.originalText = ""; entry.channel = "其他"; entry.paymentMethod = ""
            if !touched.contains(.amount) { amount = ""; entry.amount = 0 }
            persistTask?.cancel(); imageFilename = filename; needsRecognition = true; warnings = []
            if !session.isExisting { try await Persistence.repository().saveDraft(draft) }
            AppStoragePaths.removeImage(previous)
        } catch { notice = .error(error.localizedDescription) }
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
            if !touched.contains(.note) { entry.note = result.note }
            if !touched.contains(.kind) { entry.kind = result.kind }
            entry.channel = result.channel; entry.paymentMethod = result.paymentMethod
            entry.originalText = result.originalText; entry.transactionID = result.transactionID; warnings = result.warnings
        } catch { guard !finished else { return }; warnings = [error.localizedDescription, "仍可手动填写并保存。"] }
        needsRecognition = false; recognizing = false; queuePersist()
    }
    private func close() async {
        guard !saving && !finished else { return }
        finished = true; persistTask?.cancel()
        if !session.isExisting {
            entry.amount = Money.parse(amount) ?? 0
            do { try await Persistence.repository().saveDraft(draft) }
            catch { finished = false; notice = .error(error.localizedDescription); return }
        }
        await model.refresh(); if !session.isExisting { model.showToast("草稿已保留，可继续编辑") }; model.closeEditor()
    }
    private func discard() async {
        finished = true; persistTask?.cancel()
        do { try await Persistence.repository().deleteDraft(id: session.draftID); AppStoragePaths.removeImage(imageFilename); await model.refresh(); model.closeEditor() }
        catch { finished = false; notice = .error(error.localizedDescription) }
    }
    private func save(allowDuplicate: Bool = false) async {
        guard !saving && !finished else { return }
        guard let value = Money.parse(amount), value > 0 else { notice = .error("请输入有效的实付金额。"); return }
        entry.amount = value; saving = true; persistTask?.cancel()
        do {
            let repository = try Persistence.repository()
            if !session.isExisting { try await repository.saveDraft(draft) }
            let exact = try await repository.duplicateEntryID(for: entry)
            let similar = !session.isExisting && !entry.merchant.isEmpty && model.entries.contains { $0.id != entry.id && $0.kind == entry.kind && $0.amount == value && $0.merchant == entry.merchant && abs($0.paidAt.timeIntervalSince(entry.paidAt)) < 120 }
            if !allowDuplicate && (exact != nil || similar) { saving = false; notice = .duplicate; return }
            try await repository.saveEntry(entry, draftID: session.isExisting ? nil : session.draftID, allowDuplicate: allowDuplicate)
            finished = true; AppStoragePaths.removeImage(imageFilename); await model.refresh()
            model.showToast(session.isExisting ? "修改已保存" : "已保存，已加入最近记录")
            model.closeEditor(saved: session.isExisting ? nil : entry)
        } catch BookkeepingError.duplicate { notice = .duplicate }
        catch { notice = .error(error.localizedDescription) }
        saving = false
    }
}

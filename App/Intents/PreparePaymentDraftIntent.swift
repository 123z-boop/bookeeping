import AppIntents
import UniformTypeIdentifiers
import BookkeepingCore

struct PreparePaymentDraftIntent: AppIntent {
    static var title: LocalizedStringResource = "创建付款截图草稿"
    static var description = IntentDescription("将付款截图交给余白，打开可编辑的记账页；点击保存后才入账。")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "付款截图", supportedContentTypes: [.image])
    var image: IntentFile

    func perform() async throws -> some IntentResult & ReturnsValue<URL> {
        let data = image.data
        guard data.count <= 20 * 1024 * 1024 else { throw PaymentOCR.RecognitionError.tooLarge }
        let repository = try Persistence.repository()
        let id = UUID().uuidString
        let filename = try AppStoragePaths.writeImage(data, id: id)
        let entry = Entry(ledgerID: try await repository.defaultLedgerID(), amount: 0, sourceDraftID: id)
        let draft = Draft(id: id, entry: entry, imageFilename: filename, needsRecognition: true)
        do { try await repository.saveDraft(draft) } catch { AppStoragePaths.removeImage(filename); throw error }
        return .result(value: URL(string: "yubai://draft/\(id)")!)
    }
}

struct YubaiAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: PreparePaymentDraftIntent(), phrases: ["用\(.applicationName)识别付款截图"], shortTitle: "创建付款截图草稿", systemImageName: "viewfinder")
    }
}

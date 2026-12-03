import Foundation
import BookkeepingCore

enum AppStoragePaths {
    static let groupID = "group.com.zboop.yubai"
    static var hasSharedContainer: Bool { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) != nil }
    static var root: URL {
        let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--uitesting") {
            let argument = ProcessInfo.processInfo.arguments.first { $0.hasPrefix("--test-store=") }
            let candidate = argument.map { String($0.dropFirst("--test-store=".count)) } ?? ""
            let suffix = UUID(uuidString: candidate) != nil ? candidate : String(ProcessInfo.processInfo.processIdentifier)
            return base.appendingPathComponent("UITesting-\(suffix)", isDirectory: true)
        }
        #endif
        return base.appendingPathComponent("Yubai", isDirectory: true)
    }
    static var images: URL { root.appendingPathComponent("DraftImages", isDirectory: true) }
    static var widget: URL { root.appendingPathComponent("widget.json") }
    static func imageURL(_ filename: String) -> URL? {
        guard filename == URL(fileURLWithPath: filename).lastPathComponent, filename.hasSuffix(".image"), UUID(uuidString: String(filename.dropLast(6))) != nil else { return nil }
        return images.appendingPathComponent(filename)
    }
    static func writeImage(_ data: Data, id: String) throws -> String {
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        let name = id + ".image"
        try data.write(to: images.appendingPathComponent(name), options: [.atomic, .completeFileProtectionUnlessOpen])
        return name
    }
    static func removeImage(_ filename: String?) { if let filename, let url = imageURL(filename) { try? FileManager.default.removeItem(at: url) } }
}

enum Persistence {
    private static let instance: Result<BookkeepingRepository, Error> = Result { try BookkeepingRepository(url: AppStoragePaths.root.appendingPathComponent("bookkeeping.sqlite")) }
    static func repository() throws -> BookkeepingRepository { try instance.get() }
}

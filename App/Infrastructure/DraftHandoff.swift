import Foundation

@MainActor enum DraftHandoff {
    static let notification = Notification.Name("YubaiPendingDraft")
    private static let key = "pendingPaymentDraftID"
    static func request(_ id: String) {
        UserDefaults.standard.set(id, forKey: key)
        NotificationCenter.default.post(name: notification, object: nil)
    }
    static func consume() -> String? {
        guard let id = UserDefaults.standard.string(forKey: key) else { return nil }
        UserDefaults.standard.removeObject(forKey: key)
        return UUID(uuidString: id) == nil ? nil : id
    }
}

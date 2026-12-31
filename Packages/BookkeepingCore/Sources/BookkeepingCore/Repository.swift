import Foundation
import CSQLite

public enum BookkeepingError: LocalizedError {
    case invalidCategoryBudget
    case database(String), invalidAmount, missingLedger, duplicate(String), invalidBackup, draftAlreadySaved, invalidDraftRetention
    public var errorDescription: String? {
        switch self {
        case .invalidCategoryBudget: return "请检查预算名称、金额、月份和所选分类。"
        case .database(let text): return "本地数据库暂时无法操作：\(text)"
        case .invalidAmount: return "请输入大于零、最多两位小数的金额。"
        case .missingLedger: return "请选择可用账本。"
        case .duplicate(let id): return "这笔交易已记录（\(id.prefix(8))），请查看已有账目。"
        case .invalidBackup: return "备份格式或数据不正确，原有账目未改变。"
        case .draftAlreadySaved: return "这张草稿已经保存，请勿重复提交。"
        case .invalidDraftRetention: return "请输入 1–365 之间的保留天数。"
        }
    }
}

private final class SQLDatabase {
    var handle: OpaquePointer?
    init(url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else { throw BookkeepingError.database("打开失败") }
        sqlite3_busy_timeout(handle, 5000)
        try execute("PRAGMA journal_mode=WAL")
        try execute("PRAGMA foreign_keys=ON")
        try execute("CREATE TABLE IF NOT EXISTS objects (kind TEXT NOT NULL, id TEXT NOT NULL, payload TEXT NOT NULL, PRIMARY KEY(kind,id))")
        try execute("CREATE TABLE IF NOT EXISTS saved_drafts (id TEXT PRIMARY KEY, entry_id TEXT NOT NULL)")
        try execute("BEGIN IMMEDIATE")
        do {
            try execute("CREATE TABLE IF NOT EXISTS transaction_keys (key TEXT NOT NULL, entry_id TEXT NOT NULL, PRIMARY KEY(key,entry_id))")
            let columns = try rows("PRAGMA table_info(transaction_keys)")
            if columns.filter({ $0.count > 5 && $0[5] != "0" }).count == 1 {
                try execute("ALTER TABLE transaction_keys RENAME TO transaction_keys_v1")
                try execute("CREATE TABLE transaction_keys (key TEXT NOT NULL, entry_id TEXT NOT NULL, PRIMARY KEY(key,entry_id))")
                try execute("INSERT INTO transaction_keys(key,entry_id) SELECT key,entry_id FROM transaction_keys_v1")
                try execute("DROP TABLE transaction_keys_v1")
            }
            try execute("PRAGMA user_version=2")
            try execute("COMMIT")
        } catch { try? execute("ROLLBACK"); throw error }
    }
    deinit { sqlite3_close(handle) }
    func execute(_ sql: String, _ bindings: [String] = []) throws {
        let statement = try prepare(sql, bindings); defer { sqlite3_finalize(statement) }
        let code = sqlite3_step(statement)
        guard code == SQLITE_DONE || code == SQLITE_ROW else { throw error() }
    }
    func rows(_ sql: String, _ bindings: [String] = []) throws -> [[String]] {
        let statement = try prepare(sql, bindings); defer { sqlite3_finalize(statement) }
        var result: [[String]] = []
        while true {
            let code = sqlite3_step(statement)
            if code == SQLITE_DONE { return result }
            guard code == SQLITE_ROW else { throw error() }
            result.append((0..<sqlite3_column_count(statement)).map { index in sqlite3_column_text(statement, index).map { String(cString: $0) } ?? "" })
        }
    }
    private func prepare(_ sql: String, _ bindings: [String]) throws -> OpaquePointer {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw error() }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (index, value) in bindings.enumerated() {
            let code = value.withCString { sqlite3_bind_text(statement, Int32(index + 1), $0, -1, transient) }
            if code != SQLITE_OK { sqlite3_finalize(statement); throw error() }
        }
        return statement
    }
    func error() -> BookkeepingError { .database(handle.map { String(cString: sqlite3_errmsg($0)) } ?? "连接不可用") }
}

public struct BackupFile: Codable, Sendable {
    public var version: Int
    public var exportedAt: Date
    public var ledgers: [Ledger]
    public var categories: [LedgerCategory]
    public var entries: [Entry]
    public var budgets: [MonthBudget]
    public var defaultLedgerID: String
    public var categoryPlans: [CategoryBudgetPlan]? = nil
}

public actor BookkeepingRepository {
    private let database: SQLDatabase
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private var cachedSnapshot: BookkeepingSnapshot?
    private var cachedDataVersion: String?
    public init(url: URL) throws {
        database = try SQLDatabase(url: url)
        let existing = try database.rows("SELECT id FROM objects WHERE kind='ledger' LIMIT 1")
        if existing.isEmpty {
            let ledger = Ledger(name: "日常生活", symbol: "leaf")
            let payload = String(decoding: try JSONEncoder().encode(ledger), as: UTF8.self)
            try database.execute("INSERT INTO objects(kind,id,payload) VALUES('ledger',?,?)", [ledger.id, payload])
            try database.execute("INSERT OR REPLACE INTO objects(kind,id,payload) VALUES('setting','defaultLedger',?)", [ledger.id])
        }
        if try database.rows("SELECT id FROM objects WHERE kind='category' LIMIT 1").isEmpty {
            for category in LedgerCategory.defaults {
                try database.execute("INSERT INTO objects(kind,id,payload) VALUES('category',?,?)", [category.id, String(decoding: try JSONEncoder().encode(category), as: UTF8.self)])
            }
        }
    }
    private func objects<T: Decodable>(_ kind: String, as: T.Type) throws -> [T] {
        try database.rows("SELECT payload FROM objects WHERE kind=? ORDER BY rowid", [kind]).map { try decoder.decode(T.self, from: Data($0[0].utf8)) }
    }
    private func put<T: Encodable>(_ object: T, kind: String, id: String) throws {
        let data = try encoder.encode(object)
        try database.execute("INSERT INTO objects(kind,id,payload) VALUES(?,?,?) ON CONFLICT(kind,id) DO UPDATE SET payload=excluded.payload", [kind, id, String(decoding: data, as: UTF8.self)])
        cachedSnapshot = nil
    }
    private func object<T: Decodable>(_ kind: String, id: String, as: T.Type) throws -> T? {
        guard let payload = try database.rows("SELECT payload FROM objects WHERE kind=? AND id=?", [kind, id]).first?.first else { return nil }
        return try decoder.decode(T.self, from: Data(payload.utf8))
    }
    private func remove(kind: String, id: String) throws { try database.execute("DELETE FROM objects WHERE kind=? AND id=?", [kind, id]); cachedSnapshot = nil }
    private func transaction<T>(_ body: () throws -> T) throws -> T {
        try database.execute("BEGIN IMMEDIATE")
        do { let value = try body(); try database.execute("COMMIT"); return value }
        catch { try? database.execute("ROLLBACK"); throw error }
    }
    public func snapshot() throws -> BookkeepingSnapshot {
        let version = try database.rows("PRAGMA data_version").first?.first
        if let cachedSnapshot, version == cachedDataVersion { return cachedSnapshot }
        // A read transaction keeps all tables consistent if another process writes concurrently.
        try database.execute("BEGIN DEFERRED")
        do {
            let value = BookkeepingSnapshot(ledgers: try objects("ledger", as: Ledger.self), entries: try objects("entry", as: Entry.self).sorted { $0.paidAt == $1.paidAt ? $0.id < $1.id : $0.paidAt > $1.paidAt }, categories: try objects("category", as: LedgerCategory.self), drafts: try objects("draft", as: Draft.self).sorted { $0.createdAt == $1.createdAt ? $0.id < $1.id : $0.createdAt > $1.createdAt }, budgets: try objects("budget", as: MonthBudget.self), defaultLedgerID: try defaultLedgerID(), categoryPlans: try objects("categoryPlan", as: CategoryBudgetPlan.self))
            try database.execute("COMMIT"); cachedSnapshot = value; cachedDataVersion = version; return value
        } catch { try? database.execute("ROLLBACK"); throw error }
    }
    public func defaultLedgerID() throws -> String {
        let setting = try database.rows("SELECT payload FROM objects WHERE kind='setting' AND id='defaultLedger'")
        if let id = setting.first?.first, try objects("ledger", as: Ledger.self).contains(where: { $0.id == id && !$0.archived }) { return id }
        guard let ledger = try objects("ledger", as: Ledger.self).first(where: { !$0.archived }) else { throw BookkeepingError.missingLedger }
        return ledger.id
    }
    public func setDefaultLedger(_ id: String) throws {
        guard try objects("ledger", as: Ledger.self).contains(where: { $0.id == id && !$0.archived }) else { throw BookkeepingError.missingLedger }
        try database.execute("INSERT OR REPLACE INTO objects(kind,id,payload) VALUES('setting','defaultLedger',?)", [id])
        cachedSnapshot = nil
    }
    public func saveLedger(_ ledger: Ledger) throws {
        guard !ledger.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw BookkeepingError.missingLedger }
        if ledger.archived {
            if try defaultLedgerID() == ledger.id { throw BookkeepingError.database("请先将另一本账本设为默认，再归档此账本。") }
        }
        try put(ledger, kind: "ledger", id: ledger.id)
    }
    public func saveCategory(_ category: LedgerCategory) throws {
        guard !category.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        try put(category, kind: "category", id: category.id)
    }
    public func saveBudget(ledgerID: String, month: String, amount: Int64, recurring: Bool) throws {
        guard amount > 0 && amount <= Money.maximum else { throw BookkeepingError.invalidAmount }
        try transaction {
            try put(MonthBudget(ledgerID: ledgerID, month: month, amount: amount), kind: "budget", id: ledgerID + ":" + month)
            if recurring, var ledger = try objects("ledger", as: Ledger.self).first(where: { $0.id == ledgerID }) { ledger.monthlyBudget = amount; try put(ledger, kind: "ledger", id: ledgerID) }
        }
    }
    private func categoryPlan(id: String, ledgerID: String, month: String) throws -> CategoryBudgetPlan {
        guard let plan = try object("categoryPlan", id: id, as: CategoryBudgetPlan.self),
              plan.ledgerID == ledgerID, plan.active(in: month)?.budget != nil else {
            throw BookkeepingError.invalidCategoryBudget
        }
        return plan
    }
    @discardableResult
    public func saveCategoryBudget(id: String? = nil, ledgerID: String, month: String, budget: CategoryBudget, recurring: Bool) throws -> String {
        try transaction {
            guard let ledger = try object("ledger", id: ledgerID, as: Ledger.self), !ledger.archived else { throw BookkeepingError.missingLedger }
            var plan: CategoryBudgetPlan
            if let id {
                plan = try categoryPlan(id: id, ledgerID: ledgerID, month: month)
                plan.update(month: month, budget: budget, recurring: recurring)
            } else {
                plan = CategoryBudgetPlan(ledgerID: ledgerID, month: month, budget: budget, recurring: recurring)
            }
            let categories = Set(try objects("category", as: LedgerCategory.self).map(\.id))
            guard plan.isValid(categories: categories) else { throw BookkeepingError.invalidCategoryBudget }
            try put(plan, kind: "categoryPlan", id: plan.id)
            return plan.id
        }
    }
    public func deleteCategoryBudget(id: String, ledgerID: String, month: String, includingFuture: Bool) throws {
        try transaction {
            guard CategoryBudgetPlan.validMonth(month) else { throw BookkeepingError.invalidCategoryBudget }
            var plan = try categoryPlan(id: id, ledgerID: ledgerID, month: month)
            plan.delete(month: month, includingFuture: includingFuture)
            if plan.isEmpty { try remove(kind: "categoryPlan", id: id) }
            else { try put(plan, kind: "categoryPlan", id: id) }
        }
    }
    public func saveDraft(_ draft: Draft) throws {
        guard try database.rows("SELECT id FROM saved_drafts WHERE id=?", [draft.id]).isEmpty else { return }
        try put(draft, kind: "draft", id: draft.id)
    }
    public func draft(id: String) throws -> Draft? { try object("draft", id: id, as: Draft.self) }
    public func deleteDraft(id: String) throws {
        try transaction { try database.execute("INSERT OR IGNORE INTO saved_drafts(id,entry_id) VALUES(?,'')", [id]); try remove(kind: "draft", id: id) }
    }
    public func draftRetentionDays() throws -> Int {
        let value = try database.rows("SELECT payload FROM objects WHERE kind='setting' AND id='draftRetentionDays'").first?.first
        guard let value, let days = Int(value), (1...365).contains(days) else { return 3 }
        return days
    }
    public func setDraftRetentionDays(_ days: Int) throws {
        guard (1...365).contains(days) else { throw BookkeepingError.invalidDraftRetention }
        try database.execute("INSERT OR REPLACE INTO objects(kind,id,payload) VALUES('setting','draftRetentionDays',?)", [String(days)])
    }
    @discardableResult public func purgeExpiredDrafts(now: Date = Date(), excludingIDs: Set<String> = []) throws -> [Draft] {
        try transaction {
            let cutoff = now.addingTimeInterval(-Double(try draftRetentionDays()) * 86_400)
            // Age is measured from draft creation, never the payment date in an old receipt.
            let expired = try objects("draft", as: Draft.self).filter { $0.createdAt <= cutoff && !excludingIDs.contains($0.id) }
            for draft in expired {
                // Tombstones also prevent a delayed autosave from resurrecting an expired draft.
                try database.execute("INSERT OR IGNORE INTO saved_drafts(id,entry_id) VALUES(?,'')", [draft.id])
                try remove(kind: "draft", id: draft.id)
            }
            return expired
        }
    }
    public func duplicateEntryID(for entry: Entry) throws -> String? {
        guard !entry.transactionID.isEmpty else { return nil }
        let key = entry.channel + ":" + entry.transactionID + ":" + entry.kind.rawValue
        return try database.rows("SELECT entry_id FROM transaction_keys WHERE key=? AND entry_id<>? LIMIT 1", [key, entry.id]).first?.first
    }
    public func saveEntry(_ entry: Entry, draftID: String? = nil, allowDuplicate: Bool = false) throws {
        guard entry.amount > 0 && entry.amount <= Money.maximum else { throw BookkeepingError.invalidAmount }
        guard try objects("ledger", as: Ledger.self).contains(where: { $0.id == entry.ledgerID && !$0.archived }) else { throw BookkeepingError.missingLedger }
        try transaction {
            if let draftID, !(try database.rows("SELECT id FROM saved_drafts WHERE id=?", [draftID])).isEmpty { throw BookkeepingError.draftAlreadySaved }
            let previous = try object("entry", id: entry.id, as: Entry.self)
            let key = entry.transactionID.isEmpty ? nil : entry.channel + ":" + entry.transactionID + ":" + entry.kind.rawValue
            if !allowDuplicate, let duplicate = try duplicateEntryID(for: entry) { throw BookkeepingError.duplicate(duplicate) }
            if let previous, !previous.transactionID.isEmpty { try database.execute("DELETE FROM transaction_keys WHERE entry_id=?", [entry.id]) }
            if let key { try database.execute("INSERT OR REPLACE INTO transaction_keys(key,entry_id) VALUES(?,?)", [key, entry.id]) }
            try put(entry, kind: "entry", id: entry.id)
            if let draftID {
                try database.execute("INSERT INTO saved_drafts(id,entry_id) VALUES(?,?)", [draftID, entry.id])
                try remove(kind: "draft", id: draftID)
            }
        }
    }
    public func deleteEntry(id: String) throws {
        try transaction { try remove(kind: "entry", id: id); try database.execute("DELETE FROM transaction_keys WHERE entry_id=?", [id]); try database.execute("DELETE FROM saved_drafts WHERE entry_id=?", [id]) }
    }
    public func exportBackup() throws -> Data {
        let current = try snapshot()
        let plans = current.categoryPlans
        let backup = BackupFile(version: plans.isEmpty ? 1 : 2, exportedAt: Date(), ledgers: current.ledgers, categories: current.categories, entries: current.entries, budgets: current.budgets, defaultLedgerID: current.defaultLedgerID, categoryPlans: plans.isEmpty ? nil : plans)
        let exportEncoder = JSONEncoder(); exportEncoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try exportEncoder.encode(backup)
    }
    public func restoreBackup(_ data: Data) throws {
        guard let backup = try? decoder.decode(BackupFile.self, from: data),
              (backup.version == 1 && backup.categoryPlans == nil) || (backup.version == 2 && backup.categoryPlans != nil),
              !backup.ledgers.isEmpty, backup.ledgers.contains(where: { $0.id == backup.defaultLedgerID && !$0.archived }),
              Set(backup.ledgers.map(\.id)).count == backup.ledgers.count,
              Set(backup.entries.map(\.id)).count == backup.entries.count,
              !backup.categories.isEmpty,
              backup.budgets.allSatisfy({ $0.amount > 0 && $0.amount <= Money.maximum && backup.ledgers.map(\.id).contains($0.ledgerID) }),
              backup.entries.allSatisfy({ $0.amount > 0 && $0.amount <= Money.maximum && backup.ledgers.map(\.id).contains($0.ledgerID) }) else { throw BookkeepingError.invalidBackup }
        let plans = backup.categoryPlans ?? []
        let categories = Set(backup.categories.map(\.id)), ledgers = Set(backup.ledgers.map(\.id))
        guard categories.count == backup.categories.count,
              Set(plans.map(\.id)).count == plans.count,
              plans.allSatisfy({ ledgers.contains($0.ledgerID) && $0.isValid(categories: categories) }) else {
            throw BookkeepingError.invalidBackup
        }
        let retentionDays = try draftRetentionDays()
        try transaction {
            try database.execute("DELETE FROM objects"); try database.execute("DELETE FROM transaction_keys"); try database.execute("DELETE FROM saved_drafts")
            for ledger in backup.ledgers { try put(ledger, kind: "ledger", id: ledger.id) }
            for category in backup.categories { try put(category, kind: "category", id: category.id) }
            for plan in plans { try put(plan, kind: "categoryPlan", id: plan.id) }
            for budget in backup.budgets { try put(budget, kind: "budget", id: budget.ledgerID + ":" + budget.month) }
            for entry in backup.entries {
                try put(entry, kind: "entry", id: entry.id)
                if !entry.transactionID.isEmpty { try database.execute("INSERT INTO transaction_keys(key,entry_id) VALUES(?,?)", [entry.channel + ":" + entry.transactionID + ":" + entry.kind.rawValue, entry.id]) }
            }
            try database.execute("INSERT INTO objects(kind,id,payload) VALUES('setting','defaultLedger',?)", [backup.defaultLedgerID])
            try database.execute("INSERT INTO objects(kind,id,payload) VALUES('setting','draftRetentionDays',?)", [String(retentionDays)])
        }
    }
    public func exportCSV() throws -> String {
        let current = try snapshot()
        func escaped(_ value: String) -> String {
            let protected = ["=", "+", "-", "@", "\t", "\r"].contains(where: { value.hasPrefix($0) }) ? "'" + value : value
            return "\"" + protected.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        let header = ["时间", "类型", "金额", "用途", "商户", "分类", "账本", "渠道", "付款方式", "备注"]
        let rows = current.entries.map { entry in [BookCalendar.format(entry.paidAt, "yyyy-MM-dd HH:mm:ss"), entry.kind.title, Money.text(entry.amount), entry.title, entry.merchant, current.categories.first(where: { $0.id == entry.categoryID })?.name ?? "其他", current.ledgers.first(where: { $0.id == entry.ledgerID })?.name ?? "", entry.channel, entry.paymentMethod, entry.note] }
        return "\u{FEFF}" + ([header] + rows).map { $0.map(escaped).joined(separator: ",") }.joined(separator: "\r\n")
    }
}

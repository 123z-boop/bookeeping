import Foundation

public struct CategoryBudget: Codable, Equatable, Sendable {
    public let name: String
    public let amount: Int64
    public let categoryIDs: Set<String>

    public init(name: String, amount: Int64, categoryIDs: Set<String>) {
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.amount = amount
        self.categoryIDs = categoryIDs
    }

    public func netSpent(in amounts: [String: Int64]) -> Int64 {
        categoryIDs.reduce(0) { $0 + amounts[$1, default: 0] }
    }
}

public struct CategoryBudgetPlan: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let ledgerID: String
    struct Change: Codable, Equatable, Sendable {
        let month: String
        let budget: CategoryBudget?
        let recurring: Bool
    }
    private var changes: [Change]

    init(ledgerID: String, month: String, budget: CategoryBudget, recurring: Bool) {
        id = UUID().uuidString
        self.ledgerID = ledgerID
        changes = [Change(month: month, budget: budget, recurring: recurring)]
    }

    func active(in month: String) -> Change? {
        if let single = changes.first(where: { !$0.recurring && $0.month == month }) { return single }
        return changes.filter { $0.recurring && $0.month <= month }.max { $0.month < $1.month }
    }

    mutating func update(month: String, budget: CategoryBudget, recurring: Bool) {
        // A month-only override leaves the underlying recurring rule in place.
        changes.removeAll { $0.month == month && (recurring || !$0.recurring) }
        changes.append(Change(month: month, budget: budget, recurring: recurring))
    }

    mutating func delete(month: String, includingFuture: Bool) {
        if includingFuture {
            changes.removeAll { $0.month >= month }
        } else {
            changes.removeAll { $0.month == month && !$0.recurring }
        }
        // A nil rule suspends inherited terms for the requested month or range.
        if active(in: month)?.budget != nil {
            changes.append(Change(month: month, budget: nil, recurring: includingFuture))
        }
    }
    var isEmpty: Bool { changes.isEmpty }

    static func validMonth(_ value: String) -> Bool {
        value.utf8.count == 7 && value.range(of: #"^[0-9]{4}-(0[1-9]|1[0-2])$"#, options: .regularExpression) != nil
    }

    func isValid(categories: Set<String>) -> Bool {
        var keys = Set<String>()
        guard !id.isEmpty, !changes.isEmpty else { return false }
        for change in changes {
            guard Self.validMonth(change.month), keys.insert(change.month + (change.recurring ? "r" : "m")).inserted else { return false }
            guard let value = change.budget else { continue }
            guard !value.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  value.amount > 0, value.amount <= Money.maximum, !value.categoryIDs.isEmpty,
                  value.categoryIDs.isSubset(of: categories) else { return false }
        }
        return true
    }
}

public struct CategoryBudgetBalance: Identifiable, Equatable, Sendable {
    public let id: String
    public let budget: CategoryBudget
    public let recurring: Bool
    public let spent: Int64
    public var remaining: Int64 { budget.amount - spent }

    init?(plan: CategoryBudgetPlan, month: String, amounts: [String: Int64]) {
        guard let change = plan.active(in: month), let value = change.budget else { return nil }
        id = plan.id
        budget = value
        recurring = change.recurring
        spent = value.netSpent(in: amounts)
    }
}

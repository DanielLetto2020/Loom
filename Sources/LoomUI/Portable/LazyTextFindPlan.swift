import Foundation

enum LoomLazyTextFindPlan {
    static let defaultBatchRows = 8
    static let rowBudgetSeconds: Double = 0.008
    static let maxProjectedElements = 2048

    static func shouldStopForDeadline(processed: Int, first: Int, now: Double, deadline: Double) -> Bool {
        processed > first && now >= deadline
    }

    static func matchesSearch(searchID: UUID, requestedID: UUID) -> Bool {
        searchID == requestedID
    }
}

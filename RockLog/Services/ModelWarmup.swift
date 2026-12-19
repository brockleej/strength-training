import Foundation
import SwiftData

/// Batch-loads lift records and their sets into a context before a long
/// read-only walk (History's all-time bests, the Progress snapshot).
/// Walking session → record → set one relationship at a time faults every
/// row separately; two up-front fetches fill the context's row cache so the
/// same walk reads from memory. Read-only: changes no data and no results.
enum ModelWarmup {
    struct Token {
        fileprivate let records: [ExerciseRecord]
        fileprivate let sets: [SetRecord]
        var setCount: Int { sets.count }
    }

    /// Keep the returned token alive for the length of the walk.
    @MainActor
    static func liftRecordsAndSets(in context: ModelContext) -> Token {
        let records = (try? context.fetch(FetchDescriptor<ExerciseRecord>())) ?? []
        let sets = (try? context.fetch(FetchDescriptor<SetRecord>())) ?? []
        return Token(records: records, sets: sets)
    }
}

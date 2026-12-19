import SwiftUI
import SwiftData

@Observable
final class HistoryViewModel {
    var modelContext: ModelContext
    var filterDayType: DayType?

    @ObservationIgnored private var bestsCache: (key: BestsKey, value: [UUID: Double])?
    @ObservationIgnored private(set) var bestsComputeCount = 0

    private struct BestsKey: Equatable {
        let sessionIDs: [PersistentIdentifier]
        let historyRevision: Int
    }

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    /// Same answer as `SessionMath.allTimeBestE1RMs(across:)`, computed once per
    /// session list and history change instead of on every History redraw (filter taps,
    /// deletes, tab returns). First compute warms the context in two batch fetches.
    func allTimeBests(for sessions: [WorkoutSession]) -> [UUID: Double] {
        let key = BestsKey(
            sessionIDs: sessions.map(\.persistentModelID),
            historyRevision: HistoryRevision.of(modelContext).value
        )
        if let bestsCache, bestsCache.key == key { return bestsCache.value }
        let warm = ModelWarmup.liftRecordsAndSets(in: modelContext)
        let value = withExtendedLifetime(warm) { SessionMath.allTimeBestE1RMs(across: sessions) }
        bestsComputeCount += 1
        bestsCache = (key, value)
        return value
    }

    /// Group sessions by month/year for section headers, applying the current filter.
    func groupedSessions(from sessions: [WorkoutSession]) -> [(String, [WorkoutSession])] {
        let filtered: [WorkoutSession]
        if let filter = filterDayType {
            filtered = sessions.filter { $0.day == filter && $0.isCompleted && !$0.isPlanned && !$0.isSkippedPlan }
        } else {
            filtered = sessions.filter { $0.isCompleted && !$0.isPlanned && !$0.isSkippedPlan }
        }

        let grouped = Dictionary(grouping: filtered) { session in
            session.date.formatted(.dateTime.month(.wide).year())
        }

        return grouped.sorted { a, b in
            let dateA = a.value.first?.date ?? .distantPast
            let dateB = b.value.first?.date ?? .distantPast
            return dateA > dateB
        }
    }

    func deleteSession(_ session: WorkoutSession) {
        modelContext.delete(session)
        ModelSave.logged(modelContext, action: "HistoryViewModel")
    }
}

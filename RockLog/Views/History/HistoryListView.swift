import SwiftUI
import SwiftData

struct HistoryListView: View {
    @Environment(\.modelContext) private var modelContext
    var workoutVM: WorkoutViewModel?

    @Query(filter: #Predicate<WorkoutSession> { $0.isCompleted == true },
           sort: \WorkoutSession.date, order: .reverse)
    private var sessions: [WorkoutSession]

    @State private var viewModel: HistoryViewModel?
    @State private var showCoachPicker = false
    @State private var exportError: String?
    @AppStorage(CoachAthletePreferences.enabledKey)
    private var coachFeaturesEnabled = false

    var body: some View {
        NavigationStack {
            Group {
                if let vm = viewModel {
                    HistoryContent(viewModel: vm, sessions: sessions)
                } else {
                    ProgressView()
                }
            }
            .navigationTitle("History")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("All history") { exportHistory(onlyNew: false) }
                            .accessibilityIdentifier(AccessibilityID.historyExportAll)
                        Button("New since last export") { exportHistory(onlyNew: true) }
                            .accessibilityIdentifier(AccessibilityID.historyExportNew)
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Export history")
                    .accessibilityIdentifier(AccessibilityID.historyExport)
                }
                if coachFeaturesEnabled {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showCoachPicker = true
                        } label: {
                            Image(systemName: "paperplane")
                        }
                        .accessibilityLabel("Choose workouts to send")
                    }
                }
            }
            .navigationDestination(for: WorkoutSession.self) { session in
                SessionDetailView(session: session, workoutVM: workoutVM)
            }
            .alert("Export", isPresented: Binding(get: { exportError != nil }, set: { if !$0 { exportError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(exportError ?? "")
            }
            .sheet(isPresented: $showCoachPicker) {
                NavigationStack {
                    CoachWorkoutPickerView()
                }
            }
        }
        .onAppear {
            if viewModel == nil {
                viewModel = HistoryViewModel(modelContext: modelContext)
            }
        }
    }

    private func exportHistory(onlyNew: Bool) {
        do {
            let package = try CoachExportService.writeHistoryPackage(from: sessions, onlyNew: onlyNew)
            CoachExportService.present(package, ledgerKey: CoachShareLedger.historyIDsKey)
        } catch {
            exportError = error.localizedDescription
        }
    }
}

private struct HistoryContent: View {
    @Bindable var viewModel: HistoryViewModel
    let sessions: [WorkoutSession]
    @State private var dayCatalog = DayTypeRegistry.shared
    @State private var sessionPendingDelete: WorkoutSession?

    var body: some View {
        let grouped = viewModel.groupedSessions(from: sessions)
        let allTimeBests = viewModel.allTimeBests(for: sessions)

        List {
            if !sessions.isEmpty {
                summaryStrip(allTimeBests: allTimeBests)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))

                filterChips
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
            }

            if grouped.isEmpty {
                EmptyListState(
                    title: "No workouts yet",
                    systemImage: "dumbbell",
                    description: "Complete a workout to see it here."
                )
                .accessibilityIdentifier(AccessibilityID.historyEmpty)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } else {
                ForEach(grouped, id: \.0) { monthLabel, monthSessions in
                    Section {
                        ForEach(monthSessions) { session in
                            NavigationLink(value: session) {
                                HistorySessionRow(
                                    session: session,
                                    prCount: SessionMath.e1RMPRCount(for: session, allTimeBests: allTimeBests)
                                )
                            }
                            .listRowBackground(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(Color.uplift.surface1)
                                    .padding(.vertical, 4)
                                    .padding(.horizontal, 20)
                            )
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 12, leading: 34, bottom: 12, trailing: 34))
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(ListMutationCopy.deleteWorkout, role: .destructive) {
                                    sessionPendingDelete = session
                                }
                            }
                        }
                    } header: {
                        Text(monthLabel)
                            .textCase(.uppercase)
                            .font(.uplift.text(13, weight: .semibold))
                            .tracking(0.4)
                            .foregroundStyle(Color.uplift.fgMuted)
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.uplift.bgElev)
        .confirmationDialog(
            "Delete this workout?",
            isPresented: Binding(
                get: { sessionPendingDelete != nil },
                set: { if !$0 { sessionPendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(ListMutationCopy.deleteWorkout, role: .destructive) {
                if let session = sessionPendingDelete {
                    viewModel.deleteSession(session)
                }
                sessionPendingDelete = nil
            }
            Button("Cancel", role: .cancel) {
                sessionPendingDelete = nil
            }
        } message: {
            if let session = sessionPendingDelete {
                Text("Deletes your \(session.day.rawValue) session from \(session.date.formatted(.dateTime.month(.abbreviated).day())). This can’t be undone.")
            }
        }
    }

    // MARK: - Summary strip (current calendar month, unfiltered)

    private var massUnit: MassUnit { MassUnitPreferences.unit }

    private func summaryStrip(allTimeBests: [UUID: Double]) -> some View {
        let cal = Calendar.current
        let monthSessions = sessions.filter { cal.isDate($0.date, equalTo: .now, toGranularity: .month) }
        let monthVolume = monthSessions.reduce(0.0) { $0 + SessionMath.volume(of: $1) }
        let monthPRs = monthSessions.reduce(0) { $0 + SessionMath.e1RMPRCount(for: $1, allTimeBests: allTimeBests) }

        return HStack(spacing: 12) {
            SummaryStat(label: "This month", value: "\(monthSessions.count)", unit: "sessions")
            Rectangle().fill(Color.uplift.hairline).frame(width: 1)
            SummaryStat(label: "Volume", value: TodayStats.formatCompactVolume(MassMath.exactDisplay(fromPounds: monthVolume, unit: massUnit)), unit: massUnit.rawValue)
            Rectangle().fill(Color.uplift.hairline).frame(width: 1)
            SummaryStat(label: "PRs", value: "\(monthPRs)", tone: .uplift.pr)
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.uplift.surface1)
        }
    }

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FilterChip(label: "All", isSelected: viewModel.filterDayType == nil) {
                    viewModel.filterDayType = nil
                }
                ForEach(dayCatalog.activeDays) { dayType in
                    FilterChip(label: dayType.rawValue, isSelected: viewModel.filterDayType == dayType) {
                        viewModel.filterDayType = dayType
                    }
                }
            }
        }
    }
}

private struct HistorySessionRow: View {
    let session: WorkoutSession
    let prCount: Int

    private var massUnit: MassUnit { MassUnitPreferences.unit }

    var body: some View {
        HStack(spacing: 12) {
            DayChip(dayType: session.day, size: .sm)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(session.day.rawValue)
                        .font(.uplift.text(15, weight: .semibold))
                        .kerning(-0.2)
                        .foregroundStyle(Color.uplift.fg)
                    RotationTrackBadge(track: session.track)
                    if prCount > 0 {
                        HStack(spacing: 3) {
                            Image(systemName: "trophy.fill")
                                .font(.system(size: 11))
                                .accessibilityHidden(true)
                            Text("\(prCount)")
                                .font(.uplift.mono(11, weight: .semibold))
                        }
                        .foregroundStyle(Color.uplift.pr)
                    }
                }
                HStack(spacing: 0) {
                    Text(session.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                        .font(.uplift.text(12, weight: .medium))
                    Text(" · ")
                        .font(.uplift.text(12, weight: .medium))
                    Text("\(TodayStats.formatVolume(MassMath.exactDisplay(fromPounds: SessionMath.volume(of: session), unit: massUnit))) \(massUnit.rawValue)")
                        .font(.uplift.mono(12, weight: .medium))
                    Text(" · ")
                        .font(.uplift.text(12, weight: .medium))
                    Text("\(SessionMath.setCount(of: session)) sets")
                        .font(.uplift.text(12, weight: .medium))
                }
                .foregroundStyle(Color.uplift.fgMuted)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rowAccessibilityLabel)
    }

    private var rowAccessibilityLabel: String {
        var label = "\(session.day.rawValue), \(session.date.formatted(.dateTime.weekday(.wide).month(.wide).day()))"
        if let badge = session.track.badge {
            label += ", \(badge) week"
        }
        label += ", \(TodayStats.formatVolume(MassMath.exactDisplay(fromPounds: SessionMath.volume(of: session), unit: massUnit))) \(massUnit == .kilograms ? "kilograms" : "pounds"), \(SessionMath.setCount(of: session)) sets"
        if prCount > 0 {
            label += ", \(prCount) personal record\(prCount == 1 ? "" : "s")"
        }
        return label
    }
}

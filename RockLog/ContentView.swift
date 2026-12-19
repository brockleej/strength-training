import SwiftUI
import SwiftData

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @State private var workoutViewModel: WorkoutViewModel?
    @State private var healthKitService = HealthKitWorkoutService()
    @State private var cloudKitSyncService = CloudKitSyncService()
    @State private var selectedTab = "workout"
    @State private var appearance = AppAppearanceStore.shared
    /// Tabs that already have a real view. The set only grows, so leaving a
    /// tab keeps its scroll position and navigation stack. Store replacement
    /// resets it because that tears the TabView down.
    @State private var builtTabs = BuiltTabMemory(["workout"])
    @AppStorage(FirstRunPreferences.completedKey) private var hasCompletedFirstRun = false
    @State private var showFirstUseSplitSetup = false
    /// While true the TabView (including Focus / workout list) is torn down
    /// so restore can delete SwiftData rows without those views reading them.
    @State private var storeReplaceInProgress = false
    @State private var pendingProgramImport: PendingProgramImport?
    @State private var pendingIncomingSplit: ProgramDocument?
    @State private var showIncomingSplitConfirm = false
    @State private var showIncomingKeepPlannedConfirm = false
    @State private var incomingFileMessage = ""
    @State private var showIncomingFileMessage = false
    @Bindable private var restoreNotice = RestoreNotice.shared

    var body: some View {
        chrome
            .programImportAlert(pending: $pendingProgramImport) { result, mode in
                finishIncomingProgramImport(result, mode: mode)
            }
            .alert(
                ProgramImportService.importSplitTitle,
                isPresented: $showIncomingSplitConfirm
            ) {
                Button(ProgramImportService.importSplitCancelTitle, role: .cancel) {
                    pendingIncomingSplit = nil
                }
                Button(ProgramImportService.importSplitConfirmTitle) {
                    if let document = pendingIncomingSplit {
                        importIncomingSplit(document)
                    }
                    pendingIncomingSplit = nil
                }
            } message: {
                Text(ProgramImportService.importSplitMessage())
            }
            .alert(
                ProgramImportService.keepPlannedAfterSplitTitle,
                isPresented: $showIncomingKeepPlannedConfirm
            ) {
                Button(ProgramImportService.keepPlannedAfterSplitConfirmTitle) {
                    finishIncomingSplitImport(removedUnusedPlan: false)
                }
                Button(ProgramImportService.removePlannedAfterSplitTitle, role: .destructive) {
                    ProgramImportService.removeUnusedPlannedSessions(context: modelContext)
                    finishIncomingSplitImport(removedUnusedPlan: true)
                }
            } message: {
                Text(ProgramImportService.keepPlannedAfterSplitMessage())
            }
            .alert("RockLog", isPresented: $showIncomingFileMessage) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(incomingFileMessage)
            }
            .alert(
                "Success",
                isPresented: Binding(
                    get: { restoreNotice.message != nil },
                    set: { if !$0 { restoreNotice.dismiss() } }
                )
            ) {
                Button("OK", role: .cancel) { restoreNotice.dismiss() }
            } message: {
                Text(restoreNotice.message ?? "")
                    .accessibilityIdentifier("restore.notice.message")
            }
    }

    private var chrome: some View {
        rootContent
        .modifier(UITestDynamicTypeModifier())
        .tint(appearance.theme.accent)
        .preferredColorScheme(FixedSettings.colorScheme)
        .task { await appearance.applyStoredIcon() }
        .fullScreenCover(isPresented: Binding(
            get: { workoutViewModel != nil && !hasCompletedFirstRun },
            set: { if !$0 { hasCompletedFirstRun = true } }
        )) {
            FirstRunView(showsSplitSetup: showFirstUseSplitSetup) {
                hasCompletedFirstRun = true
            }
        }
        .task {
            #if DEBUG
            if UITestLaunch.isEnabled {
                await bootUITestSession()
                return
            }
            #endif
            // Hydrate iCloud split prefs before first-run UI, so a reinstall
            // does not ask to pick a split that already lives in KVS.
            SeedData.hydrateSplitPreferencesFromICloud()
            MassUnitPreferences.pullFromCloud()
            BodyProfileStore.shared.hydrateFromICloud()
            showFirstUseSplitSetup = SeedData.needsFirstUseSplitSetup(context: modelContext)

            // Show tabs immediately — don't wait on CloudKit / seed.
            DayTypeRegistry.shared.reload(context: modelContext)
            if workoutViewModel == nil {
                workoutViewModel = WorkoutViewModel(
                    modelContext: modelContext,
                    healthKitService: healthKitService
                )
            }
            await Task.yield()

            SeedData.migrateExerciseNames(context: modelContext)
            SeedData.migrateCompoundMuscleGroups(context: modelContext)
            // Dedupe walks every lift's history — only after CloudKit import.

            let exerciseCount = (try? modelContext.fetchCount(FetchDescriptor<Exercise>())) ?? 0
            let hasRemoteSplit = AppDefaults.local.bool(forKey: SeedData.hasConfiguredSplitKey)
                || SeedData.loadSplitSnapshot() != nil
                || SeedData.loadDayPlanSnapshot() != nil
            if exerciseCount == 0 && hasRemoteSplit {
                await cloudKitSyncService.waitBeforeInitialSeedIfNeeded(modelContext: modelContext)
            }

            SeedData.reconcileSplitToSnapshot(context: modelContext)
            SeedData.seedIfNeeded(
                context: modelContext,
                allowEmptyCatalogSeed: true
            )
            DayTypeRegistry.shared.reload(context: modelContext)
            SeedData.persistSplitSnapshotIfAuthoritative(context: modelContext)
            healthKitService.checkAuthorization()
        }
        .onReceive(NotificationCenter.default.publisher(
            for: NSUbiquitousKeyValueStore.didChangeExternallyNotification
        )) { _ in
            #if DEBUG
            if UITestLaunch.isEnabled { return }
            #endif
            MassUnitPreferences.pullFromCloud()
            SeedData.hydrateSplitPreferencesFromICloud()
            SeedData.reconcileSplitToSnapshot(context: modelContext)
            DayTypeRegistry.shared.reload(context: modelContext)
        }
        // Second device often seeds before iCloud import finishes — re-dedupe after sync.
        .onChange(of: cloudKitSyncService.lastSyncDate) { _, newDate in
            guard newDate != nil else { return }
            #if DEBUG
            if UITestLaunch.isEnabled { return }
            #endif
            SeedData.reconcileAfterCloudKitImport(context: modelContext)
            DayTypeRegistry.shared.reload(context: modelContext)
        }
        .onChange(of: workoutViewModel?.wantsFocusOnWorkoutTab) { _, wants in
            guard wants == true else { return }
            selectedTab = "workout"
            workoutViewModel?.wantsFocusOnWorkoutTab = false
        }
        .onReceive(NotificationCenter.default.publisher(for: .rockLogStoreWillReplace)) { _ in
            workoutViewModel?.cancelPendingWork()
            workoutViewModel?.resetAfterStoreReplace()
            storeReplaceInProgress = true
            selectedTab = "settings"
            builtTabs.reset(keeping: "settings")
        }
        .onReceive(NotificationCenter.default.publisher(for: .rockLogStoreReplaced)) { _ in
            if let hk = workoutViewModel?.healthKitService {
                workoutViewModel = WorkoutViewModel(
                    modelContext: modelContext,
                    healthKitService: hk
                )
            } else {
                workoutViewModel?.resetAfterStoreReplace()
            }
            storeReplaceInProgress = false
            selectedTab = "workout"
            builtTabs.reset(keeping: "workout")
        }
        .onOpenURL { url in
            handleIncomingURL(url)
        }
        // Don't auto-prompt HealthKit on cold launch — that dialog can stall the
        // first frame. Settings (and starting a workout) request access instead.
    }

    @ViewBuilder
    private var rootContent: some View {
        if storeReplaceInProgress {
            RockLogLaunchPlaceholder(showsProgress: true)
        } else if let vm = workoutViewModel {
            appTabs(viewModel: vm)
        } else {
            RockLogLaunchPlaceholder(showsProgress: false)
        }
    }

    /// Classic TabView (iOS 17+). The iOS 18 `Tab { }` API is not used so we keep
    /// the minimum deployment at 17.0 for broader TestFlight reach.
    private func appTabs(viewModel vm: WorkoutViewModel) -> some View {
        // Record the selection in this pass. onChange runs later and is
        // dropped while Today faults a long history, which left Settings
        // as an empty placeholder.
        let shown = builtTabs.including(selectedTab)
        return TabView(selection: $selectedTab) {
            WorkoutTabView(viewModel: vm)
                .id(appearance.theme)
                .tabItem { Label("Workout", systemImage: "dumbbell") }
                .tag("workout")
                .accessibilityIdentifier(AccessibilityID.appRoot)
            tab("history", built: shown) {
                HistoryListView(workoutVM: vm)
            }
            .id(appearance.theme)
            .activeWorkoutBar(vm)
            .tabItem { Label("History", systemImage: "clock") }
            .tag("history")
            tab("progress", built: shown) {
                ProgressDashboardView()
            }
            .id(appearance.theme)
            .activeWorkoutBar(vm)
            .tabItem { Label("Progress", systemImage: "chart.line.uptrend.xyaxis") }
            .tag("progress")
            tab("exercises", built: shown) {
                ExerciseLibraryView()
            }
            .id(appearance.theme)
            .activeWorkoutBar(vm)
            .tabItem { Label("Exercises", systemImage: "list.bullet") }
            .tag("exercises")
            tab("settings", built: shown) {
                SettingsView(healthKitService: healthKitService, cloudKitSyncService: cloudKitSyncService)
            }
            .activeWorkoutBar(vm)
            .tabItem { Label("Settings", systemImage: "gear") }
            .tag("settings")
        }
    }

    private func handleIncomingURL(_ url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }
        do {
            let data = try Data(contentsOf: url)
            handleIncomingData(data)
        } catch {
            incomingFileMessage = error.localizedDescription
            showIncomingFileMessage = true
        }
    }

    private func handleIncomingData(_ data: Data) {
        do {
            switch try IncomingRockLogFile.parse(data) {
            case .program(let document):
                pendingProgramImport = PendingProgramImport(
                    document: document,
                    prompt: ProgramImportService.importPrompt(for: document, context: modelContext)
                )
            case .split(let document):
                pendingIncomingSplit = document
                showIncomingSplitConfirm = true
            case .backup:
                incomingFileMessage = "This looks like a backup. Open Settings → Restore from backup to replace data on this phone."
                showIncomingFileMessage = true
            }
        } catch {
            incomingFileMessage = error.localizedDescription
            showIncomingFileMessage = true
        }
    }

    #if DEBUG
    /// Seed the preset, then optionally present an injected file. Skips
    /// iCloud hydration and the stock catalog (except the empty preset,
    /// which matches a real first launch).
    @MainActor
    private func bootUITestSession() async {
        let exerciseCount = (try? modelContext.fetchCount(FetchDescriptor<Exercise>())) ?? 0
        let keepExisting = UITestLaunch.keepsRelaunchStore && exerciseCount > 0
        if !keepExisting {
            UITestFixture.seed(UITestLaunch.preset, context: modelContext)
        }
        DayTypeRegistry.shared.reload(context: modelContext)
        showFirstUseSplitSetup = UITestLaunch.preset == .empty && !keepExisting
        if workoutViewModel == nil {
            workoutViewModel = WorkoutViewModel(
                modelContext: modelContext,
                healthKitService: healthKitService
            )
        }
        if let data = UITestLaunch.injectedFileData() {
            handleInjectedUITestFile(data)
        }
    }

    @MainActor
    private func handleInjectedUITestFile(_ data: Data) {
        do {
            switch try IncomingRockLogFile.parse(data) {
            case .backup(let backup):
                UITestLaunch.pendingBackupData = backup
            default:
                handleIncomingData(data)
            }
        } catch {
            incomingFileMessage = error.localizedDescription
            showIncomingFileMessage = true
        }
    }
    #endif

    private func importIncomingSplit(_ document: ProgramDocument) {
        do {
            try ProgramImportService.importSplit(document, context: modelContext)
            if ProgramImportService.hasUnusedPlannedSessions(context: modelContext) {
                Task { @MainActor in
                    showIncomingKeepPlannedConfirm = true
                }
            } else {
                finishIncomingSplitImport(removedUnusedPlan: false)
            }
        } catch {
            incomingFileMessage = error.localizedDescription
            showIncomingFileMessage = true
        }
    }

    private func finishIncomingSplitImport(removedUnusedPlan: Bool) {
        incomingFileMessage = ProgramImportService.importSplitResultMessage(
            removedUnusedPlan: removedUnusedPlan
        )
        Task { @MainActor in
            showIncomingFileMessage = true
        }
    }

    /// No result alert on success: Workout opens on What's next, which shows the new plan.
    /// A file that is already on the phone changes nothing, so that one says so.
    private func finishIncomingProgramImport(
        _ result: Result<ProgramImportResult, Error>,
        mode: ProgramImportMode
    ) {
        switch result {
        case .success(let imported):
            if imported.summary.sessionCount == 0 {
                incomingFileMessage = ProgramImportService.resultMessage(summary: imported.summary, mode: mode)
                Task { @MainActor in showIncomingFileMessage = true }
            } else {
                selectedTab = "workout"
            }
        case .failure(let error):
            incomingFileMessage = error.localizedDescription
            Task { @MainActor in showIncomingFileMessage = true }
        }
    }

    @ViewBuilder
    private func tab<Content: View>(
        _ id: String,
        built: Set<String>,
        @ViewBuilder content: () -> Content
    ) -> some View {
        if LazyTabContent.isBuilt(id: id, in: built) {
            content()
        } else {
            Color.uplift.bgElev.ignoresSafeArea()
        }
    }
}

/// Which lazy tabs have a real view. The selected tab is included in this
/// pass, and every tab that was already built stays so its scroll position
/// and navigation stack survive switching away.
enum LazyTabContent {
    static func builtIDs(selected: String, already: Set<String>) -> Set<String> {
        var next = already
        next.insert(selected)
        return next
    }

    static func isBuilt(id: String, in built: Set<String>) -> Bool {
        built.contains(id)
    }
}

/// Grows during the body that selects a tab. Assigning @State from body is
/// a later update, and that update is dropped while Today faults a long history.
final class BuiltTabMemory {
    private var ids: Set<String>

    init(_ ids: Set<String>) {
        self.ids = ids
    }

    func including(_ selected: String) -> Set<String> {
        ids = LazyTabContent.builtIDs(selected: selected, already: ids)
        return ids
    }

    func reset(keeping id: String) {
        ids = [id]
    }
}

/// Applies a launch-argument content size during UI tests. Release is a no-op.
private struct UITestDynamicTypeModifier: ViewModifier {
    func body(content: Content) -> some View {
        if let size = UITestLaunch.dynamicTypeSize {
            content.dynamicTypeSize(size)
        } else {
            content
        }
    }
}

/// Matches LaunchScreen.storyboard so the handoff does not flash.
struct RockLogLaunchPlaceholder: View {
    var showsProgress: Bool

    var body: some View {
        ZStack {
            Color.uplift.bgElev.ignoresSafeArea()
            VStack(spacing: 18) {
                Image("LaunchGlyph")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 132, height: 63)
                Text("RockLog")
                    .font(.system(size: 34, weight: .bold, design: .default))
                    .tracking(-0.6)
                    .foregroundStyle(Color.uplift.accent)
                Text("STRENGTH · PHYSIQUE")
                    .font(.system(size: 11, weight: .medium))
                    .tracking(1.2)
                    .foregroundStyle(Color.uplift.fgDim)
                if showsProgress {
                    ProgressView()
                        .tint(Color.uplift.accent)
                        .padding(.top, 8)
                }
            }
            .offset(y: -12)
        }
    }
}

# AGENTS.md

Project briefing for coding agents (and humans) working in this repository.

> **Note:** This is a Swift/iOS project. Global instructions referencing Angular/TypeScript best practices do **not** apply here.

# RockLog (Strength Training iOS App)

## Project Overview

RockLog is a native iOS strength-training app built with SwiftUI and SwiftData. Users log gym workouts, track sets/reps/weight, rest timers, assisted lifts, and body metrics (Navy BF% → FFMI). Data is on-device via SwiftData with optional iCloud/CloudKit sync (`iCloud.com.lee.lift2026`); HealthKit can start/stop Apple Fitness workouts on device.

- **Language:** Swift 6
- **Platform:** iOS 26.2+ (minimum deployment target)
- **Build:** Xcode 16+ (`.xcodeproj` — no SPM, CocoaPods, or package manager)
- **Frameworks:** SwiftUI, SwiftData, Swift Charts, HealthKit, CloudKit (all built-in)

## Build & Run

```bash
# Build for simulator
xcodebuild -scheme RockLog -destination 'platform=iOS Simulator,name=iPhone 17'

# Open in Xcode
open RockLog.xcodeproj

# RockCoach companion (Path 1 — in this GitHub repo, not TestFlight)
xcodebuild -scheme RockCoach -destination 'platform=iOS Simulator,name=iPhone 17' build
```

### Tests

```bash
# Run all iOS tests
xcodebuild test -scheme RockLog -destination 'platform=iOS Simulator,name=iPhone 17'

# Run a specific test class
xcodebuild test -scheme RockLog -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:RockLogTests/<TestClassName>
```

No lint commands are configured.

### ProgressionLab (macOS dev tool)

Local-only macOS app for visualizing and tuning the progression algorithm. Never ships to TestFlight (separate scheme, not part of the Xcode Cloud workflow). This repo has no ProgressionLab design doc (an older note pointed at `docs/superpowers/specs/2026-05-03-progression-lab-design.md`, which is not here).

```bash
# Build the macOS dev tool
xcodebuild -scheme ProgressionLab -destination 'platform=macOS' build

# Run its tests
xcodebuild test -scheme ProgressionLab -destination 'platform=macOS'
```

### Deployment

**Xcode Cloud auto-deploys RockLog on every push to `main` to TestFlight.** RockCoach is in this repo but must not be a Cloud/TestFlight product (`ci_pre_xcodebuild.sh` fails that scheme). Treat `main` as a release branch for RockLog. Direct pushes to `main` are allowed; PRs are optional.

### Local-dev caveats

- **HealthKit features require a physical device** — they will not function in the simulator.
- **CloudKit sync** requires a paid Apple Developer team, the iCloud entitlement, and a signed-in iCloud account on device. Container: `iCloud.com.lee.lift2026`.

## Architecture

**MVVM** with SwiftUI's `@Observable` macro.

```
Models/        -> SwiftData @Model classes (Exercise, WorkoutSession, ExerciseRecord, SetRecord,
                  SplitDay, BodyMetricEntry, TrainingBlock) + day/rotation types, SeedData
ViewModels/    -> @Observable classes managing state per feature (incl. BodyMetricsViewModel)
Views/         -> SwiftUI views by feature (DesignSystem, Today, Workout, History, Progress, Library, Settings)
Services/      -> Backup, coach export/share, progression, E1RM, PRs, rest timer, body composition (Navy/FFMI),
                  HealthKit, CloudKit status, gym pass, split schedule
Shared/CoachFormat/ -> rocklog.coach.session codec (RockLog export + RockCoach import)
RockCoach/     -> Companion app target (com.lee.rockcoach): import files, roster, session, set comparison
Utilities/     -> PreviewSampleData (preview helpers only)
```

### Key Patterns

- **State:** Use `@Observable` for ViewModels. Use `@Query` for reactive SwiftData reads. Use `@Bindable` for mutable ViewModel bindings. Use `@State` for local view state only.
- **Dependency injection:** Pass `ModelContext` via initializer into ViewModels — never access it directly from views.
- **SwiftData relationships:** Always define cascade delete rules on parent-side relationships.
- **CloudKit sync:** SwiftData uses `cloudKitDatabase: .automatic` with the `iCloud.com.lee.lift2026` container. `CloudKitSyncService` monitors account status and sync events in Settings.
- **HealthKit:** `HealthKitWorkoutService` handles authorization, starting/stopping Apple Fitness workouts, and saving workout metadata. Always check authorization status before performing HealthKit operations.
- **SwiftData schema:** `RockLogApp` opens `Schema(versionedSchema: RockLogSchemaV1.self)` with `RockLogMigrationPlan` (no stages yet). V1 is the current model list and is frozen. This landed on `main` in `eb497bd` and is **not on TestFlight yet**. The next model or stored field is `RockLogSchemaV2` plus one lightweight stage. CloudKit will not run a heavy stage. Also add new models to `PreviewSampleData`. Weights are stored as pounds. There is no kilogram setting yet — see [docs/specs/units-bodyweight-machine-stacks.md](docs/specs/units-bodyweight-machine-stacks.md).
- **Backup:** export on `main` includes `trainingBlocks` and `bodyMetrics`. A missing key keeps rows already on the phone. An empty array clears them. Invalid files are rejected before restore. Unknown `trainingMode` values are skipped and counted. Same commit as the schema, **not on TestFlight yet**.
- **Monthly overload:** `Shared/CoachFormat/MonthlyOverload.swift` feeds the Progress card and RockCoach. On `main` as of `a877aad` (pull request #10, **not on TestFlight yet**) a month is half-open: `start <= date < end`. Midnight on the 1st belongs to the month that is starting. `DateInterval.contains` is not the membership test. The TestFlight binary can still count that instant in both months.

## SwiftUI Conventions

### Design System ("Refined Native")

All screens compose the shared design system in `Views/DesignSystem/` — do not introduce ad-hoc styling:

- **Colors:** `Color.uplift.*` tokens only (surfaces, foregrounds, ice accent, day-type inks/washes, semantic up/down/pr, Apple-Health greens). Never hardcode hex values outside `Tokens.swift`.
- **Typography:** `Font.uplift.display/text/mono`. Hero/stat numerals use the `Num` component (SF Pro Display + tabular digits); small data numerals and live-ticking values use `Font.uplift.mono`.
- **Components:** `DayChip`, `UpliftStepper`, `UpliftSegmentedControl`, `GlassHeader`, `PillBottomBar`, `SectionHeader`, `HealthKitCard`, `Stat`/`SummaryStat`/`BigStat`, `FilterChip`, `SearchField`, `CircleButton`, `AddItemRow`, `EmptyListState`, reorder helpers in `ListMutationPatterns.swift`.
- **Appearance:** the app is locked to dark (`.preferredColorScheme(.dark)` + ice `.tint` in `ContentView`). Cards use continuous-corner rounded rectangles (14–20pt).
- **Shared math:** the Epley estimate lives in `E1RM.estimate` and per-session aggregates in `SessionMath` — never re-inline the formula.

### List mutation patterns

Keep remove / reorder / add **identical** across ordered lists (day plan, training split days, etc.):

| Action | Pattern |
|--------|---------|
| **Remove (soft)** | Verb **Remove** (from day / workout). Long-press the row, then tap Remove. Library rows use List `.swipeActions` with `allowsFullSwipe: false`. |
| **Delete (hard)** | Verb **Delete**. A logged set uses List `.swipeActions(allowsFullSwipe: true)` plus the same **Delete** in `.contextMenu`, then an Undo toast for about 5 seconds. A split day uses the same swipe, and the action still opens the **Delete day** confirm. |
| **Reorder** | Long-press the number + drag (no Edit/Done, no system move handles). Shared `UUIDListDropDelegate` / `reorderDragSource` / `reorderDropTarget`. Hint: `ListMutationCopy.reorderAndRemove`. |
| **Add to context** | Dashed `AddItemRow` (“Add exercise” / “Add day”). Exercise-in-context uses `AddExerciseSheet` (Library \| New). Library toolbar `+` is create-only. |
| **Empty lists** | `EmptyListState` with optional primary `AddItemRow`. |

Copy constants live in `ListMutationCopy` — do not invent parallel labels.

### Previews

Use `PreviewSampleData` (in `Utilities/`) for all SwiftUI previews that require a `ModelContainer`. Do not create inline preview data — extend `PreviewSampleData` if new models need preview support.

```swift
#Preview {
    SomeView()
        .modelContainer(PreviewSampleData.container)
}
```

## App Icon

The build setting `ASSETCATALOG_COMPILER_APPICON_NAME` is `AppIcon`. That asset catalog image is the primary Home Screen icon (orange on slate). Denim, pale blue-grey, green, and reddish are alternate icons in the same catalog (`AppIconDenim`, `AppIconPale`, `AppIconGreen`, `AppIconReddish`). `RockLog.icon` is kept in the repo as Icon Composer source for the orange artwork and is excluded from the RockLog target so it does not replace those catalog icons.

## Git Conventions

Use conventional commits:

```
feat: adds X feature
fix: resolves Y bug
refactor: improves Z
```

Direct pushes to `main` are allowed (every push auto-deploys to TestFlight, so confirm work is ready before pushing). Use feature branches + PRs when you want review before shipping. Keep work focused — one feature or fix per commit/PR.

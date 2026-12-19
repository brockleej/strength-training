<div align="center">
  <img src="docs/screenshots/app_icon.png" alt="RockLog Icon" width="120" />
  <h1>RockLog</h1>
  <em>Log the session. Own the data. See the trend.</em>
  <br>
  <em>A native iOS strength tracker — SwiftUI · SwiftData · built for how people actually train.</em>
  <br><br>

  <img src="https://img.shields.io/badge/Platform-iOS_26.2+-000000?style=flat-square&logo=apple&logoColor=white" />
  <img src="https://img.shields.io/badge/Swift-6-FA7343?style=flat-square&logo=swift&logoColor=white" />
  <img src="https://img.shields.io/badge/SwiftUI-blue?style=flat-square&logo=swift&logoColor=white" />
  <img src="https://img.shields.io/badge/SwiftData-CloudKit-0A84FF?style=flat-square&logo=apple&logoColor=white" />
  <img src="https://img.shields.io/badge/License-MIT-green?style=flat-square" />
</div>

---

## Origin & credit

**RockLog is a continuation of work started by [Daniel Kuhlwein](https://github.com/danielkuhlwein).**

Daniel designed and shipped the **original strength-training app**: the architecture, core logging model, progression engine, progress visualization direction, HealthKit/CloudKit foundations, backup path, and design-system bones. That is the **previous distro** this repo stands on. Most of the structure you still navigate every day is his.

This fork (**RockLog**) is maintained by [Lee Brock](https://github.com/brockleej) as a personal hobby log — branding, training-style features, and day-to-day polish layered **on top of** that foundation. **Credit for the original product and framework belongs to Daniel.** Lee is not claiming authorship of that core work.

| | Role |
| --- | --- |
| **[Daniel Kuhlwein](https://github.com/danielkuhlwein)** | **Original author** — app architecture, core product, progression, HealthKit/CloudKit/backup foundations, design-system direction |
| **[Lee Brock](https://github.com/brockleej)** | Maintainer of this fork (RockLog branding, freeform training UX, body metrics, gym pass, session-flow polish) |
| **[Grok](https://x.ai)** (xAI) | Pair-programming collaborator on later features, refactors, and docs |

> [!NOTE]
> **RockLog** (this fork) is a hobby project shaped around real gym use: freeform splits, assisted lifts, rest habits, body measurements / FFMI, gym pass, dark UI. Data is on-device (SwiftData) with optional **iCloud sync**. Export a JSON backup anytime.
>
> **How to use the app:** [User guide](docs/USER-GUIDE.md) — Today, workout overview, logging (assist, sides, warm-up, Done), History, Progress, Exercises.
>
> **Programs** (split, day plans, planned-workout import) opens from the Workout tab. **Settings** is Workout defaults, Units, Gyms, Data & Backup, and About. The app is always dark. A workout timer stays on screen on every tab while a session is open.

---

## What’s from the previous distro (Daniel)

These are the backbone of the app — **originating with the original project**, even where this fork has since renamed, restyled, or extended them:

### Architecture & platform
- **MVVM + SwiftUI + SwiftData** app structure and dependency injection patterns
- **Core models** — `Exercise`, `WorkoutSession`, `ExerciseRecord`, `SetRecord` and cascade relationships
- **Schema / seed catalog** for stock exercises
- **Shared progression algorithm** (`Shared/Algorithm/`, pure functions + types)
- **ProgressionLab** (macOS) for visualizing/tuning progression
- **JSON backup export / restore** pipeline
- **HealthKit** workout start/stop and effort rating path
- **CloudKit / iCloud** integration path (enable/disable, container-oriented setup)
- **Design-system direction** — tokenized surfaces, shared components, dark “refined” aesthetic roots
- **Haptics**, glass-style headers, and general native-feel UI approach

### Product capabilities (original)
- **Workout logging** — weight, reps, sets, warm-ups
- **Training modes** — strength vs endurance (high weight / low reps vs the reverse)
- **Progressive overload suggestions** and aggressiveness settings
- **E1RM** (Epley) estimates and **PR** detection / celebration concepts
- **History** — completed sessions list and session detail
- **Progress tab** — dashboard, charts, exercise drill-down foundation
- **Exercise library** — catalog + custom exercises, day assignment (as originally modeled)
- **Day types** and multi-day training structure (as first shipped)
- **Today / start-session** flow and active-session management
- **Settings** surface for preferences and data management

If you are evaluating “who built the app,” start here: **the previous distro is the product’s spine.**

---

## What’s added or heavily evolved in RockLog (this fork)

Layered on the foundation above for a more freeform, physique-aware gym log:

### Training & session UX
- **Freeform training splits** — user-defined ordered day types (`SplitDay`), presets, icons/colors
- **Rolling vs weekly schedule** modes
- **A/B rotation tracks** on exercises and sessions
- **Focus flow** overhaul — multi-lift navigation, **last-vs-this** set rows, superscript weight/rep deltas
- **Explicit “Done with this lift”** (any set count) + **Next** that skips only marked-done lifts
- **Finish prompt** when every lift is marked done
- **Swipe left to delete** an extra logged set (full swipe deletes; long-press has the same Delete). **Undo** stays on screen for about 5 seconds. Split-day delete still asks first.
- **Last / Target** on a workout row switches that line. It is a button, not a hidden tap.
- A planned-workout file whose `schemaVersion` is newer or unknown is rejected, and the message includes the version number. Older files in the supported range still import.
- **Per-exercise notes** — difficulty / next time / modifications (Focus + Edit); Cancel/Save stay on screen if the keyboard opens
- **Session duration** — first logged set → last logged set (not Start→Finish wall clock)
- **Rest timer** — defaults + **per-exercise** on/off (supersets), countdown sounds
- **Pounds or kilograms** — Settings → Units, default pounds. Each set keeps the number you entered. Steppers use 5 lb or 2.5 kg. Plates are a 45 lb bar or a 20 kg bar.
- **Each-side** volume doubling
- **History reopen for edit** without dropping the session from History
- **Gym pass** — one Today button. Settings → Gym Access holds barcodes, an app (Kisi or a custom link), or a web link. With several gyms it uses the nearest within 150 m, and only asks for location when you tap the button or start a workout.

### Body & progress
- **Body metrics** log (weight, waist, neck, chest, arm, hips)
- **US Navy body-fat → FFMI** muscularity index, bands, trends
- Height / sex profile wiring for composition math
- Progress dashboard polish and range/lift presentation (built on the original Progress tab)
- **This month vs last month** best set per lift (Progress and RockCoach). On `main` (`a877aad`, pull request #10, **not on TestFlight yet**) a workout at the exact start of a month counts only in the month that is starting. The TestFlight build can still show that workout in both months.

### Planned training and the coach app
- **Planned workouts** — a next-up list on Today (file order). Focus shows last time, the plan, and this session.
- **Import training split** and one **Instructions for AI** file (program and split).
- **History → Export**: all history or only workouts not exported yet, as a `.rocklogcoach` file (`rocklog.coach.batch` v1).
- **RockCoach** companion in this repo (local builds, not TestFlight): send this workout, last week, a chosen list, or unsent workouts.

### Brand, design, ops
- **RockLog** name (App Store: *RockLog* · subtitle e.g. *Strength training gym log*), icon (Icon Composer), launch screen
- **Uplift / Refined Native** token polish (ice accent, `Num`/mono stats, list mutation patterns)
- **CloudKit re-enable** for paid team (`iCloud.com.lee.lift2026`), sync status UI, post-import seed dedupe
- TestFlight / Xcode Cloud oriented workflow notes for this fork’s `main`

Many UI screens still **sit on original ViewModels and services**; RockLog changes are often presentation, product rules, and new models (e.g. body metrics, split days) rather than a greenfield rewrite.

---

## Why this fork exists

| Problem | Approach in RockLog |
| --- | --- |
| Rigid programs | Freeform splits and day plans |
| Logging mid-set is awkward | Focus flow, steppers, Done / Next |
| Assisted work breaks math | Assist flag + effective load |
| Physique tracking is separate | Body metrics + FFMI |
| Membership card is another app | Gym pass |

## Screenshots

Dark UI from a real log (August 2026, iPhone 17 Pro Max). These frames predate the planned-workout list on Today and the last / plan / this session columns. App Store 6.9" frames live in [`docs/screenshots/asc-6.9/`](docs/screenshots/asc-6.9/). What each file is: [docs/SCREENSHOTS.md](docs/SCREENSHOTS.md).

<p align="center">
  <img src="docs/screenshots/workout.png" alt="Focus: Hack Squat last vs this" width="200" />
  <img src="docs/screenshots/exercises.png" alt="Exercise library" width="200" />
  <img src="docs/screenshots/history.png" alt="History list" width="200" />
  <img src="docs/screenshots/progress.png" alt="Progress: strength score and FFMI" width="200" />
</p>

<p align="center">
  <sub>Focus (last vs this) · Exercises · History · Progress (strength score + body)</sub>
</p>

## Feature map (full product)

### Training session
- **Today** — day picker, week rotation (A/B/All), resume or start, gym pass. While planned workouts are waiting, a next-up list replaces the day cards.  
  *(day/start session: previous distro · split/rotation/pass/planned list: RockLog)*
- **Exercise list** — overview, recipe/target secondary line, progress by **marked-done** lifts  
  *(list foundation: previous distro · done tracking: RockLog)*
- **Focus** — weight × reps steppers, strength/endurance mode, last-vs-this (last / plan / this session when a plan is loaded), Warm · Log · Done  
  *(logging core: previous distro · layout / done / last-vs-this: RockLog)*
- **Rest timer**, **assist**, **each-side** — RockLog
- **Progression suggestions**, **PR celebration**, **HealthKit** — previous distro (still central)

### History
- List + detail, volume/PR callouts — **previous distro**
- Safe reopen-for-edit — **RockLog**

### Progress & body
- Dashboard, charts, drill-down — **previous distro** (evolved in both)
- Body metrics + Navy/FFMI — **RockLog**
- This month vs last month best set — **RockLog**. Midnight at the start of a month counts in the new month only on `main` (`a877aad`, **not on TestFlight yet**).

### Library & settings
- Exercise library, backup, HealthKit settings, progression aggressiveness — **previous distro**
- Freeform split editor, rest timer prefs, body profile, gym pass, iCloud status polish, planned-workout import, split import, Instructions for AI, RockCoach send — **RockLog**

### Design
- Tokenized dark UI direction — **previous distro**
- RockLog branding, ice uplift polish, list mutation conventions — **RockLog**

## Architecture

**MVVM** with SwiftUI `@Observable` ViewModels and SwiftData — as established in the original app.

```mermaid
graph LR
    A["SwiftUI Views"] --> B["ViewModels"]
    B --> C["SwiftData Models"]
    B --> F["Progression / SessionMath / PRs"]
    B --> G["BodyCompositionMath"]
    B --> E["HealthKit"]
    B --> K["CloudKit status"]
    C --> D["On-device store + CloudKit"]

    style A fill:#1a1a2e,stroke:#7dd3fc,color:#fff
    style B fill:#1a1a2e,stroke:#7dd3fc,color:#fff
    style C fill:#1a1a2e,stroke:#0f3460,color:#fff
    style D fill:#1a1a2e,stroke:#0f3460,color:#fff
    style E fill:#1a1a2e,stroke:#0f3460,color:#fff
    style F fill:#1a1a2e,stroke:#0f3460,color:#fff
    style G fill:#1a1a2e,stroke:#0f3460,color:#fff
    style K fill:#1a1a2e,stroke:#0f3460,color:#fff
```

| Layer | Role |
| --- | --- |
| **Views** | UI only; bind to VMs / `@Query` |
| **ViewModels** | Feature state; `ModelContext` injected |
| **Models** | SwiftData `@Model` graph; cascade deletes on parents |
| **Services** | Progression, E1RM, PRs, rest timer, Navy/FFMI, HealthKit, CloudKit, backup, schedule |
| **DesignSystem** | Shared tokens and components |

**Stack:** Swift 6 · iOS 26.2+ · Xcode 16+ · SwiftUI · SwiftData · Swift Charts · HealthKit · CloudKit  
**App Store name:** RockLog · **Home screen:** RockLog · **Bundle ID:** `com.lee.lift2026` (unchanged)  
**Suggested subtitle:** Strength training gym log  
**Sync (this fork):** `cloudKitDatabase: .automatic`, container `iCloud.com.lee.lift2026`  
**Icon (this fork):** asset catalog `AppIcon` (orange on slate), plus alternate icons for denim, pale blue-grey, green, and reddish

## Getting started

### Prerequisites
- Xcode 16+
- iOS 26.2+ simulator or device
- Apple Developer team for device / TestFlight / CloudKit

### Build & run

```bash
git clone https://github.com/brockleej/strength-training.git
cd strength-training

open RockLog.xcodeproj
# or
xcodebuild -scheme RockLog -destination 'platform=iOS Simulator,name=iPhone 17'

# RockCoach companion (local only, not TestFlight)
xcodebuild -scheme RockCoach -destination 'platform=iOS Simulator,name=iPhone 17' build
```

Set your **signing team** on the app target → Signing & Capabilities, then Run.

### Tests

```bash
xcodebuild test -scheme RockLog -destination 'platform=iOS Simulator,name=iPhone 17'
```

### ProgressionLab (macOS, local only)

Part of the **original** project — visualizer/tuner for the progression algorithm. Not on TestFlight.

```bash
xcodebuild -scheme ProgressionLab -destination 'platform=macOS' build
xcodebuild test -scheme ProgressionLab -destination 'platform=macOS'
```

### Local caveats
| Feature | Note |
| --- | --- |
| **HealthKit** | Physical device |
| **CloudKit** | Paid team, iCloud entitlement, signed-in iCloud |
| **Backup** | Settings → Export before a restore. Contents are described under [Backup (in TestFlight 1.1 and 1.2)](#backup-in-testflight-11-and-12). |

## TestFlight

**Xcode Cloud** on this fork ships **RockLog** (`com.lee.lift2026`) to internal TestFlight on every push to **`main`**. **RockCoach** lives in this repo for local Xcode builds — it is not on TestFlight.

Current builds for the internal groups (Lee Only and Friends):

- **1.1 (1)** — built from `fae17c6` on Oct 30, 2026.
- **1.2 (1)** — built from branch `cursor/rocklog-1.2` on Oct 31, 2026. Xcode Cloud was at its monthly limit, so this build was archived on a local Mac and uploaded to App Store Connect by hand. It is not on `main` yet.
- **1.2.1 (2)** — patch on `cursor/rocklog-1.2`. Marketing version in the RockLog target is 1.2.1, build 2 (build 1 was never uploaded). Uploaded by hand Nov 14, 2026 to Lee Only; the Friends group received it automatically.
- **1.2.2 (1)** — on branch `cursor/rocklog-1.2.2`, built on top of 1.2.1. Uploaded by hand Nov 26, 2026; Friends and Lee Only have it.
- **1.2.3 (1)** — on branch `cursor/rocklog-slim`, built on top of 1.2.2. Marketing version 1.2.3, build 1. Uploaded by hand Nov 29, 2026 to the Friends group.
- **1.2.4 (1)** — on branch `cursor/rocklog-slim`, built on top of 1.2.3. Marketing version 1.2.4, build 1 (app and rest widget). Uploaded by hand Nov 30, 2026 to the Friends group.
- **1.2.5 (1)** — on branch `cursor/rocklog-mig26`, built on top of 1.2.4 (`5fa4829`). Marketing version 1.2.5, build 1 (app and rest widget). Includes the 1.2.5 import dialog plus the iOS 26 store-open fix. Uploaded by hand Dec 5, 2026 to the Friends group.
- **1.2.6 (1)** — on branch `cursor/rocklog-mig26`. Marketing version 1.2.6, build 1 (app and rest widget). Adds five slate accent themes and matching Home Screen icons.

### What's new in 1.2.6

RockLog stays dark. You can now choose from five slate accent themes and matching Home Screen icons in **Settings → Appearance**: Orange (the new default), Denim, Pale blue-grey, Green, and Reddish. Your choices are saved on this phone and are not in backups.

### What's new in 1.2.5

From Lee's hotel-workout report (Dec 3, 2026):

- **One question when you open a planned-workout file.** The alert says **Add N workouts from this file?** (N is counted from the file) and names what it would replace. **Replace my next workout (Legs)** or **Replace my next N workouts** swaps the next N waiting workouts for the file's, and everything after them stays in order. If nothing is waiting it names your next N split days. **Add to the end of my plan** puts the file after everything already planned. **Cancel** changes nothing.
- **Add no longer jumps the line.** In 1.2.4 a file added on top of waiting workouts started its order at zero again, so a new workout could land in front of the next one. Added files now go after the plan, as one block.
- **Gone:** the second "Also change your weekly days?" question, **Start this block today**, and **Replace upcoming planned days**. Opening a file never changes your split or your History. Settings and Programs use the same alert.

### What's new in 1.2.4

From Lee's notes on 1.2.3 (Nov 30, 2026):

- **Export your history.** History has an Export button (share icon) with two choices: **All history** or **New since last export**. It writes the RockCoach workout file (every set's weight, reps, warm-up, each-side and assisted flags, plus each workout's date, notes, effort and gym). A workout only counts as exported after the share goes through, so cancelling keeps it in the next "new" export. The Programs "Export planned workouts" button (built after 1.2.3, never shipped) is gone.
- **Gym pass.** When a gym has a barcode but no name, the sheet says **Add a name to save**; tapping it jumps back to the Name field. A gym pass saved by an older build in the old single-barcode spot is copied back into the gyms list. If iCloud's gyms list comes back empty, the list saved on this phone is used.
- **Rest timer stops after Finish.** Finishing, discarding or deleting a workout ends rest completely: the countdown, the "Rest is over" alert, the Live Activity and the sound. A relaunch with no open workout clears any leftover alert.
- **Louder rest-done cue.** Three brighter notes at full level and a stronger buzz. An audiobook or music dips briefly for the cue and comes back; it never pauses. On a locked phone the alert follows the iPhone's Ringer and Alerts volume.
- **First-run split choices explained.** Each split on the first screen has a "Best for" line and a one-line summary. New split: **Desk Reset**, best for office workers (Lower, Upper, Full Body, with extra back, glute and hip work).

### What's new in 1.2.3

A slimmer, faster, less cluttered build (Lee's picks, Nov 29, 2026):

- **Faster.** Logging a set, the workout list and History do less work each time, so they respond quicker.
- **Cleaner exercise screen.** Prev / Next sit in the header with a one-line heart-rate chip. Load type moved into the ••• menu. Machine steps open from the weight step hint. Rest shows as a small pill when idle (tap to start rest, hold to turn auto-rest on or off). Assist and Sides show only when a lift uses them. Last time, plates and warm-up share one line. The note is a 📝 icon by the lift name. The swipe hint hides after a few workouts.
- **PR banner** instead of fireworks.
- **Set 2 fills in from set 1** instead of opening at 0 lb × 10.
- **Shorter Settings.** Five settings that were rarely changed now use one fixed value.
- **Removed:** the hidden half-built parts (rest learning, a pin-list stub, the old barcode migration) and the unused program export code. Backups, planned-workout files and RockCoach files are unchanged.

### What's new in 1.2.2

From Lee's notes on 1.2.1 (Nov 14 and Nov 19, 2026):

- **A/B week on What's Next.** Queue rows, the Start button and the planned-workout preview say **Lower A**, **Upper B**, **Start Lower A**. The week comes from the planned session itself. A plan with no A/B week still says just the day.
- **Back into a lift after Done.** After you tap Done, the next lift shows a bar at the top: "Bench Press done · **Edit sets**". One tap goes straight back to it. Tap a set to edit it, or swipe it to delete it. On the workout list a done lift now says **Edit** and still opens. Editing a set reopens the lift, as before, so tap Done again when you are finished.
- **Machine weight steps on the stepper.** When a lift has a machine step (Machine steps → Every 10 lb, Every 15 lb…), the weight **+ / −** moves by that step. Tap the step hint to drop to 5, 1 or 0.5 lb for one set, then back around to the machine step. Planned targets still round to the machine's step when the lift opens.
- **Machine steps in planned-workout files.** A `.rocklogprogram` exercise may carry `weightIncrementLbs` (e.g. `10` for a kneeling hamstring curl, `15` for a leg extension). Importing sets that lift's step at Home and rounds the file's targets to it (a tie rounds down). A step you already picked on the phone wins. Older files without the field import exactly as before, and older RockLog builds ignore it. Backups already carry machine steps.

### What's new in 1.2.1

Starting a planned workout keeps the A or B week that was stored on that session when it was imported. Today’s A/B picker still applies when you start a day that is not in the plan. History and the session screen show the same A/B pill as the workout summary.

Fixes from trying 1.2 (Nov 9–11, 2026):

- **Plan column on a lift.** The planned weight × reps now shows even when the Strength / Endurance switch is on the other mode. Starting a planned workout also sets the switch to the plan's mode. Before, a switch left on Endurance hid the plan and only "last" showed.
- **Rest alert with the phone locked.** With the phone in a pocket, the app no longer turns other audio down for a beep it cannot play. It leaves the "Rest is over" notification to sound instead. On screen, the 5-second countdown beeps are unchanged.
- **Rest bar and the tabs.** The Rest / Workout bar now sits above the tab bar instead of on top of it. On a lift screen it is left out because the rest card already counts down.
- **Circuits.** After the last set of a lift in a circuit, the app stays on that lift so you can tap Done there. Earlier sets still move to the next lift on their own.

### What's new in 1.2

- **Reorder Today** has Edit-mode drag handles. You can save the order for today or for all upcoming days, and group lifts into 1–3 lettered circuits (A, B, C) that move as a block.
- **Circuits work like straight sets.** No rest between lifts inside a round; one rest after each round, with the same rest card. You can **End circuit early**.
- **Rest End alert** has 4 choices: Chirp at zero, 5-second countdown beeps, Buzz only, or Off. Music or an audiobook dips during the sound and comes back after.
- **kg mode** adds a 5 kg weight step, and **Machine steps** (formerly Stack) offers kg steps of 2.5, 5 and 10.
- **Load** and **Steps** pills show the active mode and the chosen step.
- A **"Set 2 of 4"** cue sits on the sets heading so you know where you are.
- Editing only the reps on an old set **keeps its weight**.
- Plainer wording in Settings → Units and the import prompts.

Tester notes: [docs/TESTFLIGHT-WHAT-TO-TEST.md](docs/TESTFLIGHT-WHAT-TO-TEST.md).

## Backup (in TestFlight 1.1 and 1.2)

Merged to `main` in `eb497bd` (pull request #9). TestFlight 1.1 (1) and 1.2 (1) include it. Not included: the End alert choice and circuit rest, which are phone-only settings and are not in backups yet.

A new export includes body measurements and planned programs, along with the library, split, day plans, and sessions. An older file that omits those sections leaves the measurements and programs already on the phone. A file that includes an empty list clears them. Restore saves once; if that save fails, the phone rolls back to what it had. A file with bad numbers (negative reps, a weight that is not a real number, a weight over 10,000 lb, a measurement kind this app does not know) is refused and nothing changes. A lift whose training mode this version does not understand is skipped, and the app says how many. A lift you have only done once suggests a weight rounded to the nearest 5 lb. Two workouts with the same date are ordered by session id so the suggestion does not flip.

The iCloud store opens as `RockLogSchemaV1` with an empty migration plan. The next model change is `RockLogSchemaV2` plus a lightweight stage. Details for units, bodyweight loads, machine stacks, in-workout reorder, and rest groups: [docs/specs/units-bodyweight-machine-stacks.md](docs/specs/units-bodyweight-machine-stacks.md).

## Month table on main, not on TestFlight yet

Merged to `main` in `a877aad` (pull request #10). **Not in TestFlight 1.1 or 1.2** — both builds branch from before this merge.

The this-month / last-month card on Progress, and the same table in RockCoach, count a workout in one month only. A session at the exact start of a month (midnight as the 1st begins) belongs to the month that is starting. February, including a leap day, and a daylight-saving change stay with the phone’s calendar. TestFlight builds 1.1 and 1.2 can still show that midnight workout in both months.

Request beta access via [Issues](https://github.com/brockleej/strength-training/issues).

### What’s new — planned workouts and split import

This feature shipped before 1.1. The month-table fix (`a877aad`) is on `main` only and is not in a TestFlight build yet.

See [docs/TESTFLIGHT-WHAT-TO-TEST.md](docs/TESTFLIGHT-WHAT-TO-TEST.md) for the tester copy (plain language).

Planned workouts are a next-up list on Today (file order, not a calendar). Tap a later day to preview, then Start. A planned lift shows last time / the plan / this session. **Settings → Import training split** replaces days and lifts only; History stays. **Settings → Instructions for AI** shares one file covering both formats.

Sample program file: [docs/periodization/fixtures/sample-8-week-block.rocklog.program.json](docs/periodization/fixtures/sample-8-week-block.rocklog.program.json).

## Project layout

```
RockLog/
├── Models/           # Core graph + SplitDay, BodyMetricEntry, TrainingBlock
│                     # Store: RockLogSchemaV1 (main, not TestFlight yet)
├── ViewModels/
├── Views/
│   ├── Today/ Workout/ History/ Progress/ Library/ Settings/ Onboarding/
│   └── DesignSystem/
├── Services/         # Progression, HealthKit, backup, rest, body, gym pass, program import
├── Utilities/        # PreviewSampleData
├── RockLog.icon/
└── LaunchScreen.storyboard
RockCoach/            # Companion app — local scheme, not TestFlight
RockLog.xcodeproj
RockLogTests/
Shared/Algorithm/     # Progression + backup models
Shared/CoachFormat/   # rocklog.coach.session, monthly overload table
progression-lab/      # macOS tool — previous distro
docs/specs/           # units, body weight, stacks, reorder, rest
```

Agent notes: [AGENTS.md](AGENTS.md).

## Contributing

- Conventional commits: `feat:`, `fix:`, `refactor:`, `docs:`, …
- Focused PRs
- Respect the architecture Daniel established (MVVM + `@Observable` + SwiftData) — see [AGENTS.md](AGENTS.md)
- Prefer real gym workflows over generic “fitness app” checklists
- **Pushes to `main` auto-deploy to TestFlight** on this fork

## License

MIT — use, fork, and build on it.

**Please preserve credit for the original strength-training work by [Daniel Kuhlwein](https://github.com/danielkuhlwein).** This repository continues that lineage under the name **RockLog**.

//
//  FocusDeclutterTests.swift
//  RockLogTests
//
//  Nov 29 Focus declutter (Lee approved all eight changes): the rules for what
//  shows by default. Synthetic values only.
//

import XCTest
@testable import RockLog

final class FocusDeclutterTests: XCTestCase {

    // MARK: - Assist and Sides chips

    func test_assistChip_onlyForLiftsThatUseAssist() {
        XCTAssertFalse(FocusChipPolicy.showsAssist(loadMode: .bar, isAssistedNow: false, prefersAssist: false, historyHasAssist: false),
                       "A plain barbell lift keeps Assist in the ••• menu")
        XCTAssertTrue(FocusChipPolicy.showsAssist(loadMode: .assist, isAssistedNow: false, prefersAssist: false, historyHasAssist: false))
        XCTAssertTrue(FocusChipPolicy.showsAssist(loadMode: .bar, isAssistedNow: true, prefersAssist: false, historyHasAssist: false),
                      "Turned on from the menu: the chip appears so it can be turned off")
        XCTAssertTrue(FocusChipPolicy.showsAssist(loadMode: .bar, isAssistedNow: false, prefersAssist: true, historyHasAssist: false))
        XCTAssertTrue(FocusChipPolicy.showsAssist(loadMode: .added, isAssistedNow: false, prefersAssist: false, historyHasAssist: true))
    }

    func test_sidesChip_onlyForLiftsLoggedPerSide() {
        XCTAssertFalse(FocusChipPolicy.showsSides(isEachSideNow: false, historyHasEachSide: false, planHasEachSide: false, loggedHasEachSide: false))
        XCTAssertTrue(FocusChipPolicy.showsSides(isEachSideNow: true, historyHasEachSide: false, planHasEachSide: false, loggedHasEachSide: false))
        XCTAssertTrue(FocusChipPolicy.showsSides(isEachSideNow: false, historyHasEachSide: true, planHasEachSide: false, loggedHasEachSide: false))
        XCTAssertTrue(FocusChipPolicy.showsSides(isEachSideNow: false, historyHasEachSide: false, planHasEachSide: true, loggedHasEachSide: false))
        XCTAssertTrue(FocusChipPolicy.showsSides(isEachSideNow: false, historyHasEachSide: false, planHasEachSide: false, loggedHasEachSide: true))
    }

    // MARK: - Swipe hint (first few workouts)

    func test_swipeHint_showsForThreeWorkouts_thenHides() {
        var seen: [String] = []
        for session in ["w1", "w2", "w3"] {
            XCTAssertTrue(SwipeHintPolicy.shows(seen: seen, session: session), session)
            seen = SwipeHintPolicy.noting(session: session, in: seen)
            seen = SwipeHintPolicy.noting(session: session, in: seen)   // a second lift, same workout
        }
        XCTAssertEqual(seen, ["w1", "w2", "w3"], "Each workout counts once")
        XCTAssertTrue(SwipeHintPolicy.shows(seen: seen, session: "w3"), "Stays for the rest of the third workout")
        XCTAssertFalse(SwipeHintPolicy.shows(seen: seen, session: "w4"), "Hidden from the fourth workout")
        XCTAssertEqual(SwipeHintPolicy.noting(session: "w4", in: seen), seen, "Nothing more is stored")
        XCTAssertTrue(SwipeHintPolicy.shows(seen: [], session: nil))
        XCTAssertEqual(SwipeHintPolicy.noting(session: nil, in: []), [])
    }

    func test_swipeHint_storesInLocalDefaults() {
        let key = SwipeHintPolicy.key
        let saved = AppDefaults.local.stringArray(forKey: key)
        defer {
            if let saved { AppDefaults.local.set(saved, forKey: key) } else { AppDefaults.local.removeObject(forKey: key) }
        }
        AppDefaults.local.removeObject(forKey: key)
        SwipeHintPolicy.note(session: "s1")
        SwipeHintPolicy.note(session: "s1")
        SwipeHintPolicy.note(session: "s2")
        XCTAssertEqual(SwipeHintPolicy.seen(), ["s1", "s2"])
    }

    // MARK: - IDs

    /// UI tests copy these strings; a moved control keeps its old ID.
    func test_movedControls_keepTheirIDs_andNewOnesAreUnique() {
        XCTAssertEqual(AccessibilityID.focusLoadMode, "focus.loadMode")
        XCTAssertEqual(AccessibilityID.stackOverride, "stack.override")
        XCTAssertEqual(AccessibilityID.restToggle, "rest.toggle")
        XCTAssertEqual(AccessibilityID.focusPrevious, "focus.previous")
        XCTAssertEqual(AccessibilityID.focusNext, "focus.next")
        XCTAssertEqual(AccessibilityID.focusWarmupRamp, "focus.warmupRamp")
        let new = [
            AccessibilityID.focusLiftPosition, AccessibilityID.focusHeartRate,
            AccessibilityID.focusNoteButton, AccessibilityID.focusNoteLine,
            AccessibilityID.focusAssist, AccessibilityID.focusSides,
            AccessibilityID.focusMenuAssist, AccessibilityID.focusMenuSides,
            AccessibilityID.focusMenuRest, AccessibilityID.focusWarmupRampToggle,
            AccessibilityID.focusSwipeHint, AccessibilityID.restStart, AccessibilityID.restBar,
        ]
        XCTAssertEqual(Set(new).count, new.count)
        XCTAssertTrue(new.allSatisfy { $0.hasPrefix("focus.") || $0.hasPrefix("rest.") })
    }
}

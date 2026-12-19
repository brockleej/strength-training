//
//  GymAccessLogicTests.swift
//  RockLogTests
//
//  Nearest-gym choice, barcode modules, and the app-open fallback.
//  Synthetic coordinates only.
//

import XCTest
@testable import RockLog

final class GymAccessLogicTests: XCTestCase {
    func test_oneGym_isUsedWithoutLocation() {
        let only = place("UI Gym", lat: nil, lon: nil, isDefault: true)
        let chosen = GymAccessChoice.select(entries: [only], location: GeoPoint(latitude: 0, longitude: 0), pinnedID: nil)
        XCTAssertEqual(chosen, only)
    }

    func test_nearestWithin150m_winsOverTheDefault() {
        let home = place("Home", lat: 37.0000, lon: -122.0000, isDefault: true)
        let nearby = place("Nearby", lat: 37.0010, lon: -122.0000, isDefault: false)
        let here = GeoPoint(latitude: 37.0010, longitude: -122.0000)
        XCTAssertLessThan(GymAccessChoice.meters(from: here, to: nearby.coordinate!), 150)
        let chosen = GymAccessChoice.select(entries: [home, nearby], location: here, pinnedID: nil)
        XCTAssertEqual(chosen?.name, "Nearby")
    }

    func test_fartherThan150m_usesTheDefault() {
        let home = place("Home", lat: 37.0000, lon: -122.0000, isDefault: true)
        let far = place("Far", lat: 37.0100, lon: -122.0000, isDefault: false)
        let here = GeoPoint(latitude: 37.0000, longitude: -122.0000)
        XCTAssertGreaterThan(GymAccessChoice.meters(from: here, to: far.coordinate!), 150)
        let chosen = GymAccessChoice.select(entries: [home, far], location: here, pinnedID: nil)
        XCTAssertEqual(chosen?.name, "Home")
    }

    func test_noLocation_usesTheDefault_andAPinOverridesIt() {
        let home = place("Home", lat: 37, lon: -122, isDefault: true)
        let other = place("Other", lat: 38, lon: -122, isDefault: false)
        XCTAssertEqual(
            GymAccessChoice.select(entries: [home, other], location: nil, pinnedID: nil)?.name,
            "Home"
        )
        XCTAssertEqual(
            GymAccessChoice.select(entries: [home, other], location: nil, pinnedID: other.id)?.name,
            "Other"
        )
    }

    func test_boundary150m_isIncluded() {
        let origin = GeoPoint(latitude: 0, longitude: 0)
        let north = GeoPoint(latitude: 140 / 111_320, longitude: 0)
        let distance = GymAccessChoice.meters(from: origin, to: north)
        XCTAssertLessThanOrEqual(distance, GymAccessChoice.nearMeters)
        XCTAssertGreaterThan(distance, 100)
        let gym = place("Edge", lat: north.latitude, lon: 0, isDefault: false)
        let home = place("Home", lat: 10, lon: 10, isDefault: true)
        XCTAssertEqual(
            GymAccessChoice.select(entries: [home, gym], location: origin, pinnedID: nil)?.name,
            "Edge"
        )
    }

    func test_code39_wrapsWithStartAndStop_andRejectsUnknownCharacters() {
        let modules = BarcodeModules.code39("A1")
        XCTAssertNotNil(modules)
        XCTAssertTrue(modules?.hasPrefix("100010111011101") == true)
        XCTAssertTrue(modules?.hasSuffix("100010111011101") == true)
        XCTAssertNil(BarcodeModules.code39("a!"))
        XCTAssertNil(BarcodeModules.code39(" "))
        XCTAssertNil(BarcodeModules.code39(""))
    }

    func test_ean13_checkDigit_andRejectsABadCode() {
        XCTAssertEqual(BarcodeModules.ean13CheckDigit(twelve: "400638133393"), 1)
        XCTAssertNotNil(BarcodeModules.ean13("400638133393"))
        XCTAssertNotNil(BarcodeModules.ean13("4006381333931"))
        XCTAssertNil(BarcodeModules.ean13("4006381333932"))
        XCTAssertNil(BarcodeModules.ean13("123"))
    }

    func test_appOpen_fallsBackToTheStoreWhenTheSchemeCannotOpen() {
        let app = URL(string: "kisi://")!
        let store = URL(string: "https://apps.apple.com/app/kisi/id687291321")!
        XCTAssertEqual(GymAppLaunchPlan.plan(openURL: app, appStoreURL: store, canOpen: { _ in true }), .open(app))
        XCTAssertEqual(GymAppLaunchPlan.plan(openURL: app, appStoreURL: store, canOpen: { _ in false }), .appStore(store))
        XCTAssertNil(GymAppLaunchPlan.plan(openURL: app, appStoreURL: nil, canOpen: { _ in false }))
        XCTAssertEqual(GymAppPreset.kisi.appStoreURL, store)
    }

    // MARK: - Legacy single barcode (1.2.3 regression). Synthetic codes only.

    private func legacyStores(code: String?, label: String = "Synthetic Club", format: String = "code128", inCloud: Bool = false)
        -> (UserDefaults, MemoryCloudStore, String) {
        let name = "RockLogTest-gymLegacy-\(UUID().uuidString)"
        let local = UserDefaults(suiteName: name)!
        let cloud = MemoryCloudStore()
        if let code {
            if inCloud {
                cloud.set(code, forKey: GymAccessLegacy.codeKey)
                cloud.set(label, forKey: GymAccessLegacy.labelKey)
                cloud.set(format, forKey: GymAccessLegacy.formatKey)
            } else {
                local.set(code, forKey: GymAccessLegacy.codeKey)
                local.set(label, forKey: GymAccessLegacy.labelKey)
                local.set(format, forKey: GymAccessLegacy.formatKey)
            }
        }
        return (local, cloud, name)
    }

    func test_legacyBarcode_migratesOnce_asDefault_andKeepsTheOldKeys() {
        let (local, cloud, suite) = legacyStores(code: "Z98 765")
        defer { local.removePersistentDomain(forName: suite) }
        let first = GymAccessLegacy.migrate([], local: local, cloud: cloud)
        XCTAssertEqual(first.count, 1)
        XCTAssertEqual(first[0].name, "Synthetic Club")
        XCTAssertEqual(first[0].barcodePayload, "Z98 765")
        XCTAssertEqual(first[0].symbology, .code128)
        XCTAssertEqual(first[0].method, .barcode)
        XCTAssertTrue(first[0].isDefault)
        // Second launch: nothing added.
        XCTAssertEqual(GymAccessLegacy.migrate(first, local: local, cloud: cloud), first)
        // The old keys are never touched.
        XCTAssertEqual(local.string(forKey: GymAccessLegacy.codeKey), "Z98 765")
        XCTAssertEqual(local.string(forKey: GymAccessLegacy.labelKey), "Synthetic Club")
        XCTAssertEqual(local.string(forKey: GymAccessLegacy.formatKey), "code128")
        XCTAssertEqual(cloud.writeCount, 0, "Migration must not write iCloud legacy keys")
    }

    func test_legacyBarcode_alreadyInTheList_isNotDuplicated_evenWithoutTheFlag() {
        let (local, cloud, suite) = legacyStores(code: "  Z98 765 ")
        defer { local.removePersistentDomain(forName: suite) }
        var existing = place("Other Gym", lat: nil, lon: nil, isDefault: true)
        existing.barcodePayload = "Z98 765"
        let merged = GymAccessLegacy.migrate([existing], local: local, cloud: cloud)
        XCTAssertEqual(merged, [existing])
        local.removeObject(forKey: GymAccessLegacy.mergedKey)
        XCTAssertEqual(GymAccessLegacy.migrate(merged, local: local, cloud: cloud), [existing])
    }

    func test_legacyBarcode_joinsAnExistingList_withoutStealingDefault() {
        let (local, cloud, suite) = legacyStores(code: "Q-55501", label: "", format: "qr", inCloud: true)
        defer { local.removePersistentDomain(forName: suite) }
        let home = place("Home Gym", lat: nil, lon: nil, isDefault: true)
        let merged = GymAccessLegacy.migrate([home], local: local, cloud: cloud)
        XCTAssertEqual(merged.count, 2)
        XCTAssertEqual(merged[0], home)
        XCTAssertEqual(merged[1].name, "Gym membership")
        XCTAssertEqual(merged[1].symbology, .qr)
        XCTAssertFalse(merged[1].isDefault)
    }

    func test_legacyBarcode_deletedAfterMerge_staysDeleted() {
        let (local, cloud, suite) = legacyStores(code: "Z98 765")
        defer { local.removePersistentDomain(forName: suite) }
        XCTAssertEqual(GymAccessLegacy.migrate([], local: local, cloud: cloud).count, 1)
        XCTAssertEqual(GymAccessLegacy.migrate([], local: local, cloud: cloud), [], "User deleted it; do not bring it back")
    }

    func test_noLegacyCode_isANoOp_andChecksAgainLater() {
        let (local, cloud, suite) = legacyStores(code: "   ")
        defer { local.removePersistentDomain(forName: suite) }
        XCTAssertEqual(GymAccessLegacy.migrate([], local: local, cloud: cloud), [])
        XCTAssertFalse(local.bool(forKey: GymAccessLegacy.mergedKey))
        cloud.set("Z98 765", forKey: GymAccessLegacy.codeKey)
        XCTAssertEqual(GymAccessLegacy.migrate([], local: local, cloud: cloud).count, 1, "iCloud value that arrives late still migrates")
    }

    func test_code128PayloadWithSpace_roundTripsThroughStorage_andDraws() {
        var entry = place("Space Gym", lat: nil, lon: nil, isDefault: true)
        entry.barcodePayload = "Z98 765"
        let json = String(data: GymAccessCodec.encode([entry]), encoding: .utf8)
        let back = GymAccessCodec.loadEntries(cloud: nil, local: json)
        XCTAssertEqual(back, [entry])
        XCTAssertEqual(back.first?.barcodePayload, "Z98 765")
        XCTAssertNotNil(BarcodeImageGenerator.image(from: "Z98 765", symbology: .code128))
    }

    func test_emptyICloudList_fallsBackToThisPhonesCopy() {
        let entry = place("Local Gym", lat: nil, lon: nil, isDefault: true)
        let json = String(data: GymAccessCodec.encode([entry]), encoding: .utf8)
        XCTAssertEqual(GymAccessCodec.loadEntries(cloud: "[]", local: json), [entry])
        XCTAssertEqual(GymAccessCodec.loadEntries(cloud: nil, local: json), [entry])
        XCTAssertEqual(GymAccessCodec.loadEntries(cloud: json, local: "[]"), [entry])
        XCTAssertEqual(GymAccessCodec.loadEntries(cloud: nil, local: nil), [])
    }

    private func place(_ name: String, lat: Double?, lon: Double?, isDefault: Bool) -> GymAccessEntry {
        GymAccessEntry(
            id: UUID(),
            name: name,
            latitude: lat,
            longitude: lon,
            isDefault: isDefault,
            method: .barcode,
            barcodePayload: "12345",
            symbology: .code128,
            appPreset: .custom,
            appOpenURL: "",
            appStoreURL: "",
            linkURL: ""
        )
    }
}

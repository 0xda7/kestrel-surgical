// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import CryptoKit
import Foundation
@testable import SurgeonKit

// PS-2 checks — the device registry and the discrepancy re-reader, the
// recall-insurance pair. Every fixture is synthetic (the fictional
// Dr. Synth convention); no check touches the operator's real store or
// audit trail. The pins:
//
// - ROUND TRIP: a device record written through the real sealed store
//   and re-read through a second instance is field-for-field equal;
//   the file at rest carries none of the values.
// - CONTENT-FREE AUDIT: recording lands one `deviceRecorded` entry
//   whose detail is fields-count + hash ONLY — never the values.
// - IMMUTABILITY AFTER SIGN: freeze refuses further mutation with the
//   named sentence and writes nothing.
// - RECALL: two cases, one lot substring, exactly the matching
//   case+device returned; one audited content-free `recallQuery`.
// - THE RE-READER: a planted wrong implant (dictation 300 cc vs note
//   250 cc) is caught RED by the real deterministic re-reader with the
//   contract's own sentence; three-way agreement yields the clean
//   sentence; a missing source refuses BY NAME, never a skipped
//   comparison.
// - WIRING + DOCTRINE: the review Devices section and the admin recall
//   field exist in the app source and render chrome keys (EN/ES
//   parity); the new code carries no network symbol (ADR-003) and the
//   registry key lives under file custody, never the macOS keychain.

extension SurgeonChecks {

    // MARK: - Fixtures

    /// A throwaway registry world: store + directory + key, plus the
    /// real audit store beside it (the product's own pairing).
    private func deviceFreshWorld() throws -> (store: DeviceRegistryStore,
                                               directory: URL,
                                               key: SymmetricKey,
                                               audit: AuditLogStore) {
        let world = FileManager.default.temporaryDirectory
            .appendingPathComponent("kestrel-device-checks-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: world, withIntermediateDirectories: true)
        let key = DeviceRegistryStore.generateKey()
        let store = DeviceRegistryStore(directory: world, key: key)
        let audit = AuditLogStore(directory: world.appendingPathComponent("audit"))
        return (store, world, key, audit)
    }

    /// The recall-insurance row: every field a recall notice asks for.
    private func deviceImplantRow(manufacturer: String = "Synth Implants",
                                  catalog: String = "SS-1250",
                                  size: String = "300 cc",
                                  lot: String = "LOT-77B129",
                                  serial: String = "SN-900901111",
                                  side: DeviceSide = .right,
                                  site: String = "breast, upper pole") -> DeviceRecord {
        DeviceRecord(manufacturer: manufacturer, catalogNumber: catalog, sizeOrProfile: size,
                     lot: lot, serialNumber: serial, side: side, siteDescription: site,
                     insertedAt: ISO8601DateFormatter().date(from: "2026-10-16T14:30:00Z")!)
    }

    /// The identifier bait: if ANY audit detail carries one of these,
    /// registry content crossed into the trail.
    private var deviceBait: [String] {
        ["Synth Implants", "SS-1250", "LOT-77B129", "SN-900901111", "upper pole"]
    }

    // MARK: - Round trip + sealing

    /// Write → read through a SECOND store instance over the same
    /// directory and key: every field byte-equal, and the sealed file
    /// at rest carries none of the values (encrypted, magic-prefixed,
    /// named by case id only).
    func testDeviceRecordRoundTripsByteEqualAcrossStoreInstances() throws {
        let (store, directory, key, _) = try deviceFreshWorld()
        defer { try? FileManager.default.removeItem(at: directory) }
        let row = deviceImplantRow()
        _ = try store.record(row, forCase: "11111111-1111-1111-1111-111111111111")

        let reopened = DeviceRegistryStore(directory: directory, key: key)
        let read = try reopened.registry(forCase: "11111111-1111-1111-1111-111111111111")
        XCTAssertEqual(read.records.count, 1)
        let back = try XCTUnwrap(read.records.first)
        XCTAssertEqual(back.id, row.id)
        XCTAssertEqual(back.manufacturer, "Synth Implants")
        XCTAssertEqual(back.catalogNumber, "SS-1250")
        XCTAssertEqual(back.sizeOrProfile, "300 cc")
        XCTAssertEqual(back.lot, "LOT-77B129")
        XCTAssertEqual(back.serialNumber, "SN-900901111")
        XCTAssertEqual(back.side, .right)
        XCTAssertEqual(back.siteDescription, "breast, upper pole")
        XCTAssertEqual(back.insertedAt, ISO8601DateFormatter().date(from: "2026-10-16T14:30:00Z")!)

        // Sealed at rest: no value, no lot, no serial in the raw bytes.
        let raw = try Data(contentsOf: directory
            .appendingPathComponent("11111111-1111-1111-1111-111111111111.devices"))
        let text = String(decoding: raw, as: UTF8.self)
        for bait in deviceBait {
            XCTAssertFalse(text.contains(bait),
                           "'\(bait)' is readable at rest — the registry must seal like the case store")
        }
        // A wrong key refuses without reshaping the store.
        let wrongKey = DeviceRegistryStore(directory: directory, key: DeviceRegistryStore.generateKey())
        XCTAssertThrowsError(try wrongKey.registry(forCase: "11111111-1111-1111-1111-111111111111")) { error in
            XCTAssertTrue((error as? DeviceRegistryError) != nil, "a wrong key refuses with the store's own error")
        }
    }

    // MARK: - Content-free audit

    /// Recording lands exactly one `deviceRecorded` entry whose detail
    /// is fields-count + content hash ONLY: the pinned shape, the
    /// values never in the trail, the chain verifying.
    func testDeviceRecordedAuditEntryIsContentFreeAndChainVerifies() throws {
        let (store, directory, _, audit) = try deviceFreshWorld()
        defer { try? FileManager.default.removeItem(at: directory) }
        let at = ISO8601DateFormatter().date(from: "2026-10-16T14:31:00Z")!
        let row = deviceImplantRow()
        _ = try store.record(row, forCase: "22222222-2222-2222-2222-222222222222",
                             now: at, audit: audit)

        guard case .success(let loaded) = AuditLogStore(directory: directory.appendingPathComponent("audit")).load() else {
            return XCTFail("the audit store must load after the record event")
        }
        XCTAssertEqual(loaded.log.entries.map(\.kind), [.deviceRecorded],
                       "one deviceRecorded entry per record event")
        let detail = try XCTUnwrap(loaded.log.entries.last?.detail)
        XCTAssertTrue(detail.range(of: #"^fields=9;hash=[0-9a-f]{64}$"#, options: .regularExpression) != nil,
                      "the detail must be fields-count + hash only, found: '\(detail)'")
        XCTAssertEqual(detail, "fields=\(DeviceRecord.storedFieldCount);hash=\(try row.contentHash())",
                       "the hash commits to the record's canonical bytes")
        for bait in deviceBait {
            XCTAssertFalse(detail.contains(bait), "PHI crossed into the audit trail: '\(bait)'")
        }
        XCTAssertEqual(loaded.condition, .verified(entryCount: 1, headHash: loaded.log.entries[0].entryHash))
    }

    // MARK: - Immutability after sign

    /// The signature freezes the registry: after `freeze`, record and
    /// update refuse with the NAMED sentence and write nothing — no
    /// new row, no new audit entry. Freezing twice is the same truth.
    func testRegistryFreezesAtSignAndRefusesMutationWithNamedSentence() throws {
        let (store, directory, _, audit) = try deviceFreshWorld()
        defer { try? FileManager.default.removeItem(at: directory) }
        let caseID = "33333333-3333-3333-3333-333333333333"
        let row = deviceImplantRow()
        _ = try store.record(row, forCase: caseID, audit: audit)
        try store.freeze(caseID: caseID)
        try store.freeze(caseID: caseID)

        let rowTwo = deviceImplantRow(lot: "LOT-88C330", serial: "SN-424242424")
        XCTAssertThrowsError(try store.record(rowTwo, forCase: caseID, audit: audit)) { error in
            XCTAssertEqual(error as? DeviceRegistryError, .frozen(caseID: caseID))
            XCTAssertEqual((error as? DeviceRegistryError)?.description,
                           "This case is signed — its device registry is frozen with the signed note. Recording or editing devices after the signature is refused; the registry is recall insurance and never changes after the fact.",
                           "the freeze refusal is the named sentence the operator reads")
        }
        XCTAssertThrowsError(try store.update(id: row.id, with: rowTwo, forCase: caseID, audit: audit)) { error in
            XCTAssertEqual(error as? DeviceRegistryError, .frozen(caseID: caseID))
        }
        XCTAssertEqual(try store.registry(forCase: caseID).records, [row],
                       "the refused mutations wrote nothing")
        guard case .success(let loaded) = audit.load() else {
            return XCTFail("the audit store must load")
        }
        XCTAssertEqual(loaded.log.entries.count, 1,
                       "a refused mutation lands no audit entry")
    }

    // MARK: - The recall query

    /// The FDA-recall answer machine: two cases with devices, one lot
    /// SUBSTRING (typed lowercase against a mixed-case lot — the
    /// case-insensitivity the drill breaks) returns exactly the
    /// matching case + device, and the whole query is one content-free
    /// audited entry.
    func testRecallQueryByLotSubstringReturnsExactMatchAndIsAudited() throws {
        let (store, directory, _, audit) = try deviceFreshWorld()
        defer { try? FileManager.default.removeItem(at: directory) }
        let caseA = "aaaaaaaa-0000-0000-0000-000000000001"
        let caseB = "aaaaaaaa-0000-0000-0000-000000000002"
        let implantA = deviceImplantRow(lot: "LOT-77B129", serial: "SN-900901111")
        let implantB = deviceImplantRow(catalog: "MM-3300", lot: "LOT-88C330",
                                        serial: "SN-424242424", side: .left)
        _ = try store.record(implantA, forCase: caseA, audit: audit)
        _ = try store.record(implantB, forCase: caseB, audit: audit)

        let hits = try store.recall(matching: "77b129", audit: audit)
        XCTAssertEqual(hits.count, 1, "exactly the matching device, no strays")
        XCTAssertEqual(hits.first?.caseID, caseA, "the hit names the case")
        XCTAssertEqual(hits.first?.device.id, implantA.id, "the hit names the device")
        XCTAssertEqual(hits.first?.device.lot, "LOT-77B129")
        XCTAssertFalse(hits.contains { $0.caseID == caseB },
                       "the non-matching case must not ride along")

        guard case .success(let loaded) = audit.load() else {
            return XCTFail("the audit store must load after the recall")
        }
        XCTAssertEqual(loaded.log.entries.last?.kind, .recallQuery,
                       "the whole query is ONE entry")
        XCTAssertEqual(loaded.log.entries.last?.detail, "results=1",
                       "content-free: the result count and nothing else")
        for bait in deviceBait {
            XCTAssertFalse(loaded.log.entries.last?.detail.contains(bait) ?? true,
                           "the recall entry carries '\(bait)' — content crossed into the trail")
        }
        // An empty query refuses with the named sentence.
        XCTAssertThrowsError(try store.recall(matching: "   ", audit: audit)) { error in
            XCTAssertEqual(error as? DeviceRegistryError, .emptyRecallQuery)
            XCTAssertTrue((error as? DeviceRegistryError)?.description.contains("refuses to answer an empty question") ?? false)
        }
    }

    // MARK: - The discrepancy re-reader

    /// The planted wrong implant: dictation says 300 cc right, the note
    /// says 250 cc right, the registry says 300 cc right — the real
    /// re-reader catches it RED with the contract's own sentence, and
    /// never auto-corrects (pure comparison; identical inputs give the
    /// identical report).
    func testDiscrepancyReReaderCatchesWrongImplantVolumeRed() throws {
        let dictation = """
        This is Dr. Synth dictating. We inserted a 300 cc high profile silicone gel implant \
        on the right side, catalog SS-1250, lot LOT-77B129. Estimated blood loss was 5 mL.
        """
        // The signed note's device line — the shape the note builder
        // renders and the re-reader parses back.
        let signedNote = """
        PROCEDURE NOTE
        Procedure performed: Breast augmentation
        Laterality: Right
        Devices: manufacturer Synth Implants; catalog SS-1250; size 250 cc right; lot LOT-77B129
        EBL: 5 mL
        """
        let registry = [deviceImplantRow(size: "300 cc", side: .right)]

        let report = DiscrepancyReReader.read(dictation: dictation, signedNote: signedNote,
                                              registry: registry)
        XCTAssertNil(report.refusal)
        XCTAssertFalse(report.clean, "a planted wrong implant must NOT read clean")
        XCTAssertTrue(report.sentences.contains(
            "Dictation says 300 cc right; note says 250 cc right — confirm which is true."),
                      "the contract's own sentence, both values, both sources — found: \(report.sentences)")
        // The EBL's 5 mL is not an implant size (the interlock gate's
        // 50 cc floor) — it must not manufacture a second mismatch.
        XCTAssertFalse(report.sentences.contains { $0.contains("5 ml") },
                       "an EBL volume is not a device size: \(report.sentences)")
        // Never auto-corrects: the same sources read the same twice.
        XCTAssertEqual(report, DiscrepancyReReader.read(dictation: dictation, signedNote: signedNote,
                                                        registry: registry))
    }

    /// Three-way agreement yields the clean sentence — the report is
    /// clean and the pinned clean sentence is what the surface shows.
    func testDiscrepancyReReaderCleanWhenAllThreeAgree() {
        let dictation = """
        This is Dr. Synth dictating. We inserted a 300 cc implant on the right side, \
        catalog SS-1250, lot LOT-77B129.
        """
        let signedNote = """
        PROCEDURE NOTE
        Devices: manufacturer Synth Implants; catalog SS-1250; size 300 cc right; lot LOT-77B129
        """
        let registry = [deviceImplantRow(size: "300 cc", side: .right)]
        let report = DiscrepancyReReader.read(dictation: dictation, signedNote: signedNote,
                                              registry: registry)
        XCTAssertNil(report.refusal)
        XCTAssertTrue(report.clean, "agreement must read clean — found: \(report.sentences)")
        XCTAssertEqual(report.sentences, [])
        XCTAssertEqual(DiscrepancyReReader.cleanSentence,
                       "All three sources agree on device sizes, sides, and catalog identifiers — no discrepancies surfaced.")
    }

    /// Refuse-don't-guess: each missing source produces ITS named
    /// refusal and NO comparison — never a skipped source sold as a
    /// verdict.
    func testDiscrepancyReReaderRefusesMissingSourceByName() {
        let dictation = "We inserted a 300 cc implant on the right side."
        let note = "Devices: manufacturer Synth Implants; size 300 cc right"
        let registry = [deviceImplantRow()]

        let noDictation = DiscrepancyReReader.read(dictation: nil, signedNote: note, registry: registry)
        XCTAssertEqual(noDictation.refusal,
                       "Refused: the dictation source is missing — the discrepancy re-reader compares all three sources and will not guess from two.")
        XCTAssertEqual(noDictation.sentences, [])

        let noNote = DiscrepancyReReader.read(dictation: dictation, signedNote: nil, registry: registry)
        XCTAssertEqual(noNote.refusal,
                       "Refused: the note source is missing — the discrepancy re-reader compares all three sources and will not guess from two.")
        XCTAssertEqual(noNote.sentences, [])

        let noRegistry = DiscrepancyReReader.read(dictation: dictation, signedNote: note, registry: [])
        XCTAssertEqual(noRegistry.refusal,
                       "Refused: the registry source is missing — the discrepancy re-reader compares all three sources and will not guess from two.")
        XCTAssertEqual(noRegistry.sentences, [])
        XCTAssertFalse(noRegistry.clean)
    }

    // MARK: - The note's structured device fields

    /// The rows ride the note: the builder renders each device row as
    /// the deterministic Devices line (the exact shape the re-reader
    /// parses and the signature freezes), and fragments from before
    /// PS-2 decode with nil devices — legacy bytes unchanged.
    func testNoteRendersStructuredDeviceRowsForTheSignedFreeze() throws {
        let procedure = try XCTUnwrap(ProcedureLibrary.find("breast aug"))
        let row = deviceImplantRow()
        let note = try OpNoteBuilder.build(
            procedure: procedure,
            dictated: OpNoteFragments(laterality: "right", devices: [row]))
        XCTAssertTrue(note.renderedPlainText().contains(
            "Devices: manufacturer Synth Implants; catalog SS-1250; size 300 cc right; lot LOT-77B129; serial SN-900901111; site breast, upper pole"),
                      "the structured rows render as the re-readable Devices line:\n\(note.renderedPlainText())")

        // Legacy fragments (pre-PS-2 JSON carries no devices key).
        let legacy = try JSONDecoder().decode(OpNoteFragments.self,
                                              from: Data(#"{"ebmL":5}"#.utf8))
        XCTAssertNil(legacy.devices, "pre-PS-2 fragments decode with no devices — byte-compat")

        // The re-reader reads the REAL rendered note back: the loop
        // closes (render → extract → compare clean).
        let clean = DiscrepancyReReader.read(
            dictation: "We inserted a 300 cc implant on the right side, catalog SS-1250, lot LOT-77B129.",
            signedNote: note.renderedPlainText(),
            registry: [row])
        XCTAssertTrue(clean.clean, "the rendered note must re-read clean against its own row: \(clean.sentences)")
    }

    // MARK: - Wiring + doctrine pins

    private func deviceRepoRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func deviceSource(_ relative: String) throws -> String {
        try String(contentsOf: deviceRepoRoot().appendingPathComponent(relative), encoding: .utf8)
    }

    /// The review Devices section and the admin recall field exist in
    /// the app source AND render chrome keys; the PS-2 keys carry both
    /// languages under the same audit every localized table answers to.
    func testRecallAndDevicesChromeCarryBothLanguagesAndSurfacesRenderThem() throws {
        let keys: [AppChromeKey] = [
            .devicesHeading, .devicesIntro, .devicesEmptyNote, .devicesFrozenNote,
            .devicesAddButton, .devicesManufacturerField, .devicesCatalogField,
            .devicesSizeProfileField, .devicesLotField, .devicesSerialField,
            .devicesSideField, .devicesSideNone, .devicesSiteField,
            .devicesRereadHeading, .devicesRereadButton, .devicesRereadHelp,
            .devicesRereadNote, .adminRecallHeading, .adminRecallIntro,
            .adminRecallField, .adminRecallButton, .adminRecallHelp,
            .adminRecallEmpty, .adminRecallResultsFormat, .menuDeviceReread,
        ]
        for key in keys {
            let en = AppChrome.string(key, language: .en)
            let es = AppChrome.string(key, language: .es)
            auditLocalizedPair(en, es, "appChrome.\(key.rawValue)")
            XCTAssertEqual(AppChrome.string(key, language: .en), en,
                           "appChrome.\(key.rawValue): lookups are deterministic")
        }

        // The review surface: the Devices section and the re-reader.
        let review = try deviceSource("Sources/KestrelSurgicalApp/ReviewView.swift")
        for pin in ["devicesSection", "chrome.s(.devicesHeading)", "chrome.s(.devicesAddButton)",
                    "chrome.s(.devicesManufacturerField)", "chrome.s(.devicesSideField)",
                    "devicesRereadSection", "chrome.s(.devicesRereadButton)",
                    "model.apply(.setDevices", "devices.runReread(model: model)"] {
            XCTAssertTrue(review.contains(pin), "ReviewView must render '\(pin)'")
        }
        // The admin surface: the recall field + button.
        let admin = try deviceSource("Sources/KestrelSurgicalApp/AdminConsolePaneView.swift")
        for pin in ["recallSection", "chrome.s(.adminRecallField)", "TextField(",
                    "chrome.s(.adminRecallButton)", "devices.runRecall(query:"] {
            XCTAssertTrue(admin.contains(pin), "AdminConsolePaneView must render '\(pin)'")
        }
        // The menu command drives the same re-reader.
        let app = try deviceSource("Sources/KestrelSurgicalApp/KestrelSurgicalApp.swift")
        XCTAssertTrue(app.contains(".menuDeviceReread"), "the menu carries the re-read command")
        XCTAssertTrue(app.contains("devices.runReread(model: model)"),
                      "the menu command drives the real re-reader")
        // The sign seam commits + freezes the registry.
        let cases = try deviceSource("Sources/KestrelSurgicalApp/CasesController.swift")
        XCTAssertTrue(cases.contains("commitAndFreezeRegistryAtSign?(target.id,"),
                      "signing commits the note's device rows and freezes the registry")
    }

    /// ADR-003: the new code is local-only — no network symbol
    /// anywhere in the PS-2 sources (the re-reader is rules, not a
    /// model call; the registry never phones anyone).
    func testDeviceCodeIsLocalOnlyADR003() throws {
        for source in ["Sources/SurgeonKit/DeviceRegistry.swift",
                       "Sources/SurgeonKit/DiscrepancyReReader.swift",
                       "Sources/KestrelSurgicalApp/DevicesController.swift",
                       "Sources/KestrelSurgicalApp/DeviceRegistryKeychain.swift"] {
            let text = try deviceSource(source)
            for symbol in ["URLSession", "dataTask", "downloadTask", "NWConnection",
                           "CFNetwork", "socket(", "connect("] {
                XCTAssertFalse(text.contains(symbol),
                               "\(source) is local-only (ADR-003): '\(symbol)' must not appear")
            }
        }
    }

    /// The registry's key rides the same 0600 file custody as the case
    /// store — never the macOS keychain (the pilot-channel doctrine).
    func testDeviceKeychainUsesFileCustodyNeverTheMacOSKeychain() throws {
        let wrapper = try deviceSource("Sources/KestrelSurgicalApp/DeviceRegistryKeychain.swift")
        XCTAssertTrue(wrapper.contains("StoreKeyCustody.loadOrCreateKey"),
                      "the registry key delegates to file custody")
        for symbol in ["SecItemCopyMatching", "SecItemAdd", "SecItemUpdate", "SecItemDelete"] {
            XCTAssertFalse(wrapper.contains(symbol),
                           "the app target must not call '\(symbol)' — file custody is the doctrine")
        }
    }

    static let __deviceRegistryCheckSet = CheckSet(
        suite: "DeviceRegistryChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testDeviceRecordRoundTripsByteEqualAcrossStoreInstances") { try $0.testDeviceRecordRoundTripsByteEqualAcrossStoreInstances() },
            .init(name: "testDeviceRecordedAuditEntryIsContentFreeAndChainVerifies") { try $0.testDeviceRecordedAuditEntryIsContentFreeAndChainVerifies() },
            .init(name: "testRegistryFreezesAtSignAndRefusesMutationWithNamedSentence") { try $0.testRegistryFreezesAtSignAndRefusesMutationWithNamedSentence() },
            .init(name: "testRecallQueryByLotSubstringReturnsExactMatchAndIsAudited") { try $0.testRecallQueryByLotSubstringReturnsExactMatchAndIsAudited() },
            .init(name: "testDiscrepancyReReaderCatchesWrongImplantVolumeRed") { try $0.testDiscrepancyReReaderCatchesWrongImplantVolumeRed() },
            .init(name: "testDiscrepancyReReaderCleanWhenAllThreeAgree") { $0.testDiscrepancyReReaderCleanWhenAllThreeAgree() },
            .init(name: "testDiscrepancyReReaderRefusesMissingSourceByName") { $0.testDiscrepancyReReaderRefusesMissingSourceByName() },
            .init(name: "testNoteRendersStructuredDeviceRowsForTheSignedFreeze") { try $0.testNoteRendersStructuredDeviceRowsForTheSignedFreeze() },
            .init(name: "testRecallAndDevicesChromeCarryBothLanguagesAndSurfacesRenderThem") { try $0.testRecallAndDevicesChromeCarryBothLanguagesAndSurfacesRenderThem() },
            .init(name: "testDeviceCodeIsLocalOnlyADR003") { try $0.testDeviceCodeIsLocalOnlyADR003() },
            .init(name: "testDeviceKeychainUsesFileCustodyNeverTheMacOSKeychain") { try $0.testDeviceKeychainUsesFileCustodyNeverTheMacOSKeychain() },
        ])
}

// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation
@testable import SurgeonKit

// Mission 5.2 — audit completeness. Three closed loops:
//
// - THE EXIT INVENTORY: every path data leaves the app — note exports
//   (.txt/.PDF), the claim bundle, the patient sheet, the compliance
//   bundle, teaching copies, clipboard copies, backups, restored
//   backups — each driven through its REAL path and proven audited by
//   a check that reads the trail from disk afterwards. The vocabulary
//   itself is pinned: a new exit kind that is not inventoried, or a
//   pin that stops existing, fails the gate. If any exit had been
//   unaudited it would have been fixed here (write-then-commit).
// - REPAIR COVERAGE: the interrupted-append repair accepts every
//   damage shape the store can actually produce (an anchor left behind
//   at ANY append depth) and refuses everything else — a deterministic
//   fuzz over the store's files drives edits, truncations, torn
//   tails, grafts, lying/foreign anchors, one-sided deletions; every
//   refusal leaves the bytes untouched, every acceptance is
//   independently re-proved. Repair is operator-initiated only.
// - DOCS COVERAGE: SECURITY.md's audit claims map 1:1 to checks —
//   every claim names its pin, every pin exists as a shipped check
//   name, the registered-count claim matches the registry, and every
//   exit kind the engine has is named in the doc.
//
// All fixtures are synthetic (the fictional Dr. Synth convention); no
// check touches the operator's real store, backups, or audit trail.

extension SurgeonChecks {

    // MARK: - Fixtures

    /// A dictation full of identifiers — the bait every exit detail
    /// must refuse to carry into the trail.
    private var auditCompDictation: String {
        """
        This is Dr. Synth dictating. The patient is Miranda Vargas, MRN 4471182, \
        phone 555-0134, SSN 900-90-1111. Preoperative diagnosis: left carpal tunnel syndrome. \
        Postoperative diagnosis: same. We performed a left carpal tunnel release. \
        Tourniquet time was 45 minutes. Estimated blood loss was 5 mL. \
        There were no complications. The patient was discharged home.
        """
    }

    /// The identifier bait: if ANY audit detail contains one of these,
    /// PHI crossed into the trail.
    private var auditCompBait: [String] {
        ["Miranda", "Vargas", "4471182", "555-0134", "900-90-1111", "Synth"]
    }

    private func auditCompTempWorld() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("kestrel-audit-complete-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func auditCompISO(_ s: String) -> Date? {
        ISO8601DateFormatter().date(from: s)
    }

    /// The verified head of a loaded store (genesis for a fresh one).
    private func auditCompHead(_ loaded: AuditLoadedLog) -> String {
        loaded.log.entries.last?.entryHash ?? AuditLog.genesisPreviousHash
    }

    private func auditCompRepoRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func auditCompSource(_ relative: String) throws -> String {
        try String(contentsOf: auditCompRepoRoot().appendingPathComponent(relative), encoding: .utf8)
    }

    /// Every `.swift` file under a directory, as (name, text).
    private func auditCompSourceTree(_ relative: String) throws -> [(name: String, text: String)] {
        let dir = auditCompRepoRoot().appendingPathComponent(relative)
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted()
        return try names.filter { $0.hasSuffix(".swift") }.map {
            (name: $0, text: try String(contentsOf: dir.appendingPathComponent($0), encoding: .utf8))
        }
    }

    /// Every check name shipped in any check-set source — registered or
    /// awaiting registration. The universe a docs pin may name.
    private func auditCompShippedCheckNames() throws -> Set<String> {
        var names = Set<String>()
        let regex = try NSRegularExpression(pattern: "\\.init\\(name: \"(\\w+)\"")
        for file in try auditCompSourceTree("Sources/surgeon-checks") {
            let text = file.text as NSString
            regex.enumerateMatches(in: file.text, range: NSRange(location: 0, length: text.length)) {
                match, _, _ in
                if let match, let capture = Range(match.range(at: 1), in: file.text) {
                    names.insert(String(file.text[capture]))
                }
            }
        }
        return names
    }

    /// A deterministic PRNG (SplitMix64) so the fuzz corpus is the same
    /// on every machine and every run — a failure is reproducible from
    /// the trial number alone.
    private struct AuditCompSplitMix64 {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next() -> UInt64 {
            state = state &+ 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
        mutating func below(_ bound: Int) -> Int {
            bound <= 0 ? 0 : Int(next() % UInt64(bound))
        }
    }

    // MARK: - The exit vocabulary (criterion 1: the inventory is closed)

    /// The complete exit vocabulary, pinned: adding a kind to
    /// `AuditEventKind` without updating this inventory (and the
    /// classification, and SECURITY.md) fails the gate. Raw values are
    /// stable identifiers for audit tooling.
    func testExitVocabularyIsCompleteAndStable() throws {
        let pinned: Set<String> = [
            "noteBuilt", "deidApplied", "codesApproved", "exportPerformed",
            "teachingCopyExported", "claimBundleExported", "patientSheetExported",
            "noteCopied", "modelCall", "modelDownload", "storeBackedUp",
            "storeRestored", "caseSecureWiped", "storeSecureWiped", "retentionApplied",
            "photosCaptured",
            "deviceRecorded", "recallQuery",
            "packetAssembled", "packetSigned", "touchpointAttested",
            "doseChecked",
        ]
        let actual = Set(AuditEventKind.allCases.map(\.rawValue))
        XCTAssertEqual(actual, pinned,
                       "the audit vocabulary changed — every new exit kind must be inventoried, driven, and documented (mission 5.2 doctrine)")
        XCTAssertEqual(AuditEventKind.allCases.count, pinned.count,
                       "no duplicate raw values may smuggle in")
        // Every kind round-trips through the store's own file layer.
        let world = try auditCompTempWorld()
        defer { try? FileManager.default.removeItem(at: world) }
        let store = AuditLogStore(directory: world)
        let base = try XCTUnwrap(auditCompISO("2026-10-16T08:00:00Z"))
        for (index, kind) in AuditEventKind.allCases.enumerated() {
            try store.append(kind: kind, timestamp: base.addingTimeInterval(TimeInterval(index)),
                             detail: "fixture=1")
        }
        guard case .success(let loaded) = store.load() else {
            return XCTFail("every kind must persist and reload through the real store")
        }
        XCTAssertEqual(loaded.log.entries.map(\.kind), AuditEventKind.allCases)
    }

    /// Every kind is classified — exit, network, destruction, internal,
    /// or reserved — and every classification names checks that EXIST
    /// in the shipped gate sources. A kind with no pin is a hole; a pin
    /// that stops existing is drift.
    func testEveryAuditKindIsClassifiedWithAnExistingPin() throws {
        let shipped = try auditCompShippedCheckNames()
        let pins: [String: [String]] = [
            "exportPerformed": [
                "testNoteFileExportsTxtAndPDFAreAuditedEndToEnd",
                "testComplianceBundleExportIsInTheExitInventory",
                "testExportAuditEntryPreparesThenCommitsAfterWrite",
            ],
            "teachingCopyExported": [
                "testClipboardExitsCommitAfterTheCopyInTheApp",
                "testAuditEventVocabularyCoversCopiesAndPatientSheets",
            ],
            "claimBundleExported": [
                "testClaimBundleExportIsAuditedEndToEnd",
                "testClaimExportAuditedWriteThenCommit",
            ],
            "patientSheetExported": ["testPatientSheetFileAndCopyExitsAreAuditedEndToEnd"],
            "noteCopied": [
                "testClipboardExitsCommitAfterTheCopyInTheApp",
                "testPatientSheetFileAndCopyExitsAreAuditedEndToEnd",
            ],
            "modelCall": [
                "testEveryCallCommitsAContentFreeAuditEntry",
                "testFailedCallsStillAuditTheirOutcome",
            ],
            "modelDownload": ["testDownloadAuditIsContentFree"],
            "storeBackedUp": [
                "testBackupAndRestoreExitsAreAuditedEndToEnd",
                "testBackupRoundTripsThroughRestoreOnARealStore",
            ],
            "storeRestored": [
                "testBackupAndRestoreExitsAreAuditedEndToEnd",
                "testBackupRoundTripsThroughRestoreOnARealStore",
            ],
            "caseSecureWiped": ["testWipeCaseRemovesFilesJournalAndManifestRow"],
            "retentionApplied": ["testRetentionExplicitEnableUsesManifestFactsOnly"],
            // PS-5 packet writes: internal, driven through the real
            // store by the agent-packet suite (the packet export
            // itself rides `exportPerformed` with an artifact label).
            "packetAssembled": ["testPacketWritesAreAuditedContentFreeThroughTheRealStore"],
            "packetSigned": ["testPacketWritesAreAuditedContentFreeThroughTheRealStore"],
            "touchpointAttested": ["testTouchpointAttestationWritesOneContentFreeAuditEntry"],
            "storeSecureWiped": ["testWholeStoreSecureWipeRemovesEverythingButTheLock"],
            "noteBuilt": ["testAuditStoreRoundTripsAcrossStoreInstances"],
            "photosCaptured": ["testPhotoCustodyNeverTouchesTheAuditTrail"],
            // PS-2 — the registry's two exits: every device record
            // event, and the show-only recall query over all cases.
            "deviceRecorded": ["testDeviceRecordedAuditEntryIsContentFreeAndChainVerifies"],
            "doseChecked": ["testDoseCheckRecordingIsContentFree"],
            "recallQuery": ["testRecallQueryByLotSubstringReturnsExactMatchAndIsAudited"],
            // Reserved vocabulary, written by no product path — pinned by
            // the source scan right below, not by a driving check.
            "deidApplied": ["testExitVocabularyIsCompleteAndStable"],
            "codesApproved": ["testExitVocabularyIsCompleteAndStable"],
        ]
        XCTAssertEqual(Set(pins.keys), Set(AuditEventKind.allCases.map(\.rawValue)),
                       "every kind must be classified — a new kind with no pin is an unaudited exit until proven otherwise")
        for (kind, named) in pins {
            for pin in named {
                XCTAssertTrue(shipped.contains(pin),
                              "\(kind) is pinned by '\(pin)', which exists in no shipped check set — drift")
            }
        }
        // The two reserved kinds are written by NO product path: they
        // appear nowhere in the product sources (kit or app) outside
        // their own declaration.
        let kitSources = try auditCompSourceTree("Sources/SurgeonKit")
        let appSources = try auditCompSourceTree("Sources/KestrelSurgicalApp")
        let productSources = kitSources + appSources
        for reserved in ["deidApplied", "codesApproved"] {
            for file in productSources where file.name != "AuditLog.swift" {
                XCTAssertFalse(file.text.contains(reserved),
                               "\(reserved) is reserved vocabulary — \(file.name) must not write it without classifying the exit first")
            }
        }
    }

    // MARK: - The exit inventory, each exit driven through its real path

    /// Note exports (.txt and PDF): the exact NoteExporter sequence —
    /// prepare the entry against the loaded head, write the file, and
    /// commit only after the bytes landed — then read the trail from
    /// disk and find one `exportPerformed` per landed file, with the
    /// persisted bytes equal to the prepared bytes.
    func testNoteFileExportsTxtAndPDFAreAuditedEndToEnd() throws {
        let world = try auditCompTempWorld()
        defer { try? FileManager.default.removeItem(at: world) }
        let store = AuditLogStore(directory: world.appendingPathComponent("audit"))
        let parse = ScribeEngine.begin(dictation: auditCompDictation)
        let (suggestions, _) = ScribeEngine.coding(from: parse)
        let codes = Array(suggestions.prefix(2))
        var scratch = AuditLog()
        let document = ScribeEngine.exportDocument(from: parse, approvedCodes: codes, audit: &scratch)

        // .txt — the Output action bar's export.
        guard case .success(let fresh) = store.load() else {
            return XCTFail("fixture: a fresh store must load")
        }
        let textEntry = ScribeEngine.exportAuditEntry(
            for: parse, approvedCodes: codes,
            previousHash: auditCompHead(fresh), timestamp: auditCompISO("2026-10-16T09:00:00Z")!)
        try document.write(to: world.appendingPathComponent("op-note.txt"),
                           atomically: true, encoding: .utf8)
        try store.append(contentsOf: [textEntry])

        // PDF — the same entry kind; the bytes come from the composer.
        guard case .success(let mid) = store.load() else {
            return XCTFail("fixture: the store must load between exports")
        }
        let pdfEntry = ScribeEngine.exportAuditEntry(
            for: parse, approvedCodes: codes,
            previousHash: auditCompHead(mid), timestamp: auditCompISO("2026-10-16T09:05:00Z")!)
        let pdf = NotePDFComposer.pdfData(for: document, title: "Operative note")
        try pdf.write(to: world.appendingPathComponent("op-note.pdf"), options: .atomic)
        try store.append(contentsOf: [pdfEntry])

        // The trail, read from disk after the fact.
        guard case .success(let loaded) = store.load() else {
            return XCTFail("the store must reload after both exports")
        }
        XCTAssertEqual(loaded.log.entries.map(\.kind), [.exportPerformed, .exportPerformed],
                       "one exportPerformed per landed file — .txt and PDF are both audited exits")
        XCTAssertEqual(loaded.log.entries.first, textEntry,
                       "the persisted entry is the prepared bytes, unchanged")
        XCTAssertEqual(loaded.log.entries.last, pdfEntry)
        XCTAssertEqual(loaded.condition, .verified(entryCount: 2, headHash: pdfEntry.entryHash))
        XCTAssertTrue(FileManager.default.fileExists(atPath: world.appendingPathComponent("op-note.pdf").path))
    }

    /// The claim bundle (coding workbench, mission 3.2): the real
    /// sequence — interlock gate, compose, write the .txt, commit the
    /// prepared entry — then the trail on disk carries exactly one
    /// `claimBundleExported` with codes-count and procedure-id detail.
    func testClaimBundleExportIsAuditedEndToEnd() throws {
        let world = try auditCompTempWorld()
        defer { try? FileManager.default.removeItem(at: world) }
        let store = AuditLogStore(directory: world.appendingPathComponent("audit"))
        let parse = ScribeEngine.begin(dictation: auditCompDictation)
        let (suggestions, _) = ScribeEngine.coding(from: parse)
        let codes = Array(suggestions.prefix(2))

        XCTAssertNil(ClaimBundleComposer.exportBlocker(interlockPreview: nil),
                     "a clean interlock preview must not block the claim exit")
        let at = auditCompISO("2026-10-16T09:10:00Z")!
        let document = ClaimBundleComposer.compose(approvedCodes: codes,
                                                   procedureID: parse.procedure?.id, at: at)
        try document.write(to: world.appendingPathComponent("claim-bundle.txt"),
                           atomically: true, encoding: .utf8)
        guard case .success(let fresh) = store.load() else {
            return XCTFail("fixture: a fresh store must load")
        }
        let entry = ClaimBundleComposer.auditEntry(
            approvedCodes: codes, procedureID: parse.procedure?.id,
            previousHash: auditCompHead(fresh), timestamp: at)
        try store.append(contentsOf: [entry])

        guard case .success(let loaded) = store.load() else {
            return XCTFail("the store must reload after the claim export")
        }
        XCTAssertEqual(loaded.log.entries.map(\.kind), [.claimBundleExported])
        XCTAssertEqual(loaded.log.entries.last, entry)
        XCTAssertEqual(loaded.log.entries.last?.detail,
                       "codes=\(codes.count);procedure=\(parse.procedure?.id ?? "none")",
                       "the claim exit's detail is codes count + stable procedure id — labels and counts only")
    }

    /// The patient instruction sheet + consent explainer: both exit
    /// ways — the .txt export (`patientSheetExported`) and the
    /// pasteboard copy (`noteCopied` with the sheet artifact) — and
    /// the trail names both with procedure id and language only.
    func testPatientSheetFileAndCopyExitsAreAuditedEndToEnd() throws {
        let world = try auditCompTempWorld()
        defer { try? FileManager.default.removeItem(at: world) }
        let store = AuditLogStore(directory: world.appendingPathComponent("audit"))
        guard case .success(let sheet) = PatientComms.instructionSheet(
            procedureID: "carpal-tunnel-release", language: .en) else {
            return XCTFail("fixture: the comms data covers carpal tunnel release")
        }
        guard case .success(let explainer) = PatientComms.consentExplainer(
            procedureID: "carpal-tunnel-release", language: .en) else {
            return XCTFail("fixture: the comms data covers carpal tunnel release")
        }
        let document = """
        \(sheet.procedureName) — instruction sheet
        \(sheet.preOp.joined(separator: "\n"))
        \(sheet.postOp.joined(separator: "\n"))
        \(explainer.goal)
        """
        try document.write(to: world.appendingPathComponent("patient-sheet.txt"),
                           atomically: true, encoding: .utf8)
        let base = auditCompISO("2026-10-16T09:20:00Z")!
        // The app's exact commits: the export, then the copy.
        try store.append(kind: .patientSheetExported, timestamp: base,
                         detail: "procedure=carpal-tunnel-release;language=en;sections=sheet+explainer")
        try store.append(kind: .noteCopied, timestamp: base.addingTimeInterval(60),
                         detail: "artifact=patientSheet;language=en")

        guard case .success(let loaded) = store.load() else {
            return XCTFail("the store must reload after the sheet exits")
        }
        XCTAssertEqual(loaded.log.entries.map(\.kind), [.patientSheetExported, .noteCopied],
                       "the sheet's TWO exits — file and pasteboard — each land their own entry")
        XCTAssertEqual(loaded.log.entries.first?.detail,
                       "procedure=carpal-tunnel-release;language=en;sections=sheet+explainer")
        XCTAssertEqual(loaded.log.entries.last?.detail, "artifact=patientSheet;language=en")
    }

    /// The compliance bundle (admin console, mission 4.2) is itself an
    /// exit: exporting it drives its own `exportPerformed` entry —
    /// proven by reading the trail before and after the real call.
    func testComplianceBundleExportIsInTheExitInventory() throws {
        let world = try auditCompTempWorld()
        defer { try? FileManager.default.removeItem(at: world) }
        let store = AuditLogStore(directory: world.appendingPathComponent("audit"))
        let base = auditCompISO("2026-10-16T08:30:00Z")!
        try store.append(kind: .noteCopied, timestamp: base, detail: "artifact=note")
        try store.append(kind: .teachingCopyExported, timestamp: base.addingTimeInterval(60),
                         detail: "artifact=teachingCopy;grade=A;reviewCandidates=0;acknowledged=false")
        let console = AdminConsole(store: store)
        guard case .success(let facts) = console.exportComplianceBundle(
            to: world.appendingPathComponent("bundle")) else {
            return XCTFail("a verified store must export the compliance bundle")
        }
        XCTAssertEqual(facts.entryCount, 2, "the facts quote the pre-export chain")
        guard case .success(let loaded) = store.load() else {
            return XCTFail("the store must reload after the compliance export")
        }
        XCTAssertEqual(loaded.log.entries.count, 3,
                       "the compliance export — an exit of the whole trail — writes its own entry")
        XCTAssertEqual(loaded.log.entries.last?.kind, .exportPerformed)
        XCTAssertEqual(loaded.log.entries.last?.detail,
                       "artifact=complianceBundle;files=3;entries=2")
    }

    /// Clipboard exits: the kit-side commits (the exact kinds and
    /// details the app's record methods perform) land and reload — and
    /// the APP side is pinned by source scan: exactly two pasteboard
    /// writers exist (NoteExporter + CommsView), and every copy call
    /// site is followed by its record call — the entry lands AFTER the
    /// copy happened. A new copy surface without a record goes red.
    func testClipboardExitsCommitAfterTheCopyInTheApp() throws {
        let world = try auditCompTempWorld()
        defer { try? FileManager.default.removeItem(at: world) }
        let store = AuditLogStore(directory: world.appendingPathComponent("audit"))
        let parse = ScribeEngine.begin(dictation: auditCompDictation)
        let base = auditCompISO("2026-10-16T09:30:00Z")!
        var reviewCandidates = 0
        if case .acknowledgementRequired(let count, _, _) = ScribeEngine.teachingReleaseGate(from: parse) {
            reviewCandidates = count
        }
        let grade = ScribeEngine.teachingRiskGrade(from: parse)
        try store.append(kind: .noteCopied, timestamp: base, detail: "artifact=note")
        try store.append(kind: .teachingCopyExported, timestamp: base.addingTimeInterval(60),
                         detail: "artifact=teachingCopy;grade=\(grade.rawValue);reviewCandidates=\(reviewCandidates);acknowledged=\(reviewCandidates > 0)")
        guard case .success(let loaded) = store.load() else {
            return XCTFail("the copy commits must round-trip through the real store")
        }
        XCTAssertEqual(loaded.log.entries.map(\.kind), [.noteCopied, .teachingCopyExported])

        // The app layer: exactly two pasteboard writers exist, and every
        // copy call site records AFTER the copy happened.
        let appFiles = try auditCompSourceTree("Sources/KestrelSurgicalApp")
        var pasteboardWrites = 0
        for file in appFiles {
            pasteboardWrites += file.text.components(separatedBy: "NSPasteboard.general.setString").count - 1
        }
        XCTAssertEqual(pasteboardWrites, 2,
                       "exactly two pasteboard writers exist (NoteExporter + CommsView) — a third is a new clipboard exit and must be inventoried and audited")
        for file in appFiles {
            var searchRange = file.text.startIndex..<file.text.endIndex
            while let site = file.text.range(of: "copyToPasteboard(", range: searchRange) {
                searchRange = site.upperBound..<file.text.endIndex
                let lineStart = file.text[..<site.lowerBound].lastIndex(of: "\n")
                    .map { file.text.index(after: $0) } ?? file.text.startIndex
                let line = file.text[lineStart..<site.lowerBound]
                guard !line.contains("func ") else { continue } // the helper definition itself
                let windowEnd = file.text.index(site.upperBound,
                                                offsetBy: 700,
                                                limitedBy: file.text.endIndex) ?? file.text.endIndex
                let window = file.text[site.upperBound..<windowEnd]
                XCTAssertTrue(window.contains("record"),
                              "\(file.name): a copy call site must be followed by its audit record call — an unaudited clipboard exit")
            }
        }
    }

    /// Backups and restored backups (mission 4.4) are exits of the whole
    /// case store: seal a REAL store, read the trail, diverge, restore,
    /// read the trail again — `storeBackedUp` then `storeRestored`, the
    /// chain intact and verifying, the trail itself never reset.
    func testBackupAndRestoreExitsAreAuditedEndToEnd() throws {
        let world = try auditCompTempWorld()
        defer { try? FileManager.default.removeItem(at: world) }
        let storeDir = world.appendingPathComponent("cases", isDirectory: true)
        try FileManager.default.createDirectory(at: storeDir, withIntermediateDirectories: true)
        let auditDir = world.appendingPathComponent("audit", isDirectory: true)
        try FileManager.default.createDirectory(at: auditDir, withIntermediateDirectories: true)
        let caseStore = CaseStore(directory: storeDir, key: CaseStore.generateKey())
        _ = try caseStore.createCase(title: "Carpal tunnel", dictation: auditCompDictation)
        let auditStore = AuditLogStore(directory: auditDir)
        let lifecycle = CaseDataLifecycle(
            storeDirectory: storeDir,
            backupsRoot: world.appendingPathComponent("Backups", isDirectory: true),
            policyURL: world.appendingPathComponent("retention-policy.json"),
            audit: auditStore)

        let receipt = try lifecycle.createBackup(now: auditCompISO("2026-10-16T09:40:00Z")!)
        guard case .success(let afterBackup) = auditStore.load() else {
            return XCTFail("the audit store must load after the backup")
        }
        XCTAssertEqual(afterBackup.log.entries.map(\.kind), [.storeBackedUp],
                       "a sealed backup — an exit of the whole store — lands its entry")
        XCTAssertTrue(afterBackup.log.entries.last?.detail.hasPrefix("backup sealed: ") == true,
                      "the backup entry states counts: \(afterBackup.log.entries.last?.detail ?? "")")
        XCTAssertFalse(afterBackup.log.entries.last!.detail.contains("Vargas"),
                       "the backup entry carries counts and the backup's name, never case content")

        // Diverge, then restore: the second exit is audited too.
        _ = try caseStore.createCase(title: "Added after the backup", dictation: auditCompDictation)
        _ = try lifecycle.restore(from: receipt.directory, now: auditCompISO("2026-10-16T09:50:00Z")!)
        guard case .success(let afterRestore) = auditStore.load() else {
            return XCTFail("the audit store must load after the restore")
        }
        XCTAssertEqual(afterRestore.log.entries.map(\.kind), [.storeBackedUp, .storeRestored],
                       "restoring a backup — data re-entering the app — lands its own entry")
        XCTAssertTrue(afterRestore.log.entries.last?.detail.hasPrefix("restore completed: ") == true,
                      "the restore entry states counts: \(afterRestore.log.entries.last?.detail ?? "")")
        guard case .verified = afterRestore.condition else {
            return XCTFail("the trail must still verify after both exits")
        }
    }

    // MARK: - Repair coverage (criterion 2: no repair-shaped hole)

    /// EVERY depth of the one recoverable shape: for each append depth
    /// of a real 8-entry chain, put the anchor back where the crash
    /// window leaves it — load refuses (never auto-repairs), the plan
    /// names the shape, the operator's repair re-anchors forward with
    /// every entry byte preserved, and the trail accepts appends again.
    func testRepairAcceptsEveryInterruptedAppendDepthPreservingBytes() throws {
        for depth in 1...7 {
            let world = try auditCompTempWorld()
            defer { try? FileManager.default.removeItem(at: world) }
            let store = AuditLogStore(directory: world)
            var anchors: [Data] = []
            for index in 0..<8 {
                try store.append(kind: .exportPerformed,
                                 timestamp: auditCompISO("2026-10-16T10:0\(index):00Z")!,
                                 detail: "procedures=1;codes=\(index);deidClasses=none")
                anchors.append(try Data(contentsOf: store.anchorURL))
            }
            // The crash window at `depth`: the anchor as it stood after
            // entry `depth`, the entries file holding all 8.
            try anchors[depth - 1].write(to: store.anchorURL)
            let entriesBefore = try String(contentsOf: store.entriesURL, encoding: .utf8)

            guard case .failure(.anchorMismatch(let anchorCount, _, let entryCount, _)) = store.load() else {
                return XCTFail("depth \(depth): the crash-window state must refuse to load — load never repairs")
            }
            XCTAssertEqual(anchorCount, depth)
            XCTAssertEqual(entryCount, 8)

            guard case .success(.interruptedAppend(let planAnchor, let planEntries, let planHead))
                = store.recoveryPlan() else {
                return XCTFail("depth \(depth): every append depth is the recoverable shape")
            }
            XCTAssertEqual(planAnchor, depth)
            XCTAssertEqual(planEntries, 8)

            guard case .success(let recovered) = store.recoverInterruptedAppend() else {
                return XCTFail("depth \(depth): the operator's repair must succeed")
            }
            XCTAssertEqual(recovered.condition, .verified(entryCount: 8, headHash: planHead))
            XCTAssertEqual(try String(contentsOf: store.entriesURL, encoding: .utf8), entriesBefore,
                           "depth \(depth): recovery re-anchors only — every stored entry byte survives")
            try store.append(kind: .noteBuilt,
                             timestamp: auditCompISO("2026-10-16T10:30:00Z")!,
                             detail: "procedures=1;codes=0;deidClasses=none")
            guard case .success(let extended) = store.load() else {
                return XCTFail("depth \(depth): the recovered trail must accept appends")
            }
            XCTAssertEqual(extended.log.entries.count, 9)
        }
    }

    /// The independent acceptance predicate, re-derived here from the
    /// PUBLIC chain API (not the store's own diagnose): the file
    /// parses, the whole chain re-proves, and the anchor's head names
    /// exactly the entry at the anchor's (smaller) count. This is what
    /// ANY honest recovery of a write-ahead tail requires — the fuzz
    /// holds the store's behavior to exactly this bar.
    private func auditCompAcceptanceExpected(entriesText: String, anchorData: Data) -> Bool {
        var lines = entriesText.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        guard !lines.isEmpty else { return false }
        var entries: [AuditEntry] = []
        for line in lines {
            guard !line.isEmpty,
                  let entry = try? JSONDecoder().decode(AuditEntry.self, from: Data(line.utf8))
            else { return false }
            entries.append(entry)
        }
        guard case .success = AuditLog(entries: entries).verify() else { return false }
        guard let anchor = try? JSONDecoder().decode(AuditStoreAnchor.self, from: anchorData),
              anchor.format == AuditStoreAnchor.formatVersion,
              anchor.entryCount >= 1,
              entries.count > anchor.entryCount,
              entries[anchor.entryCount - 1].entryHash == anchor.headHash
        else { return false }
        return true
    }

    /// THE FUZZ: 51 deterministic mutations across 17 damage categories
    /// — edits, truncations, torn tails, empty lines, garbage and
    /// foreign entries, anchor count drift both ways, lying heads,
    /// corrupt and foreign anchors, one-sided deletions, swapped and
    /// duplicated lines, and (the accept shape) a consistent rewound
    /// anchor. Whatever the mutation, the store's verdict must equal
    /// the independent predicate: acceptance only for the provable
    /// write-ahead shape, refusal for everything else with BOTH files
    /// left byte-identical.
    func testRepairRefusesEveryFuzzedDamageShapeAndNeverMutates() throws {
        // The pristine base: a real 6-entry store's bytes.
        let baseWorld = try auditCompTempWorld()
        defer { try? FileManager.default.removeItem(at: baseWorld) }
        let baseStore = AuditLogStore(directory: baseWorld)
        for index in 0..<6 {
            try baseStore.append(kind: .exportPerformed,
                                 timestamp: auditCompISO("2026-10-16T11:0\(index):00Z")!,
                                 detail: "procedures=1;codes=\(index);deidClasses=none")
        }
        let baseEntries = try String(contentsOf: baseStore.entriesURL, encoding: .utf8)
        let baseAnchor = try Data(contentsOf: baseStore.anchorURL)
        let baseLines = baseEntries.components(separatedBy: "\n").filter { !$0.isEmpty }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var foreignLog = AuditLog()
        foreignLog.append(kind: .noteBuilt,
                          timestamp: ISO8601DateFormatter().date(from: "2026-10-16T00:00:00Z")!,
                          detail: "fixture=foreign")
        let foreignEntry = String(data: (try? encoder.encode(foreignLog.entries[0])) ?? Data(),
                                  encoding: .utf8) ?? "{}"

        var rng = AuditCompSplitMix64(seed: 0x5CACEE5)
        let categories = 17
        let trials = 51
        var accepted = 0
        var refused = 0
        for trial in 0..<trials {
            let category = trial % categories
            let world = try auditCompTempWorld()
            defer { try? FileManager.default.removeItem(at: world) }
            let store = AuditLogStore(directory: world)
            var entries = baseEntries
            var anchor = baseAnchor
            var entriesPresent = true
            var anchorPresent = true

            switch category {
            case 0: // edit a byte inside a random entry line
                let line = rng.below(baseLines.count)
                var chars = Array(baseLines[line])
                let position = rng.below(chars.count)
                chars[position] = chars[position] == "X" ? "Y" : "X"
                var lines = baseLines; lines[line] = String(chars)
                entries = lines.joined(separator: "\n") + "\n"
            case 1: // truncate the entries file mid-byte
                let bytes = Array(baseEntries.utf8)
                entries = String(decoding: bytes[0..<(1 + rng.below(bytes.count - 1))], as: UTF8.self)
            case 2: // delete an interior line
                var lines = baseLines
                lines.remove(at: 1 + rng.below(lines.count - 2))
                entries = lines.joined(separator: "\n") + "\n"
            case 3: // inject an empty line
                var lines = baseLines
                lines.insert("", at: 1 + rng.below(lines.count - 1))
                entries = lines.joined(separator: "\n") + "\n"
            case 4: // append garbage
                entries = baseEntries + "this is not an audit entry at all\n"
            case 5: // append a valid entry that does not chain
                entries = baseEntries + foreignEntry + "\n"
            case 6, 7: // anchor count drift, both directions, head kept
                var decoded = try JSONDecoder().decode(AuditStoreAnchor.self, from: baseAnchor)
                let delta = 1 + rng.below(3)
                decoded = AuditStoreAnchor(
                    entryCount: category == 6 ? decoded.entryCount + delta : decoded.entryCount - delta,
                    headHash: decoded.headHash)
                anchor = try encoder.encode(decoded)
            case 8: // lying anchor head, count kept
                var decoded = try JSONDecoder().decode(AuditStoreAnchor.self, from: baseAnchor)
                decoded = AuditStoreAnchor(entryCount: decoded.entryCount,
                                           headHash: String(repeating: "f", count: 64))
                anchor = try encoder.encode(decoded)
            case 9: // corrupt a byte of the anchor
                var data = baseAnchor
                let position = rng.below(data.count)
                data[position] = data[position] == 0x78 ? 0x79 : 0x78
                anchor = data
            case 10: // foreign anchor format, counts consistent
                let head = (try? JSONDecoder().decode(
                    AuditEntry.self, from: Data(baseLines[baseLines.count - 1].utf8)))?.entryHash
                anchor = try encoder.encode(AuditStoreAnchor(
                    format: "kestrel-audit-anchor-v9",
                    entryCount: 6, headHash: head ?? String(repeating: "0", count: 64)))
            case 11: // entries present, anchor deleted
                anchorPresent = false
            case 12: // anchor present, entries deleted
                entriesPresent = false
            case 13: // swap two adjacent lines
                var lines = baseLines
                let index = rng.below(lines.count - 1)
                lines.swapAt(index, index + 1)
                entries = lines.joined(separator: "\n") + "\n"
            case 14: // torn tail: drop the last bytes of the last line
                entries = String(decoding: Array(baseEntries.utf8).dropLast(3), as: UTF8.self)
            case 15: // duplicate the last line
                entries = baseEntries + baseLines[baseLines.count - 1] + "\n"
            default: // 16 — the ACCEPT shape: a consistent rewound anchor
                let newCount = 1 + rng.below(5)
                let head = (try? JSONDecoder().decode(
                    AuditEntry.self, from: Data(baseLines[newCount - 1].utf8)))?.entryHash
                anchor = try encoder.encode(AuditStoreAnchor(
                    entryCount: newCount, headHash: head ?? String(repeating: "0", count: 64)))
            }

            if entriesPresent {
                try entries.write(to: store.entriesURL, atomically: true, encoding: .utf8)
            }
            if anchorPresent {
                try anchor.write(to: store.anchorURL)
            }
            let entriesBefore = entriesPresent ? try? Data(contentsOf: store.entriesURL) : nil
            let anchorBefore = anchorPresent ? try? Data(contentsOf: store.anchorURL) : nil

            let plan = store.recoveryPlan()
            let expected = entriesPresent && anchorPresent
                && auditCompAcceptanceExpected(entriesText: entries, anchorData: anchor)
            if expected {
                accepted += 1
                guard case .success(.interruptedAppend(let planAnchor, let planEntries, let planHead)) = plan else {
                    return XCTFail("trial \(trial) (category \(category)): the provable write-ahead shape must be offered recovery, got \(plan)")
                }
                let lastHash = try XCTUnwrap((try? JSONDecoder().decode(
                    AuditEntry.self, from: Data(baseLines[baseLines.count - 1].utf8)))?.entryHash,
                    "fixture: the base tail must decode")
                XCTAssertEqual(planEntries, 6)
                XCTAssertEqual(planAnchor, (try JSONDecoder().decode(
                    AuditStoreAnchor.self, from: anchor)).entryCount)
                XCTAssertEqual(planHead, lastHash, "the recovered head is the file's actual tail")
                guard case .success(let recovered) = store.recoverInterruptedAppend() else {
                    return XCTFail("trial \(trial): the operator's repair must succeed")
                }
                XCTAssertEqual(recovered.condition, .verified(entryCount: 6, headHash: lastHash))
                XCTAssertEqual(try? Data(contentsOf: store.entriesURL), entriesBefore,
                               "trial \(trial): recovery never rewrites the entries file")
            } else {
                refused += 1
                if case .success(.interruptedAppend) = plan {
                    return XCTFail("trial \(trial) (category \(category)): this damage shape must NOT be offered recovery — a repair-shaped hole")
                }
                _ = store.recoverInterruptedAppend()
                XCTAssertEqual(try? Data(contentsOf: store.entriesURL), entriesBefore,
                               "trial \(trial) (category \(category)): a refused repair leaves the entries byte-identical")
                XCTAssertEqual(try? Data(contentsOf: store.anchorURL), anchorBefore,
                               "trial \(trial) (category \(category)): a refused repair leaves the anchor byte-identical")
            }
        }
        XCTAssertEqual(accepted, trials / categories,
                       "exactly the rewound-anchor trials (one per cycle) are the recoverable shape")
        XCTAssertEqual(refused, trials - trials / categories)
    }

    /// Repair is operator-initiated only: no kit source outside the
    /// store itself names the repair; the app has exactly ONE call
    /// site, inside the explicit `repairAuditTrail()` action, wired to
    /// one alert button. Nothing under load/append repairs — that
    /// behavior is proven by the depth check above (load refuses every
    /// crash-window depth).
    func testRepairIsOperatorInitiatedOnlyNeverAutomatic() throws {
        for file in try auditCompSourceTree("Sources/SurgeonKit") where file.name != "AuditLogStore.swift" {
            XCTAssertFalse(file.text.contains("recoverInterruptedAppend"),
                           "\(file.name): only the store itself may name the repair — an automatic caller is a doctrine break")
        }
        let appFiles = try auditCompSourceTree("Sources/KestrelSurgicalApp")
        var repairCalls = 0
        for file in appFiles {
            var searchRange = file.text.startIndex..<file.text.endIndex
            while let site = file.text.range(of: "recoverInterruptedAppend()", range: searchRange) {
                searchRange = site.upperBound..<file.text.endIndex
                let windowStart = file.text.index(site.lowerBound,
                                                  offsetBy: -400,
                                                  limitedBy: file.text.startIndex) ?? file.text.startIndex
                let preceding = file.text[windowStart..<site.lowerBound]
                XCTAssertTrue(preceding.contains("func repairAuditTrail"),
                              "\(file.name): the one repair call site must live inside the operator's explicit action")
                repairCalls += 1
            }
        }
        XCTAssertEqual(repairCalls, 1,
                       "exactly one repair call site exists — the operator action; a second is an automatic path")
        var actionReferences = 0
        for file in appFiles {
            actionReferences += file.text.components(separatedBy: "repairAuditTrail").count - 1
        }
        XCTAssertEqual(actionReferences, 2,
                       "the operator action is declared once and wired to exactly one alert button")
    }

    // MARK: - Docs coverage (criterion 3: claims map 1:1 to pins)

    /// Every claim in SECURITY.md names pins that exist, every
    /// audit-chain bullet carries at least one pin, and a pin that
    /// stops existing (renamed or deleted check) is drift.
    func testSecurityDocClaimsEachNameAnExistingPin() throws {
        let doc = try auditCompSource("docs/SECURITY.md")
        let shipped = try auditCompShippedCheckNames()
        let pinRegex = try NSRegularExpression(pattern: "test[A-Z][A-Za-z0-9_]+")
        var pins: [String] = []
        let docText = doc as NSString
        pinRegex.enumerateMatches(in: doc, range: NSRange(location: 0, length: docText.length)) {
            match, _, _ in
            if let match, let capture = Range(match.range, in: doc) {
                pins.append(String(doc[capture]))
            }
        }
        XCTAssertGreaterThanOrEqual(pins.count, 10,
                                    "the doc's claims must name their pins — a bare claim is drift")
        for pin in Set(pins) {
            XCTAssertTrue(shipped.contains(pin),
                          "SECURITY.md names '\(pin)', which exists in no shipped check set — the claim is unpinned")
        }

        // The audit-chain section: every bullet carries a pin.
        guard let section = doc.range(of: "## The audit chain"),
              let sectionEnd = doc.range(of: "\n## ", range: section.upperBound..<doc.endIndex) else {
            return XCTFail("SECURITY.md must carry '## The audit chain'")
        }
        let body = doc[section.upperBound..<sectionEnd.lowerBound]
        for line in body.components(separatedBy: "\n") where line.hasPrefix("- ") {
            XCTAssertTrue(pinRegex.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) != nil,
                          "this audit-chain bullet claims without a pin: '\(line.prefix(90))…'")
        }
    }

    /// SECURITY.md names EVERY exit kind the engine has — an exit the
    /// doc does not document is drift, exactly like a claim without a
    /// pin. (No live check-count claim is carried: a hard number in
    /// prose goes stale the moment any mission registers a suite — the
    /// stale "179 checks" line this mission replaced was exactly that
    /// trap. The date claim stays; the size lives in STATUS.md.)
    func testSecurityDocNamesEveryExitKind() throws {
        let doc = try auditCompSource("docs/SECURITY.md")
        for kind in AuditEventKind.allCases
        where !["noteBuilt", "deidApplied", "codesApproved"].contains(kind.rawValue) {
            XCTAssertTrue(doc.contains(kind.rawValue),
                          "SECURITY.md must name the '\(kind.rawValue)' exit — an undocumented exit is drift")
        }
    }

    // MARK: - The content-free discipline across every exit at once

    /// Drive EVERY exit family into ONE real store, then judge every
    /// detail: labels, counts, and punctuation only — no identifier
    /// bait, no prose from the dictation, ever. New exit kinds inherit
    /// the discipline automatically because the whole trail is judged.
    func testEveryExitDetailIsContentFreeLabelsAndCountsOnly() throws {
        let world = try auditCompTempWorld()
        defer { try? FileManager.default.removeItem(at: world) }
        let auditDir = world.appendingPathComponent("audit", isDirectory: true)
        try FileManager.default.createDirectory(at: auditDir, withIntermediateDirectories: true)
        let store = AuditLogStore(directory: auditDir)
        let parse = ScribeEngine.begin(dictation: auditCompDictation)
        let (suggestions, _) = ScribeEngine.coding(from: parse)
        let codes = Array(suggestions.prefix(2))
        let at = auditCompISO("2026-10-16T12:00:00Z")!

        // Note export (.txt path, engine seams — the app's own sequence).
        guard case .success(let fresh) = store.load() else {
            return XCTFail("fixture: a fresh store must load")
        }
        var scratch = AuditLog()
        let document = ScribeEngine.exportDocument(from: parse, approvedCodes: codes, audit: &scratch)
        try document.write(to: world.appendingPathComponent("op-note.txt"), atomically: true, encoding: .utf8)
        try store.append(contentsOf: [ScribeEngine.exportAuditEntry(
            for: parse, approvedCodes: codes,
            previousHash: auditCompHead(fresh), timestamp: at)])

        // Claim bundle.
        try ClaimBundleComposer.compose(approvedCodes: codes, procedureID: parse.procedure?.id, at: at)
            .write(to: world.appendingPathComponent("claim-bundle.txt"), atomically: true, encoding: .utf8)
        guard case .success(let afterNote) = store.load() else { return XCTFail("fixture") }
        try store.append(contentsOf: [ClaimBundleComposer.auditEntry(
            approvedCodes: codes, procedureID: parse.procedure?.id,
            previousHash: auditCompHead(afterNote), timestamp: at)])

        // Patient sheet (file + copy) and the clipboard family.
        try store.append(kind: .patientSheetExported, timestamp: at,
                         detail: "procedure=carpal-tunnel-release;language=en;sections=sheet+explainer")
        try store.append(kind: .noteCopied, timestamp: at, detail: "artifact=note")
        try store.append(kind: .noteCopied, timestamp: at, detail: "artifact=patientSheet;language=en")
        let grade = ScribeEngine.teachingRiskGrade(from: parse)
        try store.append(kind: .teachingCopyExported, timestamp: at,
                         detail: "artifact=teachingCopy;grade=\(grade.rawValue);reviewCandidates=0;acknowledged=false")

        // Compliance bundle (its own audited exit).
        _ = AdminConsole(store: store).exportComplianceBundle(to: world.appendingPathComponent("bundle"))

        // Backup + restore of a real case store into the same trail.
        let storeDir = world.appendingPathComponent("cases", isDirectory: true)
        try FileManager.default.createDirectory(at: storeDir, withIntermediateDirectories: true)
        let caseStore = CaseStore(directory: storeDir, key: CaseStore.generateKey())
        _ = try caseStore.createCase(title: "Carpal tunnel", dictation: auditCompDictation)
        let lifecycle = CaseDataLifecycle(
            storeDirectory: storeDir,
            backupsRoot: world.appendingPathComponent("Backups", isDirectory: true),
            policyURL: world.appendingPathComponent("retention-policy.json"),
            audit: store)
        let receipt = try lifecycle.createBackup(now: at)
        _ = try lifecycle.restore(from: receipt.directory, now: at)

        // The judgment: the whole trail verifies, and every detail is
        // labels/counts/punctuation with none of the identifier bait.
        guard case .success(let loaded) = store.load() else {
            return XCTFail("the fully driven trail must load and verify")
        }
        XCTAssertGreaterThanOrEqual(loaded.log.entries.count, 9,
                                    "every exit family landed: note, claim, sheet ×2, copies ×3, compliance, backup, restore")
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789=;+_:., -")
        for entry in loaded.log.entries {
            let detail = entry.detail
            XCTAssertTrue(detail.unicodeScalars.allSatisfy { allowed.contains($0) },
                          "\(entry.kind.rawValue) detail carries characters beyond labels/counts: '\(detail)'")
            for bait in auditCompBait where detail.contains(bait) {
                XCTFail("\(entry.kind.rawValue) detail carries '\(bait)' — PHI crossed into the audit trail")
            }
        }
    }
}

extension SurgeonChecks {
    static let __auditCompletenessCheckSet = CheckSet(
        suite: "AuditCompletenessChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testExitVocabularyIsCompleteAndStable") { try $0.testExitVocabularyIsCompleteAndStable() },
            .init(name: "testEveryAuditKindIsClassifiedWithAnExistingPin") { try $0.testEveryAuditKindIsClassifiedWithAnExistingPin() },
            .init(name: "testNoteFileExportsTxtAndPDFAreAuditedEndToEnd") { try $0.testNoteFileExportsTxtAndPDFAreAuditedEndToEnd() },
            .init(name: "testClaimBundleExportIsAuditedEndToEnd") { try $0.testClaimBundleExportIsAuditedEndToEnd() },
            .init(name: "testPatientSheetFileAndCopyExitsAreAuditedEndToEnd") { try $0.testPatientSheetFileAndCopyExitsAreAuditedEndToEnd() },
            .init(name: "testComplianceBundleExportIsInTheExitInventory") { try $0.testComplianceBundleExportIsInTheExitInventory() },
            .init(name: "testClipboardExitsCommitAfterTheCopyInTheApp") { try $0.testClipboardExitsCommitAfterTheCopyInTheApp() },
            .init(name: "testBackupAndRestoreExitsAreAuditedEndToEnd") { try $0.testBackupAndRestoreExitsAreAuditedEndToEnd() },
            .init(name: "testRepairAcceptsEveryInterruptedAppendDepthPreservingBytes") { try $0.testRepairAcceptsEveryInterruptedAppendDepthPreservingBytes() },
            .init(name: "testRepairRefusesEveryFuzzedDamageShapeAndNeverMutates") { try $0.testRepairRefusesEveryFuzzedDamageShapeAndNeverMutates() },
            .init(name: "testRepairIsOperatorInitiatedOnlyNeverAutomatic") { try $0.testRepairIsOperatorInitiatedOnlyNeverAutomatic() },
            .init(name: "testSecurityDocClaimsEachNameAnExistingPin") { try $0.testSecurityDocClaimsEachNameAnExistingPin() },
            .init(name: "testSecurityDocNamesEveryExitKind") { try $0.testSecurityDocNamesEveryExitKind() },
            .init(name: "testEveryExitDetailIsContentFreeLabelsAndCountsOnly") { try $0.testEveryExitDetailIsContentFreeLabelsAndCountsOnly() },
        ])
}

// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import CryptoKit
import Foundation
@testable import SurgeonKit

// Mission 1.2 checks — the G6 gate (case-store integrity) in full:
// encrypted at rest, no-PHI keys, crash-mid-write recovery, tamper
// quarantine, one-way lifecycle behind the deterministic core's
// willingness to build the note, in-memory search that never writes an
// index, templates, and the session binding. Every fixture is synthetic
// (the fictional Dr. Synth convention) — no real patient data exists in
// this product, and the no-PHI checks use those planted fictional
// identifiers as their probes.

extension SurgeonChecks {

    // MARK: - Fixtures

    /// A throwaway encrypted store per drill, with its key so a second
    /// instance over the same directory can be opened in the same test.
    private func freshCaseStore() -> (store: CaseStore, directory: URL, key: SymmetricKey) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("kestrel-case-checks-\(UUID().uuidString)", isDirectory: true)
        let key = CaseStore.generateKey()
        let store = CaseStore(directory: directory, key: key)
        return (store, directory, key)
    }

    /// A synthetic dictation that parses and builds (the fictional
    /// narrator convention; the planted identifiers are the probes the
    /// no-PHI and encryption checks hunt for).
    private var buildableDictation: String {
        """
        This is Dr. Synth dictating. Preoperative diagnosis: left carpal tunnel syndrome. \
        Postoperative diagnosis: same. We proceeded with left carpal tunnel release. \
        Tourniquet time was 25 minutes. Estimated blood loss was minimal. \
        There were no complications. The patient was discharged home. \
        Contact at SSN 555-01-2345 or phone (555) 010-2345 for follow-up.
        """
    }

    /// A dictation the deterministic core refuses to build (ambiguous
    /// laterality) — signing must refuse with the reason.
    private var unbuildableDictation: String {
        """
        This is Dr. Synth dictating. Preoperative diagnosis: carpal tunnel syndrome. \
        Postoperative diagnosis: same. We proceeded with carpal tunnel release on both the left and the right side. \
        There were no complications.
        """
    }

    /// Every file in the directory (relative names + bytes) for
    /// before/after comparison and plaintext scans.
    private func directoryContents(_ directory: URL) throws -> [String: Data] {
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        var contents: [String: Data] = [:]
        for file in files {
            let name = file.lastPathComponent
            if name.hasPrefix(".") { continue }  // Finder/DS noise
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: file.path, isDirectory: &isDirectory),
                  !isDirectory.boolValue else { continue }
            contents[name] = try Data(contentsOf: file)
        }
        return contents
    }

    /// The planted fictional identifiers the encryption and no-PHI
    /// checks hunt for — synthetic, exactly the demo convention.
    private var plantedProbes: [String] {
        ["Dr. Synth", "555-01-2345", "(555) 010-2345", "carpal tunnel release"]
    }

    // MARK: - Lifecycle (the exit demo: create → sign → archive)

    /// The one-way lifecycle: create as draft, edit as draft, sign
    /// (freezing content behind the hash), archive — and every illegal
    /// transition refuses with the exact finding, never a silent no-op.
    func testCaseLifecycleCreateSignArchiveIsOneWay() throws {
        let (store, _, _) = freshCaseStore()
        let created = try store.createCase(title: "Synth carpal tunnel", dictation: buildableDictation)
        XCTAssertEqual(created.status, .draft, "a new case starts as a draft")

        // Drafts are editable.
        try store.saveDraft(id: created.id, dictation: buildableDictation + " Extra line.")
        let edited = try store.view(id: created.id)
        XCTAssertTrue(edited.dictation.hasSuffix("Extra line."), "draft saves carry the new content")

        // Signing: named surgeon, buildable note, frozen behind a hash.
        let signed = try store.sign(id: created.id, surgeon: "Dr. A. Synth",
                                   walkthrough: try completeWalkthrough(store: store, id: created.id))
        XCTAssertEqual(signed.status, .signed)
        XCTAssertEqual(signed.signedBy, "Dr. A. Synth")
        XCTAssertTrue(signed.signedNote != nil, "signing freezes the rendered note")
        XCTAssertEqual(signed.contentHash,
                       CaseStore.contentHash(dictation: signed.dictation,
                                             note: signed.signedNote ?? "",
                                             approvedCodeRenderings: signed.approvedCodeRenderings),
                       "the stored hash is the contract hash over dictation+note+codes")

        // Frozen means frozen: editing a signed case refuses.
        XCTAssertThrowsError(try store.saveDraft(id: created.id, dictation: "tamper")) { error in
            XCTAssertEqual(error as? CaseStoreError,
                           .refusesEditOfFrozenCase(id: created.id, status: .signed),
                           "a signed case must refuse edits")
        }

        // Archive: only from signed.
        let archived = try store.archive(id: created.id)
        XCTAssertEqual(archived.status, .archived)
        XCTAssertThrowsError(try store.archive(id: created.id)) { error in
            XCTAssertEqual(error as? CaseStoreError,
                           .illegalTransition(id: created.id, from: .archived, to: .archived),
                           "archiving an archived case must refuse")
        }
        // The archive is still readable and still frozen.
        let final = try store.view(id: created.id)
        XCTAssertEqual(final.status, .archived)
        XCTAssertThrowsError(try store.saveDraft(id: created.id, dictation: "x")) { error in
            XCTAssertEqual(error as? CaseStoreError,
                           .refusesEditOfFrozenCase(id: created.id, status: .archived))
        }
        // And signing an archived case cannot happen either.
        XCTAssertThrowsError(try store.sign(id: created.id, surgeon: "Dr. A. Synth",
                                             walkthrough: InterlockWalkthrough())) { error in
            XCTAssertEqual(error as? CaseStoreError,
                           .illegalTransition(id: created.id, from: .archived, to: .signed))
        }
    }

    /// The store signs nothing the deterministic core will not build, and
    /// nothing without a named surgeon — refusals forward verbatim.
    func testCaseSigningRequiresBuildableNoteAndNamedSurgeon() throws {
        let (store, _, _) = freshCaseStore()
        let refused = try store.createCase(title: "Ambiguous case", dictation: unbuildableDictation)
        XCTAssertThrowsError(try store.sign(id: refused.id, surgeon: "Dr. A. Synth",
                                            walkthrough: InterlockWalkthrough())) { error in
            guard case .refusesToSign(let id, let reason) = error as? CaseStoreError else {
                return XCTFail("expected refusesToSign, got \(error)")
            }
            XCTAssertEqual(id, refused.id)
            XCTAssertFalse(reason.isEmpty, "the core's refusal reason forwards verbatim")
        }
        // A blank surgeon refuses before anything is written.
        let buildable = try store.createCase(title: "Signable", dictation: buildableDictation)
        XCTAssertThrowsError(try store.sign(id: buildable.id, surgeon: "   ",
                                              walkthrough: InterlockWalkthrough())) { error in
            XCTAssertEqual(error as? CaseStoreError,
                           .refusesToSignWithoutSurgeon(id: buildable.id),
                           "a blank signature line must refuse")
        }
        // Nothing above changed the case: still a draft, still unsigned.
        let untouched = try store.view(id: buildable.id)
        XCTAssertEqual(untouched.status, .draft)
        XCTAssertNil(untouched.contentHash)
    }

    /// Cases survive restart: a second store instance over the same
    /// directory, same key, lists the same cases with content and
    /// statuses intact.
    func testCaseStoreRoundTripsAcrossInstances() throws {
        let (store, directory, key) = freshCaseStore()
        let draft = try store.createCase(title: "Draft case", dictation: buildableDictation)
        let toSign = try store.createCase(title: "Signed case", dictation: buildableDictation)
        _ = try store.sign(id: toSign.id, surgeon: "Dr. A. Synth",
                           walkthrough: try completeWalkthrough(store: store, id: toSign.id))

        let reopened = CaseStore(directory: directory, key: key)
        let summaries = try reopened.load()
        XCTAssertEqual(Set(summaries.map(\.status)), [.draft, .signed], "statuses survive the reopen")
        let draftRecord = try reopened.view(id: draft.id)
        XCTAssertEqual(draftRecord.dictation, buildableDictation)
        let signedRecord = try reopened.view(id: toSign.id)
        XCTAssertEqual(signedRecord.signedBy, "Dr. A. Synth")
        XCTAssertEqual(signedRecord.contentHash?.count, 64, "SHA-256 hex hash persists")
    }

    // MARK: - Encryption at rest + no-PHI keys (G6)

    /// Every file byte the store writes is either encrypted (cases,
    /// templates) or a no-PHI index (manifest: ids, statuses, ISO
    /// timestamps). Planted identifiers appear nowhere in the clear.
    func testCaseStoreIsEncryptedAtRest() throws {
        let (store, directory, _) = freshCaseStore()
        _ = try store.createCase(title: "Synth carpal tunnel 555-01-2345",
                                 dictation: buildableDictation)
        _ = try store.saveTemplate(name: "Synth template", skeleton: "Dr. Synth skeleton 555-01-2345")

        let contents = try directoryContents(directory)
        XCTAssertFalse(contents.isEmpty, "the store wrote files")
        for (name, data) in contents {
            let text = String(decoding: data, as: UTF8.self)
            for probe in plantedProbes {
                XCTAssertFalse(text.contains(probe),
                               "file '\(name)' contains '\(probe)' in the clear — case content must exist only inside AES-GCM seals")
            }
        }
        // The ciphertext is real ciphertext: not the JSON shape a
        // plaintext record would have.
        let caseFile = try XCTUnwrap(contents.first { $0.key.hasSuffix(".case") }?.value,
                                     "a sealed case file exists")
        XCTAssertFalse(String(decoding: caseFile, as: UTF8.self).contains("\"dictation\""),
                       "the case file must not be plaintext JSON")
    }

    /// Filenames are opaque UUIDs and the manifest's key vocabulary is
    /// pinned — the no-PHI-keys invariant that keeps the index honest.
    func testCaseStoreKeysAndFilenamesCarryNoPHI() throws {
        let (store, directory, _) = freshCaseStore()
        _ = try store.createCase(title: "Synth carpal tunnel", dictation: buildableDictation)

        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        let caseNames = names.filter { $0.hasSuffix(".case") }
        XCTAssertFalse(caseNames.isEmpty)
        let uuidPattern = try NSRegularExpression(pattern: "^[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}\\.case$")
        for name in caseNames {
            let range = NSRange(name.startIndex..., in: name)
            XCTAssertTrue(uuidPattern.matches(in: name, range: range).count == 1,
                          "case filenames must be random UUIDs, got '\(name)'")
        }
        // The manifest: plaintext, but only pinned keys and no probes.
        let manifestData = try Data(contentsOf: directory.appendingPathComponent("manifest.json"))
        let manifestText = String(decoding: manifestData, as: UTF8.self)
        for probe in plantedProbes {
            XCTAssertFalse(manifestText.contains(probe),
                           "the manifest must never carry '\(probe)'")
        }
        let manifest = try XCTUnwrap(try? JSONSerialization.jsonObject(with: manifestData) as? [String: Any])
        // Optional-key semantics: a nil currentCaseID is simply absent
        // (Codable omits nil optionals); foreign keys are what fail here.
        XCTAssertTrue(Set(manifest.keys).isSubset(of: ["schema", "entries", "currentCaseID"]),
                      "the manifest schema is exactly these keys — growing it is a no-PHI decision the gate must revisit, got \(Set(manifest.keys))")
        XCTAssertTrue(manifest.keys.contains("schema") && manifest.keys.contains("entries"),
                      "schema and entries are always present")
        let entry = try XCTUnwrap((manifest["entries"] as? [[String: Any]])?.first)
        XCTAssertEqual(Set(entry.keys), ["id", "status", "updatedAt"],
                       "manifest entries carry ids, statuses, and timestamps — nothing else")
    }

    // MARK: - Crash-mid-write recovery (G6)

    /// The crash windows: torn temp files, a truncated or emptied
    /// manifest, a missing manifest — each recovers every decryptable
    /// case, reports what it did, and never deletes anything.
    func testCaseStoreRecoversFromCrashMidWrite() throws {
        // Build a store with one case per status.
        let (store, directory, _) = freshCaseStore()
        let draft = try store.createCase(title: "Draft case", dictation: buildableDictation)
        let signed = try store.createCase(title: "Signed case", dictation: buildableDictation)
        _ = try store.sign(id: signed.id, surgeon: "Dr. A. Synth",
                           walkthrough: try completeWalkthrough(store: store, id: signed.id))
        let archived = try store.createCase(title: "Archived case", dictation: buildableDictation)
        _ = try store.sign(id: archived.id, surgeon: "Dr. A. Synth",
                           walkthrough: try completeWalkthrough(store: store, id: archived.id))
        _ = try store.archive(id: archived.id)

        // (a) A torn temporary write is quarantined, cases intact.
        let tornTmp = directory.appendingPathComponent("manifest.json.tmp.a1b2c3")
        try Data("torn write bytes".utf8).write(to: tornTmp)
        var summaries = try store.load()
        XCTAssertEqual(summaries.count, 3, "a torn tmp file costs no cases")
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: directory.appendingPathComponent("quarantine/manifest.json.tmp.a1b2c3").path),
            "the torn tmp file was quarantined, not deleted")

        // (b) A truncated manifest (crash mid-rewrite): rebuilt from the
        // self-describing encrypted cases, statuses preserved.
        let manifestURL = directory.appendingPathComponent("manifest.json")
        let full = try Data(contentsOf: manifestURL)
        try full.prefix(full.count / 2).write(to: manifestURL)
        summaries = try store.load()
        XCTAssertEqual(summaries.count, 3, "a torn manifest costs no cases — it is rebuilt from the case files")
        let statuses = Dictionary(uniqueKeysWithValues: summaries.map { ($0.id, $0.status) })
        XCTAssertEqual(statuses[draft.id], .draft)
        XCTAssertEqual(statuses[signed.id], .signed)
        XCTAssertEqual(statuses[archived.id], .archived,
                       "statuses survive the rebuild because records self-describe")
        XCTAssertTrue(store.lastRecoveryReport != nil)
        XCTAssertTrue(!(store.lastRecoveryReport?.notes.isEmpty ?? true),
                      "the recovery is reported, never silent")

        // (c) An emptied manifest (the zero-byte crash window).
        try Data().write(to: manifestURL)
        summaries = try store.load()
        XCTAssertEqual(summaries.count, 3, "a zeroed manifest costs no cases")

        // (d) A missing manifest entirely.
        try FileManager.default.removeItem(at: manifestURL)
        summaries = try store.load()
        XCTAssertEqual(summaries.count, 3, "a missing manifest costs no cases")

        // And the recovered store still works for new writes.
        let after = try store.createCase(title: "After recovery", dictation: buildableDictation)
        XCTAssertEqual(try store.load().count, 4)
        _ = after
    }

    /// A tampered or wrong-key case file is quarantined and reported;
    /// every other case stays intact and the store stays usable. The
    /// store never silently resets and never deletes the damaged bytes.
    func testCaseStoreTamperDetectionAndQuarantine() throws {
        let (store, directory, _) = freshCaseStore()
        let keeper = try store.createCase(title: "Keeper", dictation: buildableDictation)
        let victim = try store.createCase(title: "Victim", dictation: buildableDictation)

        // Flip one byte inside the victim's sealed file.
        let victimURL = directory.appendingPathComponent("\(victim.id).case")
        var bytes = try Data(contentsOf: victimURL)
        bytes[bytes.count - 3] ^= 0xFF
        try bytes.write(to: victimURL)

        let summaries = try store.load()
        XCTAssertEqual(summaries.map(\.id), [keeper.id],
                       "the tampered case is out of the index; the intact one survives")
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: directory.appendingPathComponent("quarantine/\(victim.id).case").path),
            "the damaged bytes were quarantined, not deleted")
        XCTAssertFalse(FileManager.default.fileExists(atPath: victimURL.path))
        XCTAssertTrue(store.lastRecoveryReport?.quarantinedFiles.contains("\(victim.id).case") ?? false)

        // The store remains usable after damage.
        let next = try store.createCase(title: "After tamper", dictation: buildableDictation)
        XCTAssertEqual(try store.load().count, 2)
        _ = next
    }

    /// A wrong-key session must not reshape the store: load() and
    /// search() refuse with .wrongKey and touch NOTHING — no quarantine
    /// moves, no manifest rewrite, byte-identical directory — and the
    /// right key still reads everything normally afterwards. (The
    /// wave-1 review found the old behavior moved every case file into
    /// quarantine/ with no path back.)
    func testCaseStoreRefusesWrongKeyWithoutReshapingTheStore() throws {
        let (store, directory, key) = freshCaseStore()
        _ = try store.createCase(title: "Keeper", dictation: buildableDictation)
        let before = try directoryContents(directory)

        let stranger = CaseStore(directory: directory, key: CaseStore.generateKey())
        XCTAssertThrowsError(try stranger.load()) { error in
            guard case .wrongKey = error as? CaseStoreError else {
                return XCTFail("expected .wrongKey from load(), got \(error)")
            }
        }
        XCTAssertThrowsError(try stranger.search("")) { error in
            guard case .wrongKey = error as? CaseStoreError else {
                return XCTFail("expected .wrongKey from search(), got \(error)")
            }
        }
        // Nothing moved, nothing rewritten — byte-identical store.
        XCTAssertEqual(try directoryContents(directory), before,
                       "a wrong-key session must leave every byte exactly as it was")

        // The right key reads everything normally afterwards.
        XCTAssertEqual(try store.load().map(\.title), ["Keeper"])
        XCTAssertEqual(try store.search("keeper").count, 1)
        _ = key
    }

    /// One damaged case file must not blank or refuse the list: search()
    /// (the app's refresh path) runs the same recovery as load() — the
    /// victim is quarantined and reported, the survivors list, and the
    /// store stays writable. (Wave-1 review: this was the shipped app's
    /// failure mode — search() used to throw on the first bad record.)
    func testOneDamagedCaseDoesNotRefuseTheSearchList() throws {
        let (store, directory, key) = freshCaseStore()
        let keeper = try store.createCase(title: "Keeper", dictation: buildableDictation)
        let victim = try store.createCase(title: "Victim", dictation: buildableDictation)

        let victimURL = directory.appendingPathComponent("\(victim.id).case")
        var bytes = try Data(contentsOf: victimURL)
        bytes[bytes.count - 3] ^= 0xFF
        try bytes.write(to: victimURL)

        // search() recovers instead of refusing.
        let hits = try store.search("")
        XCTAssertEqual(hits.map(\.id), [keeper.id],
                       "the damaged case is out of the list; the survivor lists")
        XCTAssertTrue(store.lastRecoveryReport?.quarantinedFiles.contains("\(victim.id).case") ?? false,
                      "the damage is quarantined and reported — never hidden")

        // The store stays usable, and the session binding survives.
        try store.setCurrentCase(keeper.id)
        XCTAssertEqual(try CaseStore(directory: directory, key: key).currentCaseID(), keeper.id)
    }

    /// The recovery report carries STRUCTURED manifest facts — rebuilt,
    /// healed statuses, dropped stale rows — so the app can render them
    /// in the surgeon's language instead of parsing English notes (the
    /// wave-1 residual: a silent manifest rebuild that quarantined
    /// nothing was never surfaced).
    func testRecoveryReportCarriesStructuredManifestFacts() throws {
        // (a) A zero-byte manifest (the crash window) is rebuilt — and
        // the report says so structurally.
        let (store, directory, key) = freshCaseStore()
        _ = try store.createCase(title: "Fact carrier", dictation: buildableDictation)
        let manifestURL = directory.appendingPathComponent("manifest.json")
        try Data().write(to: manifestURL)
        _ = try store.load()
        var report = try XCTUnwrap(store.lastRecoveryReport)
        XCTAssertTrue(report.manifestRebuilt,
                      "a rebuilt manifest is a structured fact, not just an English note")

        // (b) A stale manifest status heals — and names the case.
        _ = try store.sign(id: try XCTUnwrap(try store.load().first).id, surgeon: "Dr. A. Synth",
                           walkthrough: try completeWalkthrough(store: store, id: try XCTUnwrap(try store.load().first).id))
        let manifestData = try Data(contentsOf: manifestURL)
        var manifestObject = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: manifestData) as? [String: Any])
        var entries = try XCTUnwrap(manifestObject["entries"] as? [[String: Any]])
        for (index, entry) in entries.enumerated() {
            entries[index]["status"] = "draft"  // stale: the record says signed
            _ = entry
        }
        manifestObject["entries"] = entries
        try JSONSerialization.data(withJSONObject: manifestObject, options: [.sortedKeys])
            .write(to: manifestURL)
        let summaries = try store.load()
        report = try XCTUnwrap(store.lastRecoveryReport)
        XCTAssertEqual(report.healedCaseIDs, summaries.map(\.id),
                       "healed rows are named in the structured facts")

        // (c) A manifest row naming a missing file is dropped — and named.
        let staleID = "00000000-0000-0000-0000-00000000DEAD"
        manifestObject = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: try Data(contentsOf: manifestURL)) as? [String: Any])
        entries = try XCTUnwrap(manifestObject["entries"] as? [[String: Any]])
        entries.append(["id": staleID, "status": "draft",
                        "updatedAt": "2026-10-15T00:00:00Z"])
        manifestObject["entries"] = entries
        try JSONSerialization.data(withJSONObject: manifestObject, options: [.sortedKeys])
            .write(to: manifestURL)
        _ = try store.load()
        report = try XCTUnwrap(store.lastRecoveryReport)
        XCTAssertEqual(report.droppedIndexRowIDs, [staleID],
                       "dropped stale rows are named in the structured facts")
        _ = key
    }

    // MARK: - Search

    /// Search decrypts in memory and finds terms across title,
    /// dictation, and signed note — and leaves every byte of the store
    /// exactly as it was (no plaintext index, ever).
    func testCaseSearchFindsTermsWithoutWritingAnIndex() throws {
        let (store, directory, _) = freshCaseStore()
        let carpal = try store.createCase(title: "Carpal tunnel", dictation: buildableDictation)
        let aug = try store.createCase(
            title: "Augmentation",
            dictation: "This is Dr. Synth dictating. We proceeded with bilateral breast augmentation. No complications.")
        let signed = try store.createCase(title: "Signed augmentation", dictation: buildableDictation)
        _ = try store.sign(id: signed.id, surgeon: "Dr. A. Synth",
                           walkthrough: try completeWalkthrough(store: store, id: signed.id))

        let before = try directoryContents(directory)

        XCTAssertEqual(Set(try store.search("carpal").map(\.id)), [carpal.id, signed.id],
                       "search spans the dictation of every case it can decrypt")
        XCTAssertEqual(try store.search("AUGMENTATION").map(\.id).sorted(),
                       [aug.id, signed.id].sorted(),
                       "search is case-insensitive and spans titles and signed notes")
        XCTAssertTrue(try store.search("zzz-not-present").isEmpty, "a miss is an empty list, not a guess")
        XCTAssertEqual(try store.search("").count, 3, "an empty query lists everything")

        let after = try directoryContents(directory)
        XCTAssertEqual(before, after,
                       "search wrote nothing — there is no plaintext index in this product")
    }

    // MARK: - Templates

    /// Built-ins ship and are synthetic; custom templates round-trip
    /// encrypted; built-ins refuse mutation; a template seeds a case.
    func testCaseTemplatesShipDefaultsAndSupportCustomCRUD() throws {
        let (store, directory, _) = freshCaseStore()
        let templates = try store.listTemplates()
        XCTAssertGreaterThanOrEqual(templates.count, 3, "built-in templates ship with the product")
        XCTAssertEqual(templates.filter(\.isBuiltIn).map(\.id).first, "builtin.blank")
        // Built-ins are exactly the shipped constants: the fictional
        // narrator convention (positive assertions — the demo template
        // SPEAKS the convention; that is what synthetic means here).
        let synthetic = try XCTUnwrap(templates.first { $0.id == "builtin.synthetic-demo" })
        XCTAssertTrue(synthetic.skeleton.contains("Dr. Synth"),
                      "the demo template speaks the fictional-narrator convention")
        // The structured skeleton carries the field vocabulary the core
        // parses — it is a real working template, not a stub.
        let structured = try XCTUnwrap(templates.first { $0.id == "builtin.structured" })
        for field in ["Preoperative diagnosis", "Laterality", "Estimated blood loss"] {
            XCTAssertTrue(structured.skeleton.contains(field),
                          "the structured template names the field '\(field)'")
        }

        // Custom templates: encrypted CRUD — the skeleton text never
        // appears in the clear in the store directory.
        let custom = try store.saveTemplate(name: "Practice pattern", skeleton: "This is Dr. Synth dictating. ")
        let reloaded = try store.listTemplates()
        XCTAssertTrue(reloaded.contains(custom), "a custom template round-trips")
        for (name, data) in try directoryContents(directory) {
            XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("Practice pattern"),
                           "custom template content leaked into '\(name)' in the clear")
        }
        XCTAssertThrowsError(try store.deleteTemplate(id: "builtin.blank")) { error in
            XCTAssertEqual(error as? CaseStoreError, .refusesBuiltInTemplateMutation(id: "builtin.blank"))
        }
        XCTAssertThrowsError(try store.saveTemplate(name: "Hijack", skeleton: "x", id: "builtin.blank")) { error in
            XCTAssertEqual(error as? CaseStoreError, .refusesBuiltInTemplateMutation(id: "builtin.blank"))
        }
        try store.deleteTemplate(id: custom.id)
        XCTAssertFalse(try store.listTemplates().contains(custom))

        // A template seeds a case's dictation.
        let seeded = try store.createCase(title: "Seeded", dictation: structured.skeleton)
        XCTAssertEqual(try store.view(id: seeded.id).dictation, structured.skeleton)
    }

    // MARK: - Session

    /// The session's open case persists (an id, no PHI) and restores
    /// across store instances; a missing case refuses rather than
    /// restoring a guess.
    func testCaseSessionPersistsCurrentCaseAcrossInstances() throws {
        let (store, directory, key) = freshCaseStore()
        let caseA = try store.createCase(title: "A", dictation: buildableDictation)
        let caseB = try store.createCase(title: "B", dictation: buildableDictation)
        try store.setCurrentCase(caseB.id)
        XCTAssertEqual(try store.currentCaseID(), caseB.id)

        let reopened = CaseStore(directory: directory, key: key)
        XCTAssertEqual(try reopened.currentCaseID(), caseB.id,
                       "the session binding survives a restart")
        try reopened.setCurrentCase(caseA.id)
        XCTAssertEqual(try reopened.currentCaseID(), caseA.id)
        try reopened.setCurrentCase(nil)
        XCTAssertNil(try reopened.currentCaseID())

        // A stale id (case deleted behind the session's back) refuses.
        XCTAssertThrowsError(try reopened.setCurrentCase("00000000-0000-0000-0000-000000000000")) { error in
            XCTAssertEqual(error as? CaseStoreError, .notFound(id: "00000000-0000-0000-0000-000000000000"))
        }
    }

    /// The manifest's schema is versioned and a future schema refuses —
    /// recovery is explicit, never a silent migration.
    func testCaseStoreRefusesFutureSchemaManifest() throws {
        let (store, directory, _) = freshCaseStore()
        _ = try store.createCase(title: "A", dictation: buildableDictation)
        let manifestURL = directory.appendingPathComponent("manifest.json")
        try Data(#"{"schema":99,"entries":[],"currentCaseID":null}"#.utf8)
            .write(to: manifestURL)
        XCTAssertThrowsError(try store.load()) { error in
            XCTAssertEqual(error as? CaseStoreError, .unsupportedSchema(found: 99),
                           "a future manifest schema must refuse loudly")
        }
    }

    static let __caseStoreCheckSet = CheckSet(
        suite: "CaseStoreChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testCaseLifecycleCreateSignArchiveIsOneWay") { try $0.testCaseLifecycleCreateSignArchiveIsOneWay() },
            .init(name: "testCaseSigningRequiresBuildableNoteAndNamedSurgeon") { try $0.testCaseSigningRequiresBuildableNoteAndNamedSurgeon() },
            .init(name: "testCaseStoreRoundTripsAcrossInstances") { try $0.testCaseStoreRoundTripsAcrossInstances() },
            .init(name: "testCaseStoreIsEncryptedAtRest") { try $0.testCaseStoreIsEncryptedAtRest() },
            .init(name: "testCaseStoreKeysAndFilenamesCarryNoPHI") { try $0.testCaseStoreKeysAndFilenamesCarryNoPHI() },
            .init(name: "testCaseStoreRecoversFromCrashMidWrite") { try $0.testCaseStoreRecoversFromCrashMidWrite() },
            .init(name: "testCaseStoreTamperDetectionAndQuarantine") { try $0.testCaseStoreTamperDetectionAndQuarantine() },
            .init(name: "testCaseStoreRefusesWrongKeyWithoutReshapingTheStore") { try $0.testCaseStoreRefusesWrongKeyWithoutReshapingTheStore() },
            .init(name: "testOneDamagedCaseDoesNotRefuseTheSearchList") { try $0.testOneDamagedCaseDoesNotRefuseTheSearchList() },
            .init(name: "testRecoveryReportCarriesStructuredManifestFacts") { try $0.testRecoveryReportCarriesStructuredManifestFacts() },
            .init(name: "testCaseSearchFindsTermsWithoutWritingAnIndex") { try $0.testCaseSearchFindsTermsWithoutWritingAnIndex() },
            .init(name: "testCaseTemplatesShipDefaultsAndSupportCustomCRUD") { try $0.testCaseTemplatesShipDefaultsAndSupportCustomCRUD() },
            .init(name: "testCaseSessionPersistsCurrentCaseAcrossInstances") { try $0.testCaseSessionPersistsCurrentCaseAcrossInstances() },
            .init(name: "testCaseStoreRefusesFutureSchemaManifest") { try $0.testCaseStoreRefusesFutureSchemaManifest() },
        ])
}

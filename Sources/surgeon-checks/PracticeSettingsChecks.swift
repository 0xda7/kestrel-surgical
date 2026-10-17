// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import CryptoKit
import Foundation
@testable import SurgeonKit

// Mission 4.1 checks — the Practice Settings gate. The mission's exit
// demo is "add a surgeon to the roster; their name is scrubbed from
// teaching copy," and the whole point is practice data held to the
// case store's discipline, so the gate proves exactly those claims:
//
// - the PROFILE and ROSTER are sealed at rest (magic-prefixed
//   AES-GCM, no plaintext probes in any file byte) and carry NO PHI
//   in keys (roster files are UUID-named, the profile sits at one
//   fixed name-free path);
// - the store refuses, never guesses: blank and duplicate roster
//   names refuse with sentences (nothing written), unknown ids
//   refuse, a WRONG KEY refuses whole and touches nothing, and a
//   tampered entry quarantines while survivors load;
// - the ROSTER FEEDS DeIdentifier.knownNames END TO END: a rostered
//   two-word name the rules do not own is scrubbed from teaching
//   copy (grade, gate, and export agree), every scrub the floor
//   performed still happens with the roster while review candidates
//   never grow (the roster only WIDENS coverage), and the no-roster
//   floor is byte-pinned to the
//   pre-4.1 product — the deterministic core is unchanged;
// - the ROLE vocabulary is exactly admin/surgeon and rides the
//   sealed roster; template governance derives from it (an admin
//   edits shared templates, a surgeon uses them and edits only their
//   own, legacy nil-owner templates count as shared, built-ins
//   refuse for everyone), with the enforcing overloads refusing
//   through named sentences and writing nothing;
// - the template governance FIELDS round-trip through the sealed
//   template store while every pre-governance shape — built-ins,
//   hand-written legacy JSON, saves through the old signature —
//   decodes nil/nil and behaves exactly as before;
// - the Practice pane reads the bilingual AppChrome table (no bare
//   literals) and the practice store/controller/keychain sources
//   carry no network constructs (ADR-003).
//
// Fixture helpers are file-scope (uniquely named) so this suite adds
// only its check methods to SurgeonChecks — the house convention
// every suite file follows.

// MARK: - File-scope fixtures

/// A fresh sealed practice-settings store in a unique temp directory,
/// with its key so checks can reopen the same store.
private func practiceMakeStore() throws -> (store: PracticeSettingsStore, directory: URL, key: SymmetricKey) {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("practice-settings-checks-\(UUID().uuidString)", isDirectory: true)
    let key = PracticeSettingsStore.generateKey()
    return (PracticeSettingsStore(directory: directory, key: key), directory, key)
}

/// A fresh sealed CASE store (for template governance) in a unique
/// temp directory.
private func practiceMakeCaseStore() throws -> (store: CaseStore, directory: URL, key: SymmetricKey) {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("practice-cases-checks-\(UUID().uuidString)", isDirectory: true)
    let key = CaseStore.generateKey()
    return (CaseStore(directory: directory, key: key), directory, key)
}
/// The feed fixture: a dictation whose narrator name is a TWO-WORD
/// invented name the de-ID rules do not own ("Quinn Harlow" — rules
/// catch honorifics like "Dr. Synth", not bare two-word names), plus
/// rules-owned identifiers (10-digit phone, SSN, date) so the floor
/// has real findings to preserve.
private let practiceFixtureDictation = "This is Quinn Harlow dictating. The patient reached me at 415-555-0143, SSN 123-45-6789, and was seen on 03/14/2026. Preoperative diagnosis: left carpal tunnel syndrome. Procedure: carpal tunnel release. Estimated blood loss was minimal."

/// The teaching copy of `practiceFixtureDictation` as the PRE-4.1
/// product produced it — surrogate mode is document-hash
/// deterministic, so this is byte-stable. Captured 2026-10-16 from
/// the unmodified main-tree build (a scratch print run through the
/// surgeon-checks binary with main.swift restored byte-exact after;
/// recorded in the mission journal) and frozen here: any drift in the
/// deterministic floor fails the check.
private let practiceFloorTeachingScrubbed = "This is Quinn Harlow dictating. The patient reached me at 555-010107, SSN 900-90-0041, and was seen on 04/05/2026. Preoperative diagnosis: left carpal tunnel syndrome. Procedure: carpal tunnel release. Estimated blood loss was minimal."

/// The fixture as a parse (teaching surfaces read the dictation; the
/// structured fields stay empty — they carry clinical facts, not
/// identities).
private func practiceFixtureParse() -> ScribeParse {
    ScribeParse(dictation: practiceFixtureDictation, procedure: nil,
                fragments: OpNoteFragments(), refusals: [])
}

/// The rostered name the rules do not own — the feed's whole story.
private let practiceRosteredName = "Quinn Harlow"

/// Read one repo source file (the ChromeParity scan's path rule).
private func practiceSource(_ relative: String) throws -> String {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    return try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
}

extension SurgeonChecks {

    // MARK: - Sealed at rest, no PHI anywhere (criterion 1 + the
    // no-PHI-keys gate)

    /// The profile round-trips sealed: same instance, a fresh instance
    /// on the same directory+key, and no probe in any file byte.
    func testPracticeProfileRoundTripsSealedAtRest() throws {
        let (store, directory, key) = try practiceMakeStore()
        try store.saveProfile(PracticeProfile(
            name: "Northlatch Plastic Surgery",
            contact: "front desk 415-555-0100, office@northlatch.example"))

        XCTAssertEqual(try store.loadProfile()?.name, "Northlatch Plastic Surgery")
        XCTAssertEqual(try store.loadProfile()?.contact,
                       "front desk 415-555-0100, office@northlatch.example")
        // A fresh instance WITH THE SAME KEY reads the same truth —
        // the files are the store, not this object.
        let reopened = PracticeSettingsStore(directory: directory, key: key)
        XCTAssertEqual(try reopened.loadProfile()?.name, "Northlatch Plastic Surgery",
                       "the profile persists across store instances")

        // Sealed at rest: the probes appear in NO file byte, the fixed
        // path exists, and the file is not plaintext JSON.
        let files = try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil)
        XCTAssertTrue(files.contains { $0.lastPathComponent == "profile.prac" },
                      "the profile sits at its one fixed, name-free path")
        for url in files {
            let text = String(decoding: try Data(contentsOf: url), as: UTF8.self)
            for probe in ["Northlatch Plastic Surgery", "office@northlatch.example", "415-555-0100"] {
                XCTAssertFalse(text.contains(probe),
                               "file '\(url.lastPathComponent)' contains '\(probe)' in the clear — practice data exists only inside AES-GCM seals")
            }
        }
        let profileBytes = try Data(contentsOf: directory.appendingPathComponent("profile.prac"))
        XCTAssertFalse(String(decoding: profileBytes, as: UTF8.self).contains("\"contact\""),
                       "the profile file must not be plaintext JSON")
    }

    /// Roster files are UUID-named (never the surgeon's name), the
    /// store writes no manifest, and every probe stays out of every
    /// file byte — the no-PHI-keys invariant.
    func testPracticeStoreIsSealedAtRestWithNoPHIInKeys() throws {
        let (store, directory, key) = try practiceMakeStore()
        try store.saveProfile(PracticeProfile(name: "Northlatch Plastic Surgery",
                                              contact: "office@northlatch.example"))
        _ = try store.addSurgeon(name: "Dr. Ada Synth", role: .admin)
        _ = try store.addSurgeon(name: practiceRosteredName, role: .surgeon)

        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        let rosterFiles = names.filter { $0.hasSuffix(".srg") }
        XCTAssertEqual(rosterFiles.count, 2, "one sealed file per roster entry")
        let uuidPattern = try NSRegularExpression(
            pattern: "^[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}\\.srg$")
        for name in rosterFiles {
            let range = NSRange(name.startIndex..., in: name)
            XCTAssertTrue(uuidPattern.matches(in: name, range: range).count == 1,
                          "roster filenames must be random UUIDs — never names — got '\(name)'")
            XCTAssertFalse(name.contains("Quinn") || name.contains("Harlow")
                           || name.contains("Synth"),
                           "no part of a surgeon's name may appear in a file key: '\(name)'")
        }
        XCTAssertEqual(Set(names).subtracting(rosterFiles),
                       ["profile.prac", "practice-settings.lock"],
                       "no manifest, no index — the files are the store")

        for url in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            let text = String(decoding: try Data(contentsOf: url), as: UTF8.self)
            for probe in ["Quinn Harlow", "Dr. Ada Synth", "Northlatch Plastic Surgery"] {
                XCTAssertFalse(text.contains(probe),
                               "file '\(url.lastPathComponent)' carries '\(probe)' in the clear")
            }
        }
        // And the ciphertext is real ciphertext, not the JSON shape.
        let entry = try XCTUnwrap(rosterFiles.first)
        let bytes = try Data(contentsOf: directory.appendingPathComponent(entry))
        XCTAssertFalse(String(decoding: bytes, as: UTF8.self).contains("\"role\""),
                       "a sealed roster file must not be plaintext JSON")
    }

    /// A wrong key refuses whole and touches nothing; one tampered
    /// entry quarantines (kept, never deleted) while the survivors
    /// load and the damage is reported — the case store's two-phase
    /// rule.
    func testWrongKeyRefusesWholeAndTamperedEntryQuarantines() throws {
        let (store, directory, key) = try practiceMakeStore()
        _ = try store.addSurgeon(name: "Dr. Ada Synth", role: .admin)
        _ = try store.addSurgeon(name: practiceRosteredName, role: .surgeon)
        let before = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()

        // Wrong key: EVERY file fails authentication — refuse whole.
        let wrongKey = PracticeSettingsStore(directory: directory,
                                             key: PracticeSettingsStore.generateKey())
        XCTAssertThrowsError(try wrongKey.loadRoster()) { error in
            guard case PracticeSettingsError.keyMismatch = error else {
                return XCTFail("a wrong key must refuse with keyMismatch, got \(error)")
            }
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted(),
                       before,
                       "a wrong-key session moved, quarantined, or rewrote nothing")

        // Tamper: flip a ciphertext byte in ONE entry — quarantine that
        // file, keep the survivor, report the damage.
        let victim = try XCTUnwrap(before.first { $0.hasSuffix(".srg") })
        let victimURL = directory.appendingPathComponent(victim)
        var bytes = try Data(contentsOf: victimURL)
        XCTAssertGreaterThanOrEqual(bytes.count, 32)
        bytes[bytes.count - 1] ^= 0xFF
        try bytes.write(to: victimURL)

        let survivors = try store.loadRoster()
        XCTAssertEqual(survivors.count, 1, "one bad file costs one entry, never the roster")
        XCTAssertFalse(survivors.isEmpty)
        XCTAssertFalse(store.lastRecoveryNotes.isEmpty,
                       "the quarantine is reported, never silent")
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: directory.appendingPathComponent("quarantine/\(victim)").path),
            "the tampered file was quarantined, not deleted")
    }

    // MARK: - Roster CRUD honesty (criterion 1)

    /// Deterministic order, and every bad input refuses with a
    /// sentence while nothing is written.
    func testRosterCRUDIsDeterministicAndRefusesBadInput() throws {
        let (store, _, _) = try practiceMakeStore()
        let ada = try store.addSurgeon(name: "Dr. Ada Synth", role: .admin)
        _ = try store.addSurgeon(name: practiceRosteredName, role: .surgeon)
        _ = try store.addSurgeon(name: "Dr. Bea Corte", role: .surgeon)

        // Name-sorted, stable, and the feed derives from it.
        XCTAssertEqual(try store.loadRoster().map(\.name),
                       ["Dr. Ada Synth", "Dr. Bea Corte", practiceRosteredName])
        XCTAssertEqual(try store.knownNames(),
                       ["Dr. Ada Synth", "Dr. Bea Corte", practiceRosteredName])

        // Update rides the same entry id (role change is the 4.2 story).
        let promoted = try store.updateSurgeon(id: ada.id, name: "Dr. Ada Synth", role: .surgeon)
        XCTAssertEqual(promoted.id, ada.id, "an update keeps the entry's identity")
        XCTAssertEqual(try store.loadRoster().first?.role, .surgeon)

        // Blank and whitespace-only names refuse; nothing is written.
        let snapshot = try store.loadRoster()
        XCTAssertThrowsError(try store.addSurgeon(name: "   ", role: .surgeon)) { error in
            XCTAssertEqual(error as? PracticeSettingsError, .blankSurgeonName)
        }
        XCTAssertThrowsError(try store.updateSurgeon(id: ada.id, name: "\t\n", role: .admin)) { error in
            XCTAssertEqual(error as? PracticeSettingsError, .blankSurgeonName)
        }

        // Duplicates refuse case-insensitively — the feed matches
        // case-insensitively, so the roster cannot hold two spellings.
        XCTAssertThrowsError(try store.addSurgeon(name: "quinn harlow", role: .admin)) { error in
            XCTAssertEqual(error as? PracticeSettingsError,
                           .duplicateSurgeonName(name: "quinn harlow"))
        }
        XCTAssertThrowsError(try store.updateSurgeon(id: ada.id, name: "DR. BEA CORTE", role: .admin)) { error in
            guard case PracticeSettingsError.duplicateSurgeonName = error else {
                return XCTFail("a colliding update must refuse as a duplicate, got \(error)")
            }
        }

        // Unknown ids refuse.
        XCTAssertThrowsError(try store.updateSurgeon(id: "no-such-id", name: "X Y", role: .surgeon)) { error in
            XCTAssertEqual(error as? PracticeSettingsError, .notFound(id: "no-such-id"))
        }
        XCTAssertThrowsError(try store.removeSurgeon(id: "no-such-id")) { error in
            XCTAssertEqual(error as? PracticeSettingsError, .notFound(id: "no-such-id"))
        }

        // Every refusal left the roster exactly as it was.
        XCTAssertEqual(try store.loadRoster(), snapshot,
                       "refusals write nothing")

        // Remove works and only removes its entry.
        try store.removeSurgeon(id: ada.id)
        XCTAssertEqual(try store.loadRoster().map(\.name),
                       ["Dr. Bea Corte", practiceRosteredName])
    }

    // MARK: - The roster → de-ID feed (criterion 2 — THE pin)

    /// A rostered surgeon's name is scrubbed from teaching copy END TO
    /// END: the store's knownNames() passed to the engine's seam does
    /// it, without the roster the name passes through, the findings
    /// only grow, and the app wiring actually passes the roster (the
    /// source pins).
    func testRosterFeedsDeIdentifierKnownNamesEndToEnd() throws {
        let (store, _, _) = try practiceMakeStore()
        _ = try store.addSurgeon(name: practiceRosteredName, role: .surgeon)
        let names = try store.knownNames()
        XCTAssertEqual(names, [practiceRosteredName])
        let parse = practiceFixtureParse()

        // WITHOUT the roster the name passes through (it is a bare
        // two-word name the rules do not own — that is the feed's job).
        let without = ScribeEngine.teachingCopy(from: parse)
        XCTAssertTrue(without.scrubbed.contains(practiceRosteredName),
                      "the floor leaves the un-rostered name in the clear — the feed is what must catch it")

        // WITH the roster the name is scrubbed and reported as a
        // personName finding.
        let with = ScribeEngine.teachingCopy(from: parse, knownNames: names)
        // The findings themselves come from the same process call the
        // seam makes — teachingCopy returns the tuple, not the result.
        let floorResult = DeIdentifier.process(practiceFixtureDictation, mode: .surrogate,
                                                profile: .teaching)
        let rosterResult = DeIdentifier.process(practiceFixtureDictation, mode: .surrogate,
                                                profile: .teaching, knownNames: names)
        XCTAssertFalse(with.scrubbed.contains(practiceRosteredName),
                       "a rostered surgeon's name must be scrubbed from teaching copy")
        XCTAssertTrue(rosterResult.findings.contains { $0.original == practiceRosteredName },
                      "the scrubbed name rides the findings as a personName span")

        // The roster only WIDENS coverage, precisely stated: every
        // SCRUB the floor performed (a finding that replaced text —
        // review candidates are surfaced for review, not scrubbed)
        // still happens with the roster. A rostered span may SUBSUME
        // a floor review candidate into a real scrub ("Harlow" alone
        // was only review-flagged; rostered, the whole name is
        // actually replaced) — that is the widening, never a loss.
        let floorScrubs = Set(floorResult.findings
            .filter { $0.kind != .reviewCandidate }
            .map { "\($0.kind.rawValue)|\($0.original)" })
        let rosterScrubs = Set(rosterResult.findings
            .filter { $0.kind != .reviewCandidate }
            .map { "\($0.kind.rawValue)|\($0.original)" })
        XCTAssertTrue(floorScrubs.isSubset(of: rosterScrubs),
                      "the roster may only add scrubs, never remove one — lost: \(floorScrubs.subtracting(rosterScrubs))")
        XCTAssertTrue(rosterScrubs.contains("personName|\(practiceRosteredName)"))
        // And unresolved review candidates never grow when the roster
        // is present — the feed resolves spans, it does not open new
        // ones.
        XCTAssertLessThanOrEqual(
            rosterResult.findings.filter { $0.kind == .reviewCandidate }.count,
            floorResult.findings.filter { $0.kind == .reviewCandidate }.count,
            "a rostered name subsumes or leaves each review candidate — it never creates one")

        // The app wiring passes the roster through the seam — the
        // engine threads knownNames, the model passes its roster, and
        // the app root injects the practice controller (source pins,
        // the ChromeParity precedent).
        let engine = try practiceSource("Sources/SurgeonKit/ScribeEngine.swift")
        XCTAssertTrue(engine.contains("knownNames: knownNames"),
                      "the engine threads knownNames into every DeIdentifier.process seam call")
        let model = try practiceSource("Sources/KestrelSurgicalApp/ScribeModel.swift")
        let seamPasses = model.components(separatedBy: "knownNames: practiceRosterNames()").count - 1
        XCTAssertEqual(seamPasses, 6,
                       "ALL SIX teaching seam call sites in the scribe model pass the roster (teachingCopy, grade, gate, exportDocument, prepareExport's document + audit entry) — a severed feed is a red, not a silent narrowing; found \(seamPasses)")
        let app = try practiceSource("Sources/KestrelSurgicalApp/KestrelSurgicalApp.swift")
        XCTAssertTrue(app.contains("practiceRosterNames: { practice.knownNames }"),
                      "the app root injects the practice controller's roster feed")
    }

    /// The deterministic floor is byte-pinned to the pre-4.1 product,
    /// the explicit empty roster equals the no-argument call, and the
    /// grade/gate/export surfaces agree with the roster-scrubbed
    /// copy they grade (the badge can never disagree with the copy).
    func testTeachingSeamFloorIsBytePinnedAndRosterOnlyWidens() throws {
        let (store, _, _) = try practiceMakeStore()
        _ = try store.addSurgeon(name: practiceRosteredName, role: .surgeon)
        let names = try store.knownNames()
        let parse = practiceFixtureParse()

        // The floor is EXACTLY today's bytes (captured before any 4.1
        // edit — see the fixture's note).
        XCTAssertEqual(ScribeEngine.teachingCopy(from: parse).scrubbed,
                       practiceFloorTeachingScrubbed,
                       "the no-roster teaching copy drifted from the pre-4.1 pinned bytes")
        // Explicit empty set == the defaulted call.
        XCTAssertEqual(ScribeEngine.teachingCopy(from: parse, knownNames: []).scrubbed,
                       practiceFloorTeachingScrubbed)

        // The grade and the release gate accept the roster and agree
        // with the direct process they derive from.
        let direct = DeIdentifier.process(practiceFixtureDictation, mode: .surrogate,
                                          profile: .teaching, knownNames: names)
        XCTAssertEqual(ScribeEngine.teachingRiskGrade(from: parse, knownNames: names),
                       direct.riskGrade,
                       "the badge grades the same scrub the copy carries")
        let expectedGate: TeachingReleaseGate
        switch direct.releaseRequirement {
        case .none:
            expectedGate = .ready
        case .acknowledgement(let count, let grade):
            expectedGate = .acknowledgementRequired(reviewCandidates: count, grade: grade,
                                                    prompt: direct.releasePrompt)
        }
        XCTAssertEqual(ScribeEngine.teachingReleaseGate(from: parse, knownNames: names),
                       expectedGate,
                       "the release gate gates the same scrub the copy carries")
        XCTAssertNotEqual(ScribeEngine.teachingCopy(from: parse, knownNames: names).scrubbed,
                          practiceFloorTeachingScrubbed,
                          "the rostered scrub differs from the floor — the feed does real work")

        // The export document embeds the roster-scrubbed teaching copy
        // and leaves the floor alone when no roster is passed.
        let rostered = ScribeEngine.exportDocument(from: parse, approvedCodes: [], knownNames: names)
        XCTAssertFalse(rostered.contains(practiceRosteredName),
                       "the export's teaching-copy section scrubs the rostered name")
        let floored = ScribeEngine.exportDocument(from: parse, approvedCodes: [])
        XCTAssertTrue(floored.contains(practiceRosteredName),
                      "the export without a roster keeps today's bytes — the name stays")
        XCTAssertTrue(floored.contains(practiceFloorTeachingScrubbed),
                      "the export's teaching section is the pinned floor bytes")
    }

    // MARK: - Roles (criterion 3)

    /// The vocabulary is exactly admin/surgeon (mission 4.2 consumes
    /// it), Codable, and it rides the sealed roster.
    func testRoleVocabularyIsExactlyAdminAndSurgeon() throws {
        XCTAssertEqual(PracticeRole.allCases, [.admin, .surgeon],
                       "the role vocabulary is admin and surgeon — exactly")
        XCTAssertEqual(PracticeRole.allCases.map(\.rawValue), ["admin", "surgeon"])

        // Codable round-trip (the seal's payload is JSON).
        let decoded = try JSONDecoder().decode(
            [PracticeRole].self, from: JSONEncoder().encode([PracticeRole.admin, .surgeon]))
        XCTAssertEqual(decoded, [.admin, .surgeon])

        // Both roles ride the sealed roster round-trip.
        let (store, _, _) = try practiceMakeStore()
        _ = try store.addSurgeon(name: "Dr. Ada Synth", role: .admin)
        _ = try store.addSurgeon(name: practiceRosteredName, role: .surgeon)
        let roles = Dictionary(uniqueKeysWithValues: try store.loadRoster().map { ($0.name, $0.role) })
        XCTAssertEqual(roles["Dr. Ada Synth"], .admin)
        XCTAssertEqual(roles[practiceRosteredName], .surgeon)

        // Governance consumes the same vocabulary — the derivation is
        // total over it.
        for role in PracticeRole.allCases {
            let actor = SurgeonEntry(name: "Any Body", role: role)
            _ = PracticeTemplateGovernance.canEdit(
                template: CaseTemplate(id: "t", name: "T", skeleton: "", isBuiltIn: false),
                actor: actor)
        }
    }

    // MARK: - Template governance (criterion 4)

    /// The full matrix: an admin edits shared templates; a surgeon
    /// uses them and edits only their own; legacy nil-owner templates
    /// count as shared; built-ins refuse for everyone — and the
    /// enforcing overloads refuse through named sentences while
    /// writing nothing.
    func testTemplateGovernanceDerivesFromRoles() throws {
        let admin = SurgeonEntry(name: "Dr. Ada Synth", role: .admin)
        let quinn = SurgeonEntry(name: practiceRosteredName, role: .surgeon)
        let other = SurgeonEntry(name: "Dr. Bea Corte", role: .surgeon)
        let (store, _, _) = try practiceMakeCaseStore()

        // An admin's template is shared practice material.
        let shared = try store.saveTemplate(name: "Shared block-time note",
                                            skeleton: "Dr. Synth skeleton",
                                            as: admin)
        XCTAssertEqual(shared.visibility, .shared)
        XCTAssertEqual(shared.ownerID, admin.id)
        XCTAssertTrue(PracticeTemplateGovernance.canEdit(template: shared, actor: admin))
        XCTAssertFalse(PracticeTemplateGovernance.canEdit(template: shared, actor: quinn),
                       "a surgeon uses shared templates — editing them is the admin's role")
        XCTAssertFalse(PracticeTemplateGovernance.canEdit(template: shared, actor: other))

        // A surgeon's own template is theirs (private by default) and
        // an admin may still edit it.
        let own = try store.saveTemplate(name: "Quinn's carpal skeleton",
                                         skeleton: "Dr. Synth skeleton",
                                         as: quinn)
        XCTAssertEqual(own.visibility, .private)
        XCTAssertEqual(own.ownerID, quinn.id)
        XCTAssertTrue(PracticeTemplateGovernance.canEdit(template: own, actor: quinn))
        XCTAssertTrue(PracticeTemplateGovernance.canEdit(template: own, actor: admin))
        XCTAssertFalse(PracticeTemplateGovernance.canEdit(template: own, actor: other),
                       "one surgeon does not edit another surgeon's template")

        // Legacy nil-owner templates (pre-4.1 saves) count as shared.
        let legacy = try store.saveTemplate(name: "Legacy template", skeleton: "old bytes")
        XCTAssertNil(legacy.ownerID)
        XCTAssertNil(legacy.visibility)
        XCTAssertTrue(PracticeTemplateGovernance.canEdit(template: legacy, actor: admin))
        XCTAssertFalse(PracticeTemplateGovernance.canEdit(template: legacy, actor: quinn))

        // Built-ins refuse for everyone, with the product's own
        // sentence — governance never waters it down.
        let builtin = BuiltinCaseTemplates.all[0]
        for actor in [admin, quinn] {
            XCTAssertFalse(PracticeTemplateGovernance.canEdit(template: builtin, actor: actor))
            XCTAssertThrowsError(try store.deleteTemplate(id: builtin.id, as: actor)) { error in
                XCTAssertEqual(error as? CaseStoreError,
                               .refusesBuiltInTemplateMutation(id: builtin.id))
            }
            XCTAssertThrowsError(try store.saveTemplate(name: "X", skeleton: "Y",
                                                        id: builtin.id, as: actor)) { error in
                XCTAssertEqual(error as? CaseStoreError,
                               .refusesBuiltInTemplateMutation(id: builtin.id))
            }
        }

        // The enforcing overloads: a surgeon editing or deleting the
        // shared template refuses with the governance sentence and
        // writes NOTHING; an admin edit succeeds and preserves
        // ownership; a surgeon deletes their own fine.
        let before = try store.listTemplates()
        XCTAssertThrowsError(try store.saveTemplate(name: "Hijack", skeleton: "s",
                                                    id: shared.id, as: quinn)) { error in
            guard case PracticeSettingsError.refusesTemplateGovernance(let sentence) = error else {
                return XCTFail("a surgeon editing a shared template must refuse through governance, got \(error)")
            }
            XCTAssertFalse(sentence.isEmpty, "the refusal names itself")
            XCTAssertTrue(sentence.contains("nothing was changed"))
        }
        XCTAssertThrowsError(try store.deleteTemplate(id: shared.id, as: quinn)) { error in
            guard case PracticeSettingsError.refusesTemplateGovernance = error else {
                return XCTFail("a surgeon deleting a shared template must refuse, got \(error)")
            }
        }
        XCTAssertEqual(try store.listTemplates(), before,
                       "refused governance writes changed nothing")

        let edited = try store.saveTemplate(name: "Shared, renamed by admin",
                                            skeleton: "s2", id: shared.id, as: admin)
        XCTAssertEqual(edited.ownerID, admin.id,
                       "an edit preserves ownership")
        XCTAssertEqual(edited.visibility, .shared)
        try store.deleteTemplate(id: own.id, as: quinn)
        XCTAssertFalse(try store.listTemplates().contains { $0.id == own.id },
                       "a surgeon deleted their own template")

        // An unknown id refuses with notFound through the governed path.
        XCTAssertThrowsError(try store.deleteTemplate(id: "no-such-template", as: admin)) { error in
            XCTAssertEqual(error as? CaseStoreError, .notFound(id: "no-such-template"))
        }
    }

    /// The governance fields ride the seal round-trip, and every
    /// pre-governance shape — built-ins, hand-written legacy JSON, the
    /// old save signature — decodes nil/nil exactly as before (no
    /// behavior break for existing templates).
    func testTemplateGovernanceFieldsRoundTripAndLegacyTemplatesDecode() throws {
        let (store, directory, caseKey) = try practiceMakeCaseStore()
        let admin = SurgeonEntry(name: "Dr. Ada Synth", role: .admin)

        let saved = try store.saveTemplate(name: "Governed", skeleton: "skeleton",
                                           ownerID: admin.id, visibility: .private)
        XCTAssertEqual(saved.ownerID, admin.id)
        XCTAssertEqual(saved.visibility, .private)
        let listed = try XCTUnwrap(try store.listTemplates().first { $0.id == saved.id })
        XCTAssertEqual(listed.ownerID, admin.id)
        XCTAssertEqual(listed.visibility, .private)

        // A fresh store instance WITH THE SAME KEY reads the same
        // fields — they live in the seal, not in memory.
        let reopened = CaseStore(directory: directory, key: caseKey)
        let again = try reopened.listTemplates().first { $0.id == saved.id }
        XCTAssertEqual(again?.ownerID, admin.id)
        XCTAssertEqual(again?.visibility, .private)

        // Hand-written legacy JSON (no ownerID/visibility keys) decodes
        // nil/nil — pre-governance sealed files load unchanged.
        let legacyJSON = """
            {"id":"legacy.tpl","name":"Old template","skeleton":"old skeleton","isBuiltIn":false}
            """
        let legacy = try JSONDecoder().decode(CaseTemplate.self,
                                              from: Data(legacyJSON.utf8))
        XCTAssertNil(legacy.ownerID)
        XCTAssertNil(legacy.visibility)
        XCTAssertEqual(legacy.name, "Old template")

        // Built-ins carry no governance state.
        for builtin in BuiltinCaseTemplates.all {
            XCTAssertNil(builtin.ownerID)
            XCTAssertNil(builtin.visibility)
        }

        // The old signature (no governance arguments) behaves exactly
        // as today: nil/nil, listed like any custom.
        let oldStyle = try store.saveTemplate(name: "Old-style save", skeleton: "s")
        XCTAssertNil(oldStyle.ownerID)
        XCTAssertNil(oldStyle.visibility)
        XCTAssertTrue(try store.listTemplates().contains { $0.id == oldStyle.id })
    }

    // MARK: - Chrome + local-only (criteria 5 and the invariants)

    /// The Practice pane reads the bilingual AppChrome table (no bare
    /// literals), the tab label reads the table, and every new key
    /// carries both languages with the same punctuation class.
    func testPracticeChromeCarriesBothLanguagesAndPaneReadsIt() throws {
        let pane = try practiceSource("Sources/KestrelSurgicalApp/PracticePaneView.swift")
        for needle in ["chrome.s(.practiceIntro)", "chrome.s(.practiceProfileHeading)",
                       "chrome.s(.practiceProfileNameField)", "chrome.s(.practiceProfileContactField)",
                       "chrome.s(.practiceProfileSaveButton)", "chrome.s(.practiceRosterHeading)",
                       "chrome.s(.practiceRosterNote)", "chrome.s(.practiceRosterEmpty)",
                       "chrome.s(.practiceRosterNameField)", "chrome.s(.practiceRosterRoleField)",
                       "chrome.s(.practiceRoleAdmin)", "chrome.s(.practiceRoleSurgeon)",
                       "chrome.s(.practiceRosterAddButton)", "chrome.s(.practiceRosterRemoveButton)",
                       "chrome.s(.practiceStoreRefusedHeading)", "chrome.s(.practiceRefusalPrefix)"] {
            XCTAssertTrue(pane.contains(needle),
                          "the pane reads its chrome: \(needle)")
        }

        // The Settings tab is wired through the table.
        let tabs = try practiceSource("Sources/KestrelSurgicalApp/ModelManagerPaneView.swift")
        XCTAssertTrue(tabs.contains("chrome.s(.settingsPracticeTab)"),
                      "the Practice tab's label reads from AppChrome")

        // No bare chrome literals in the new pane (the ChromeParity
        // scan's own regex, applied to the new file directly).
        let pattern = try NSRegularExpression(
            pattern: #"(Text|Button|Label|TextField|Toggle|Picker|Menu|Section)\("[A-Za-zÁÉÍÓÚÑáéíóúñ][^"]*""#)
        let range = NSRange(pane.startIndex..., in: pane)
        var offenders: [String] = []
        for match in pattern.matches(in: pane, range: range) {
            guard let swiftRange = Range(match.range, in: pane) else { continue }
            offenders.append(String(pane[swiftRange]))
        }
        XCTAssertEqual(offenders, [],
                       "the pane holds no bare string literals in user-facing positions")

        // Every new key carries both languages and the same
        // punctuation class (the parity audit applied to the
        // mission's keys).
        for key: AppChromeKey in [.settingsPracticeTab, .practiceIntro,
                                  .practiceProfileHeading, .practiceProfileNameField,
                                  .practiceProfileContactField, .practiceProfileSaveButton,
                                  .practiceRosterHeading, .practiceRosterNote,
                                  .practiceRosterEmpty, .practiceRosterNameField,
                                  .practiceRosterRoleField, .practiceRoleAdmin,
                                  .practiceRoleSurgeon, .practiceRosterAddButton,
                                  .practiceRosterRemoveButton, .practiceStoreRefusedHeading,
                                  .practiceRefusalPrefix] {
            auditLocalizedPair(AppChrome.string(key, language: .en),
                               AppChrome.string(key, language: .es),
                               "appChrome.\(key.rawValue)")
        }
    }

    /// ADR-003: the practice store, controller, and keychain are
    /// files, a key, and a lock — no network construct exists in
    /// them.
    func testPracticeStoreIsLocalOnlyADR003() throws {
        for source in ["Sources/SurgeonKit/PracticeSettingsStore.swift",
                       "Sources/KestrelSurgicalApp/PracticeSettingsController.swift",
                       "Sources/KestrelSurgicalApp/PracticeKeychain.swift"] {
            let text = try practiceSource(source)
            for symbol in ["URLSession", "dataTask", "downloadTask", "NWConnection",
                           "CFNetwork", "socket(", "connect("] {
                XCTAssertFalse(text.contains(symbol),
                               "\(source) is local-only: '\(symbol)' must not appear")
            }
        }
    }

    /// Key custody doctrine (pilot channel, ad-hoc builds): the three
    /// encrypted stores' keys live as 0600 owner-only files under
    /// ~/.kestrel-surgical/keys/ via StoreKeyCustody — never the
    /// Keychain, whose per-build identity churn password-prompted the
    /// operator and locked stores out on denial (observed live:
    /// three denials, three dead stores). No keychain API call may
    /// exist anywhere in the app target; the Keychain returns as
    /// custody the day a stable Developer ID signature ships.
    func testKeyCustodyIsPromptFreeFileBased() throws {
        let dir = URL(fileURLWithPath: "Sources/KestrelSurgicalApp", isDirectory: true)
        let appSources = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        for file in appSources {
            let text = try String(contentsOf: file, encoding: .utf8)
            for symbol in ["SecItemCopyMatching", "SecItemAdd", "SecItemUpdate", "SecItemDelete"] {
                XCTAssertFalse(text.contains(symbol),
                               "the app target must not call '\(symbol)' — file custody is the doctrine; keychain access prompts on ad-hoc builds")
            }
        }
        let custody = try practiceSource("Sources/KestrelSurgicalApp/StoreKeyCustody.swift")
        XCTAssertTrue(custody.contains("0o600"), "key files are owner-only (0600)")
        XCTAssertTrue(custody.contains(".kestrel-surgical"), "keys live under ~/.kestrel-surgical/keys — outside every data directory")
        for wrapper in ["PracticeKeychain", "ProcedureKeychain", "CaseKeychain"] {
            let text = try practiceSource("Sources/KestrelSurgicalApp/\(wrapper).swift")
            XCTAssertTrue(text.contains("StoreKeyCustody.loadOrCreateKey"),
                          "\(wrapper) delegates to file custody")
        }
    }

    // MARK: - Suite registration
    //
    // NOT registered in main.swift — the parallel-merge protocol holds
    // main.swift for the supervisor. The registration line (append to
    // the registry, after __procedureManagerCheckSet):
    //
    //     SurgeonChecks.__practiceSettingsCheckSet,
    //
    // is recorded in .agents/missions/2026-10-16-practice-settings/journal.md.

    static let __practiceSettingsCheckSet = CheckSet(
        suite: "PracticeSettingsChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testPracticeProfileRoundTripsSealedAtRest") { try $0.testPracticeProfileRoundTripsSealedAtRest() },
            .init(name: "testPracticeStoreIsSealedAtRestWithNoPHIInKeys") { try $0.testPracticeStoreIsSealedAtRestWithNoPHIInKeys() },
            .init(name: "testWrongKeyRefusesWholeAndTamperedEntryQuarantines") { try $0.testWrongKeyRefusesWholeAndTamperedEntryQuarantines() },
            .init(name: "testRosterCRUDIsDeterministicAndRefusesBadInput") { try $0.testRosterCRUDIsDeterministicAndRefusesBadInput() },
            .init(name: "testRosterFeedsDeIdentifierKnownNamesEndToEnd") { try $0.testRosterFeedsDeIdentifierKnownNamesEndToEnd() },
            .init(name: "testTeachingSeamFloorIsBytePinnedAndRosterOnlyWidens") { try $0.testTeachingSeamFloorIsBytePinnedAndRosterOnlyWidens() },
            .init(name: "testRoleVocabularyIsExactlyAdminAndSurgeon") { try $0.testRoleVocabularyIsExactlyAdminAndSurgeon() },
            .init(name: "testTemplateGovernanceDerivesFromRoles") { try $0.testTemplateGovernanceDerivesFromRoles() },
            .init(name: "testTemplateGovernanceFieldsRoundTripAndLegacyTemplatesDecode") { try $0.testTemplateGovernanceFieldsRoundTripAndLegacyTemplatesDecode() },
            .init(name: "testPracticeChromeCarriesBothLanguagesAndPaneReadsIt") { try $0.testPracticeChromeCarriesBothLanguagesAndPaneReadsIt() },
            .init(name: "testPracticeStoreIsLocalOnlyADR003") { try $0.testPracticeStoreIsLocalOnlyADR003() },
            .init(name: "testKeyCustodyIsPromptFreeFileBased") { try $0.testKeyCustodyIsPromptFreeFileBased() },
        ])
}

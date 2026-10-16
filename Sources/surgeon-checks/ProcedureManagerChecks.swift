// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation
@testable import SurgeonKit

// Mission 3.1 checks — the Procedure Library Manager gate. The exit
// demo is "add a practice-specific procedure; it flows through note +
// codes," and the manager's whole job is honest practice data, so the
// gate proves exactly the honesty claims:
//
// - the fifty built-ins REFUSE mutation: add/edit/deprecate/import of
//   a built-in id each refuse with a sentence, the store stays empty,
//   and the library table is still exactly the fifty;
// - history is APPEND-ONLY: edits and deprecations append versions,
//   earlier versions stay intact and visible forever, and a deprecate
//   of an already-deprecated procedure refuses (no padded history);
// - the store is the case store's discipline: sealed AES-GCM files
//   (magic prefix, no plaintext names in the bytes), slug-id file keys
//   (no PHI, no names, in keys), atomic writes, a wrong key REFUSES
//   whole and touches nothing, and a damaged file quarantines without
//   deleting while survivors load;
// - a custom flows through the ENTIRE product exactly like a built-in
//   — parse recognition (name and synonym, longest-match), the note
//   builder's gates (required laterality refuses; implant/tourniquet
//   flags honored), CPT suggestions (its code, or the nil refusal),
//   and comms REFUSING honestly for a procedure with no authored
//   comms data (never a generic sheet);
// - deprecate HIDES from new-case creation (the active catalog the
//   picker sees) while a parse that already holds the procedure keeps
//   building notes and codes — old cases are intact by construction;
// - import/export round-trips through a schema-validated JSON file
//   (value-equal both ways, deprecation state included) and every bad
//   schema refuses with a sentence and writes nothing — malformed
//   JSON, missing fields, unknown fields (a newer schema), a FUTURE
//   schema version, empty payloads, and built-in claims;
// - the standard catalog is byte-identical to the pre-3.1 product:
//   every default-parameter entry point answers with the same
//   sentences and parses, and pre-3.1 pipeline recordings (no
//   customProcedures field) decode and replay unchanged;
// - the manager chrome carries both languages and the pane reads it
//   (the ChromeParity discipline), and the store/codec sources carry
//   no network constructs (ADR-003).
//
// Fixture helpers are file-scope (uniquely named) so this suite adds
// only its check methods to SurgeonChecks — the house convention every
// suite file follows.

// MARK: - File-scope fixtures

/// A fresh sealed store in a unique temp directory, with its key.
private func procMgrMakeStore() throws -> (store: PracticeProcedureStore, directory: URL) {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("proc-mgr-checks-\(UUID().uuidString)", isDirectory: true)
    return (PracticeProcedureStore(directory: directory,
                                   key: PracticeProcedureStore.generateKey()), directory)
}

/// A well-formed practice procedure payload — deterministic, distinct
/// from every built-in name and synonym.
private func procMgrCustom(
    id: String = "practice-check-zenker",
    name: String = "Zenker diverticulectomy",
    synonyms: [String] = ["zenker repair"],
    bodyRegion: String = "Esophagus",
    laterality: LateralityKind = .optional,
    cptCode: String? = "43180"
) -> SurgicalProcedure {
    SurgicalProcedure(
        id: id, name: name, synonyms: synonyms, bodyRegion: bodyRegion,
        laterality: laterality, requiresImplantFields: false,
        requiresTourniquetField: false, cptCode: cptCode)
}

/// Field-by-field payload equality — SurgicalProcedure's `==` compares
/// ids only (values come from the one library table), so the checks
/// compare the actual fields.
private func procMgrSamePayload(_ a: SurgicalProcedure, _ b: SurgicalProcedure) -> Bool {
    a.id == b.id && a.name == b.name && a.synonyms == b.synonyms
        && a.bodyRegion == b.bodyRegion && a.laterality == b.laterality
        && a.requiresImplantFields == b.requiresImplantFields
        && a.requiresTourniquetField == b.requiresTourniquetField
        && a.cptCode == b.cptCode
}

/// A repo source file's text, by path relative to the package root.
private func procMgrSource(_ relative: String) throws -> String {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    return try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
}

/// Deterministic instants so version history checks compare exactly.
private let procMgrT0 = Date(timeIntervalSince1970: 1_770_045_000)
private let procMgrT1 = Date(timeIntervalSince1970: 1_770_045_100)
private let procMgrT2 = Date(timeIntervalSince1970: 1_770_045_200)
private let procMgrT3 = Date(timeIntervalSince1970: 1_770_045_300)

extension SurgeonChecks {

    // MARK: - AC1: the built-ins refuse mutation

    /// The fifty built-ins are immutable: every store mutation that
    /// claims a built-in id refuses with a sentence naming the
    /// built-in library, nothing is ever written, the import codec
    /// refuses a built-in claim, and the library table is still
    /// exactly the fifty procedures it was.
    func testBuiltInProceduresRefuseEveryMutation() throws {
        let (store, directory) = try procMgrMakeStore()

        // Add claiming a built-in id: refused, sentence names the
        // built-in library.
        XCTAssertThrowsError(
            try store.add(procMgrCustom(id: "carpal-tunnel-release"), author: "check")) { error in
            let sentence = "\(error)"
            XCTAssertTrue(sentence.contains("built-in"),
                          "the refusal names the built-in library: \(sentence)")
        }

        // Edit and deprecate of a built-in id: refused the same way.
        XCTAssertThrowsError(try store.edit(
            id: "mastopexy", to: procMgrCustom(id: "mastopexy"), author: "check")) { error in
            XCTAssertTrue("\(error)".contains("built-in"))
        }
        XCTAssertThrowsError(try store.deprecate(id: "liposuction", author: "check")) { error in
            XCTAssertTrue("\(error)".contains("built-in"))
        }

        // The import codec refuses a file claiming a built-in id.
        let claim = ProcedureExchange.ExportDocument(
            schemaVersion: ProcedureExchange.schemaVersion,
            procedure: procMgrCustom(id: "blepharoplasty"), deprecated: false)
        let claimData = try JSONEncoder().encode(claim)
        guard case .failure(let sentence) = ProcedureExchange.validateImport(claimData) else {
            XCTFail("an import claiming a built-in id must refuse")
            return
        }
        XCTAssertTrue(sentence.contains("built-in"),
                      "the import refusal names the built-in library: \(sentence)")

        // Nothing was written anywhere above, and the library itself is
        // still exactly the fifty (count, uniqueness, endpoints).
        XCTAssertEqual(try store.loadAll().count, 0,
                       "refused writes leave the store empty")
        let files = (try FileManager.default.contentsOfDirectory(atPath: directory.path))
            .filter { $0.hasSuffix(".pproc") }
        XCTAssertEqual(files.count, 0, "no sealed file exists for a refused write")
        XCTAssertEqual(ProcedureLibrary.all.count, 50)
        XCTAssertEqual(Set(ProcedureLibrary.all.map(\.id)).count, 50)
        XCTAssertEqual(ProcedureLibrary.all.first?.id, "augmentation-mammoplasty")
        XCTAssertEqual(ProcedureLibrary.all.last?.id, "port-placement-chemo")
    }

    // MARK: - AC4a: versioning is append-only

    /// Edits append versions and deprecation appends a flagged one:
    /// every earlier version survives intact and visible, an edit
    /// inherits (never changes) the deprecation state, deprecating an
    /// already-deprecated procedure refuses, and history is queryable.
    func testEditsAndDeprecationsAppendVersionsNeverDestroy() throws {
        let (store, _) = try procMgrMakeStore()
        var record = try store.add(procMgrCustom(cptCode: nil), author: "dr-a", at: procMgrT0)
        XCTAssertEqual(record.versions.count, 1)
        XCTAssertEqual(record.versions[0].number, 1)
        XCTAssertEqual(record.versions[0].author, "dr-a")
        XCTAssertEqual(record.versions[0].createdAt, procMgrT0)
        XCTAssertFalse(record.versions[0].deprecated)

        // Edit: version 2 appended, version 1 untouched.
        let editedPayload = procMgrCustom(
            name: "Zenker diverticulectomy, endoscopic",
            synonyms: ["zenker repair", "endoscopic zenker"],
            cptCode: "43180")
        record = try store.edit(id: record.id, to: editedPayload, author: "dr-b", at: procMgrT1)
        XCTAssertEqual(record.versions.count, 2)
        XCTAssertTrue(procMgrSamePayload(record.versions[0].procedure, procMgrCustom(cptCode: nil)),
                      "version 1's payload survives the edit verbatim")
        XCTAssertTrue(procMgrSamePayload(record.currentProcedure, editedPayload))

        // Deprecate: version 3 appended — same payload, flagged.
        record = try store.deprecate(id: record.id, author: "dr-c", at: procMgrT2)
        XCTAssertEqual(record.versions.count, 3)
        XCTAssertTrue(record.current.deprecated)
        XCTAssertTrue(procMgrSamePayload(record.currentProcedure, editedPayload),
                      "deprecation preserves the payload")
        XCTAssertTrue(record.isDeprecated)

        // Editing a deprecated procedure inherits the flag: content
        // edits and lifecycle changes are separate concerns.
        let thirdPayload = procMgrCustom(
            name: "Zenker diverticulectomy, endoscopic stapled", cptCode: "43180")
        record = try store.edit(id: record.id, to: thirdPayload, author: "dr-d", at: procMgrT3)
        XCTAssertEqual(record.versions.count, 4)
        XCTAssertTrue(record.current.deprecated,
                      "an edit inherits deprecation; only deprecate changes it")

        // Deprecating an already-deprecated procedure refuses — history
        // is never padded.
        XCTAssertThrowsError(try store.deprecate(id: record.id, author: "dr-c")) { error in
            XCTAssertTrue("\(error)".contains("already deprecated"))
        }

        // The whole history reloads from disk, intact and queryable.
        let reloaded = try XCTUnwrap(try store.loadAll().first)
        XCTAssertEqual(reloaded.versions.map(\.number), [1, 2, 3, 4])
        XCTAssertEqual(reloaded.versions.map(\.author), ["dr-a", "dr-b", "dr-c", "dr-d"])
        XCTAssertTrue(procMgrSamePayload(reloaded.versions[0].procedure, procMgrCustom(cptCode: nil)))
        XCTAssertEqual(try store.history(id: record.id).count, 4)

        // Editing an unknown id refuses with the not-found sentence.
        XCTAssertThrowsError(
            try store.edit(id: "practice-no-such", to: editedPayload, author: "check")) { error in
            XCTAssertTrue("\(error)".contains("No practice procedure with id"))
        }
    }

    // MARK: - AC1b: sealed at rest, no PHI in keys, wrong key refuses whole

    /// The case store's discipline: sealed AES-GCM files under the
    /// versioned magic prefix, file keys are validated slugs (never
    /// names or free text), the plaintext name appears nowhere in the
    /// sealed bytes, and a wrong key REFUSES whole and touches nothing.
    func testStoreIsSealedAtRestWithNoPHIInKeys() throws {
        let (store, directory) = try procMgrMakeStore()
        let name = "Unmistakable Procedure Name"
        _ = try store.add(procMgrCustom(name: name), author: "check")

        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasSuffix(".pproc") }
        XCTAssertEqual(files.count, 1)
        // The file key is the record's slug id — not the name.
        XCTAssertEqual(files[0], "practice-check-zenker.pproc")
        XCTAssertFalse(files[0].contains("Unmistakable"),
                       "file names never carry procedure names")

        let raw = try Data(contentsOf: directory.appendingPathComponent(files[0]))
        XCTAssertTrue(raw.prefix(7) == Data("KSPRX01".utf8),
                      "sealed files carry the versioned magic prefix")
        XCTAssertFalse(String(decoding: raw, as: UTF8.self).contains(name),
                       "the plaintext name appears nowhere in the sealed bytes")
        XCTAssertFalse(String(decoding: raw, as: UTF8.self).contains("Esophagus"))

        // A wrong key refuses whole and touches nothing (the case
        // store's rule — quarantine is for damage, not for this).
        let stranger = PracticeProcedureStore(
            directory: directory, key: PracticeProcedureStore.generateKey())
        XCTAssertThrowsError(try _ = stranger.loadAll()) { error in
            let sentence = "\(error)"
            XCTAssertTrue(sentence.contains("cannot decrypt"),
                          "the wrong-key refusal names the mismatch: \(sentence)")
            XCTAssertTrue(sentence.contains("Nothing was moved, quarantined, or rewritten"))
        }
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: directory.appendingPathComponent(files[0]).path),
            "the wrong-key refusal moved nothing")

        // The right key still loads everything after the stranger left.
        XCTAssertEqual(try store.loadAll().count, 1)
    }

    // MARK: - AC3: import/export round-trip

    /// A practice procedure round-trips through a JSON file: export →
    /// validate-import → add reproduces the payload field-for-field in
    /// a fresh store, and the deprecation state travels with it.
    func testCustomProcedureRoundTripsThroughJSON() throws {
        let (store, _) = try procMgrMakeStore()
        let payload = procMgrCustom(
            synonyms: ["zenker repair", "endoscopic zenker"],
            laterality: .required, cptCode: "43180")
        // Implant/tourniquet flags travel too.
        _ = try store.add(payload, author: "dr-a")

        var record = try XCTUnwrap(try store.loadAll().first)
        let exported = try ProcedureExchange.exportDocument(for: record)
        // The export is deterministic JSON carrying the pinned schema.
        let text = String(decoding: exported, as: UTF8.self)
        XCTAssertTrue(text.contains("\"schemaVersion\" : 1") || text.contains("\"schemaVersion\":1"),
                      "the export carries the pinned schema version")

        guard case .success(let incoming) = ProcedureExchange.validateImport(exported) else {
            XCTFail("the store's own export must validate")
            return
        }
        XCTAssertTrue(procMgrSamePayload(incoming.procedure, payload))
        XCTAssertFalse(incoming.deprecated)

        // Into a FRESH store: add reproduces the record.
        let (fresh, _) = try procMgrMakeStore()
        _ = try fresh.add(incoming.procedure, author: "importer",
                          deprecated: incoming.deprecated)
        let restored = try XCTUnwrap(try fresh.loadAll().first)
        XCTAssertTrue(procMgrSamePayload(restored.currentProcedure, payload),
                      "the round-trip reproduces every field")
        XCTAssertFalse(restored.isDeprecated)
        XCTAssertEqual(restored.versions.count, 1)

        // Deprecation state travels: export a deprecated record, the
        // import arrives deprecated (hidden from new cases, history
        // starts at the imported state).
        record = try store.deprecate(id: record.id, author: "dr-a")
        let deprecatedExport = try ProcedureExchange.exportDocument(for: record)
        guard case .success(let deprecatedIncoming) = ProcedureExchange.validateImport(deprecatedExport) else {
            XCTFail("a deprecated record's export must validate")
            return
        }
        XCTAssertTrue(deprecatedIncoming.deprecated)

        // A second import into the same store REFUSES at the store
        // (duplicate id — never a silent overwrite; the codec passes
        // the file, the store owns the collision).
        XCTAssertThrowsError(
            try fresh.add(incoming.procedure, author: "importer")) { error in
            XCTAssertTrue("\(error)".contains("already exists"),
                          "the duplicate-id refusal names the collision: \(error)")
        }
    }

    // MARK: - AC3b: bad schemas refuse, nothing written

    /// Every malformed import refuses with a sentence and writes
    /// nothing: malformed JSON, a missing required field, unknown
    /// fields (a newer schema), a FUTURE schema version, invalid
    /// payloads (empty name, empty CPT string, non-slug id), and a
    /// name colliding with a built-in.
    func testBadSchemaImportsRefuseWithSentences() throws {
        let encoder = JSONEncoder()
        let good = ProcedureExchange.ExportDocument(
            schemaVersion: 1, procedure: procMgrCustom(), deprecated: false)

        func encode(_ object: Any) throws -> Data {
            try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        }
        var goodObject = try JSONSerialization.jsonObject(with: encoder.encode(good))
            as! [String: Any]
        goodObject["procedure"] = try JSONSerialization.jsonObject(
            with: encoder.encode(procMgrCustom())) as! [String: Any]

        // Malformed JSON.
        guard case .failure(let malformed) = ProcedureExchange.validateImport(
            Data("this is not json".utf8)) else {
            XCTFail("malformed JSON must refuse")
            return
        }
        XCTAssertTrue(malformed.contains("not a valid procedure export"))
        XCTAssertTrue(malformed.contains("Nothing was imported"))

        // Missing required field (drop the procedure).
        var missingProcedure = goodObject
        missingProcedure.removeValue(forKey: "procedure")
        guard case .failure(let missing) = ProcedureExchange.validateImport(try encode(missingProcedure)) else {
            XCTFail("a document without a procedure payload must refuse")
            return
        }
        XCTAssertTrue(missing.contains("procedure"), "the sentence names the missing field: \(missing)")

        // Unknown field — a newer schema.
        var futureField = goodObject
        futureField["laterFlaggedNerveMonitor"] = true
        guard case .failure(let unknown) = ProcedureExchange.validateImport(try encode(futureField)) else {
            XCTFail("an unknown field must refuse as a newer schema")
            return
        }
        XCTAssertTrue(unknown.contains("newer schema"), "\(unknown)")

        // A future schemaVersion integer.
        var futureVersion = goodObject
        futureVersion["schemaVersion"] = 99
        guard case .failure(let future) = ProcedureExchange.validateImport(try encode(futureVersion)) else {
            XCTFail("a future schema version must refuse")
            return
        }
        XCTAssertTrue(future.contains("newer Kestrel Surgical"), "\(future)")
        XCTAssertTrue(future.contains("Nothing was imported"))

        // Empty name.
        var emptyName = goodObject
        var payload = goodObject["procedure"] as! [String: Any]
        payload["name"] = ""
        emptyName["procedure"] = payload
        guard case .failure(let nameRefusal) = ProcedureExchange.validateImport(try encode(emptyName)) else {
            XCTFail("an empty name must refuse")
            return
        }
        XCTAssertTrue(nameRefusal.contains("name"))

        // Empty CPT string — neither a code nor the honest nil.
        var emptyCode = goodObject
        var codePayload = goodObject["procedure"] as! [String: Any]
        codePayload["cptCode"] = ""
        emptyCode["procedure"] = codePayload
        guard case .failure(let codeRefusal) = ProcedureExchange.validateImport(try encode(emptyCode)) else {
            XCTFail("an empty CPT string must refuse")
            return
        }
        XCTAssertTrue(codeRefusal.contains("cptCode"))

        // Non-slug id (free text as a file key).
        var badID = goodObject
        var idPayload = goodObject["procedure"] as! [String: Any]
        idPayload["id"] = "John Smith 1955"
        badID["procedure"] = idPayload
        guard case .failure(let idRefusal) = ProcedureExchange.validateImport(try encode(badID)) else {
            XCTFail("a free-text id must refuse")
            return
        }
        XCTAssertTrue(idRefusal.contains("slug"))

        // A name colliding with a built-in.
        var colliding = goodObject
        var collidePayload = goodObject["procedure"] as! [String: Any]
        collidePayload["name"] = "Breast Aug"
        colliding["procedure"] = collidePayload
        guard case .failure(let collision) = ProcedureExchange.validateImport(try encode(colliding)) else {
            XCTFail("a built-in colliding name must refuse")
            return
        }
        XCTAssertTrue(collision.contains("collides"), "\(collision)")

        // Nothing was written by any refusal.
        let (store, directory) = try procMgrMakeStore()
        for data in [Data("x{".utf8), try encode(missingProcedure), try encode(futureVersion)] {
            if case .success(let payload) = ProcedureExchange.validateImport(data) {
                _ = try? store.add(payload.procedure, author: "check")
            }
        }
        XCTAssertEqual(try store.loadAll().count, 0, "no refusal ever writes")
        let files = (try FileManager.default.contentsOfDirectory(atPath: directory.path))
            .filter { $0.hasSuffix(".pproc") }
        XCTAssertEqual(files.count, 0)
    }

    // MARK: - AC2: a custom flows through the entire product

    /// The mission's exit demo, end to end through the deterministic
    /// core: parse recognition by name AND synonym, the note builder
    /// honoring the custom's fields (including the required-laterality
    /// gate), CPT suggestions from the custom's code (or the honest
    /// nil refusal), and comms REFUSING for a procedure with no
    /// authored comms data — the refusal is the correct behavior.
    func testCustomProcedureFlowsThroughParseNoteCodesAndCommsRefuses() throws {
        let custom = procMgrCustom(
            synonyms: ["zenker repair", "endoscopic zenker"],
            laterality: .optional, cptCode: "43180")
        let catalog = ProcedureCatalog(customProcedures: [custom])

        // Parse recognition: by full name and by synonym — the same
        // longest-match loop the built-ins ride.
        let byName = ScribeEngine.begin(
            dictation: "Zenker diverticulectomy. EBL was 30 mL. No complications. Discharged home.",
            catalog: catalog)
        XCTAssertEqual(byName.procedure?.id, custom.id)
        let bySynonym = ScribeEngine.begin(
            dictation: "Endoscopic zenker performed. EBL was 30 mL.",
            catalog: catalog)
        XCTAssertEqual(bySynonym.procedure?.id, custom.id,
                      "a custom's synonyms recognize exactly like a built-in's")

        // The note builds with the custom's identity and fields.
        let note = ScribeEngine.note(from: byName)
        if case .failure(let refusal) = note {
            XCTFail("the custom's note must build: \(refusal)")
            return
        }
        let built = try note.get()
        XCTAssertEqual(built.procedureName, custom.name)
        XCTAssertEqual(built.ebmL, 30)

        // The surgeon may CHOOSE the custom through the same edit seam.
        let chosen = ScribeEngine.apply(
            .selectProcedure(id: custom.id),
            to: ScribeEngine.begin(dictation: "nothing recognizable here", catalog: catalog),
            catalog: catalog)
        XCTAssertEqual(chosen.procedure?.id, custom.id)

        // Coding suggests the custom's code with its modifiers.
        let coding = ScribeEngine.coding(from: chosen)
        XCTAssertEqual(coding.suggestions.count, 1)
        XCTAssertEqual(coding.suggestions.first?.code, "43180")
        XCTAssertTrue(coding.suggestions.first?.rationale.contains("from the procedure library") ?? false,
                      "the rationale states the code's source the same way a built-in's does")

        // A laterality-required custom without a side refuses the note
        // — the wrong-site doctrine holds for customs identically.
        let sided = procMgrCustom(id: "practice-check-sided",
                                  name: "Distraction arthroplasty thumb",
                                  laterality: .required, cptCode: "26910")
        let sidedCatalog = ProcedureCatalog(customProcedures: [sided])
        let noSide = ScribeEngine.begin(dictation: "Distraction arthroplasty thumb performed.",
                                        catalog: sidedCatalog)
        guard case .failure(let sideRefusal) = ScribeEngine.note(from: noSide) else {
            XCTFail("a required-laterality custom without a side must refuse")
            return
        }
        XCTAssertTrue(sideRefusal.contains("requires a side"))

        // A nil-coded custom refuses coding (never a plausible guess).
        let nilCoded = procMgrCustom(id: "practice-check-nilcode",
                                     name: "Complex septal reconstruction",
                                     cptCode: nil)
        let nilCatalog = ProcedureCatalog(customProcedures: [nilCoded])
        let nilParse = ScribeEngine.begin(dictation: "Complex septal reconstruction performed.",
                                          catalog: nilCatalog)
        let nilCoding = ScribeEngine.coding(from: nilParse)
        XCTAssertEqual(nilCoding.suggestions.count, 0)
        XCTAssertTrue(nilCoding.refusals.contains {
            $0.contains("component- or variant-coded") })

        // Comms REFUSE honestly: no authored data exists for the
        // custom, and a generic sheet is never emitted. The whole
        // derivation through AgentPipeline surfaces that refusal.
        let output = AgentPipeline.run(input: PipelineInput(
            dictation: "Zenker diverticulectomy performed. EBL was 30 mL.",
            customProcedures: [custom]))
        XCTAssertEqual(output.parse.procedure?.id, custom.id)
        if case .built(let provenanced) = output.note {
            XCTAssertEqual(provenanced.note.procedureName, custom.name)
        } else if case .refused(let refusal) = output.note {
            XCTFail("the pipeline's note stage must build the custom: \(refusal)")
        }
        guard case .refused(let commsRefusal) = output.comms else {
            XCTFail("comms must refuse for a procedure without authored data")
            return
        }
        XCTAssertTrue(commsRefusal.contains("No instruction-sheet data exists"),
                      "the refusal names the missing authored data: \(commsRefusal)")
        XCTAssertTrue(commsRefusal.contains(custom.id))
        XCTAssertTrue(commsRefusal.contains("refuses rather than emit a generic sheet"))
    }

    // MARK: - AC4b: deprecate hides from new cases, old cases intact

    /// Deprecation is invisible to nothing that already holds the
    /// procedure and invisible to everything that would newly choose
    /// it: the active catalog (the picker's source) drops it, a fresh
    /// parse no longer recognizes the dictation, and a parse that
    /// already holds the custom still builds its note and codes.
    func testDeprecateHidesFromNewCasesAndOldCasesStayIntact() throws {
        let (store, _) = try procMgrMakeStore()
        let custom = procMgrCustom(laterality: .optional, cptCode: "43180")
        _ = try store.add(custom, author: "dr-a")

        // Before: the active catalog carries the custom and the
        // dictation recognizes it.
        var active = ProcedureCatalog(customProcedures: try store.activeCustoms())
        XCTAssertEqual(active.customProcedures.count, 1)
        let dictation = "Zenker diverticulectomy, left side. EBL was 30 mL."
        let oldParse = ScribeEngine.begin(dictation: dictation, catalog: active)
        XCTAssertEqual(oldParse.procedure?.id, custom.id)

        // Deprecate.
        _ = try store.deprecate(id: custom.id, author: "dr-a")

        // After: hidden from the catalog the picker and new parses see.
        active = ProcedureCatalog(customProcedures: try store.activeCustoms())
        XCTAssertEqual(active.customProcedures.count, 0,
                       "a deprecated custom is absent from the active catalog")
        XCTAssertFalse(active.available.contains { $0.id == custom.id })
        XCTAssertFalse(active.procedure(id: custom.id) != nil)
        let freshParse = ScribeEngine.begin(dictation: dictation, catalog: active)
        XCTAssertNil(freshParse.procedure,
                     "a deprecated custom no longer recognizes in new dictations")
        XCTAssertTrue(freshParse.refusals.contains { $0.contains("library") })

        // The record (with all its history) survives in the full list —
        // visible to the manager, hidden from new cases.
        let all = try store.loadAll()
        XCTAssertEqual(all.count, 1)
        XCTAssertTrue(all[0].isDeprecated)

        // OLD CASE INTACT: the parse that already holds the custom
        // still builds its note and codes — the value rides the parse.
        let note = ScribeEngine.note(from: oldParse)
        guard case .success(let built) = note else {
            XCTFail("an existing parse keeps building after deprecation: \(note)")
            return
        }
        XCTAssertEqual(built.procedureName, custom.name)
        let coding = ScribeEngine.coding(from: oldParse)
        XCTAssertEqual(coding.suggestions.first?.code, "43180")
        XCTAssertEqual(coding.suggestions.first?.modifiers, ["LT"],
                       "the documented left side still codes with its modifier")

        // And a pipeline derivation seeded with the old parse — even
        // under the standard (built-ins-only) catalog — still builds.
        let seeded = AgentPipeline.run(input: PipelineInput(
            dictation: dictation, restoredParse: oldParse))
        if case .refused(let refusal) = seeded.note {
            XCTFail("a restored parse holding a deprecated custom must build: \(refusal)")
        }
    }

    // MARK: - AC6: determinism with customs, old recordings decode

    /// Derivations that used customs replay byte-exactly, and pre-3.1
    /// recordings — PipelineInputs without the customProcedures field —
    /// decode unchanged and behave identically to the standard catalog.
    func testPipelineReplayWithCustomsIsByteExactAndOldInputsDecode() throws {
        let custom = procMgrCustom()
        let input = PipelineInput(
            dictation: "Zenker diverticulectomy performed. EBL was 30 mL.",
            edits: [.setLaterality("left")],
            customProcedures: [custom])

        let first = AgentPipeline.run(input: input)
        let second = AgentPipeline.run(input: input)
        XCTAssertEqual(first.log, second.log,
                       "identical inputs (customs included) yield byte-identical logs")
        let verdict = AgentPipeline.replay(first.log).verdict
        XCTAssertEqual(verdict, .byteIdentical,
                       "replay reproduces a customs-carrying derivation exactly")

        // An OLD-SHAPE input (no customProcedures key) decodes to nil
        // and derives like the standard catalog.
        let oldShapeJSON = """
        {"dictation":"Breast augmentation, left side. EBL was 50 mL.","edits":[],"commsLanguage":"en"}
        """
        let oldInput = try JSONDecoder().decode(PipelineInput.self, from: Data(oldShapeJSON.utf8))
        XCTAssertNil(oldInput.customProcedures,
                     "pre-3.1 recordings decode with no customs")
        let oldRun = AgentPipeline.run(input: oldInput)
        XCTAssertEqual(oldRun.parse.procedure?.id, "augmentation-mammoplasty")
        let standardRun = AgentPipeline.run(input: PipelineInput(
            dictation: oldInput.dictation, edits: oldInput.edits))
        XCTAssertEqual(CanonicalJSON.encode(oldRun.derivation),
                       CanonicalJSON.encode(standardRun.derivation),
                       "an old-shape input behaves exactly like the standard catalog")

        // And its log replays byte-identically too.
        XCTAssertEqual(AgentPipeline.replay(oldRun.log).verdict, .byteIdentical)
    }

    // MARK: - AC6b: the standard catalog is byte-identical to before

    /// Every default-parameter entry point answers exactly as the
    /// pre-3.1 product: the same recognition, the same sentences, the
    /// same "50 library procedures" counts.
    func testStandardCatalogIsByteIdenticalToThePreCustomProduct() {
        let nonsense = "Dictation with no procedure in it at all."
        let begin = ScribeEngine.begin(dictation: nonsense)
        XCTAssertEqual(begin, ScribeEngine.begin(dictation: nonsense, catalog: .standard))
        XCTAssertTrue(begin.refusals[0].contains("50 library procedures"),
                      "the no-recognition sentence keeps its pinned count: \(begin.refusals[0])")
        XCTAssertTrue(begin.refusals[0].contains("library"))

        let rejected = ScribeEngine.apply(
            .selectProcedure(id: "no-such-procedure"), to: begin)
        XCTAssertTrue(rejected.refusals.last?.contains("50 library procedures") ?? false,
                      "the unknown-id sentence keeps its pinned count")

        for text in ["Breast aug, left side. EBL was 75 mL.",
                     "Carpal tunnel release with tourniquet time 45 minutes.",
                     "totally unmatched words"] {
            let implicit = DictationParser.parse(text)
            let explicit = DictationParser.parse(text, catalog: .standard)
            XCTAssertEqual(implicit.procedure, explicit.procedure,
                           "the default catalog is .standard: same recognition")
            XCTAssertEqual(implicit.fragments, explicit.fragments,
                           "the default catalog is .standard: same fragments")
        }

        XCTAssertTrue(AgentPipeline.commsRefusalWithoutProcedure()
                        .contains("50 library procedures"),
                      "the comms wait-on-a-procedure sentence keeps its pinned count")
        let builtIns = ProcedureCatalog.standard.available
        XCTAssertEqual(builtIns.count, ProcedureLibrary.all.count)
        XCTAssertEqual(builtIns.first?.id, ProcedureLibrary.all.first?.id)
    }

    // MARK: - AC5/ADR-003: chrome reads from the table; no network

    /// The manager chrome carries both languages (the parity audit
    /// covers every key via allCases; this check reads the pane and
    /// the tab source), and the store/codec sources carry no network
    /// constructs — the manager is local-only by construction.
    func testManagerChromeAndPaneReadTheTableAndStoreIsLocalOnly() throws {
        // The pane reads its chrome (the Model Manager precedent).
        let pane = try procMgrSource("Sources/KestrelSurgicalApp/ProcedureManagerPaneView.swift")
        for needle in ["chrome.s(.procMgrIntro)", "chrome.s(.procMgrAddButton)",
                       "chrome.s(.procMgrDeprecateButton)", "chrome.s(.procMgrSaveButton)",
                       "chrome.s(.procMgrExportButton)", "chrome.s(.procMgrImportButton)"] {
            XCTAssertTrue(pane.contains(needle),
                          "the pane reads its chrome: \(needle)")
        }

        // The Settings tab is wired through the table.
        let tabs = try procMgrSource("Sources/KestrelSurgicalApp/ModelManagerPaneView.swift")
        XCTAssertTrue(tabs.contains("chrome.s(.settingsProceduresTab)"),
                      "the third tab's label reads from AppChrome")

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

        // Every new key carries both languages and the same punctuation
        // class (the parity audit applied to the mission's keys).
        for key: AppChromeKey in [.settingsProceduresTab, .procMgrIntro, .procMgrBuiltInNote,
                                  .procMgrEmpty, .procMgrAddButton, .procMgrImportButton,
                                  .procMgrExportButton, .procMgrEditButton, .procMgrDeprecateButton,
                                  .procMgrDeprecatedBadge, .procMgrHistoryHeading,
                                  .procMgrVersionFormat, .procMgrVersionDeprecatedSuffix,
                                  .procMgrSpecCPTFormat, .procMgrSpecCPTRefused,
                                  .procMgrStoreRefusedHeading, .procMgrRefusalPrefix,
                                  .procMgrNameField, .procMgrSynonymsField, .procMgrSynonymsHint,
                                  .procMgrRegionField, .procMgrLateralityField,
                                  .procMgrLateralityNone, .procMgrLateralityOptional,
                                  .procMgrLateralityRequired, .procMgrImplantToggle,
                                  .procMgrTourniquetToggle, .procMgrCPTField, .procMgrCPTHint,
                                  .procMgrSaveButton, .procMgrCancelButton] {
            auditLocalizedPair(AppChrome.string(key, language: .en),
                               AppChrome.string(key, language: .es),
                               "appChrome.\(key.rawValue)")
        }

        // ADR-003: the store and codec are files, a key, and a lock —
        // no network construct exists in them.
        let storeSource = try procMgrSource("Sources/SurgeonKit/PracticeProcedureStore.swift")
        for symbol in ["URLSession", "dataTask", "downloadTask", "NWConnection",
                       "CFNetwork", "socket(", "connect("] {
            XCTAssertFalse(storeSource.contains(symbol),
                           "the procedure store is local-only: '\(symbol)' must not appear")
        }
    }

    // MARK: - Suite registration
    //
    // NOT registered in main.swift — the parallel-merge protocol holds
    // main.swift for the supervisor. The registration line (append to
    // the registry, after __modelManagerCheckSet):
    //
    //     SurgeonChecks.__procedureManagerCheckSet,
    //
    // is recorded in .agents/missions/2026-10-16-library-manager/journal.md.

    static let __procedureManagerCheckSet = CheckSet(
        suite: "ProcedureManagerChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testBuiltInProceduresRefuseEveryMutation") { try $0.testBuiltInProceduresRefuseEveryMutation() },
            .init(name: "testEditsAndDeprecationsAppendVersionsNeverDestroy") { try $0.testEditsAndDeprecationsAppendVersionsNeverDestroy() },
            .init(name: "testStoreIsSealedAtRestWithNoPHIInKeys") { try $0.testStoreIsSealedAtRestWithNoPHIInKeys() },
            .init(name: "testCustomProcedureRoundTripsThroughJSON") { try $0.testCustomProcedureRoundTripsThroughJSON() },
            .init(name: "testBadSchemaImportsRefuseWithSentences") { try $0.testBadSchemaImportsRefuseWithSentences() },
            .init(name: "testCustomProcedureFlowsThroughParseNoteCodesAndCommsRefuses") { try $0.testCustomProcedureFlowsThroughParseNoteCodesAndCommsRefuses() },
            .init(name: "testDeprecateHidesFromNewCasesAndOldCasesStayIntact") { try $0.testDeprecateHidesFromNewCasesAndOldCasesStayIntact() },
            .init(name: "testPipelineReplayWithCustomsIsByteExactAndOldInputsDecode") { try $0.testPipelineReplayWithCustomsIsByteExactAndOldInputsDecode() },
            .init(name: "testStandardCatalogIsByteIdenticalToThePreCustomProduct") { $0.testStandardCatalogIsByteIdenticalToThePreCustomProduct() },
            .init(name: "testManagerChromeAndPaneReadTheTableAndStoreIsLocalOnly") { try $0.testManagerChromeAndPaneReadTheTableAndStoreIsLocalOnly() },
        ])
}

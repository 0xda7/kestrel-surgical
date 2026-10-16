// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import CryptoKit
import Foundation
@testable import SurgeonKit

// Mission 3.3 checks — the safety interlocks. The exit demo is one
// sentence — attempt a wrong-side sequence; the app stops you — so
// these checks are built around STOPS, not happy paths:
//
// - bilateral implied (documented side or a -50 rendering) with no
//   explicit coding-step confirmation blocks signing with the named
//   refusal, and a MATCHING confirmation signs and freezes;
// - a confirmation that contradicts the documented laterality is the
//   wrong-side never-event: the WRONG-SIDE STOP refusal, hard, on any
//   case it occurs on;
// - the never-events walk is not skippable: every cataloged event must
//   be checked; an unknown checked id refuses too;
// - implant unit/count validation refuses nonsense (non-volume sizes,
//   out-of-range volumes, impossible line counts) with sentences —
//   never a guess, never a coercion;
// - the negative space: a correct unilateral case signs without
//   bilateral friction — no confirmation demanded, its own (shorter)
//   checklist walked;
// - the catalog itself: every one of the 50 procedures carries a
//   non-empty deterministic checklist, wrong-side exactly when the
//   procedure has a side;
// - the wiring: the willingness gate still refuses FIRST (unchanged
//   sentence), old records decode without the interlock fields, and
//   the app surfaces actually compose the interlocks (source-pinned).
//
// All fixtures are synthetic (the fictional Dr. Synth convention); the
// bilateral/unilateral dictations reuse the bundled demo shapes.

extension SurgeonChecks {

    // MARK: - Fixtures

    private func freshInterlockStore() -> (store: CaseStore, directory: URL, key: SymmetricKey) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("kestrel-interlock-checks-\(UUID().uuidString)", isDirectory: true)
        let key = CaseStore.generateKey()
        let store = CaseStore(directory: directory, key: key)
        return (store, directory, key)
    }

    /// The shared complete-walkthrough fixture: what the sign sheet
    /// composes when the surgeon reviews every cataloged event, plus
    /// the coding-step confirmation riding the record. Used by this
    /// suite AND the success-path sign sites of the older suites
    /// (CaseStoreChecks, DraftSafetyChecks) — one honest definition of
    /// "the walkthrough is complete," never a bypass.
    func completeWalkthrough(store: CaseStore, id: String) throws -> InterlockWalkthrough {
        let preview = try store.signingPreview(id: id)
        return InterlockWalkthrough(
            lateralityConfirmation: preview.confirmation,
            checkedNeverEventIDs: preview.events.map(\.id))
    }

    /// The bilateral augmentation dictation — the demo case's shape:
    /// documented bilateral, one 350 cc implant line, a -50 suggestion.
    private var bilateralDictation: String {
        """
        This is Dr. Synth dictating. Preoperative diagnosis: bilateral mammary hypoplasia. \
        Postoperative diagnosis: same. We proceeded with bilateral breast augmentation. \
        Three hundred fifty cc — dictated as 350 cc — high profile silicone gel implants \
        from Mentor, lot number SY7N421, were placed in the subpectoral plane. \
        Estimated blood loss was approximately 75 mL. There were no complications. \
        The patient was discharged home.
        """
    }

    /// The unilateral dictation — the carpal-tunnel demo's shape:
    /// documented left, tourniquet documented, no implants.
    private var unilateralDictation: String {
        """
        This is Dr. Synth dictating. Preoperative diagnosis: left carpal tunnel syndrome. \
        Postoperative diagnosis: same. We performed a left carpal tunnel release. \
        Tourniquet time was 45 minutes. Estimated blood loss was 5 mL. \
        There were no complications. The patient was discharged home.
        """
    }

    /// A laterality confirmation (surgeon, caller-supplied instant —
    /// the core never reads a clock).
    private func confirmation(_ side: String) -> LateralityConfirmation {
        LateralityConfirmation(side: side, surgeon: "Dr. A. Synth",
                               at: Date(timeIntervalSince1970: 1_800_000_000))
    }

    /// The bilateral case's full walkthrough: every augmentation
    /// never-event checked plus the given confirmation.
    private func completeBilateralWalkthrough(confirming side: String) throws -> InterlockWalkthrough {
        let parse = ScribeEngine.begin(dictation: bilateralDictation)
        let events = NeverEventCatalog.events(for: try XCTUnwrap(parse.procedure))
        return InterlockWalkthrough(
            lateralityConfirmation: confirmation(side),
            checkedNeverEventIDs: events.map(\.id))
    }

    /// Every event on the unilateral case's checklist, checked.
    private func completeUnilateralWalkthrough() throws -> InterlockWalkthrough {
        let parse = ScribeEngine.begin(dictation: unilateralDictation)
        let events = NeverEventCatalog.events(for: try XCTUnwrap(parse.procedure))
        return InterlockWalkthrough(checkedNeverEventIDs: events.map(\.id))
    }

    // MARK: - Bilateral confirmation (criterion 1)

    /// A case whose procedure/codes imply bilateral surgery cannot be
    /// signed without the explicit left/right/bilateral confirmation
    /// recorded at the coding step — the refusal names the gap, and
    /// nothing about the case changed (still a draft, still unsigned,
    /// no journal .sign version).
    func testUnconfirmedBilateralBlocksSigning() throws {
        let (store, _, _) = freshInterlockStore()
        let created = try store.createCase(title: "Bilateral aug", dictation: bilateralDictation)

        // Everything else complete; only the confirmation missing.
        let walkthrough = try completeWalkthrough(store: store, id: created.id)
        XCTAssertTrue(walkthrough.lateralityConfirmation == nil,
                      "a fresh bilateral draft carries no confirmation — the fixture isolates the gate")
        XCTAssertThrowsError(try store.sign(id: created.id, surgeon: "Dr. A. Synth",
                                            walkthrough: walkthrough)) { error in
            guard case .refusesToSign(_, let reason) = error as? CaseStoreError else {
                return XCTFail("expected refusesToSign, got \(error)")
            }
            XCTAssertTrue(reason.contains("Bilateral confirmation required"),
                          "the refusal names the bilateral gap, got: \(reason)")
        }

        // The refusal changed nothing.
        let untouched = try store.view(id: created.id)
        XCTAssertEqual(untouched.status, .draft)
        XCTAssertNil(untouched.contentHash)
        XCTAssertNil(untouched.signedWalkthrough)
        XCTAssertFalse(try store.versions(id: created.id).contains { $0.why == .sign },
                       "a refused signature appends no .sign version")
    }

    /// A matching confirmation signs and freezes: the walkthrough —
    /// checked events and confirmation — rides the signed record as
    /// the interlock evidence behind the hash.
    func testMatchingBilateralConfirmationSignsAndFreezes() throws {
        let (store, _, _) = freshInterlockStore()
        let created = try store.createCase(title: "Bilateral aug", dictation: bilateralDictation)
        // The coding-step confirmation rides the draft (the autosave
        // path the scribe uses), then the walkthrough carries it.
        try store.autosaveDraft(id: created.id, dictation: bilateralDictation,
                                approvedCodeRenderings: ["19325-50"],
                                lateralityConfirmation: confirmation("bilateral"))
        let preview = try store.signingPreview(id: created.id)
        XCTAssertTrue(preview.bilateralImplied, "the documented side and the -50 rendering both imply bilateral")
        XCTAssertEqual(preview.confirmation?.side, "bilateral")
        XCTAssertNil(preview.confirmationRefusal, "a matching confirmation is clean")

        let signed = try store.sign(id: created.id, surgeon: "Dr. A. Synth",
                                    walkthrough: try completeWalkthrough(store: store, id: created.id))
        XCTAssertEqual(signed.status, .signed)
        XCTAssertEqual(signed.signedWalkthrough?.lateralityConfirmation?.side, "bilateral",
                       "the confirmation is frozen with the signature")
        XCTAssertEqual(Set(signed.signedWalkthrough?.checkedNeverEventIDs ?? []),
                       Set(preview.events.map(\.id)),
                       "every cataloged event is frozen as reviewed")
        XCTAssertEqual(signed.contentHash,
                       CaseStore.contentHash(dictation: signed.dictation, note: signed.signedNote ?? "",
                                             approvedCodeRenderings: signed.approvedCodeRenderings),
                       "the freeze hash is the pinned contract hash")
    }

    // MARK: - Wrong side stops hard (criterion 4)

    /// A confirmation that contradicts the documented laterality is the
    /// wrong-side never-event: the WRONG-SIDE STOP refusal, hard —
    /// whether the case implies bilateral or not. The gate never
    /// reconciles, never picks, never signs.
    func testWrongSideConfirmationStopsHard() throws {
        // (a) The pure gate: bilateral documented, left confirmed.
        let bilateral = ScribeEngine.begin(dictation: bilateralDictation)
        let refusals = SafetyInterlocks.signingRefusals(
            parse: bilateral, approvedCodeRenderings: [],
            walkthrough: try completeBilateralWalkthrough(confirming: "left"))
        XCTAssertTrue(refusals.contains { $0.hasPrefix("WRONG-SIDE STOP") },
                      "the wrong-side refusal is named and hard, got: \(refusals)")

        // (b) The unilateral variant: left documented, right confirmed.
        let unilateral = ScribeEngine.begin(dictation: unilateralDictation)
        let unilateralEvents = NeverEventCatalog.events(for: try XCTUnwrap(unilateral.procedure))
        let unilateralRefusals = SafetyInterlocks.signingRefusals(
            parse: unilateral, approvedCodeRenderings: [],
            walkthrough: InterlockWalkthrough(
                lateralityConfirmation: confirmation("right"),
                checkedNeverEventIDs: unilateralEvents.map(\.id)))
        XCTAssertTrue(unilateralRefusals.contains { $0.hasPrefix("WRONG-SIDE STOP") },
                      "a wrong-side attempt stops on a unilateral case too, got: \(unilateralRefusals)")

        // (c) The store refuses and leaves the case a draft.
        let (store, _, _) = freshInterlockStore()
        let created = try store.createCase(title: "Bilateral aug", dictation: bilateralDictation)
        try store.autosaveDraft(id: created.id, dictation: bilateralDictation,
                                lateralityConfirmation: confirmation("left"))
        XCTAssertThrowsError(try store.sign(id: created.id, surgeon: "Dr. A. Synth",
                                            walkthrough: try completeBilateralWalkthrough(confirming: "left"))) { error in
            guard case .refusesToSign(_, let reason) = error as? CaseStoreError else {
                return XCTFail("expected refusesToSign, got \(error)")
            }
            XCTAssertTrue(reason.contains("WRONG-SIDE STOP"),
                          "the store forwards the wrong-side stop verbatim, got: \(reason)")
            XCTAssertTrue(reason.contains("bilateral") && reason.contains("left"),
                          "the refusal names both sides — the surgeon reads the contradiction")
        }
        XCTAssertEqual(try store.view(id: created.id).status, .draft, "a stopped signature freezes nothing")
    }

    // MARK: - The never-events walk (criterion 3)

    /// An unchecked never-event blocks signing, named event by named
    /// event: each unchecked item surfaces its own refusal sentence.
    func testUncheckedNeverEventBlocksSigning() throws {
        let parse = ScribeEngine.begin(dictation: unilateralDictation)
        let events = NeverEventCatalog.events(for: try XCTUnwrap(parse.procedure))
        let lastEvent = try XCTUnwrap(events.last)
        XCTAssertGreaterThanOrEqual(events.count, 3, "the fixture needs a multi-event checklist")

        // Nothing checked: one refusal per cataloged event, in order.
        let none = SafetyInterlocks.signingRefusals(
            parse: parse, approvedCodeRenderings: [], walkthrough: InterlockWalkthrough())
        XCTAssertEqual(none.count, events.count, "one named refusal per unchecked event")
        for (refusal, event) in zip(none, events) {
            XCTAssertTrue(refusal.contains(event.sentence),
                          "the refusal quotes the unchecked event's sentence, got: \(refusal)")
        }

        // One event left unchecked: exactly that event's refusal. The
        // unwrap keeps the drill honest: a gate that stops refusing
        // fails here, it never crashes the runner.
        let partial = SafetyInterlocks.signingRefusals(
            parse: parse, approvedCodeRenderings: [],
            walkthrough: InterlockWalkthrough(
                checkedNeverEventIDs: events.dropLast().map(\.id)))
        XCTAssertEqual(partial.count, 1)
        let soleRefusal = try XCTUnwrap(partial.first,
                                        "one unchecked event produces exactly one refusal")
        XCTAssertTrue(soleRefusal.contains(lastEvent.sentence),
                      "the refusal names the one unchecked event")

        // The store blocks on the incomplete walkthrough.
        let (store, _, _) = freshInterlockStore()
        let created = try store.createCase(title: "Left CTR", dictation: unilateralDictation)
        XCTAssertThrowsError(try store.sign(id: created.id, surgeon: "Dr. A. Synth",
                                            walkthrough: InterlockWalkthrough(
                                                checkedNeverEventIDs: events.dropLast().map(\.id)))) { error in
            guard case .refusesToSign(_, let reason) = error as? CaseStoreError else {
                return XCTFail("expected refusesToSign, got \(error)")
            }
            XCTAssertTrue(reason.contains("Never-event unchecked"),
                          "an unchecked never-event blocks the signature, got: \(reason)")
        }
    }

    /// A checked id the catalog does not carry refuses: the walkthrough
    /// confirms what this procedure's checklist says — nothing else
    /// counts, and no invented acknowledgment slips through.
    func testUnknownCheckedNeverEventRefuses() throws {
        let parse = ScribeEngine.begin(dictation: unilateralDictation)
        let events = NeverEventCatalog.events(for: try XCTUnwrap(parse.procedure))
        let refusals = SafetyInterlocks.signingRefusals(
            parse: parse, approvedCodeRenderings: [],
            walkthrough: InterlockWalkthrough(
                checkedNeverEventIDs: events.map(\.id) + ["not-an-event"]))
        XCTAssertEqual(refusals.count, 1, "the events themselves are all checked")
        let sole = try XCTUnwrap(refusals.first,
                                 "only the unknown id refuses — a gate that stops checking fails here, never crashes")
        XCTAssertTrue(sole.contains("not-an-event"),
                      "the refusal names the unknown id, got: \(sole)")
    }

    // MARK: - The negative space (criterion 6)

    /// A correct unilateral case signs without bilateral friction: no
    /// confirmation is demanded (none recorded, none needed), and its
    /// own — shorter — checklist is all the walkthrough requires.
    func testUnilateralCaseSignsWithoutBilateralFriction() throws {
        let (store, _, _) = freshInterlockStore()
        let created = try store.createCase(title: "Left CTR", dictation: unilateralDictation)

        let preview = try store.signingPreview(id: created.id)
        XCTAssertFalse(preview.bilateralImplied, "a unilateral case implies no bilateral confirmation")
        XCTAssertNil(preview.confirmationRefusal, "no confirmation recorded, none demanded — no friction")
        XCTAssertNil(preview.events.first { $0.id == "implants-verified" },
                     "the checklist carries only this procedure's events")

        let signed = try store.sign(id: created.id, surgeon: "Dr. A. Synth",
                                    walkthrough: try completeWalkthrough(store: store, id: created.id))
        XCTAssertEqual(signed.status, .signed, "the unilateral case signs on its own checklist alone")
        XCTAssertNil(signed.signedWalkthrough?.lateralityConfirmation)
    }

    // MARK: - Implant unit/count validation (criterion 2)

    /// Nonsense implant sizes refuse with sentences — a size that is
    /// not a positive volume (letters, zero, negatives, empty) is a
    /// named refusal; nothing is coerced into a plausible number.
    func testImplantUnitNonsenseRefuses() throws {
        let nonsense = ["350cc", "abc", "0", "-40", "", "35.0.1"]
        for size in nonsense {
            let record = ImplantRecord(kind: "silicone", size: size)
            let refusals = SafetyInterlocks.implantRefusals([record], laterality: "bilateral")
            XCTAssertEqual(refusals.count, 1, "size \"\(size)\" refuses exactly once")
            let sole = try XCTUnwrap(refusals.first,
                                     "a nonsense size must refuse — validation that guesses instead fails here, never crashes")
            XCTAssertTrue(sole.contains("not a valid implant volume"),
                          "the refusal names the nonsense quantity/unit, got: \(refusals)")
            XCTAssertTrue(sole.contains("refusing rather than guessing"),
                          "the refusal states the doctrine, got: \(refusals)")
        }
        // A valid volume passes clean.
        XCTAssertTrue(SafetyInterlocks.implantRefusals(
            [ImplantRecord(kind: "silicone", size: "350")], laterality: "bilateral").isEmpty)
    }

    /// Volumes outside the plausible documented range (50–2000 cc)
    /// refuse — reachable end to end through the parser, so the gate
    /// sees exactly what a dictated dictation produces.
    func testImplantVolumesOutsidePlausibleRangeRefuse() throws {
        for nonsenseVolume in ["10", "9999"] {
            let refusals = SafetyInterlocks.implantRefusals(
                [ImplantRecord(kind: "silicone", size: nonsenseVolume)], laterality: "bilateral")
            XCTAssertEqual(refusals.count, 1)
            let sole = try XCTUnwrap(refusals.first,
                                     "an out-of-range volume must refuse, never pass silently")
            XCTAssertTrue(sole.contains("outside the plausible implant-volume range"),
                          "the range refusal names the bound, got: \(refusals)")
        }
        // End to end: the parser produces the record, the gate refuses it.
        let dictation = """
            This is Dr. Synth dictating. Preoperative diagnosis: bilateral mammary hypoplasia. \
            Postoperative diagnosis: same. We proceeded with bilateral breast augmentation. \
            We placed 10 cc implants in the subpectoral plane. No complications.
            """
        let parse = ScribeEngine.begin(dictation: dictation)
        XCTAssertEqual(parse.fragments.implants?.count, 1, "the fixture's record exists")
        XCTAssertEqual(parse.fragments.implants?.first?.size, "10")
        let refusals = SafetyInterlocks.signingRefusals(
            parse: parse, approvedCodeRenderings: [],
            walkthrough: try completeBilateralWalkthrough(confirming: "bilateral"))
        XCTAssertTrue(refusals.contains { $0.contains("outside the plausible implant-volume range") },
                      "the signing gate surfaces the dictated nonsense volume, got: \(refusals)")
    }

    /// Impossible implant line counts refuse: a unilateral case carries
    /// at most one device line, a bilateral case at most two — more is
    /// count nonsense, and the interlock refuses to pick which line is
    /// real. Parser-reachable on both laterality kinds.
    func testImplantCountMismatchRefuses() throws {
        // Direct: left + two distinct lines.
        let twoLines = [
            ImplantRecord(kind: "saline", size: "300"),
            ImplantRecord(kind: "saline", size: "350"),
        ]
        XCTAssertTrue(SafetyInterlocks.implantRefusals(twoLines, laterality: "left")
            .contains { $0.contains("distinct implant lines") && $0.contains("at most 1") },
                      "unilateral count nonsense names the bound")

        // Direct: bilateral + three distinct lines.
        let threeLines = twoLines + [ImplantRecord(kind: "saline", size: "400")]
        XCTAssertTrue(SafetyInterlocks.implantRefusals(threeLines, laterality: "bilateral")
            .contains { $0.contains("distinct implant lines") && $0.contains("at most 2") },
                      "bilateral count nonsense names the bound")

        // Clean: bilateral + two (one per side), bilateral + one (shared size), left + one.
        XCTAssertTrue(SafetyInterlocks.implantRefusals(twoLines, laterality: "bilateral").isEmpty)
        XCTAssertTrue(SafetyInterlocks.implantRefusals(
            [ImplantRecord(kind: "saline", size: "350")], laterality: "bilateral").isEmpty)
        XCTAssertTrue(SafetyInterlocks.implantRefusals(
            [ImplantRecord(kind: "saline", size: "350")], laterality: "left").isEmpty)

        // End to end through the parser: three sentences, three records.
        let dictation = """
            This is Dr. Synth dictating. Preoperative diagnosis: bilateral mammary hypoplasia. \
            Postoperative diagnosis: same. We proceeded with bilateral breast augmentation. \
            We placed 300 cc implants. A second 350 cc implant was placed. \
            A third 400 cc implant was also placed. No complications.
            """
        let parse = ScribeEngine.begin(dictation: dictation)
        XCTAssertEqual(parse.fragments.implants?.count, 3, "the fixture's three lines exist")
        let refusals = SafetyInterlocks.signingRefusals(
            parse: parse, approvedCodeRenderings: [],
            walkthrough: try completeBilateralWalkthrough(confirming: "bilateral"))
        XCTAssertTrue(refusals.contains { $0.contains("3 distinct implant lines") },
                      "the gate names the impossible count, got: \(refusals)")
    }

    /// The demo's own implant line passes the gate clean: the
    /// bilateral 350 cc fixture produces no implant refusals at all.
    func testValidImplantLinePassesValidation() throws {
        let parse = ScribeEngine.begin(dictation: bilateralDictation)
        let refusals = SafetyInterlocks.signingRefusals(
            parse: parse, approvedCodeRenderings: ["19325-50"],
            walkthrough: try completeBilateralWalkthrough(confirming: "bilateral"))
        XCTAssertTrue(refusals.isEmpty,
                      "a clean walkthrough over the demo case signs — zero refusals, got: \(refusals)")
    }

    // MARK: - The catalog (criterion 3)

    /// Every one of the 50 library procedures carries a non-empty,
    /// deterministic checklist: wrong-side exactly when the procedure
    /// has a side, implant verification exactly when the procedure
    /// declares implant fields, tourniquet exactly when it declares
    /// tourniquet fields — the catalog adds no second opinion.
    func testNeverEventCatalogCoversEveryProcedure() throws {
        XCTAssertEqual(ProcedureLibrary.all.count, 50)
        for procedure in ProcedureLibrary.all {
            let events = NeverEventCatalog.events(for: procedure)
            XCTAssertFalse(events.isEmpty, "\(procedure.name) carries a checklist")
            XCTAssertEqual(events, NeverEventCatalog.events(for: procedure),
                           "\(procedure.name)'s checklist is deterministic")
            XCTAssertEqual(Set(events.map(\.id)).count, events.count,
                           "\(procedure.name)'s event ids are unique")
            XCTAssertTrue(events.allSatisfy { !$0.sentence.isEmpty },
                          "\(procedure.name)'s event sentences are real")
            let ids = Set(events.map(\.id))
            XCTAssertTrue(ids.contains("wrong-patient"), "\(procedure.name) checks wrong patient")
            XCTAssertTrue(ids.contains("wrong-procedure"), "\(procedure.name) checks wrong procedure")
            XCTAssertEqual(ids.contains("wrong-side"), procedure.laterality != .none,
                           "wrong-side is an event exactly when \(procedure.name) has a side")
            XCTAssertEqual(ids.contains("implants-verified"), procedure.requiresImplantFields,
                           "implant verification is an event exactly when \(procedure.name) declares implant fields")
            XCTAssertEqual(ids.contains("tourniquet-time"), procedure.requiresTourniquetField,
                           "tourniquet documentation is an event exactly when \(procedure.name) declares it")
        }
        // A no-side procedure's checklist is the two base events.
        let midline = try XCTUnwrap(ProcedureLibrary.all.first { $0.laterality == .none })
        XCTAssertEqual(NeverEventCatalog.events(for: midline).map(\.id),
                       ["wrong-patient", "wrong-procedure"])
    }

    /// A confirmation recorded on a case that does not imply bilateral
    /// is a stale act riding the record — surfaced, never carried into
    /// a signature silently. (The exact-ledger rule.)
    func testStaleConfirmationRefuses() throws {
        let parse = ScribeEngine.begin(dictation: unilateralDictation)
        let refusals = SafetyInterlocks.signingRefusals(
            parse: parse, approvedCodeRenderings: [],
            walkthrough: InterlockWalkthrough(
                lateralityConfirmation: confirmation("left"),
                checkedNeverEventIDs: try completeUnilateralWalkthrough().checkedNeverEventIDs))
        XCTAssertEqual(refusals.count, 1)
        XCTAssertTrue(refusals[0].contains("Laterality confirmation not required"),
                      "the stale confirmation is named, got: \(refusals)")
    }

    /// The gate is pure and its refusals are deterministically ordered:
    /// unchecked events in catalog order, unknown ids in walkthrough
    /// order, implant findings in record order, then the confirmation
    /// finding. Same inputs, identical refusals.
    func testInterlockRefusalsAreDeterministicAndOrdered() throws {
        let parse = ScribeEngine.begin(dictation: bilateralDictation)
        let events = NeverEventCatalog.events(for: try XCTUnwrap(parse.procedure))
        // Nothing checked, no confirmation: one refusal per event, in order.
        let first = SafetyInterlocks.signingRefusals(
            parse: parse, approvedCodeRenderings: [], walkthrough: InterlockWalkthrough())
        let second = SafetyInterlocks.signingRefusals(
            parse: parse, approvedCodeRenderings: [], walkthrough: InterlockWalkthrough())
        XCTAssertEqual(first, second, "the gate is deterministic")
        XCTAssertEqual(first.count, events.count + 1, "events + the unconfirmed-bilateral finding")
        XCTAssertTrue(first.last?.contains("Bilateral confirmation required") == true,
                      "the confirmation finding comes last, got: \(first)")

        // Unknown id after the unchecked events: order holds — the
        // unchecked events lead (catalog order), the unknown id
        // follows, the confirmation finding closes.
        let mixed = SafetyInterlocks.signingRefusals(
            parse: parse, approvedCodeRenderings: [],
            walkthrough: InterlockWalkthrough(checkedNeverEventIDs: ["ghost"]))
        XCTAssertEqual(mixed.count, events.count + 2,
                       "unchecked events + the unknown id + the confirmation finding")
        for refusal in mixed.dropLast(2) {
            XCTAssertTrue(refusal.contains("Never-event unchecked"),
                          "the unchecked events lead in catalog order, got: \(refusal)")
        }
        let ghostRefusal = try XCTUnwrap(mixed.dropLast().last,
                                         "the unknown id sits just before the closing confirmation finding")
        XCTAssertTrue(ghostRefusal.contains("ghost"),
                      "the unknown id follows the unchecked events, got: \(ghostRefusal)")
        XCTAssertTrue(mixed.last?.contains("Bilateral confirmation required") == true,
                      "the confirmation finding closes")
    }

    /// The preview drives the surfaces with the same derivation the
    /// gate enforces — and a derivation without a procedure carries no
    /// checklist at all (the willingness refusal owns that case).
    func testSigningPreviewDrivesTheSurfaces() throws {
        let bilateral = ScribeEngine.begin(dictation: bilateralDictation)
        let preview = SafetyInterlocks.signingPreview(
            parse: bilateral, codeRenderings: [],
            confirmation: confirmation("left"))
        XCTAssertEqual(preview.procedureName, "Augmentation mammoplasty")
        XCTAssertEqual(preview.documentedSide, "bilateral")
        XCTAssertTrue(preview.bilateralImplied)
        XCTAssertTrue(preview.confirmationRefusal?.hasPrefix("WRONG-SIDE STOP") == true,
                      "the preview surfaces the wrong-side stop the gate would enforce")

        // A -50 rendering alone implies bilateral even without the side
        // word; a confirmation matching the documented side stays clean.
        let unilateral = ScribeEngine.begin(dictation: unilateralDictation)
        let byRendering = SafetyInterlocks.signingPreview(
            parse: unilateral, codeRenderings: ["64721-50"],
            confirmation: confirmation("left"))
        XCTAssertTrue(byRendering.bilateralImplied, "the bilateral modifier implies bilateral")
        XCTAssertNil(byRendering.confirmationRefusal,
                     "the demanded side is the documented side — a matching confirmation is clean")

        // No procedure: no checklist, no interlock opinion.
        let bare = SafetyInterlocks.signingPreview(
            parse: ScribeEngine.begin(dictation: "Nothing here."), codeRenderings: [],
            confirmation: nil)
        XCTAssertNil(bare.procedureName)
        XCTAssertTrue(bare.events.isEmpty)
        XCTAssertFalse(bare.bilateralImplied)
    }

    /// The willingness gate still refuses FIRST and unchanged: a case
    /// with no derivable procedure gets the core's own sentence — the
    /// interlocks add nothing to it and never replace it.
    func testNoteWillingnessStillRefusesFirst() throws {
        let (store, _, _) = freshInterlockStore()
        let created = try store.createCase(
            title: "No procedure", dictation: "A dictation naming no library procedure.")
        XCTAssertThrowsError(try store.sign(id: created.id, surgeon: "Dr. A. Synth",
                                            walkthrough: InterlockWalkthrough())) { error in
            guard case .refusesToSign(_, let reason) = error as? CaseStoreError else {
                return XCTFail("expected refusesToSign, got \(error)")
            }
            XCTAssertTrue(reason.contains("No procedure is selected"),
                          "the willingness refusal forwards verbatim, got: \(reason)")
        }
    }

    /// Records written before mission 3.3 decode without the interlock
    /// fields (nil confirmation, nil walkthrough) and re-sign through
    /// the walkthrough like any other draft.
    func testOldRecordsDecodeAndSignThroughTheWalkthrough() throws {
        let pre33JSON = """
        {"appliedSequence":3,"approvedCodeRenderings":["64721-LT"],"createdAt":"2026-10-01T10:00:00Z",\
        "dictation":"placeholder","id":"00000000-0000-0000-0000-00000000CAFE",\
        "status":"draft","title":"Pre-3.3 case","updatedAt":"2026-10-01T11:00:00Z"}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let record = try decoder.decode(CaseRecord.self, from: Data(pre33JSON.utf8))
        XCTAssertNil(record.lateralityConfirmation, "no confirmation field decodes as nil")
        XCTAssertNil(record.signedWalkthrough, "no walkthrough field decodes as nil")

        // The same shape, live: a pre-3.3-style draft (no confirmation
        // stored) signs through the walkthrough alone.
        let (store, _, _) = freshInterlockStore()
        let created = try store.createCase(title: "Left CTR", dictation: unilateralDictation)
        let preview = try store.signingPreview(id: created.id)
        XCTAssertNil(preview.confirmation, "a confirmation-less draft previews clean on a unilateral case")
        let signed = try store.sign(id: created.id, surgeon: "Dr. A. Synth",
                                    walkthrough: try completeWalkthrough(store: store, id: created.id))
        XCTAssertEqual(signed.status, .signed)
    }

    /// The app surfaces actually compose the interlocks (source-pinned —
    /// the glue is what rots): the coding step records the explicit
    /// confirmation, the controller persists it and passes the
    /// walkthrough, the sign sheet walks the catalog's events, and the
    /// interlock chrome is bilingual by construction.
    func testAppSurfacesWireTheInterlocks() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        func appSource(_ name: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent("Sources/KestrelSurgicalApp/\(name)"),
                       encoding: .utf8)
        }
        let model = try appSource("ScribeModel.swift")
        XCTAssertTrue(model.contains("func confirmLaterality("),
                      "the scribe records the coding-step confirmation")
        XCTAssertTrue(model.contains("SafetyInterlocks.signingPreview("),
                      "the scribe's interlock preview derives through the gate's own function")
        XCTAssertTrue(model.contains("func clearLateralityConfirmation()"),
                      "a stale confirmation can be cleared")

        let controller = try appSource("CasesController.swift")
        XCTAssertTrue(controller.contains("lateralityConfirmation: model.lateralityConfirmation"),
                      "the draft autosave carries the coding-step confirmation")
        XCTAssertTrue(controller.contains("walkthrough: walkthrough"),
                      "the sign commit passes the walkthrough the sheet collected")
        XCTAssertTrue(controller.contains("store.signingPreview(id: target.id)"),
                      "the sheet's checklist is the store's own derivation")

        let review = try appSource("ReviewView.swift")
        XCTAssertTrue(review.contains("interlockSection"),
                      "the coding step surfaces the bilateral confirmation section")
        XCTAssertTrue(review.contains("model.confirmLaterality(confirmSide)"),
                      "confirming is an explicit act on the review screen")
        XCTAssertTrue(review.contains("confirmationRefusal"),
                      "the wrong-side stop banner renders verbatim from the core")

        let cases = try appSource("CasesView.swift")
        XCTAssertTrue(cases.contains("interlock.events"),
                      "the sign sheet walks the cataloged never-events")
        XCTAssertTrue(cases.contains("checkedNeverEventIDs: checked.sorted())"),
                      "the sign commit carries the reviewed events")

        // Chrome parity is swept by the table checks; pin the section's
        // keys exist in both languages through the same lookup.
        for key: AppChromeKey in [.interlockBilateralHeading, .interlockBilateralNote,
                                  .interlockConfirmSide, .interlockConfirmSideHelp,
                                  .interlockConfirmedPrefix, .interlockClearConfirmation,
                                  .interlockClearHelp, .interlockUnconfirmedNote,
                                  .interlockChecklistHeading, .interlockChecklistNote,
                                  .interlockChecklistToggle, .interlockChecklistToggleHelp,
                                  .interlockSignRefusedHeading] {
            XCTAssertFalse(AppChrome.string(key, language: .en).isEmpty,
                           "\(key.rawValue) carries English chrome")
            XCTAssertFalse(AppChrome.string(key, language: .es).isEmpty,
                           "\(key.rawValue) carries Spanish chrome")
        }
    }

    static let __interlockCheckSet = CheckSet(
        suite: "InterlockChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testUnconfirmedBilateralBlocksSigning") { try $0.testUnconfirmedBilateralBlocksSigning() },
            .init(name: "testMatchingBilateralConfirmationSignsAndFreezes") { try $0.testMatchingBilateralConfirmationSignsAndFreezes() },
            .init(name: "testWrongSideConfirmationStopsHard") { try $0.testWrongSideConfirmationStopsHard() },
            .init(name: "testUncheckedNeverEventBlocksSigning") { try $0.testUncheckedNeverEventBlocksSigning() },
            .init(name: "testUnknownCheckedNeverEventRefuses") { try $0.testUnknownCheckedNeverEventRefuses() },
            .init(name: "testUnilateralCaseSignsWithoutBilateralFriction") { try $0.testUnilateralCaseSignsWithoutBilateralFriction() },
            .init(name: "testImplantUnitNonsenseRefuses") { try $0.testImplantUnitNonsenseRefuses() },
            .init(name: "testImplantVolumesOutsidePlausibleRangeRefuse") { try $0.testImplantVolumesOutsidePlausibleRangeRefuse() },
            .init(name: "testImplantCountMismatchRefuses") { try $0.testImplantCountMismatchRefuses() },
            .init(name: "testValidImplantLinePassesValidation") { try $0.testValidImplantLinePassesValidation() },
            .init(name: "testNeverEventCatalogCoversEveryProcedure") { try $0.testNeverEventCatalogCoversEveryProcedure() },
            .init(name: "testStaleConfirmationRefuses") { try $0.testStaleConfirmationRefuses() },
            .init(name: "testInterlockRefusalsAreDeterministicAndOrdered") { try $0.testInterlockRefusalsAreDeterministicAndOrdered() },
            .init(name: "testSigningPreviewDrivesTheSurfaces") { try $0.testSigningPreviewDrivesTheSurfaces() },
            .init(name: "testNoteWillingnessStillRefusesFirst") { try $0.testNoteWillingnessStillRefusesFirst() },
            .init(name: "testOldRecordsDecodeAndSignThroughTheWalkthrough") { try $0.testOldRecordsDecodeAndSignThroughTheWalkthrough() },
            .init(name: "testAppSurfacesWireTheInterlocks") { try $0.testAppSurfacesWireTheInterlocks() },
        ])
}

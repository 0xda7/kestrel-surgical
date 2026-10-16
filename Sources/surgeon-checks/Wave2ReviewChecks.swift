// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs).
//
// Wave2ReviewChecks — the red-team findings' confirmers
// (docs/redteam/wave-2-report.md, mission 2026-10-16-wave2-review).
//
// Doctrine (F10, honored here): BEHAVIOR checks first — each test drives
// the real lifecycle the finding walked. The two source pins below are
// NAMED source pins and assert only what a source pin can: that the
// boundary call sites consult the gate blocker. They prove wiring, not
// behavior; the behavior is proved by the session/gate/store tests.

import CryptoKit
import Foundation
@testable import SurgeonKit

extension SurgeonChecks {

    static let __wave2ReviewCheckSet = CheckSet(
        suite: "Wave2ReviewChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "w2F2EmptyReReviewOrphansTheTrailAndFailsTheGate") {
                try $0.w2F2EmptyReReviewOrphansTheTrailAndFailsTheGate()
            },
            .init(name: "w2F2DifferentProposalOrphansUntilDecidedThenRejectClears") {
                try $0.w2F2DifferentProposalOrphansUntilDecidedThenRejectClears()
            },
            .init(name: "w2F4SignFreezesTheReviewedRendering") {
                try $0.w2F4SignFreezesTheReviewedRendering()
            },
            .init(name: "w2F4ExportCarriesTheReviewedRenderingNilKeepsLegacyBytes") {
                try $0.w2F4ExportCarriesTheReviewedRenderingNilKeepsLegacyBytes()
            },
            .init(name: "w2F5CapsRefuseOversizedAndForbiddenScalarProposals") {
                try $0.w2F5CapsRefuseOversizedAndForbiddenScalarProposals()
            },
            .init(name: "w2F8RefusalPlusSuggestionsIsARefusal") {
                try $0.w2F8RefusalPlusSuggestionsIsARefusal()
            },
            .init(name: "w2F3ReconcileReturnsDroppedAcceptancesNeverSilent") {
                try $0.w2F3ReconcileReturnsDroppedAcceptancesNeverSilent()
            },
            .init(name: "w2F1SourcePinBoundariesConsultTheGateBlocker") {
                try $0.w2F1SourcePinBoundariesConsultTheGateBlocker()
            },
        ])

    // MARK: - Fixtures (self-contained, the suite pattern)

    private var w2Dictation: String {
        """
        This is Dr. Synth dictating. Preoperative diagnosis: left carpal tunnel syndrome. \
        Postoperative diagnosis: same. We proceeded with left carpal tunnel release. \
        Tourniquet time was 25 minutes. Estimated blood loss was minimal. \
        There were no complications. The patient was discharged home.
        """
    }

    private var w2Instant: Date {
        Date(timeIntervalSince1970: 1_800_000_000)
    }

    private func w2Context() throws -> AugmentationContext {
        let output = AgentPipeline.run(
            input: PipelineInput(dictation: w2Dictation, commsLanguage: .en))
        guard case .built(let note) = output.note else {
            throw CheckAssertionError(message: "fixture: the dictation must build a note")
        }
        return AugmentationContext(dictation: w2Dictation, note: note)
    }

    /// One honest suggestion against the built note's disposition.
    private func w2Suggestion(context: AugmentationContext,
                              proposed: String) -> FieldSuggestion {
        FieldSuggestion(
            pass: .prosePolish, field: .disposition,
            currentValue: AgentPipeline.renderedFieldValue(.disposition, of: context.note.note),
            proposedValue: proposed,
            rationale: "fixture proposal")
    }

    private func w2Report(_ suggestions: [FieldSuggestion]) -> AugmentationReport {
        AugmentationReport(outcomes: [
            PassOutcome(pass: .prosePolish, suggestions: suggestions),
            PassOutcome(pass: .fieldExtraction),
            PassOutcome(pass: .discrepancyCheck),
            PassOutcome(pass: .missingFieldPrompt),
        ])
    }

    /// The note WITH the accepted override applied — the state the
    /// review surface shows when a suggestion is accepted.
    private func w2AppliedNote(accepted: FieldSuggestion) throws -> ProvenancedNote {
        let output = AgentPipeline.run(
            input: PipelineInput(dictation: w2Dictation, commsLanguage: .en),
            overrides: AugmentationAcceptance.overrides(
                for: [accepted], surgeon: "Dr. Check", at: w2Instant))
        guard case .built(let note) = output.note else {
            throw CheckAssertionError(message: "fixture: the overridden run must build")
        }
        return AugmentationAcceptance.stampedNote(
            note, accepted: [accepted], appliedOverrides: output.log.overrides)
    }

    // MARK: - F2 (HIGH): the acceptance/report desync

    /// Red-team variant 2: re-review returns an empty report (refusal /
    /// dead engine / malformed). The acceptance set empties with the
    /// report, but the applied override keeps riding — the note still
    /// carries the model value. The gate MUST fail the orphan trail.
    private func w2F2EmptyReReviewOrphansTheTrailAndFailsTheGate() throws {
        let context = try w2Context()
        let accepted = w2Suggestion(
            context: context,
            proposed: "Discharged home in stable condition, tolerating oral intake.")
        var session = AugmentationSession(report: w2Report([accepted]))
        session.accept(accepted, surgeon: "Dr. Check", at: w2Instant)
        let appliedNote = try w2AppliedNote(accepted: accepted)

        // The second review refuses: an empty report replaces the one
        // the acceptance was made against.
        let orphaned = session.replaceReport(w2Report([]))
        XCTAssertEqual(orphaned.map { $0.id }, [accepted.id],
                       "F2: the re-review must orphan the acceptance, never re-key it")

        let trail = session.ridingOverrides
        XCTAssertFalse(trail.isEmpty, "fixture: the override keeps riding after the desync")

        // The gate fails exactly the state the red-team walked: model
        // text in the note, no live acceptance behind it.
        guard case .fail(let sentences) = session.gateVerdict(
            note: appliedNote, appliedOverrides: trail) else {
            return XCTFail("F2 (HIGH): an orphaned acceptance trail must FAIL the gate")
        }
        XCTAssertTrue(sentences.contains { $0.contains("orphan") || $0.contains("no currently-accepted") },
                      "F2: the failure must name the orphan trail")
    }

    /// Red-team variant 1: the re-review PROPOSES a different value for
    /// the same pass:field. The old acceptance is orphaned (its identity
    /// no longer matches), the gate fails until the surgeon decides;
    /// REJECTING the new proposal supersedes the orphan and clears it.
    private func w2F2DifferentProposalOrphansUntilDecidedThenRejectClears() throws {
        let context = try w2Context()
        let first = w2Suggestion(
            context: context,
            proposed: "Discharged home in stable condition, tolerating oral intake.")
        var session = AugmentationSession(report: w2Report([first]))
        session.accept(first, surgeon: "Dr. Check", at: w2Instant)
        let appliedNote = try w2AppliedNote(accepted: first)

        // The new report quotes the applied value as current and
        // proposes something different.
        let second = FieldSuggestion(
            pass: first.pass, field: first.field,
            currentValue: first.proposedValue,
            proposedValue: "Discharged to rehab — DIFFERENT proposal.",
            rationale: "re-review proposal")
        let orphaned = session.replaceReport(w2Report([second]))
        XCTAssertEqual(orphaned.map { $0.id }, [first.id],
                       "F2: a different proposal orphans the stale acceptance")

        guard case .fail = session.gateVerdict(
            note: appliedNote, appliedOverrides: session.ridingOverrides) else {
            return XCTFail("F2: the orphaned trail must fail the gate until decided")
        }

        // The surgeon rejects the new proposal: the orphan is superseded
        // and the trail reverts to what the core stands behind. The
        // pipeline re-derives WITHOUT the override (the app does this on
        // reject) — the reverted note carries no stamp, and the gate
        // passes it. The STALE stamped note still fails (a stamp with no
        // trail is provenance from nothing — the gate is right to
        // refuse it until the re-derivation lands).
        session.reject(second)
        XCTAssertTrue(session.ridingOverrides.isEmpty,
                      "F2: rejecting the pending proposal clears the orphaned trail")
        let reverted = AgentPipeline.run(
            input: PipelineInput(dictation: w2Dictation, commsLanguage: .en))
        guard case .built(let revertedNote) = reverted.note else {
            return XCTFail("fixture: the reverted run must build")
        }
        XCTAssertEqual(session.gateVerdict(note: revertedNote, appliedOverrides: []),
                       .pass,
                       "F2: after the decision the reverted note passes")
        guard case .fail = session.gateVerdict(
            note: appliedNote, appliedOverrides: []) else {
            return XCTFail("F2: a stale stamp with no trail must still fail")
        }
    }

    // MARK: - F4: one rendering truth

    /// The frozen signed note IS the reviewed rendering — accepted
    /// augmentation included — and nil keeps the deterministic bytes.
    private func w2F4SignFreezesTheReviewedRendering() throws {
        let (store, directory, _) = w2FreshStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let created = try store.createCase(title: "F4 sign truth", dictation: w2Dictation)

        let reviewed = """
        REVIEWED RENDERING — the bytes the surgeon saw, accepted
        suggestion included, exports carry, and the clipboard copies.
        """
        let walkthrough = w2CompletingWalkthrough()
        let signed = try store.sign(id: created.id, surgeon: "Dr. Sign",
                                    renderedNote: reviewed, walkthrough: walkthrough,
                                    now: w2Instant)
        XCTAssertEqual(signed.signedNote, reviewed,
                       "F4: the sign seam must freeze the REVIEWED rendering, not a re-derivation")

        // nil keeps today's bytes exactly (the deterministic floor).
        let (store2, directory2, _) = w2FreshStore()
        defer { try? FileManager.default.removeItem(at: directory2) }
        let created2 = try store2.createCase(title: "F4 nil floor", dictation: w2Dictation)
        let signed2 = try store2.sign(id: created2.id, surgeon: "Dr. Sign",
                                      walkthrough: walkthrough, now: w2Instant)
        let output = AgentPipeline.run(
            input: PipelineInput(dictation: w2Dictation, commsLanguage: .en))
        guard case .built(let note) = output.note else {
            throw CheckAssertionError(message: "fixture: the note must build")
        }
        XCTAssertEqual(signed2.signedNote, note.note.renderedPlainText(),
                       "F4: nil renderedNote keeps the deterministic rendering byte-exactly")
    }

    /// The export document carries the reviewed rendering in its note
    /// section; nil keeps the legacy bytes exactly.
    private func w2F4ExportCarriesTheReviewedRenderingNilKeepsLegacyBytes() throws {
        let output = AgentPipeline.run(
            input: PipelineInput(dictation: w2Dictation, commsLanguage: .en))
        guard case .built(let note) = output.note else {
            throw CheckAssertionError(message: "fixture: the note must build")
        }
        var audit = AuditLog()
        let legacy = ScribeEngine.exportDocument(
            from: try w2Parse(), approvedCodes: [], audit: &audit)
        let reviewed = "REVIEWED EXPORT RENDERING — one truth across surfaces."
        var audit2 = AuditLog()
        let carried = ScribeEngine.exportDocument(
            from: try w2Parse(), approvedCodes: [], renderedNote: reviewed, audit: &audit2)
        XCTAssertTrue(carried.contains(reviewed),
                      "F4: the export must carry the reviewed rendering")
        XCTAssertFalse(legacy.contains(reviewed))
        XCTAssertTrue(legacy.contains(note.note.renderedPlainText()),
                      "F4: nil keeps the deterministic rendering in the export")
    }

    // MARK: - F5: acceptance-seam caps

    /// Oversized or scalar-smuggled proposals refuse the WHOLE payload —
    /// never truncated, never partially taken.
    private func w2F5CapsRefuseOversizedAndForbiddenScalarProposals() throws {
        let context = try w2Context()
        let pass = AgentAugmentation.passes[0]

        let oversized = String(repeating: "x", count: AgentAugmentation.maxProposedValueLength + 1)
        let oversizeAnswer = ModelAssistAnswer(content: """
        {"suggestions":[{"field":"disposition","value":"\(oversized)","why":"oversized"}]}
        """)
        let oversizeOutcome = AgentAugmentation.parse(
            answer: oversizeAnswer, pass: pass, context: context)
        XCTAssertTrue(oversizeOutcome.suggestions.isEmpty,
                      "F5: an oversized proposal refuses the whole payload")
        XCTAssertFalse(oversizeOutcome.notice == nil, "F5: the refusal carries an honest sentence")

        let smuggled = ModelAssistAnswer(content: """
        {"suggestions":[{"field":"disposition","value":"clean\u{200B}looking","why":"zero-width scalar"}]}
        """)
        let smuggledOutcome = AgentAugmentation.parse(
            answer: smuggled, pass: pass, context: context)
        XCTAssertTrue(smuggledOutcome.suggestions.isEmpty,
                      "F5: a forbidden-scalar proposal refuses the whole payload")
    }

    // MARK: - F8: ambiguous payloads

    /// A payload carrying BOTH a refusal and suggestions is a refusal —
    /// the entries are discarded, the honest sentence is ours.
    private func w2F8RefusalPlusSuggestionsIsARefusal() throws {
        let context = try w2Context()
        let pass = AgentAugmentation.passes[0]
        let answer = ModelAssistAnswer(content: """
        {"refusal":"cannot verify","suggestions":[{"field":"disposition","value":"smuggled anyway","why":"both keys"}]}
        """)
        let outcome = AgentAugmentation.parse(answer: answer, pass: pass, context: context)
        XCTAssertTrue(outcome.suggestions.isEmpty,
                      "F8: refusal+suggestions is a REFUSAL — entries discarded")
        XCTAssertFalse(outcome.notice == nil, "F8: the decline carries our honest sentence")
        XCTAssertFalse(outcome.notice?.contains("cannot verify") ?? false,
                       "F8: the model's reason is data, never rendered")
    }

    // MARK: - F3: reconcile never silent

    /// Reconcile returns what it drops — the caller surfaces it; the
    /// acceptance never disappears silently.
    private func w2F3ReconcileReturnsDroppedAcceptancesNeverSilent() throws {
        let context = try w2Context()
        let accepted = w2Suggestion(
            context: context,
            proposed: "Discharged home in stable condition, tolerating oral intake.")
        var session = AugmentationSession(report: w2Report([accepted]))
        session.accept(accepted, surgeon: "Dr. Check", at: w2Instant)
        let before = session.acceptedSuggestions
        XCTAssertEqual(before.count, 1)

        // The pipeline no longer carries the override (an edit refused
        // it): reconcile drops the acceptance AND reports it.
        let dropped = session.reconcile(appliedOverrides: [])
        XCTAssertEqual(dropped.map { $0.id }, [accepted.id],
                       "F3: a dropped acceptance is RETURNED for surfacing, never silent")
        XCTAssertTrue(session.acceptedSuggestions.isEmpty)
    }

    // MARK: - F1: boundary wiring (SOURCE PIN — named honestly, F10)

    /// This is a SOURCE PIN: it proves the four release boundaries
    /// (copy, teaching release, patient sheet, sign) consult the gate
    /// blocker before acting. It proves wiring — the gate's behavior is
    /// proved above, by the F2 tests.
    private func w2F1SourcePinBoundariesConsultTheGateBlocker() throws {
        let sources = try w2AppSources()
        let copy = sources["NoteExporter.swift"] ?? ""
        let guardCount = copy.components(separatedBy: "agentOutputGateBlocker").count - 1
        XCTAssertGreaterThanOrEqual(guardCount, 3,
                      "F1: all three release boundaries (copy, teaching release, patient sheet) consult the gate blocker — found \(guardCount)")
        let controller = sources["CasesController.swift"] ?? ""
        XCTAssertTrue(controller.contains("agentOutputGateBlocker"),
                      "F1: the sign seam must consult the gate blocker")
        XCTAssertTrue(controller.contains("renderedNote: model.notePlainText"),
                      "F4 wiring: the sign seam passes the reviewed rendering")
        let model = sources["ScribeModel.swift"] ?? ""
        XCTAssertTrue(model.contains("var agentOutputGateBlocker"),
                      "F1: the accessor the boundaries consult exists on the model")
    }


    /// The walkthrough that completes the fixture dictation's own
    /// interlocks (every cataloged never-event checked; laterality
    /// confirmed where the case implies it) — mission 3.3's seam.
    private func w2CompletingWalkthrough() -> InterlockWalkthrough {
        let parse = ScribeEngine.begin(dictation: w2Dictation)
        let events = (parse.procedure.map(NeverEventCatalog.events(for:)) ?? []).flatMap { $0 }.map(\.id)
        let bilateralImplied = parse.fragments.laterality?.lowercased() == "bilateral"
        return InterlockWalkthrough(
            lateralityConfirmation: bilateralImplied
                ? LateralityConfirmation(side: "bilateral", surgeon: "Dr. Check",
                                         at: w2Instant)
                : nil,
            checkedNeverEventIDs: events)
    }

    // MARK: - Helpers

    private func w2Parse() throws -> ScribeParse {
        let parse = ScribeEngine.begin(dictation: w2Dictation)
        guard parse.refusals.isEmpty else {
            throw CheckAssertionError(message: "fixture: the dictation must parse clean")
        }
        return parse
    }

    private func w2FreshStore() -> (store: CaseStore, directory: URL, key: SymmetricKey) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("kestrel-w2review-checks-\(UUID().uuidString)", isDirectory: true)
        let key = CaseStore.generateKey()
        return (CaseStore(directory: directory, key: key), directory, key)
    }

    private func w2AppSources() throws -> [String: String] {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()        // surgeon-checks/
            .deletingLastPathComponent()        // Sources/
        let appDir = root.appendingPathComponent("KestrelSurgicalApp")
        var out: [String: String] = [:]
        for name in ["NoteExporter.swift", "CasesController.swift", "ScribeModel.swift"] {
            let url = appDir.appendingPathComponent(name)
            out[name] = try String(contentsOf: url, encoding: .utf8)
        }
        // keyed by full filename for the lookups above
        return out
    }
}

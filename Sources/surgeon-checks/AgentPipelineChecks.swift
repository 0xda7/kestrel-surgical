// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation
@testable import SurgeonKit

// Mission 2.1 checks — the agent-pipeline gate. The exit demo is
// "replay a note's whole derivation; audit its provenance," so these
// checks are built around evidence, not happy paths:
//
// - the four derivation stages run through ONE typed entry point, and
//   the app's scribe flow actually invokes it (source-pinned — glue is
//   what silently rots);
// - a recorded log replays byte-exactly, and two runs of the same
//   derivation produce byte-identical logs (determinism pinned);
// - an override is a first-class record — who/when/old/new in the log,
//   verified against the step's actual output, replayed faithfully —
//   and an override the core refuses is surfaced, never guessed around;
// - every note field carries provenance — deterministic on every
//   plain run; the model seam (`.modelAssisted`,
//   `ModelAssistProvider`) carries exactly one endpoint conformor
//   (mission 2.3) that serves only the quarantined augmentation
//   layer, never the pipeline;
// - the pipeline brings no network of any kind (source-scan), and the
//   deterministic floor runs end-to-end with zero model present;
// - patient comms refuse for procedures without authored data — never
//   a generic sheet.
//
// All fixtures are synthetic (the fictional Dr. Synth convention).

extension SurgeonChecks {

    // MARK: - Fixtures

    /// A dictation that builds a note end to end (the DraftSafety
    /// fixture vocabulary): carpal tunnel, left, fully dictated.
    private var pipelineBuildableDictation: String {
        """
        This is Dr. Synth dictating. Preoperative diagnosis: left carpal tunnel syndrome. \
        Postoperative diagnosis: same. We proceeded with left carpal tunnel release. \
        Tourniquet time was 25 minutes. Estimated blood loss was minimal. \
        There were no complications. The patient was discharged home.
        """
    }

    /// A fixed instant for override records — caller-supplied data, so
    /// the checks pin that the log's bytes depend only on values.
    private var pipelineFixedInstant: Date {
        Date(timeIntervalSince1970: 1_769_472_000)
    }

    private var pipelineRepoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func pipelineSource(_ relative: String) throws -> String {
        try String(contentsOf: pipelineRepoRoot.appendingPathComponent(relative), encoding: .utf8)
    }

    /// Every Swift source under Sources/, for the no-conformor and
    /// no-network scans.
    private func pipelineAllSources() throws -> [(name: String, text: String)] {
        let root = pipelineRepoRoot.appendingPathComponent("Sources")
        var files: [(String, String)] = []
        for dir in ["SurgeonKit", "KestrelSurgicalApp", "surgeon-checks", "MedKitNER"] {
            let dirURL = root.appendingPathComponent(dir)
            let names = (try FileManager.default.contentsOfDirectory(at: dirURL, includingPropertiesForKeys: nil))
                .filter { $0.pathExtension == "swift" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
            for name in names {
                files.append((dir + "/" + name.lastPathComponent,
                              try String(contentsOf: name, encoding: .utf8)))
            }
        }
        return files
    }

    // MARK: - Typed steps, one entry point

    /// The four derivation stages run as typed steps through the single
    /// entry point, and the app layer invokes that entry point for the
    /// scribe flow — the parse/note/coding/comms the app shows all come
    /// from the pipeline, never from scattered direct calls.
    func testPipelineRunsFourTypedStagesThroughOneEntryPoint() throws {
        let output = AgentPipeline.run(
            input: PipelineInput(dictation: pipelineBuildableDictation, commsLanguage: .en))
        XCTAssertEqual(output.log.steps.map(\.stage),
                       [.dictationParse, .noteBuild, .codeSuggest, .commsGenerate],
                       "the derivation is exactly the four typed stages, in product order")
        XCTAssertEqual(output.log.steps.map(\.label),
                       ["dictation-parse", "note-build", "code-suggest", "comms-generate"],
                       "each stage carries its typed step's label")
        for record in output.log.steps {
            XCTAssertTrue(record.input.hasPrefix("{") && record.output.hasPrefix("{"),
                          "step records carry canonical JSON bytes of their typed input and output")
            XCTAssertEqual(record.inputDigest.count, 64, "SHA-256 digest over the input bytes")
            XCTAssertEqual(record.outputDigest.count, 64, "SHA-256 digest over the output bytes")
        }

        // The app's scribe flow runs through the entry point (glue is
        // source-pinned because glue is what silently rots).
        let scribeModel = try pipelineSource("Sources/KestrelSurgicalApp/ScribeModel.swift")
        XCTAssertTrue(scribeModel.contains("AgentPipeline.run("),
                      "ScribeModel must invoke the one pipeline entry point")
        XCTAssertTrue(scribeModel.contains("PipelineInput("),
                      "the scribe flow's derivations enter through the typed input")
        let commsView = try pipelineSource("Sources/KestrelSurgicalApp/CommsView.swift")
        XCTAssertTrue(commsView.contains("model.pipelineComms("),
                      "the comms surface reads the pipeline's comms stage through the model")
        XCTAssertFalse(commsView.contains("PatientComms."),
                       "the comms view must not call PatientComms directly — one path for every stage")
    }

    // MARK: - Replay

    /// The exit demo's core: replaying a recorded derivation reproduces
    /// the structured output byte-exactly — the note the surgeon signed
    /// is the note the log re-derives.
    func testReplayReproducesTheDerivationByteExactly() throws {
        let output = AgentPipeline.run(
            input: PipelineInput(dictation: pipelineBuildableDictation, commsLanguage: .es))
        let (replayed, verdict) = AgentPipeline.replay(output.log)
        XCTAssertEqual(verdict, .byteIdentical,
                       "a recorded derivation must replay byte-identically")
        XCTAssertEqual(CanonicalJSON.encode(replayed.derivation),
                       CanonicalJSON.encode(output.derivation),
                       "the whole structured output — parse, note, coding, comms, refusals — is byte-identical after replay")
        XCTAssertEqual(replayed.notePlainText, output.notePlainText,
                       "the rendered note is byte-for-byte the same text")
        XCTAssertEqual(replayed.note, output.note,
                       "the provenanced note equals value-for-value after replay")
    }

    /// Determinism pinned by re-derivation: two independent runs of the
    /// same input (including a caller-stamped override) produce
    /// byte-identical logs, and the canonical bytes survive a
    /// JSON round trip unchanged.
    func testReplayLogBytesAreDeterministicAcrossRuns() throws {
        let override = PipelineOverride(
            stage: .noteBuild,
            oldValue: .noteField(.dressing, "Not dictated"),
            newValue: .noteField(.dressing, "Xeroform and gauze dressing applied."),
            surgeon: "Dr. Synth",
            at: pipelineFixedInstant)
        let first = AgentPipeline.run(
            input: PipelineInput(dictation: pipelineBuildableDictation), overrides: [override])
        let second = AgentPipeline.run(
            input: PipelineInput(dictation: pipelineBuildableDictation), overrides: [override])
        XCTAssertEqual(CanonicalJSON.encode(first.log),
                       CanonicalJSON.encode(second.log),
                       "identical inputs (identical caller-stamped instants included) yield byte-identical logs — no clock, no randomness inside the derivation")

        // Round trip: encode → decode → encode is a fixed point (sorted
        // keys, ISO-8601 UTC — the log's serialization is stable).
        let bytes = CanonicalJSON.encode(first.log).data(using: .utf8) ?? Data()
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try XCTUnwrap(try decoder.decode(ReplayLog.self, from: bytes),
                                    "the log is Codable and round-trips")
        XCTAssertEqual(CanonicalJSON.encode(decoded), CanonicalJSON.encode(first.log),
                       "the canonical bytes are a fixed point across a JSON round trip")
    }

    // MARK: - Overrides

    /// An override is a first-class record — who/when/old/new in the
    /// log, the old value verified against the step's actual output —
    /// and replay reproduces the overridden note byte-exactly.
    func testOverridesAreRecordedAndNeverSilent() throws {
        let plain = AgentPipeline.run(
            input: PipelineInput(dictation: pipelineBuildableDictation))
        guard case .built(let originalNote) = plain.note else {
            return XCTFail("fixture must build a note")
        }
        XCTAssertEqual(originalNote.note.dressing, "Not dictated",
                       "fixture sanity: dressing is not dictated before the override")

        let override = PipelineOverride(
            stage: .noteBuild,
            oldValue: .noteField(.dressing, "Not dictated"),
            newValue: .noteField(.dressing, "Xeroform and gauze dressing applied."),
            surgeon: "Dr. Synth",
            at: pipelineFixedInstant)
        let overridden = AgentPipeline.run(
            input: PipelineInput(dictation: pipelineBuildableDictation), overrides: [override])

        // The override changed the note — never silently: the log
        // records the exact record the surgeon made.
        guard case .built(let note) = overridden.note else {
            return XCTFail("an override must not unbuild a built note")
        }
        XCTAssertEqual(note.note.dressing, "Xeroform and gauze dressing applied.",
                       "the override replaces the step's output downstream")
        XCTAssertEqual(overridden.log.overrides, [override],
                       "the applied override is recorded verbatim — stage, old, new, who, when")
        XCTAssertEqual(note.provenance.count, NoteField.allCases.count,
                       "provenance stays complete on every field after an override")

        // Replay carries the override: the re-derived note is the
        // overridden note, byte-exactly.
        let (replayed, verdict) = AgentPipeline.replay(overridden.log)
        XCTAssertEqual(verdict, .byteIdentical)
        XCTAssertEqual(replayed.notePlainText, overridden.notePlainText,
                       "replay reproduces the overridden note byte-for-byte")
    }

    /// The approval override is how codes the surgeon stands behind
    /// enter the derivation — and an approval can never invent a code
    /// the code-suggest step did not suggest.
    func testApprovedCodesOverrideStaysWithinSuggestions() throws {
        let output = AgentPipeline.run(
            input: PipelineInput(dictation: pipelineBuildableDictation))
        let suggestions = output.coding.suggestions
        XCTAssertFalse(suggestions.isEmpty, "fixture sanity: the coding pass suggests")
        XCTAssertEqual(output.approvedCodes, [],
                       "without an override nothing is approved — approvals are the surgeon's act")

        let approveFirst = PipelineOverride(
            stage: .codeSuggest,
            oldValue: .cptSuggestions(suggestions),
            newValue: .cptSuggestions([suggestions[0]]),
            surgeon: "Dr. Synth",
            at: pipelineFixedInstant)
        let approved = AgentPipeline.run(
            input: PipelineInput(dictation: pipelineBuildableDictation), overrides: [approveFirst])
        XCTAssertEqual(approved.approvedCodes, [suggestions[0]],
                       "the approved list is what the derivation carries forward")
        XCTAssertEqual(approved.log.overrides.last?.stage, .codeSuggest,
                       "the approval is an override record in the log")

        let invented = CPTSuggestion(code: "99999", modifiers: [], rationale: "invented")
        let approveInvented = PipelineOverride(
            stage: .codeSuggest,
            oldValue: .cptSuggestions(suggestions),
            newValue: .cptSuggestions([invented]),
            surgeon: "Dr. Synth",
            at: pipelineFixedInstant)
        let refused = AgentPipeline.run(
            input: PipelineInput(dictation: pipelineBuildableDictation), overrides: [approveInvented])
        XCTAssertEqual(refused.approvedCodes, [],
                       "an invented code is never approved")
        XCTAssertEqual(refused.log.overrides, [],
                       "the refused override was not applied — and not recorded as if it were")
        XCTAssertTrue(refused.refusals.contains { $0.contains("never invents") },
                      "the refusal surfaces: an approval selects from what the core stands behind")
    }

    /// Every way an override can be wrong refuses loudly and changes
    /// nothing — the core never guesses, never coerces, never drops a
    /// record silently.
    func testOverrideRefusalsSurfaceNeverGuess() throws {
        let plain = AgentPipeline.run(
            input: PipelineInput(dictation: pipelineBuildableDictation))
        guard case .built(let original) = plain.note else {
            return XCTFail("fixture sanity")
        }

        let invalidLaterality = PipelineOverride(
            stage: .noteBuild,
            oldValue: .noteField(.laterality, "Left"),
            newValue: .noteField(.laterality, "slightly left"),
            surgeon: "Dr. Synth", at: pipelineFixedInstant)
        let staleOldValue = PipelineOverride(
            stage: .noteBuild,
            oldValue: .noteField(.dressing, "something the step did not produce"),
            newValue: .noteField(.dressing, "Xeroform."),
            surgeon: "Dr. Synth", at: pipelineFixedInstant)
        let identityField = PipelineOverride(
            stage: .noteBuild,
            oldValue: .noteField(.procedureName, original.note.procedureName),
            newValue: .noteField(.procedureName, "A Different Procedure"),
            surgeon: "Dr. Synth", at: pipelineFixedInstant)
        let wrongStage = PipelineOverride(
            stage: .dictationParse,
            oldValue: .noteField(.dressing, "Not dictated"),
            newValue: .noteField(.dressing, "Xeroform."),
            surgeon: "Dr. Synth", at: pipelineFixedInstant)

        let refused = AgentPipeline.run(
            input: PipelineInput(dictation: pipelineBuildableDictation),
            overrides: [invalidLaterality, staleOldValue, identityField, wrongStage])
        XCTAssertEqual(refused.refusals.count, 4,
                       "each invalid override surfaces its own refusal sentence")
        XCTAssertEqual(refused.log.overrides, [],
                       "nothing was applied — no silent partial application")
        XCTAssertEqual(refused.note, plain.note,
                       "the note is exactly what the steps produced, unchanged by refused overrides")
        XCTAssertTrue(refused.refusals.contains { $0.contains("not a valid laterality") },
                      "an improvised side is refused, not expanded")
        XCTAssertTrue(refused.refusals.contains { $0.contains("does not match what the note-build step produced") },
                      "a stale old value is a false provenance trail and is refused")
        XCTAssertTrue(refused.refusals.contains { $0.contains("not overridable at the pipeline seam") },
                      "identity fields and non-seam stages refuse at the seam")
    }

    // MARK: - Provenance and the model seam

    /// Every field of every structured note carries provenance. A
    /// plain pipeline run (no accepted augmentation riding the
    /// overrides) is all `.deterministic`, across every demo case —
    /// acceptance is the ONLY event that stamps `.modelAssisted`
    /// (the augmentation layer, on a pipeline-verified override).
    func testEveryNoteFieldCarriesDeterministicProvenance() throws {
        var builtCount = 0
        for demo in DemoCases.all {
            let output = AgentPipeline.run(
                input: PipelineInput(dictation: demo.dictation, commsLanguage: .en))
            guard case .built(let note) = output.note else { continue }
            builtCount += 1
            XCTAssertEqual(note.provenance.map(\.field), NoteField.allCases,
                           "\(demo.id): provenance covers every field, in canonical order")
            for entry in note.provenance {
                XCTAssertEqual(entry.origin, .deterministic,
                               "\(demo.id)/\(entry.field.rawValue): with no accepted augmentation riding the overrides, every field stays deterministic — acceptance is the only event that stamps .modelAssisted")
            }
        }
        XCTAssertGreaterThanOrEqual(builtCount, 3,
                                    "at least three demo cases build — the provenance sweep asserted something")

        // And the fixture builds, so the loop above actually asserted.
        let output = AgentPipeline.run(
            input: PipelineInput(dictation: pipelineBuildableDictation))
        guard case .built(let note) = output.note else {
            return XCTFail("fixture must build a provenanced note")
        }
        XCTAssertEqual(note.provenance.count, NoteField.allCases.count)
    }

    /// The model-assist seam exists as a typed plug point
    /// (`.modelAssisted` provenance, the `ModelAssistProvider`
    /// protocol) and — since mission 2.3 — carries EXACTLY ONE
    /// conformor: `EndpointModelAssist`
    /// (`SurgeonKit/EndpointModelAssist.swift`), the endpoint-backed
    /// adapter that routes every call through mission 2.2's
    /// `EndpointClient`. The pipeline itself STILL takes no provider:
    /// derivations run deterministic, and the conformor serves only
    /// the quarantined augmentation layer (pinned by
    /// AgentOutputChecks). The `.modelAssisted` ORIGIN has exactly TWO
    /// legitimate production writers — the NER link layer (2.6, for
    /// surgeon-ACCEPTED model de-ID candidates) and the augmentation
    /// acceptance path (2.3, for surgeon-ACCEPTED field suggestions,
    /// stamped only through a pipeline-verified override).
    func testModelSeamIsTypedWithExactlyOneEndpointConformor() throws {
        // The seam is typed: both halves compile as real API.
        let seamOrigin: FieldProvenance = .modelAssisted
        XCTAssertEqual(seamOrigin, .modelAssisted)

        // Exactly ONE conformor, pinned by file: a type declares the
        // conformance only in EndpointModelAssist.swift — the adapter
        // that routes through the 2.2 client (AgentOutputChecks pins
        // the routing and its consent/audit behavior).
        let sources = try pipelineAllSources()
        let conformors = sources
            .filter { !$0.name.hasPrefix("surgeon-checks/") }
            .filter { $0.text.contains(": ModelAssistProvider") }
        XCTAssertEqual(conformors.map(\.name), ["SurgeonKit/EndpointModelAssist.swift"],
                       "exactly one production type conforms to ModelAssistProvider — the endpoint adapter; a second conformor is a second network path")

        // The ONLY files that mention the seam are the pipeline, its
        // adapter, the augmentation layer, and the checks that pin
        // them. (The NER provider is a NERProvider, behind the ADR-004
        // seam — deliberately NOT a ModelAssistProvider.)
        let allowlist = ["SurgeonKit/AgentPipeline.swift",
                         "SurgeonKit/AgentAugmentation.swift",
                         "SurgeonKit/EndpointModelAssist.swift",
                         "surgeon-checks/AgentPipelineChecks.swift",
                         "KestrelSurgicalApp/AugmentationController.swift",
                         "surgeon-checks/EndpointClientChecks.swift",
                         "surgeon-checks/AgentOutputChecks.swift"]
        for (name, text) in sources where !allowlist.contains(name) {
            XCTAssertFalse(text.contains("ModelAssistProvider"),
                           "\(name): the model seam must not be referenced outside the pipeline, its one adapter, the augmentation layer, and their checks")
        }
        // The origin's three legitimate writers, each acceptance-
        // gated: the NER link layer (surgeon-accepted model de-ID
        // candidates), the augmentation acceptance stamp (surgeon-
        // accepted field suggestions), and PS-5's packet polish stamp
        // (PacketProvenance.modelAssisted — written ONLY by an
        // explicitly applied polish suggestion on a packet document;
        // AgentPacketChecks pins the suggestion-only gate). Anything
        // else writing the origin is drift.
        let originWriters: Set<String> = ["SurgeonKit/NERLink.swift",
                                          "SurgeonKit/AgentAugmentation.swift",
                                          "SurgeonKit/PreOpPacket.swift"]
        let productionSources = sources.filter { !$0.name.hasPrefix("surgeon-checks/") }
        for (name, text) in productionSources
        where text.contains("origin: .modelAssisted") && !originWriters.contains(name) {
            XCTFail("\(name): production code must not write .modelAssisted — the only writers are the NER link layer and the augmentation acceptance stamp, each on surgeon acceptance (NERLinkChecks and AgentOutputChecks pin them)")
        }
        let pipelineSource = try pipelineSource("Sources/SurgeonKit/AgentPipeline.swift")
        XCTAssertFalse(pipelineSource.contains("ModelAssistProvider?"),
                       "the pipeline entry point takes no provider — zero model is the floor, not a mode")
    }

    // MARK: - Deterministic floor and local-only posture

    /// The pipeline runs end-to-end with zero model present — over
    /// every demo case and a dictation that matches no procedure: a
    /// dead model changes nothing, and ambiguity surfaces instead of
    /// resolving itself.
    func testDeterministicFloorRunsEndToEndWithZeroModel() throws {
        for demo in DemoCases.all {
            let output = AgentPipeline.run(input: PipelineInput(dictation: demo.dictation))
            XCTAssertEqual(output.log.steps.count, 4,
                           "\(demo.id): all four stages ran with zero model present")
        }
        let nonsense = AgentPipeline.run(
            input: PipelineInput(dictation: "This dictation names no library procedure at all."))
        XCTAssertNil(nonsense.parse.procedure,
                     "an unmatched procedure stays unmatched — never the closest-looking guess")
        guard case .refused(let noteRefusal) = nonsense.note else {
            return XCTFail("a note with no procedure must refuse, not template")
        }
        XCTAssertTrue(noteRefusal.contains("No procedure is selected"),
                      "the note refusal surfaces the human decision point")
        guard case .refused(let commsRefusal) = nonsense.comms else {
            return XCTFail("comms with no procedure must refuse")
        }
        XCTAssertTrue(commsRefusal.contains("wait on a procedure"),
                      "the comms stage surfaces its own wait-on-a-procedure refusal")
        XCTAssertEqual(nonsense.log.steps.count, 4,
                       "even a refusing derivation records all four stages — refusal is a result, not an absence")
    }

    /// The pipeline brings no network of any kind: no URLSession, no
    /// sockets, no client constructs — the local-only PHI invariant is
    /// source-pinned on the new code. (The app's provider probe is a
    /// mission-1.x surface with loopback-only validation; it is not the
    /// pipeline and pre-dates this mission.)
    func testPipelineBringsNoNetwork() throws {
        let text = try pipelineSource("Sources/SurgeonKit/AgentPipeline.swift")
        for forbidden in ["URLSession", "URLRequest", "NWConnection", "CFNetwork",
                          "CFStream", "dataTask", "socket", "http://", "https://", "Network.framework"] {
            XCTAssertFalse(text.contains(forbidden),
                           "the pipeline must not contain '\(forbidden)' — nothing leaves the machine")
        }
    }

    // MARK: - Comms coverage

    /// The comms stage refuses for procedures without authored data and
    /// generates for covered ones — a generic sheet is never invented,
    /// and the refusal names what is missing.
    func testCommsStageRefusesUncoveredProcedures() throws {
        let covered = Set(PatientComms.coveredProcedureIDs)
        XCTAssertLessThan(covered.count, ProcedureLibrary.all.count,
                          "the library carries procedures beyond those with authored comms — the refusal path is real")
        let uncovered = try XCTUnwrap(
            ProcedureLibrary.all.first { !covered.contains($0.id) },
            "an uncovered library procedure exists")
        let refusal = AgentPipeline.commsGenerateStep.run(
            CommsRequest(procedureID: uncovered.id, language: .en))
        guard case .refused(let sentence) = refusal else {
            return XCTFail("an uncovered procedure must refuse")
        }
        XCTAssertTrue(sentence.contains(uncovered.id),
                      "the refusal names the procedure with no authored data")
        XCTAssertTrue(sentence.contains("refuses"),
                      "the refusal states the doctrine, not an apology")

        let coveredOutcome = AgentPipeline.commsGenerateStep.run(
            CommsRequest(procedureID: "carpal-tunnel-release", language: .en))
        guard case .generated(let pair) = coveredOutcome else {
            return XCTFail("a covered procedure generates its pair")
        }
        XCTAssertEqual(pair.sheet.language, .en)
        XCTAssertEqual(pair.explainer.language, .en)
        XCTAssertFalse(pair.sheet.preOp.isEmpty, "the sheet carries authored content")

        // Through the entry point: a dictation whose procedure has no
        // comms data surfaces the refusal in the derivation.
        let output = AgentPipeline.run(
            input: PipelineInput(dictation: "We performed a brow lift. No complications. Discharged home."))
        XCTAssertEqual(output.parse.procedure?.id, "brow-lift",
                       "fixture sanity: the brow-lift dictation parsed to an uncovered procedure")
        guard case .refused = output.comms else {
            return XCTFail("the pipeline's comms stage must refuse uncovered procedures")
        }
    }

    // MARK: - Restored-state derivations (undo/redo)

    /// A review state restored wholesale (undo/redo, a version restore)
    /// seeds the parse stage and replays byte-exactly — the log records
    /// the seed verbatim, so even undo derivations are honest.
    func testRestoredParseSeedsTheDerivationDeterministically() throws {
        let base = AgentPipeline.run(
            input: PipelineInput(dictation: pipelineBuildableDictation))
        var edited = base.parse
        edited = ScribeEngine.apply(.setDressing("Steri-strips and a bulky dressing."), to: edited)
        edited = ScribeEngine.apply(.setEBL(10), to: edited)

        let seeded = AgentPipeline.run(
            input: PipelineInput(dictation: pipelineBuildableDictation,
                                 restoredParse: edited,
                                 commsLanguage: .es))
        XCTAssertEqual(seeded.parse, edited,
                       "the restored state IS the parse stage's output")
        XCTAssertEqual(seeded.log.steps.first?.stage, .dictationParse,
                       "the seeded derivation still records its parse stage")

        let (replayed, verdict) = AgentPipeline.replay(seeded.log)
        XCTAssertEqual(verdict, .byteIdentical,
                       "a seeded derivation replays byte-exactly")
        XCTAssertEqual(CanonicalJSON.encode(replayed.derivation),
                       CanonicalJSON.encode(seeded.derivation))

        let again = AgentPipeline.run(
            input: PipelineInput(dictation: pipelineBuildableDictation,
                                 restoredParse: edited,
                                 commsLanguage: .es))
        XCTAssertEqual(CanonicalJSON.encode(again.log),
                       CanonicalJSON.encode(seeded.log),
                       "two seeded runs are byte-identical")
    }

    static let __agentPipelineCheckSet = CheckSet(
        suite: "AgentPipelineChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testPipelineRunsFourTypedStagesThroughOneEntryPoint") { try $0.testPipelineRunsFourTypedStagesThroughOneEntryPoint() },
            .init(name: "testReplayReproducesTheDerivationByteExactly") { try $0.testReplayReproducesTheDerivationByteExactly() },
            .init(name: "testReplayLogBytesAreDeterministicAcrossRuns") { try $0.testReplayLogBytesAreDeterministicAcrossRuns() },
            .init(name: "testOverridesAreRecordedAndNeverSilent") { try $0.testOverridesAreRecordedAndNeverSilent() },
            .init(name: "testApprovedCodesOverrideStaysWithinSuggestions") { try $0.testApprovedCodesOverrideStaysWithinSuggestions() },
            .init(name: "testOverrideRefusalsSurfaceNeverGuess") { try $0.testOverrideRefusalsSurfaceNeverGuess() },
            .init(name: "testEveryNoteFieldCarriesDeterministicProvenance") { try $0.testEveryNoteFieldCarriesDeterministicProvenance() },
            .init(name: "testModelSeamIsTypedWithExactlyOneEndpointConformor") { try $0.testModelSeamIsTypedWithExactlyOneEndpointConformor() },
            .init(name: "testDeterministicFloorRunsEndToEndWithZeroModel") { try $0.testDeterministicFloorRunsEndToEndWithZeroModel() },
            .init(name: "testPipelineBringsNoNetwork") { try $0.testPipelineBringsNoNetwork() },
            .init(name: "testCommsStageRefusesUncoveredProcedures") { try $0.testCommsStageRefusesUncoveredProcedures() },
            .init(name: "testRestoredParseSeedsTheDerivationDeterministically") { try $0.testRestoredParseSeedsTheDerivationDeterministically() },
        ])
}

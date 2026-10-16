// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import CryptoKit
import Foundation

// Mission 2.1 — the agent pipeline framework. The four derivation stages
// of a note (dictation parse → structured note → CPT suggestions →
// patient comms) become typed, composable steps that run through ONE
// entry point, `AgentPipeline.run`. Every run records a replay log —
// re-running the recorded derivation reproduces the structured output
// byte-exactly — and every stage's output can be overridden by the
// surgeon through first-class override records that are never silent.
//
// Doctrine, made literal:
// - The pipeline composes the EXISTING deterministic core (ScribeEngine,
//   OpNoteBuilder, CPTAssist, PatientComms); it duplicates no logic.
// - Deterministic floor: the pipeline runs end-to-end with zero model
//   present. The model-assist seam is a TYPE (`ModelAssistProvider`,
//   `FieldProvenance.modelAssisted`) with no conformor and no network —
//   mission 2.2 supplies the endpoint client, 2.3 the augmentation
//   passes. Nothing here opens a network connection of any kind.
// - Refuse, don't guess: a stage that cannot produce a result refuses
//   with a sentence (unmatched procedure, uncovered comms, unbuildable
//   note); an override the core will not stand behind is refused and
//   surfaced, never coerced or dropped silently.
// - The surgeon signs everything: overrides carry who/when/old/new in
//   the replay log; no text enters a note unrecorded.
// - The derivation is pure: no clock, no randomness. Every timestamp in
//   a log is CALLER-SUPPLIED data (the app may read a clock; the core
//   never does), so replay re-derives from stored values only.

// MARK: - Stages and provenance

/// The four derivation stages of a note, in execution order. The order
/// is the product: parsing precedes the note, the note precedes coding,
/// and comms close the derivation.
public enum PipelineStage: String, Codable, Sendable, Equatable, CaseIterable {
    case dictationParse
    case noteBuild
    case codeSuggest
    case commsGenerate
}

/// Every field of the structured note carries its provenance. The
/// distinction is the trust boundary the surgeon reads: did the
/// deterministic core write this value, or did a model assist it?
public enum FieldProvenance: String, Codable, Sendable, Equatable {
    /// Written by the deterministic core (library, parser, builder).
    /// A surgeon OVERRIDE is also labeled here: provenance answers
    /// "model-touched or not", and a human decision is not a model —
    /// its full who/when/old/new trail lives in the override records,
    /// which is a stronger statement than a flag.
    case deterministic
    /// The typed model-assist seam. NOTHING produces this value in this
    /// mission — no conformor to `ModelAssistProvider` exists — and the
    /// check suite pins that. Mission 2.2's endpoint client becomes the
    /// first conformor; 2.3's augmentation passes stamp exactly the
    /// fields they touch.
    case modelAssisted
}

/// The fields of the structured note, one case per `OpNote` field. The
/// enum is the completeness contract: a note's provenance covers every
/// field, present or absent — an omitted field was deterministically
/// omitted, and that is a provenance fact too.
public enum NoteField: String, Codable, Sendable, Equatable, CaseIterable {
    case preopDiagnosis
    case postopDiagnosis
    case procedureName
    case laterality
    case implants
    case ebmL
    case tourniquetMinutes
    case complications
    case dressing
    case disposition
}

/// One field's provenance, as recorded in the structured note.
public struct ProvenanceEntry: Codable, Sendable, Equatable {
    public let field: NoteField
    public let origin: FieldProvenance

    public init(field: NoteField, origin: FieldProvenance) {
        self.field = field
        self.origin = origin
    }
}

/// A structured note with provenance on every field — what mission 2.3
/// quarantines field-by-field and what the surgeon audits when a note
/// is signed.
public struct ProvenancedNote: Codable, Sendable, Equatable {
    public let note: OpNote
    /// One entry per `NoteField`, in `NoteField.allCases` order —
    /// complete by construction, deterministic by order.
    public let provenance: [ProvenanceEntry]

    /// Wrap a deterministic-core note: every field `.deterministic`
    /// (no model exists in this mission — the checks pin it).
    init(note: OpNote) {
        self.note = note
        self.provenance = NoteField.allCases.map {
            ProvenanceEntry(field: $0, origin: .deterministic)
        }
    }

    public init(note: OpNote, provenance: [ProvenanceEntry]) {
        self.note = note
        self.provenance = provenance
    }

    /// Provenance lookup by field.
    public func provenance(for field: NoteField) -> FieldProvenance? {
        provenance.first { $0.field == field }?.origin
    }
}

/// The typed model-assist seam. Mission 2.1 landed it empty; mission
/// 2.2 supplied the transport (`EndpointClient`) without conforming;
/// mission 2.3 gives it its one requirement and its ONE conformor —
/// the endpoint-backed `EndpointModelAssist`, which routes every call
/// through that client (consent-gated, loopback-seam-validated,
/// content-free-audited) and opens no network path of its own. The
/// pipeline itself still takes no provider: derivations stay
/// deterministic, and model assistance happens ONLY in the
/// augmentation layer, which produces quarantined suggestions the
/// surgeon accepts or rejects field-by-field. Accepted suggestions
/// ride THIS machinery — PipelineOverride records with verified old
/// values — and stamp `.modelAssisted` on exactly the accepted fields
/// (the second legitimate writer of that origin, beside the NER link
/// layer; pinned by the seam checks).
public protocol ModelAssistProvider: Sendable {
    /// One pass's ask, through the transport. The provider answers with
    /// the assistant's raw content; interpreting it defensively is the
    /// augmentation layer's job — the provider is transport only.
    func assist(_ request: ModelAssistRequest) async -> Result<ModelAssistAnswer, EndpointCallError>
}

// MARK: - Step inputs and outputs

/// Everything the dictation-parse stage consumes: the raw dictation,
/// the review-screen edits applied in order (attempted AND rejected —
/// the engine's refusals are part of the derivation), optionally a
/// review state restored wholesale (undo/redo, a version restore) that
/// becomes the fold's starting point instead of a fresh parse, and —
/// mission 3.1 — optionally the practice's active custom procedures.
/// Customs ride INSIDE the recorded input so a derivation that used
/// them replays byte-exactly, while recordings from before 3.1 decode
/// unchanged (`customProcedures` absent means the standard catalog).
public struct ParseStageInput: Codable, Sendable, Equatable {
    public let dictation: String
    public let edits: [ScribeEdit]
    public let restoredParse: ScribeParse?
    public let customProcedures: [SurgicalProcedure]?

    public init(dictation: String, edits: [ScribeEdit],
                restoredParse: ScribeParse? = nil,
                customProcedures: [SurgicalProcedure]? = nil) {
        self.dictation = dictation
        self.edits = edits
        self.restoredParse = restoredParse
        self.customProcedures = customProcedures
    }

    /// The catalog this derivation resolves procedures against:
    /// built-ins plus the recorded customs, or built-ins alone.
    var catalog: ProcedureCatalog {
        customProcedures.map { ProcedureCatalog(customProcedures: $0) } ?? .standard
    }
}

/// The note-build outcome: a provenanced note, or the core's refusal
/// verbatim (an unbuildable note is a surfaced refusal, never a
/// partially-guessed note).
public enum NoteOutcome: Codable, Sendable, Equatable {
    case built(ProvenancedNote)
    case refused(String)
}

/// The code-suggest step's output: advisory suggestions plus the
/// refusals the coding pass surfaced (component-coded procedures,
/// missing laterality).
public struct CodingOutcome: Codable, Sendable, Equatable {
    public let suggestions: [CPTSuggestion]
    public let refusals: [String]

    public init(suggestions: [CPTSuggestion], refusals: [String]) {
        self.suggestions = suggestions
        self.refusals = refusals
    }
}

/// What the comms stage generates for one procedure: the instruction
/// sheet and the consent explainer, same language, same tables.
public struct CommsPair: Codable, Sendable, Equatable {
    public let sheet: InstructionSheet
    public let explainer: ConsentExplainer

    public init(sheet: InstructionSheet, explainer: ConsentExplainer) {
        self.sheet = sheet
        self.explainer = explainer
    }
}

/// The comms stage's outcome: the generated pair, or the authored-data
/// refusal verbatim — a procedure without comms data never gets a
/// generic sheet.
public enum CommsOutcome: Codable, Sendable, Equatable {
    case generated(CommsPair)
    case refused(String)
}

/// The comms stage's declared input.
public struct CommsRequest: Codable, Sendable, Equatable {
    public let procedureID: String
    public let language: CommsLanguage

    public init(procedureID: String, language: CommsLanguage) {
        self.procedureID = procedureID
        self.language = language
    }
}

// MARK: - The typed step

/// One typed pipeline step: a declared input type, a declared output
/// type, the stage it belongs to, and the pure transform. Steps
/// compose only through matching types — the compiler refuses a
/// mis-threaded chain, and every step stays independently runnable,
/// recordable, and replayable.
public struct PipelineStep<Input, Output> {
    public let stage: PipelineStage
    public let label: String
    public let run: (Input) -> Output

    public init(stage: PipelineStage, label: String, run: @escaping (Input) -> Output) {
        self.stage = stage
        self.label = label
        self.run = run
    }
}

// MARK: - Overrides

/// The old/new values an override can carry — one shape per overridable
/// step output, so the record stays typed rather than stringly.
public enum OverridePayload: Codable, Sendable, Equatable {
    /// A free-text note field and its rendered value (the noteBuild
    /// step). Overridable fields: the five free-text sections plus
    /// laterality; identity and numeric fields refuse at this seam.
    case noteField(NoteField, String)
    /// The codeSuggest step's suggestion list — the surgeon approves a
    /// subset; the approved list is what the derivation carries.
    case cptSuggestions([CPTSuggestion])
}

/// One surgeon decision replacing a pipeline step's output. First-class
/// and never silent: the record carries the stage overridden, the value
/// the step produced (`oldValue` — verified against the step's actual
/// output; a stale record is refused), the value the surgeon stood
/// behind (`newValue`), who decided, and when. `at` is caller-supplied
/// data — the pipeline never reads a clock — so replay re-applies
/// overrides from the recorded instants, byte-exactly.
public struct PipelineOverride: Codable, Sendable, Equatable {
    public let stage: PipelineStage
    public let oldValue: OverridePayload
    public let newValue: OverridePayload
    public let surgeon: String
    public let at: Date

    public init(stage: PipelineStage,
                oldValue: OverridePayload,
                newValue: OverridePayload,
                surgeon: String,
                at: Date) {
        self.stage = stage
        self.oldValue = oldValue
        self.newValue = newValue
        self.surgeon = surgeon
        self.at = at
    }
}

// MARK: - The replay log

/// One recorded step execution: the stage, the step's label, and the
/// canonical JSON bytes of its typed input and output. The bytes ARE
/// the evidence replay compares; the digests make divergence reports
/// point at the exact record.
public struct PipelineStepRecord: Codable, Sendable, Equatable {
    public let stage: PipelineStage
    public let label: String
    public let input: String
    public let output: String

    public var inputDigest: String { CanonicalJSON.digest(of: input) }
    public var outputDigest: String { CanonicalJSON.digest(of: output) }
}

/// The structured output of a whole derivation — what replay must
/// reproduce byte-exactly: the parse, the (possibly overridden) note
/// with its provenance, the coding pass, the approved codes, the comms,
/// and every surfaced refusal.
public struct PipelineDerivation: Codable, Sendable, Equatable {
    public let parse: ScribeParse
    public let note: NoteOutcome
    public let coding: CodingOutcome
    public let approvedCodes: [CPTSuggestion]
    public let comms: CommsOutcome
    public let refusals: [String]
}

/// The recorded, replayable derivation of a note. Deterministic-core
/// only: identical inputs (including identical caller-supplied
/// override instants) yield byte-identical logs, and `AgentPipeline
/// .replay` re-runs the recorded derivation and proves it.
public struct ReplayLog: Codable, Sendable, Equatable {
    /// Everything the derivation needs to re-run: dictation, edits,
    /// a restored parse if one seeded the fold, comms language.
    public let input: PipelineInput
    /// The four step records, in execution order.
    public let steps: [PipelineStepRecord]
    /// The overrides applied, in application order (who/when/old/new).
    public let overrides: [PipelineOverride]
    /// The final structured output — replay's byte-exact target.
    public let derivation: PipelineDerivation
}

// MARK: - Input and output

/// The pipeline's single input: everything a derivation consumes.
/// Mission 3.1: `customProcedures` carries the practice's active
/// customs when a derivation ran with them — part of the recorded
/// input, so replay re-derives from the exact catalog. Absent (nil)
/// means the standard built-ins-only catalog; pre-3.1 recordings
/// decode unchanged and behave identically.
public struct PipelineInput: Codable, Sendable, Equatable {
    public let dictation: String
    public let edits: [ScribeEdit]
    public let restoredParse: ScribeParse?
    public let commsLanguage: CommsLanguage
    public let customProcedures: [SurgicalProcedure]?

    public init(dictation: String,
                edits: [ScribeEdit] = [],
                restoredParse: ScribeParse? = nil,
                commsLanguage: CommsLanguage = .en,
                customProcedures: [SurgicalProcedure]? = nil) {
        self.dictation = dictation
        self.edits = edits
        self.restoredParse = restoredParse
        self.commsLanguage = commsLanguage
        self.customProcedures = customProcedures
    }

    var parseStageInput: ParseStageInput {
        ParseStageInput(dictation: dictation, edits: edits,
                        restoredParse: restoredParse,
                        customProcedures: customProcedures)
    }
}

/// One pipeline run's complete result: the structured derivation (with
/// its per-field provenance and approved codes), every surfaced
/// refusal, and the replay log that reproduces all of it.
public struct PipelineOutput: Sendable, Equatable {
    public let derivation: PipelineDerivation
    public let log: ReplayLog

    /// The parse stage's output.
    public var parse: ScribeParse { derivation.parse }
    /// The note stage's outcome (possibly overridden by the surgeon).
    public var note: NoteOutcome { derivation.note }
    /// The code-suggest stage's output (advisory suggestions).
    public var coding: CodingOutcome { derivation.coding }
    /// The codes the surgeon stands behind (override or empty).
    public var approvedCodes: [CPTSuggestion] { derivation.approvedCodes }
    /// The comms stage's outcome.
    public var comms: CommsOutcome { derivation.comms }
    /// Refusals surfaced by the pipeline itself (refused overrides).
    public var refusals: [String] { derivation.refusals }

    /// The note as the surgeon signs it — the rendered plain text, or
    /// nil when the note refused (the refusal rides `note`).
    public var notePlainText: String? {
        guard case .built(let provenanced) = note else { return nil }
        return provenanced.note.renderedPlainText()
    }
}

// MARK: - Canonical serialization

/// Deterministic JSON for the replay log: sorted keys, ISO-8601 UTC
/// timestamps (the log's time resolution is the second — two overrides
/// in one second remain distinct in-memory records, applied in order,
/// and encode identically), SHA-256 digests over the canonical bytes.
enum CanonicalJSON {
    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    static func encode<T: Encodable>(_ value: T) -> String {
        guard let data = try? encoder.encode(value) else {
            // Every logged type is synthesized-Codable over String,
            // Int, arrays, and Date — encoding cannot fail; a failure
            // here is a programming error that must stop the line, not
            // a condition to log around.
            preconditionFailure("canonical JSON encoding failed for \(type(of: value))")
        }
        return String(decoding: data, as: UTF8.self)
    }

    static func digest(of text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - The pipeline

/// The agent pipeline: four typed derivation steps, one entry point,
/// a replay log, first-class overrides, per-field provenance.
public enum AgentPipeline {

    /// Stage 1 — dictation parse. Composes the engine exactly as the
    /// review screen does: a fresh parse (or a restored review state)
    /// with the recorded edits folded in order, refusals included.
    public static let dictationParseStep = PipelineStep<ParseStageInput, ScribeParse>(
        stage: .dictationParse,
        label: "dictation-parse") { input in
        var parse = input.restoredParse ?? ScribeEngine.begin(dictation: input.dictation, catalog: input.catalog)
        for edit in input.edits {
            parse = ScribeEngine.apply(edit, to: parse, catalog: input.catalog)
        }
        return parse
    }

    /// Stage 2 — structured note. The engine builds or refuses; a
    /// built note carries provenance on every field.
    public static let noteBuildStep = PipelineStep<ScribeParse, NoteOutcome>(
        stage: .noteBuild,
        label: "note-build") { parse in
        switch ScribeEngine.note(from: parse) {
        case .success(let note): return .built(ProvenancedNote(note: note))
        case .failure(let refusal): return .refused(refusal)
        }
    }

    /// Stage 3 — CPT suggestions. Advisory: the surgeon approves every
    /// code (the approval is the step's override record).
    public static let codeSuggestStep = PipelineStep<ScribeParse, CodingOutcome>(
        stage: .codeSuggest,
        label: "code-suggest") { parse in
        let result = ScribeEngine.coding(from: parse)
        return CodingOutcome(suggestions: result.suggestions, refusals: result.refusals)
    }

    /// Stage 4 — patient comms. The authored tables only: an uncovered
    /// procedure refuses, never a generic sheet.
    public static let commsGenerateStep = PipelineStep<CommsRequest, CommsOutcome>(
        stage: .commsGenerate,
        label: "comms-generate") { request in
        switch PatientComms.instructionSheet(procedureID: request.procedureID, language: request.language) {
        case .success(let sheet):
            switch PatientComms.consentExplainer(procedureID: request.procedureID, language: request.language) {
            case .success(let explainer):
                return .generated(CommsPair(sheet: sheet, explainer: explainer))
            case .failure(let refusal):
                return .refused(refusal)
            }
        case .failure(let refusal):
            return .refused(refusal)
        }
    }

    /// The refusal the comms stage answers when no procedure is in the
    /// derivation yet — surfaced, never guessed around. Mirrors the
    /// coding pass's wait-on-a-procedure sentence. Mission 3.1: the
    /// count reflects the derivation's own catalog (built-ins plus
    /// active customs); the default `.standard` is byte-identical to
    /// the pre-3.1 sentence.
    public static func commsRefusalWithoutProcedure(catalog: ProcedureCatalog = .standard) -> String {
        "Patient comms wait on a procedure. Choose one from the \(catalog.available.count) library procedures in the procedure picker on the review screen."
    }

    // MARK: The single entry point

    /// Run the whole derivation through the four typed steps and record
    /// everything. Overrides are applied after their stage runs, are
    /// verified against the stage's actual output, and are recorded in
    /// the log; an override the core refuses is surfaced in
    /// `refusals` and changes nothing. No clock, no randomness, no
    /// network — the deterministic floor is the whole pipeline.
    public static func run(input: PipelineInput,
                           overrides: [PipelineOverride] = []) -> PipelineOutput {
        var records: [PipelineStepRecord] = []
        var surfaced: [String] = []
        var appliedOverrides: [PipelineOverride] = []

        // Stage 1 — parse (dictation + edits, or a restored seed).
        let parseInput = input.parseStageInput
        let parse = record(dictationParseStep, input: parseInput, into: &records)

        // Stage 2 — the note, then any note-field overrides.
        let builtNote = record(noteBuildStep, input: parse, into: &records)
        let note: NoteOutcome
        switch builtNote {
        case .refused(let refusal):
            note = .refused(refusal)
        case .built(var provenanced):
            for override in overrides where override.stage == .noteBuild {
                switch applyNoteOverride(override, to: &provenanced) {
                case .applied:
                    appliedOverrides.append(override)
                case .refused(let why):
                    surfaced.append(why)
                }
            }
            note = .built(provenanced)
        }

        // Stage 3 — coding, then the approval override.
        let coding = record(codeSuggestStep, input: parse, into: &records)
        var approvedCodes: [CPTSuggestion] = []
        for override in overrides where override.stage == .codeSuggest {
            switch applyApprovalOverride(override, stepOutput: coding) {
            case .applied(let approved):
                approvedCodes = approved
                appliedOverrides.append(override)
            case .refused(let why):
                surfaced.append(why)
            }
        }

        // Stages the pipeline does not override at this seam refuse
        // loudly (never silently ignored).
        for override in overrides
        where override.stage == .dictationParse || override.stage == .commsGenerate {
            surfaced.append(
                "Override refused: the \(override.stage.rawValue) stage is not overridable at the pipeline seam. " +
                (override.stage == .dictationParse
                 ? "Change the review state through the review screen — the parse step records every edit."
                 : "Patient comms are authored tables; a sheet cannot be overridden into existence."))
        }

        // Stage 4 — comms, for the derivation's procedure and language.
        let comms: CommsOutcome
        if let procedure = parse.procedure {
            let request = CommsRequest(procedureID: procedure.id, language: input.commsLanguage)
            comms = record(commsGenerateStep, input: request, into: &records)
        } else {
            // No procedure yet: the stage runs and refuses, so the log
            // always carries all four records and replay compares four.
            let request = CommsRequest(procedureID: "", language: input.commsLanguage)
            let refusal = commsRefusalWithoutProcedure(catalog: parseInput.catalog)
            comms = .refused(refusal)
            records.append(PipelineStepRecord(
                stage: commsGenerateStep.stage,
                label: commsGenerateStep.label,
                input: CanonicalJSON.encode(request),
                output: CanonicalJSON.encode(comms)))
        }

        let derivation = PipelineDerivation(
            parse: parse,
            note: note,
            coding: coding,
            approvedCodes: approvedCodes,
            comms: comms,
            refusals: surfaced)
        let log = ReplayLog(
            input: input,
            steps: records,
            overrides: appliedOverrides,
            derivation: derivation)
        return PipelineOutput(derivation: derivation, log: log)
    }

    /// What replay found when it re-ran a recorded derivation.
    public enum ReplayVerdict: Sendable, Equatable {
        /// Every step re-derived the same canonical bytes and the
        /// final structured output is byte-identical.
        case byteIdentical
        /// The named stage re-derived different bytes than the log
        /// records (expected = recorded, actual = re-derived).
        case diverged(stage: PipelineStage, expected: String, actual: String)
    }

    /// Replay a recorded derivation: re-run every step from the log's
    /// recorded input, re-apply the recorded overrides, and compare
    /// byte-for-byte. A log that cannot be replayed is a derivation
    /// that was never honestly recorded.
    public static func replay(_ log: ReplayLog) -> (output: PipelineOutput, verdict: ReplayVerdict) {
        let rerun = run(input: log.input, overrides: log.overrides)
        guard log.steps.count == rerun.log.steps.count else {
            return (rerun, .diverged(
                stage: .dictationParse,
                expected: "\(log.steps.count) recorded steps",
                actual: "\(rerun.log.steps.count) re-derived steps"))
        }
        for (recorded, redone) in zip(log.steps, rerun.log.steps) where recorded != redone {
            return (rerun, .diverged(
                stage: recorded.stage,
                expected: recorded.output,
                actual: redone.output))
        }
        guard CanonicalJSON.encode(log.derivation) == CanonicalJSON.encode(rerun.log.derivation) else {
            return (rerun, .diverged(
                stage: .noteBuild,
                expected: CanonicalJSON.encode(log.derivation),
                actual: CanonicalJSON.encode(rerun.log.derivation)))
        }
        return (rerun, .byteIdentical)
    }

    // MARK: - Step recording

    /// Run one typed step and record its typed input and output as
    /// canonical bytes. The generic constraints ARE the type
    /// declarations: only Codable-in/Codable-out steps can be logged,
    /// so every stage's evidence is replayable by construction.
    private static func record<Input: Codable, Output: Codable>(
        _ step: PipelineStep<Input, Output>,
        input: Input,
        into records: inout [PipelineStepRecord]) -> Output {
        let output = step.run(input)
        records.append(PipelineStepRecord(
            stage: step.stage,
            label: step.label,
            input: CanonicalJSON.encode(input),
            output: CanonicalJSON.encode(output)))
        return output
    }

    // MARK: - Override application (refuse, don't guess)

    private enum OverrideResult {
        case applied
        case refused(String)
    }

    private enum ApprovalOverrideResult {
        case applied([CPTSuggestion])
        case refused(String)
    }

    /// The note fields overridable at this seam: free-text sections the
    /// surgeon may reword, plus laterality (valid sides only). Identity
    /// and numeric fields refuse — a renamed procedure must come from
    /// the library through the review screen, and numbers change as
    /// dictated facts, not free text. Internal (not private) since
    /// mission 2.3: the augmentation layer proposes ONLY these fields,
    /// through the same set the override seam enforces — one truth,
    /// never a forked copy.
    static let overridableNoteFields: Set<NoteField> = [
        .preopDiagnosis, .postopDiagnosis, .complications, .dressing, .disposition, .laterality,
    ]

    private static func applyNoteOverride(_ override: PipelineOverride,
                                          to note: inout ProvenancedNote) -> OverrideResult {
        guard case .noteField(let field, let newText) = override.newValue,
              case .noteField(let recordedField, let recordedOld) = override.oldValue,
              field == recordedField else {
            return .refused("Override refused: a note-field override must carry the same field in its old and new values. The override by \(override.surgeon) was not applied.")
        }
        guard overridableNoteFields.contains(field) else {
            return .refused("Override refused: '\(field.rawValue)' is not overridable at the pipeline seam — identity and numeric fields change through the review screen, not free text. The override was not applied.")
        }
        let current = renderedFieldValue(field, of: note.note)
        guard normalizedOverrideText(recordedOld, for: field) == normalizedOverrideText(current, for: field) else {
            return .refused("Override refused: the override's recorded old value does not match what the note-build step produced for '\(field.rawValue)'. An override record must quote the step's actual output — a stale record is a false provenance trail. The override was not applied.")
        }
        guard let replaced = replacing(field, with: newText, in: note.note) else {
            return .refused("Override refused: '\(newText)' is not a valid laterality. Set Left, Right, or Bilateral — the note never guesses a side. The override was not applied.")
        }
        note = ProvenancedNote(note: replaced, provenance: note.provenance)
        return .applied
    }

    /// The approval override: the surgeon's approved list must quote
    /// the step's suggestions as its old value and stay within them —
    /// an approval can never invent a code the core did not suggest.
    private static func applyApprovalOverride(_ override: PipelineOverride,
                                              stepOutput coding: CodingOutcome) -> ApprovalOverrideResult {
        guard case .cptSuggestions(let approved) = override.newValue,
              case .cptSuggestions(let produced) = override.oldValue else {
            return .refused("Override refused: a code-approval override must carry CPT suggestion lists in its old and new values. The override was not applied.")
        }
        guard produced == coding.suggestions else {
            return .refused("Override refused: the override's recorded old value does not match the code-suggest step's suggestions. Re-review the current suggestions and approve against them. The override was not applied.")
        }
        guard approved.allSatisfy(coding.suggestions.contains) else {
            return .refused("Override refused: the approved list contains a code the code-suggest step did not suggest. An approval selects from what the core stands behind — it never invents. The override was not applied.")
        }
        return .applied(approved)
    }

    /// Rendered value of a note field, for old-value verification.
    /// Internal (not private) since mission 2.3: the augmentation layer
    /// quotes the SAME rendering when building suggestion diffs — the
    /// note's own value is the ground truth a suggestion quotes, never
    /// a value the model supplies.
    static func renderedFieldValue(_ field: NoteField, of note: OpNote) -> String {
        switch field {
        case .preopDiagnosis: return note.preopDiagnosis
        case .postopDiagnosis: return note.postopDiagnosis
        case .procedureName: return note.procedureName
        case .laterality: return note.laterality
        case .implants: return note.implants.map { "\($0)" } ?? ""
        case .ebmL: return note.ebmL.map(String.init) ?? ""
        case .tourniquetMinutes: return note.tourniquetMinutes.map(String.init) ?? ""
        case .complications: return note.complications
        case .dressing: return note.dressing
        case .disposition: return note.disposition
        }
    }

    /// Laterality compares normalized (case-insensitive); free text
    /// compares verbatim — an override quotes what the surgeon saw.
    private static func normalizedOverrideText(_ text: String, for field: NoteField) -> String {
        field == .laterality
            ? text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            : text
    }

    /// Replace one overridable field, or nil for an invalid laterality
    /// (the only value with a constrained vocabulary).
    private static func replacing(_ field: NoteField, with text: String, in note: OpNote) -> OpNote? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch field {
        case .preopDiagnosis:
            return OpNote(preopDiagnosis: value, postopDiagnosis: note.postopDiagnosis,
                          procedureName: note.procedureName, laterality: note.laterality,
                          implants: note.implants, ebmL: note.ebmL,
                          tourniquetMinutes: note.tourniquetMinutes,
                          complications: note.complications, dressing: note.dressing,
                          disposition: note.disposition)
        case .postopDiagnosis:
            return OpNote(preopDiagnosis: note.preopDiagnosis, postopDiagnosis: value,
                          procedureName: note.procedureName, laterality: note.laterality,
                          implants: note.implants, ebmL: note.ebmL,
                          tourniquetMinutes: note.tourniquetMinutes,
                          complications: note.complications, dressing: note.dressing,
                          disposition: note.disposition)
        case .laterality:
            let lowered = value.lowercased()
            guard ["left", "right", "bilateral"].contains(lowered) else { return nil }
            return OpNote(preopDiagnosis: note.preopDiagnosis, postopDiagnosis: note.postopDiagnosis,
                          procedureName: note.procedureName, laterality: lowered.capitalized,
                          implants: note.implants, ebmL: note.ebmL,
                          tourniquetMinutes: note.tourniquetMinutes,
                          complications: note.complications, dressing: note.dressing,
                          disposition: note.disposition)
        case .complications:
            return OpNote(preopDiagnosis: note.preopDiagnosis, postopDiagnosis: note.postopDiagnosis,
                          procedureName: note.procedureName, laterality: note.laterality,
                          implants: note.implants, ebmL: note.ebmL,
                          tourniquetMinutes: note.tourniquetMinutes,
                          complications: value, dressing: note.dressing,
                          disposition: note.disposition)
        case .dressing:
            return OpNote(preopDiagnosis: note.preopDiagnosis, postopDiagnosis: note.postopDiagnosis,
                          procedureName: note.procedureName, laterality: note.laterality,
                          implants: note.implants, ebmL: note.ebmL,
                          tourniquetMinutes: note.tourniquetMinutes,
                          complications: note.complications, dressing: value,
                          disposition: note.disposition)
        case .disposition:
            return OpNote(preopDiagnosis: note.preopDiagnosis, postopDiagnosis: note.postopDiagnosis,
                          procedureName: note.procedureName, laterality: note.laterality,
                          implants: note.implants, ebmL: note.ebmL,
                          tourniquetMinutes: note.tourniquetMinutes,
                          complications: note.complications, dressing: note.dressing,
                          disposition: value)
        case .procedureName, .implants, .ebmL, .tourniquetMinutes:
            // Unreachable: refused before by overridableNoteFields.
            return note
        }
    }
}

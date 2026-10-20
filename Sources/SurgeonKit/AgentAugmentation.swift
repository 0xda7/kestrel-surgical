// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

// Mission 2.3 — the augmentation passes: where a local model finally
// touches the note, quarantined every step. Four typed passes compose
// AROUND the agent pipeline (never inside it): each consumes a
// derivation's current state, asks the model through the ONE
// ModelAssistProvider conformor, and emits SUGGESTIONS ONLY —
// structured diffs against the note's current field values. Nothing
// here writes a note, a fragment, or a pipeline input.
//
// Doctrine, made literal:
// - SUGGESTION-ONLY, ALWAYS. A pass's output is `FieldSuggestion`
//   display data. The ONLY path from suggestion to note is the
//   surgeon's acceptance, which rides mission 2.1's EXISTING override
//   machinery (`PipelineOverride`, old value verified against the
//   note-build step's actual output) — the same `applyNoteOverride`
//   seam a hand edit answers to. No second machinery exists.
// - THE NOTE IS THE GROUND TRUTH. The model proposes field/value/why;
//   the CURRENT value a suggestion quotes comes from the note itself
//   (the pipeline's own rendering), never from the model.
// - REFUSE, DON'T GUESS. Malformed JSON, refusal shapes, timeouts,
//   dead engines, and payloads containing ANY entry Kestrel cannot
//   stand behind degrade to "no suggestion" plus an honest sentence —
//   the whole payload is discarded, never partially salvaged.
// - CONSENT + AUDIT + LOOPBACK, BY CONSTRUCTION. The only provider is
//   `EndpointModelAssist`, which routes every call through mission
//   2.2's `EndpointClient`: no recorded consent → no socket; every
//   attempt commits a content-free audit entry; every URL validates
//   through the loopback-only seam.
// - THE DETERMINISTIC FLOOR. `provider: nil`, a dead engine, or a
//   refusing model changes NOTHING about any derivation — the report
//   is advisory data the review surface shows, and the pipeline runs
//   byte-identically without it.
// - NO CLOCK IN THE CORE LAYER. `AugmentationAcceptance` records take
//   caller-supplied instants (the app passes now; checks pass fixed
//   instants), matching the replay-log doctrine.
//
// `.modelAssisted` provenance: acceptance is the ONLY event that
// stamps it here — the second legitimate production writer of that
// origin, beside the NER link layer (mission 2.6), pinned by the seam
// checks in AgentPipelineChecks and AgentOutputChecks.

// MARK: - The seam's wire vocabulary

/// One pass's ask through the model-assist seam. The prompt is
/// composed by the pass (fixed templates + the derivation's current
/// values); the content travels ONLY to the loopback endpoint the
/// client's seam validated, consent-gated, audited content-free.
public struct ModelAssistRequest: Sendable, Equatable {
    /// The pass asking — audit-relevant context the provider may carry.
    public let pass: AugmentationPassKind
    /// The composed prompt (system contract rides the provider, not
    /// the per-pass request).
    public let prompt: String

    public init(pass: AugmentationPassKind, prompt: String) {
        self.pass = pass
        self.prompt = prompt
    }
}

/// The provider's raw answer: the assistant's message content,
/// unparsed. Interpreting (and refusing) it is the augmentation
/// layer's job — the provider is transport only.
public struct ModelAssistAnswer: Sendable, Equatable {
    public let content: String

    public init(content: String) {
        self.content = content
    }
}

// MARK: - The pass vocabulary

/// The four augmentation passes, in canonical order. Each is a typed
/// step in the pipeline vocabulary — declared input (the derivation
/// context), declared output (suggestions for its allowed fields), a
/// label, and a pure prompt composer; the network half is the ONE
/// provider, never the pass.
public enum AugmentationPassKind: String, Codable, Sendable, Equatable, CaseIterable {
    /// (a) Field-extraction assist: propose values the dictation
    /// supports for fields the deterministic parser left empty or
    /// "Not documented".
    case fieldExtraction
    /// (b) Discrepancy check: the dictation versus the note — propose
    /// corrections ONLY where a note value contradicts the dictation.
    case discrepancyCheck
    /// (c) Missing-field prompting: name what is missing; propose the
    /// dictation-supported value where one exists.
    case missingFieldPrompt
    /// (d) Prose polish: cleaner clinical rewrites of the free-text
    /// fields, every clinical fact kept identical.
    case prosePolish
}

/// The fields each pass may propose — the same set the 2.1 override
/// seam enforces (`AgentPipeline.overridableNoteFields`), narrowed for
/// prose polish (laterality is a constrained vocabulary, not prose).
/// A proposal outside the pass's set refuses the whole payload.
extension AugmentationPassKind {
    public var allowedFields: Set<NoteField> {
        switch self {
        case .fieldExtraction, .discrepancyCheck, .missingFieldPrompt:
            return AgentPipeline.overridableNoteFields
        case .prosePolish:
            return [.preopDiagnosis, .postopDiagnosis, .complications, .dressing, .disposition]
        }
    }

    /// The typed step's label, in the pipeline's label discipline.
    public var label: String {
        switch self {
        case .fieldExtraction: return "field-extraction-assist"
        case .discrepancyCheck: return "discrepancy-check"
        case .missingFieldPrompt: return "missing-field-prompt"
        case .prosePolish: return "prose-polish"
        }
    }
}

/// One quarantined suggestion: a structured diff against ONE field's
/// current value. `currentValue` is the note's own rendering (ground
/// truth by construction); `proposedValue` and `rationale` are the
/// model's proposal, offered for the surgeon's field-by-field
/// decision. Nothing anywhere applies it but acceptance.
public struct FieldSuggestion: Sendable, Equatable, Identifiable {
    /// Stable identity: the pass and the field — one suggestion per
    /// pass/field pair (duplicates refuse the payload).
    public let id: String
    public let pass: AugmentationPassKind
    public let field: NoteField
    /// The field's current value, verbatim from the note.
    public let currentValue: String
    /// The model's proposed replacement (offered, never applied).
    public let proposedValue: String
    /// The pass's one-sentence rationale for the proposal.
    public let rationale: String

    init(pass: AugmentationPassKind, field: NoteField,
         currentValue: String, proposedValue: String, rationale: String) {
        self.id = "\(pass.rawValue):\(field.rawValue)"
        self.pass = pass
        self.field = field
        self.currentValue = currentValue
        self.proposedValue = proposedValue
        self.rationale = rationale
    }
}

// MARK: - The report

/// One pass's outcome — its suggestions, or the ONE honest sentence
/// that explains their absence. Exactly one of the two is non-empty:
/// that xor is the refusal ledger, check-pinned.
public struct PassOutcome: Sendable, Equatable {
    public let pass: AugmentationPassKind
    public let suggestions: [FieldSuggestion]
    public let notice: String?
    /// The model's raw answer, verbatim — diagnostic data for the
    /// operator's troubleshooting, riding beside the verdict, never
    /// substituting it. nil when no answer existed (dead engine,
    /// refused consent, timeout).
    public let rawAnswer: String?

    init(pass: AugmentationPassKind,
         suggestions: [FieldSuggestion] = [],
         notice: String? = nil,
         rawAnswer: String? = nil) {
        self.pass = pass
        self.suggestions = suggestions
        self.notice = notice
        self.rawAnswer = rawAnswer
    }
}

/// What the four passes produced for one derivation state, in
/// canonical pass order — advisory data for the review surface and
/// the G5 gate, nothing more.
public struct AugmentationReport: Sendable, Equatable {
    /// One outcome per pass, in `AugmentationPassKind.allCases` order.
    public let outcomes: [PassOutcome]

    public init(outcomes: [PassOutcome]) {
        self.outcomes = outcomes
    }

    public var suggestions: [FieldSuggestion] {
        outcomes.flatMap(\.suggestions)
    }

    /// The honest sentences, in pass order (dead engine, consent
    /// refusal, malformed payload, refusal, clean empty — each its own
    /// sentence, each attributable to its pass through `outcomes`).
    public var notices: [String] {
        outcomes.compactMap(\.notice)
    }
}

// MARK: - The derivation context a pass reads

/// Everything a pass may read: the dictation verbatim and the note the
/// deterministic core built (with its provenance). The context is
/// immutable data — passes cannot mutate a derivation in flight.
public struct AugmentationContext: Sendable, Equatable {
    public let dictation: String
    public let note: ProvenancedNote

    public init(dictation: String, note: ProvenancedNote) {
        self.dictation = dictation
        self.note = note
    }
}

// MARK: - The passes (prompt composers)

/// The four typed augmentation passes and their single runner.
public enum AgentAugmentation {

    /// The system sentence every pass rides — the JSON contract the
    /// defensive parser holds the model to. Fixed English, pinned by
    /// the checks: it is wire data, not chrome.
    public static let systemSentence =
        "You assist a surgical note on a surgeon's own computer. Answer with ONE JSON object and nothing else — no prose, no markdown. To propose edits: {\"suggestions\":[{\"field\":\"<field name>\",\"value\":\"<proposed value>\",\"why\":\"<one short sentence>\"}]}. To decline: {\"refusal\":\"<one short sentence>\"}. Propose only the fields the task lists. Never invent clinical facts the dictation does not contain; never change clinical meaning."


    /// Wave-2 review (F5) — the acceptance-seam caps on model-proposed
    /// text. A value or reason that breaches its cap (or carries
    /// control/invisible-formatting scalars) refuses the whole payload,
    /// exactly like any other malformed entry: refuse, don't truncate.
    /// A clinical sentence is meters, not kilometers; anything past
    /// these caps is a hostile or broken endpoint, not a proposal.
    public static let maxProposedValueLength = 2_000
    public static let maxProposedRationaleLength = 500

    /// True when the text carries a scalar outside the proposal
    /// vocabulary: anything in the Unicode control (C0/C1) or format
    /// (Cf) classes — NUL, bidi overrides, zero-width spaces — except
    /// the two whitespace scalars a clinical sentence legitimately
    /// uses: newline and tab.
    static func carriesForbiddenScalars(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            if scalar == "\n" || scalar == "\t" { return false }
            let category = scalar.properties.generalCategory
            return category == .control || category == .format
        }
    }
    /// (a) Field-extraction assist.
    public static func fieldExtractionPrompt(_ context: AugmentationContext) -> String {
        passPrompt("For the listed fields whose current value is empty or \"Not documented\", propose the value the dictation supports. If no listed field has dictation support, answer with a refusal naming what is missing.",
                   fields: AugmentationPassKind.fieldExtraction.allowedFields, context: context)
    }

    /// (b) Discrepancy check (dictation vs note).
    public static func discrepancyPrompt(_ context: AugmentationContext) -> String {
        passPrompt("Compare each listed field's current value against the dictation. Propose a corrected value ONLY where the current value contradicts what the dictation says. If every listed value matches the dictation, answer with a refusal saying the note matches the dictation.",
                   fields: AugmentationPassKind.discrepancyCheck.allowedFields, context: context)
    }

    /// (c) Missing-field prompting.
    public static func missingFieldPrompt(_ context: AugmentationContext) -> String {
        passPrompt("Identify the listed fields whose current value is empty or \"Not documented\". Propose the value the dictation supports for each one. If the dictation is also silent on every missing field, answer with a refusal naming the missing fields so the surgeon can dictate them.",
                   fields: AugmentationPassKind.missingFieldPrompt.allowedFields, context: context)
    }

    /// (d) Prose polish.
    public static func prosePolishPrompt(_ context: AugmentationContext) -> String {
        passPrompt("Propose a cleaner clinical rewrite for the listed free-text fields. Keep every clinical fact identical; change only wording, capitalization, and abbreviation style. If the fields are already clean, answer with a refusal saying so.",
                   fields: AugmentationPassKind.prosePolish.allowedFields, context: context)
    }

    /// The typed passes, canonical order: kind + label + the pure
    /// prompt composer. The transform's output type is the prompt
    /// string; the runner owns the (async) provider call and the
    /// defensive parse, so no pass can invent its own transport.
    public static let passes: [(kind: AugmentationPassKind,
                                label: String,
                                makePrompt: (AugmentationContext) -> String)] = [
        (kind: .fieldExtraction, label: AugmentationPassKind.fieldExtraction.label,
         makePrompt: fieldExtractionPrompt),
        (kind: .discrepancyCheck, label: AugmentationPassKind.discrepancyCheck.label,
         makePrompt: discrepancyPrompt),
        (kind: .missingFieldPrompt, label: AugmentationPassKind.missingFieldPrompt.label,
         makePrompt: missingFieldPrompt),
        (kind: .prosePolish, label: AugmentationPassKind.prosePolish.label,
         makePrompt: prosePolishPrompt),
    ]

    /// The shared prompt frame: pass identity, the dictation verbatim,
    /// the listed fields with their current values, the task.
    private static func passPrompt(_ task: String,
                                   fields: Set<NoteField>,
                                   context: AugmentationContext) -> String {
        var lines = ["PASS: \(task)"]
        lines.append("DICTATION (verbatim):")
        lines.append(context.dictation)
        lines.append("LISTED FIELDS (propose only these):")
        for field in NoteField.allCases where fields.contains(field) {
            lines.append("- \(field.rawValue): \(AgentPipeline.renderedFieldValue(field, of: context.note.note))")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: The operator's dials (Settings ▸ Inference)

    /// Validation strictness — the OPERATOR's call, not the code's.
    /// strict is the original all-or-nothing gate and the default;
    /// loose keeps every good line and skips only the unusable one.
    public enum Strictness: String, Codable, Sendable, Hashable, CaseIterable {
        case strict
        case loose

        private static let key = "com.northlatch.kestrel-surgical.augmentation-strictness"

        public static func current(defaults: UserDefaults = .standard) -> Strictness {
            Strictness(rawValue: defaults.string(forKey: key) ?? "") ?? .strict
        }

        public static func set(_ value: Strictness, defaults: UserDefaults = .standard) {
            defaults.set(value.rawValue, forKey: key)
        }
    }

    /// Seconds the app waits for the model's answer — default 45 (the
    /// shipped value); the operator raises it for large models on
    /// CPU-only hardware. Their clock, their call.
    public enum ChatBudget {
        private static let key = "com.northlatch.kestrel-surgical.chat-budget-seconds"
        public static let range: ClosedRange<Double> = 5...600

        public static func current(defaults: UserDefaults = .standard) -> TimeInterval {
            let value = defaults.double(forKey: key)
            return range.contains(value) ? value : 45
        }

        public static func set(_ seconds: TimeInterval, defaults: UserDefaults = .standard) {
            defaults.set(min(max(seconds, range.lowerBound), range.upperBound), forKey: key)
        }
    }

    // MARK: The runner

    /// Run all four passes for one derivation state. The provider is
    /// optional BY DESIGN: nil is the deterministic floor — every pass
    /// reports the honest absent sentence and zero suggestions. A dead
    /// engine, missing consent, timeout, refusal, or malformed answer
    /// degrades per-pass to zero suggestions plus the honest sentence
    /// (the client's own sentence for transport failures, verbatim).
    /// The report is advisory data; no derivation is touched.
    public static func suggestions(for context: AugmentationContext,
                                   provider: (any ModelAssistProvider)?,
                                   strictness: Strictness = .strict) async -> AugmentationReport {
        var outcomes: [PassOutcome] = []
        for pass in passes {
            guard let provider else {
                outcomes.append(PassOutcome(
                    pass: pass.kind,
                    notice: "The \(pass.label) pass did not run: no model-assist provider is available. The deterministic core's output stands unchanged."))
                continue
            }
            let request = ModelAssistRequest(pass: pass.kind, prompt: pass.makePrompt(context))
            switch await provider.assist(request) {
            case .failure(let error):
                // Transport-level truth, verbatim: the consent gate's
                // sentence, the loopback seam's refusal, the dead
                // engine's expected-posture sentence, the timeout.
                outcomes.append(PassOutcome(pass: pass.kind, notice: error.sentence))
            case .success(let answer):
                outcomes.append(parse(answer: answer, pass: pass, context: context, strictness: strictness))
            }
        }
        return AugmentationReport(outcomes: outcomes)
    }

    // MARK: The defensive parse (refuse, don't guess)

    /// The wire shape the contract allows. Unknown keys are ignored by
    /// the decoder (a "current" the model hallucinates never lands);
    /// known-but-wrong values refuse the payload.
    private struct PayloadDTO: Decodable {
        struct EntryDTO: Decodable {
            let field: String?
            let value: String?
            let why: String?
        }
        let suggestions: [EntryDTO]?
        let refusal: String?
    }

    /// Interpret one pass's answer under the operator's dial: strict
    /// routes to the original all-or-nothing gate, loose to the
    /// line-by-line salvage. Both keep the surgeon's Accept toggle as
    /// the only path into the note.
    public static func parse(answer: ModelAssistAnswer,
                      pass: (kind: AugmentationPassKind, label: String, makePrompt: (AugmentationContext) -> String),
                      context: AugmentationContext,
                      strictness: Strictness = .strict) -> PassOutcome {
        switch strictness {
        case .strict: return strictParse(answer: answer, pass: pass, context: context)
        case .loose: return looseParse(answer: answer, pass: pass, context: context)
        }
    }

    /// The original gate, verbatim doctrine of the builds before the
    /// dial existed: any defect refuses the WHOLE payload — no
    /// partial salvage, one bad entry poisons the batch.
    private static func strictParse(answer: ModelAssistAnswer,
                      pass: (kind: AugmentationPassKind, label: String, makePrompt: (AugmentationContext) -> String),
                      context: AugmentationContext) -> PassOutcome {
        guard let data = answer.content.data(using: .utf8),
              let payload = try? JSONDecoder().decode(PayloadDTO.self, from: data) else {
            return PassOutcome(
                pass: pass.kind,
                notice: "The model's answer for the \(pass.label) pass was not the JSON object it was asked for — no suggestion was taken from it, and nothing was guessed.",
                rawAnswer: answer.content)
        }
        if let refusal = payload.refusal?.trimmingCharacters(in: .whitespacesAndNewlines),
           !refusal.isEmpty {
            return PassOutcome(
                pass: pass.kind,
                notice: "The model declined to suggest anything for the \(pass.label) pass. No suggestion was taken; nothing was guessed.",
                rawAnswer: answer.content)
        }
        guard let entries = payload.suggestions else {
            return PassOutcome(
                pass: pass.kind,
                notice: "The model's answer for the \(pass.label) pass carried neither suggestions nor a refusal — no suggestion was taken from it, and nothing was guessed.",
                rawAnswer: answer.content)
        }
        if entries.isEmpty {
            return PassOutcome(
                pass: pass.kind,
                notice: "The \(pass.label) pass found nothing to suggest — the note stands as the deterministic core built it.",
                rawAnswer: answer.content)
        }

        var seen = Set<NoteField>()
        var suggestions: [FieldSuggestion] = []
        var noOpFields: [String] = []
        for entry in entries {
            guard let rawField = entry.field?.trimmingCharacters(in: .whitespacesAndNewlines),
                  let field = NoteField(rawValue: rawField) else {
                return refusePayload(answer: answer, pass: pass, because: "an unknown field name ('\((entry.field ?? "").prefix(40))')")
            }
            guard pass.kind.allowedFields.contains(field) else {
                return refusePayload(answer: answer, pass: pass, because: "field '\(field.rawValue)' is not one this pass may propose")
            }
            guard !seen.contains(field) else {
                return refusePayload(answer: answer, pass: pass, because: "field '\(field.rawValue)' was proposed twice")
            }
            guard let value = entry.value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
                return refusePayload(answer: answer, pass: pass, because: "field '\(field.rawValue)' carried an empty value")
            }
            guard let why = entry.why?.trimmingCharacters(in: .whitespacesAndNewlines), !why.isEmpty else {
                return refusePayload(answer: answer, pass: pass, because: "field '\(field.rawValue)' carried no reason")
            }
            guard value.count <= Self.maxProposedValueLength else {
                return refusePayload(answer: answer, pass: pass, because: "field '\(field.rawValue)' proposed a value longer than \(Self.maxProposedValueLength) characters")
            }
            guard why.count <= Self.maxProposedRationaleLength else {
                return refusePayload(answer: answer, pass: pass, because: "field '\(field.rawValue)' carried a reason longer than \(Self.maxProposedRationaleLength) characters")
            }
            guard !Self.carriesForbiddenScalars(value) else {
                return refusePayload(answer: answer, pass: pass, because: "field '\(field.rawValue)' carried control or invisible formatting characters in its value")
            }
            guard !Self.carriesForbiddenScalars(why) else {
                return refusePayload(answer: answer, pass: pass, because: "field '\(field.rawValue)' carried control or invisible formatting characters in its reason")
            }
            let current = AgentPipeline.renderedFieldValue(field, of: context.note.note)
            if field == .laterality {
                guard ["left", "right", "bilateral"].contains(value.lowercased()) else {
                    return refusePayload(answer: answer, pass: pass, because: "'\(value)' is not a valid laterality (Left, Right, or Bilateral)")
                }
            }
            if value == current {
                // A no-op NEVER kills the batch — the entry drops
                // alone, in every mode. Standing operator order.
                noOpFields.append(field.rawValue)
                continue
            }
            seen.insert(field)
            suggestions.append(FieldSuggestion(
                pass: pass.kind, field: field, currentValue: current,
                proposedValue: field == .laterality ? value.lowercased().capitalized : value,
                rationale: why))
        }
        if suggestions.isEmpty, !noOpFields.isEmpty {
            return PassOutcome(
                pass: pass.kind,
                notice: "The \(pass.label) pass restated current values for: \(noOpFields.joined(separator: ", ")) — nothing new to suggest; the note stands as built.",
                rawAnswer: answer.content)
        }
        return PassOutcome(pass: pass.kind, suggestions: suggestions, rawAnswer: answer.content)
    }

    /// The whole-payload refusal — one honest sentence, nothing salvaged.
    private static func refusePayload(answer: ModelAssistAnswer,
                                      pass: (kind: AugmentationPassKind,
                                             label: String,
                                             makePrompt: (AugmentationContext) -> String),
                                      because why: String) -> PassOutcome {
        PassOutcome(
            pass: pass.kind,
            notice: "The model's answer for the \(pass.label) pass contained \(why) — the entire payload was discarded. No suggestion was taken; nothing was partially applied.",
            rawAnswer: answer.content)
    }

    /// The loose read: fences stripped, prose ignored, per-line
    /// salvage — the operator's testing mode.
    private static func looseParse(answer: ModelAssistAnswer,
                      pass: (kind: AugmentationPassKind, label: String, makePrompt: (AugmentationContext) -> String),
                      context: AugmentationContext) -> PassOutcome {
        guard let payload = Self.looseJSONPayload(in: answer.content) else {
            return PassOutcome(
                pass: pass.kind,
                notice: "The model's answer for the \(pass.label) pass was not the JSON object it was asked for — no suggestion was taken from it, and nothing was guessed.",
                rawAnswer: answer.content)
        }
        let entries = payload.suggestions ?? []
        let refusal = payload.refusal?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if entries.isEmpty {
            if !refusal.isEmpty {
                return PassOutcome(
                    pass: pass.kind,
                    notice: "The model declined to suggest anything for the \(pass.label) pass. No suggestion was taken; nothing was guessed.",
                    rawAnswer: answer.content)
            }
            return PassOutcome(
                pass: pass.kind,
                notice: "The \(pass.label) pass found nothing to suggest — the note stands as the deterministic core built it.",
                rawAnswer: answer.content)
        }
        // Suggestions present: they win over any hedging refusal the
        // model also emitted — the operator decides at the toggle.
        var seen = Set<NoteField>()
        var suggestions: [FieldSuggestion] = []
        var noOpFields: [String] = []
        for entry in entries {
            guard let rawField = entry.field?.trimmingCharacters(in: .whitespacesAndNewlines),
                  let field = NoteField(rawValue: rawField),
                  pass.kind.allowedFields.contains(field),
                  !seen.contains(field) else { continue }
            guard let value = entry.value?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !value.isEmpty else { continue }
            var why = entry.why?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if why.isEmpty { why = "Proposed from the dictation." }
            if value.count > Self.maxProposedValueLength { continue }
            if why.count > Self.maxProposedRationaleLength { continue }
            // The one hard stop: control/format bytes (NUL, bidi
            // overrides, zero-width) never ride a proposal.
            guard !Self.carriesForbiddenScalars(value),
                  !Self.carriesForbiddenScalars(why) else { continue }
            let current = AgentPipeline.renderedFieldValue(field, of: context.note.note)
            if value == current {
                noOpFields.append(field.rawValue)
                continue
            }
            seen.insert(field)
            suggestions.append(FieldSuggestion(
                pass: pass.kind, field: field, currentValue: current,
                proposedValue: field == .laterality ? value.lowercased().capitalized : value,
                rationale: why))
        }
        if suggestions.isEmpty, !noOpFields.isEmpty {
            return PassOutcome(
                pass: pass.kind,
                notice: "The \(pass.label) pass restated current values for: \(noOpFields.joined(separator: ", ")) — nothing new to suggest; the note stands as built.",
                rawAnswer: answer.content)
        }
        if suggestions.isEmpty {
            return PassOutcome(
                pass: pass.kind,
                notice: "The \(pass.label) pass carried no usable proposals (unknown fields, empty values, or oversized lines were skipped) — the note stands as built.",
                rawAnswer: answer.content)
        }
        return PassOutcome(pass: pass.kind, suggestions: suggestions, rawAnswer: answer.content)
    }

    /// Tolerant wire read: markdown fences stripped, surrounding prose
    /// ignored — the JSON object anywhere in the content counts.
    private static func looseJSONPayload(in content: String) -> PayloadDTO? {
        var text = content
        if text.contains("```") {
            text = text
                .components(separatedBy: "\n")
                .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("```") }
                .joined(separator: "\n")
        }
        if let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end {
            text = String(text[start...end])
        }
        guard let data = text.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(PayloadDTO.self, from: data)
    }
}

// MARK: - Acceptance (the only path from suggestion to note)

/// The surgeon's field-by-field acceptance, expressed through mission
/// 2.1's EXISTING machinery: one `PipelineOverride` per accepted
/// suggestion (old value = the suggestion's verbatim quote of the
/// note, verified by the pipeline against the note-build step's
/// actual output), plus the `.modelAssisted` provenance stamp on
/// exactly the accepted fields — the second legitimate writer of that
/// origin, on acceptance only. Neither half alone is an acceptance.
public enum AugmentationAcceptance {

    /// Build the override records for the accepted suggestions. Pure:
    /// `at` is caller-supplied (the app passes now; checks pass fixed
    /// instants) — the replay-log doctrine. The records are NOT
    /// applied here; they enter `AgentPipeline.run(overrides:)` as
    /// caller-supplied data, where the pipeline verifies each old
    /// value and refuses a stale one.
    public static func overrides(for accepted: [FieldSuggestion],
                                 surgeon: String,
                                 at: Date) -> [PipelineOverride] {
        accepted.map { suggestion in
            PipelineOverride(
                stage: .noteBuild,
                oldValue: .noteField(suggestion.field, suggestion.currentValue),
                newValue: .noteField(suggestion.field, suggestion.proposedValue),
                surgeon: surgeon,
                at: at)
        }
    }

    /// Stamp `.modelAssisted` on exactly the fields whose accepted
    /// suggestion the pipeline ACTUALLY applied — the stamp requires
    /// an override the pipeline verified and carried into its log
    /// (`log.overrides`), so a stale or refused acceptance stamps
    /// nothing. Everything else keeps its existing provenance, in
    /// canonical field order.
    public static func stampedNote(_ note: ProvenancedNote,
                                   accepted: [FieldSuggestion],
                                   appliedOverrides: [PipelineOverride]) -> ProvenancedNote {
        var provenance = note.provenance
        for (index, entry) in provenance.enumerated() {
            guard accepted.contains(where: { $0.field == entry.field }) else { continue }
            let applied = appliedOverrides.contains { override in
                guard case .noteField(let field, let newValue) = override.newValue,
                      field == entry.field else { return false }
                let suggestion = accepted.first { $0.field == field }
                return suggestion.map { newValue == $0.proposedValue } ?? false
            }
            if applied {
                provenance[index] = ProvenanceEntry(field: entry.field, origin: .modelAssisted)
            }
        }
        return ProvenancedNote(note: note.note, provenance: provenance)
    }

    /// The ONE rendering of the reviewed note (wave-2 review, F4): the
    /// note's plain text — accepted overrides already applied by the
    /// pipeline — plus, only when model-assisted values were applied, a
    /// provenance footer naming them in canonical field order. Signed
    /// note, exports, and clipboard copy all derive from THIS text,
    /// byte-for-byte; the CaseStore freeze hash covers the accepted
    /// values and their provenance because both are inside it. The
    /// footer derives from the override records alone, so the review
    /// surface and the sign seam cannot disagree about what was
    /// accepted. Zero applied overrides ⇒ no footer ⇒ today's bytes
    /// exactly (the deterministic floor).
    public static func reviewedNoteText(note: OpNote,
                                        appliedOverrides: [PipelineOverride]) -> String {
        var acceptedFields: [NoteField] = []
        for field in NoteField.allCases {
            let applied = appliedOverrides.contains { override in
                guard case .noteField(let overrideField, _) = override.newValue else { return false }
                return overrideField == field
            }
            if applied { acceptedFields.append(field) }
        }
        let plain = note.renderedPlainText()
        guard !acceptedFields.isEmpty else { return plain }
        return plain + "\n\n"
            + "AI-assisted fields accepted by the surgeon: "
            + acceptedFields.map(\.rawValue).joined(separator: ", ")
            + "."
    }
}

// MARK: - The G5 agent-output gate

/// G5 — the agent-output gate (docs/MASTER-BUILD-PLAN.md §5): a note
/// containing UNACCEPTED model text fails; every model-touched field
/// carries provenance; provenance never appears without its verified
/// acceptance trail. The gate reads evidence only — it never touches
/// the network, the clock, or the pipeline.
public enum AgentOutputGate {

    /// What the gate inspects: the note as it would be signed (stamped
    /// provenance included), the full suggestion set the passes
    /// produced, the surgeon's accepted subset, and the override trail
    /// the pipeline verified and recorded (`log.overrides`).
    public struct Evidence: Sendable, Equatable {
        public let note: ProvenancedNote
        public let suggestions: [FieldSuggestion]
        public let accepted: [FieldSuggestion]
        public let appliedOverrides: [PipelineOverride]

        public init(note: ProvenancedNote,
                    suggestions: [FieldSuggestion],
                    accepted: [FieldSuggestion],
                    appliedOverrides: [PipelineOverride]) {
            self.note = note
            self.suggestions = suggestions
            self.accepted = accepted
            self.appliedOverrides = appliedOverrides
        }
    }

    public enum Verdict: Sendable, Equatable {
        /// The note contains no unaccepted model text, and every
        /// `.modelAssisted` field has its verified acceptance trail.
        case pass
        /// One honest sentence per violation.
        case fail([String])
    }

    /// Inspect the evidence. Every rule fails LOUD, with a sentence
    /// naming the field — a silent gate would be a gate that rots.
    public static func inspect(_ evidence: Evidence) -> Verdict {
        var failures: [String] = []
        let acceptedIDs = Set(evidence.accepted.map(\.id))

        // Rule 1 — unaccepted model text cannot be in the note. For
        // every suggestion the surgeon did NOT accept, its proposed
        // value must not be the note's value for that field. (A
        // same-field duplicate from another pass that WAS accepted is
        // not a violation — the value stands accepted.)
        for suggestion in evidence.suggestions where !acceptedIDs.contains(suggestion.id) {
            let acceptedSameValue = evidence.accepted.contains {
                $0.field == suggestion.field && $0.proposedValue == suggestion.proposedValue
            }
            guard !acceptedSameValue else { continue }
            let noteValue = AgentPipeline.renderedFieldValue(suggestion.field, of: evidence.note.note)
            if noteValue == suggestion.proposedValue {
                failures.append(
                    "The note's '\(suggestion.field.rawValue)' carries the \(suggestion.pass.label) pass's proposed text, which was never accepted — unaccepted model text cannot enter a note. Reject the suggestion or accept it on the review screen.")
            }
        }

        // Rule 2 — every model-touched field carries its provenance: a
        // field whose value came from an accepted suggestion must be
        // stamped `.modelAssisted`.
        for suggestion in evidence.accepted {
            let noteValue = AgentPipeline.renderedFieldValue(suggestion.field, of: evidence.note.note)
            guard noteValue == suggestion.proposedValue,
                  evidence.note.provenance(for: suggestion.field) != .modelAssisted else { continue }
            failures.append(
                "The note's '\(suggestion.field.rawValue)' holds an accepted suggestion's value without `.modelAssisted` provenance — a model-touched field must say so.")
        }

        // Rule 3 — provenance never lies: a `.modelAssisted` stamp
        // requires an accepted suggestion AND a verified, applied
        // override whose new value is what the note now holds.
        for entry in evidence.note.provenance where entry.origin == .modelAssisted {
            let noteValue = AgentPipeline.renderedFieldValue(entry.field, of: evidence.note.note)
            let acceptedValue = evidence.accepted
                .first { $0.field == entry.field }?
                .proposedValue
            let overrideApplied = evidence.appliedOverrides.contains { override in
                guard case .noteField(let field, let newValue) = override.newValue else { return false }
                return field == entry.field && newValue == noteValue
            }
            guard let acceptedValue, acceptedValue == noteValue, overrideApplied else {
                failures.append(
                    "The note's '\(entry.field.rawValue)' carries `.modelAssisted` provenance without its verified acceptance trail (an accepted suggestion plus the pipeline-verified override) — provenance must never appear from nothing.")
                continue
            }
        }

        // Rule 4 — the trail never outlives its acceptance (wave-2
        // review, F2): every APPLIED note-field override must stand
        // behind a currently-accepted suggestion — same field, same
        // proposed value. A re-review that replaces the report orphans
        // stale acceptances; an override still applying model text
        // after that is an orphan trail — model text in the note with
        // no live acceptance record, indistinguishable from smuggled
        // text. The gate makes that state LOUD; the release boundaries
        // refuse on it until the surgeon resolves it.
        for override in evidence.appliedOverrides {
            guard case .noteField(let field, let newValue) = override.newValue else { continue }
            let standsBehind = evidence.accepted.contains {
                $0.field == field && $0.proposedValue == newValue
            }
            guard standsBehind else {
                failures.append(
                    "The note's '\(field.rawValue)' carries an applied, pipeline-verified override that no currently-accepted suggestion stands behind — a newer review orphaned its acceptance. Re-accept or reject the suggestion on the review screen.")
                continue
            }
        }

        // Rule 5 — provenance completeness, the 2.1 contract: one
        // entry per field, canonical order.
        if evidence.note.provenance.map(\.field) != NoteField.allCases {
            failures.append(
                "The note's provenance does not cover every field in canonical order — the completeness contract of the provenanced note is broken.")
        }

        return failures.isEmpty ? .pass : .fail(failures)
    }
    /// The release-boundary refusal for a verdict (wave-2 review, F1):
    /// nil when nothing blocks (a nil verdict — no augmentation state,
    /// the deterministic floor — or a pass), otherwise one fixed lead
    /// sentence plus every failure sentence, one per line. Copy Note,
    /// both exports, the patient sheet, and Sign render exactly this
    /// at their boundaries and refuse while it is non-nil.
    public static func releaseRefusal(for verdict: Verdict?) -> String? {
        guard case .fail(let sentences)? = verdict, !sentences.isEmpty else { return nil }
        return (["The agent-output gate refused this release:"] + sentences)
            .joined(separator: "\n")
    }
}

// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

/// One step of the scribe flow. The order is the product: dictation first,
/// review always in the middle (a note nobody reviewed is not a note), and
/// output last — reachable only when the core agrees to build the note.
public enum ScribeStep: Equatable, Sendable {
    case dictate
    case review
    case output
}

/// What releasing a teaching copy requires from a human before it leaves
/// the machine (the de-ID release doctrine, surfaced for the export and
/// copy controls).
public enum TeachingReleaseGate: Equatable, Sendable {
    /// Grades A and B — nothing open; release proceeds without sign-off.
    case ready
    /// Grades C and D — the residual review-candidate count must be
    /// acknowledged first. `prompt` is the deterministic, PHI-free
    /// sentence to show.
    case acknowledgementRequired(reviewCandidates: Int, grade: DeIdRiskGrade, prompt: String)
}

/// One field edit from the review screen. Free-text cases carry the raw
/// string; numeric cases carry the parsed value. The engine validates every
/// edit and answers a refusal for anything it will not accept — an edit can
/// clear a refusal, but no edit can create an invalid state silently.
public enum ScribeEdit: Equatable, Sendable, Codable {
    /// Choose the library procedure by stable id (the unmatched-procedure
    /// picker). An id outside the library is refused, never mapped to the
    /// closest-looking procedure — the same doctrine parsing follows.
    case selectProcedure(id: String)
    /// left / right / bilateral only. Anything else is refused: an improvised
    /// or abbreviated side is a wrong-site hazard, and the engine never
    /// expands abbreviations on the surgeon's behalf.
    case setLaterality(String)
    case setPreopDiagnosis(String)
    case setPostopDiagnosis(String)
    case setComplications(String)
    case setDressing(String)
    case setDisposition(String)
    /// Estimated blood loss in mL; a negative value is refused.
    case setEBL(Int)
    /// Tourniquet time in minutes; a negative value is refused.
    case setTourniquetMinutes(Int)
    /// PS-2 — the structured device rows, wholesale (the review
    /// surface's Devices section edits one row and submits the whole
    /// list, the same shape every other field edit takes). A row with
    /// neither manufacturer nor catalog number is refused: an
    /// untraceable device row is exactly what recall insurance cannot
    /// answer for.
    case setDevices([DeviceRecord])
}

/// Everything the review screen shows for one parse: the source dictation,
/// the matched procedure or nil, the editable fragments, and the core's
/// refusals. The dictation rides along because teaching copy scrubs the
/// narrative — identifiers live in the prose, not in the structured fields.
/// `refusals` is derived state, recomputed from procedure + fragments on
/// every transition, so the banners can never drift from what the note
/// builder would actually do.
public struct ScribeParse: Equatable, Sendable, Codable {
    public let dictation: String
    public let procedure: SurgicalProcedure?
    public var fragments: OpNoteFragments
    public var refusals: [String]
}

// Manual conformances (synthesis cannot happen outside the declaring file).
// Procedures compare by id: values always come from the one immutable
// library table, where the id is the unique key, so id equality is value
// equality here. Fragments and implants compare field by field so parse
// equality — the property the flow-determinism check leans on — is exact.
extension SurgicalProcedure: Equatable {
    public static func == (lhs: SurgicalProcedure, rhs: SurgicalProcedure) -> Bool {
        lhs.id == rhs.id
    }
}

extension ImplantRecord: Equatable {
    public static func == (lhs: ImplantRecord, rhs: ImplantRecord) -> Bool {
        lhs.kind == rhs.kind && lhs.size == rhs.size && lhs.profile == rhs.profile
            && lhs.manufacturer == rhs.manufacturer && lhs.lot == rhs.lot
    }
}

extension OpNoteFragments: Equatable {
    public static func == (lhs: OpNoteFragments, rhs: OpNoteFragments) -> Bool {
        lhs.preopDiagnosis == rhs.preopDiagnosis
            && lhs.postopDiagnosis == rhs.postopDiagnosis
            && lhs.laterality == rhs.laterality
            && lhs.implants == rhs.implants
            && lhs.devices == rhs.devices
            && lhs.ebmL == rhs.ebmL
            && lhs.tourniquetMinutes == rhs.tourniquetMinutes
            && lhs.complications == rhs.complications
            && lhs.dressing == rhs.dressing
            && lhs.disposition == rhs.disposition
    }
}

// The engine's mandated `Result<OpNote, String>` shape makes the refusal a
// plain user-readable sentence, so String must be usable as the failure
// type. This conformance exists for exactly that signature and nothing else.
extension String: @retroactive Error {}


/// Deterministic scribe flow: dictation text → parse → edits → export.
/// The engine is the single source of truth; views render, never decide.
///
/// Pure and Sendable end to end: no clock, no randomness (teaching copy
/// uses the surrogate de-ID mode, which derives its fakes from the text's
/// own digest), so identical inputs always produce identical bytes — the
/// property both the determinism check and the signing surgeon depend on.
public enum ScribeEngine {
    /// Parse dictation into the initial review state. An unmatched procedure
    /// is a refusal naming the library, never a closest-match guess: the
    /// review screen offers the library procedures by name and the surgeon
    /// chooses — a wrong procedure silently templates the wrong note.
    ///
    /// Mission 3.1: `catalog` adds the practice's active customs — the
    /// engine consumes them exactly like built-ins (no parallel path);
    /// `.standard` (built-ins only) is byte-identical to the pre-3.1
    /// engine.
    public static func begin(dictation: String,
                             catalog: ProcedureCatalog = .standard) -> ScribeParse {
        let parsed = DictationParser.parse(dictation, catalog: catalog)
        return ScribeParse(
            dictation: dictation,
            procedure: parsed.procedure,
            fragments: parsed.fragments,
            refusals: derivedRefusals(procedure: parsed.procedure, fragments: parsed.fragments, catalog: catalog))
    }

    /// Apply one review-screen edit. An invalid edit returns the parse
    /// unchanged plus a refusal naming what was wrong and where to fix it;
    /// a valid edit recomputes the refusal list from the new state, which
    /// is exactly how a correct edit clears an earlier refusal.
    public static func apply(_ edit: ScribeEdit, to parse: ScribeParse,
                             catalog: ProcedureCatalog = .standard) -> ScribeParse {
        var fragments = parse.fragments
        var procedure = parse.procedure
        switch edit {
        case .selectProcedure(let id):
            guard let chosen = catalog.available.first(where: { $0.id == id }) else {
                return rejected(parse, because:
                    "\"\(id)\" is not in the procedure library. Choose one of the \(catalog.available.count) library procedures in the procedure picker.")
            }
            procedure = chosen
        case .setLaterality(let side):
            guard let normalized = normalizedSide(side) else {
                return rejected(parse, because:
                    "\"\(side)\" is not a valid laterality. Set Left, Right, or Bilateral in the laterality picker — the note never guesses a side.")
            }
            fragments.laterality = normalized
        case .setEBL(let mL):
            guard mL >= 0 else {
                return rejected(parse, because:
                    "EBL cannot be negative. Enter the estimated blood loss in mL as a non-negative number.")
            }
            fragments.ebmL = mL
        case .setTourniquetMinutes(let minutes):
            guard minutes >= 0 else {
                return rejected(parse, because:
                    "Tourniquet time cannot be negative. Enter the minutes as a non-negative number.")
            }
            fragments.tourniquetMinutes = minutes
        case .setDevices(let rows):
            // The editing surface takes rows as-typed — a row is often
            // half-entered mid-edit, and a per-keystroke refusal here
            // would bounce the surgeon's typing. Untraceability bites
            // where it matters: the registry store refuses to RECORD a
            // row with neither manufacturer nor catalog number, and
            // that named refusal surfaces on the review devices
            // section at sync time.
            fragments.devices = rows.isEmpty ? nil : rows
        case .setPreopDiagnosis(let text):
            fragments.preopDiagnosis = editableField(text)
        case .setPostopDiagnosis(let text):
            fragments.postopDiagnosis = editableField(text)
        case .setComplications(let text):
            fragments.complications = editableField(text)
        case .setDressing(let text):
            fragments.dressing = editableField(text)
        case .setDisposition(let text):
            fragments.disposition = editableField(text)
        }
        return ScribeParse(
            dictation: parse.dictation,
            procedure: procedure,
            fragments: fragments,
            refusals: derivedRefusals(procedure: procedure, fragments: fragments, catalog: catalog))
    }

    /// Build the note, or refuse with a sentence stating what is missing and
    /// where on the review screen to fix it — never an error code, because
    /// this string is what the surgeon reads.
    public static func note(from parse: ScribeParse) -> Result<OpNote, String> {
        guard let procedure = parse.procedure else {
            return .failure("No procedure is selected. Choose the intended procedure from the \(ProcedureLibrary.all.count) library procedures in the procedure picker on the review screen.")
        }
        do {
            return .success(try OpNoteBuilder.build(procedure: procedure, dictated: parse.fragments))
        } catch OpNoteError.missingLaterality {
            return .failure("\(procedure.name) requires a side. Set Left, Right, or Bilateral in the laterality picker on the review screen — a note without a confirmed side is a wrong-site hazard.")
        } catch {
            return .failure("\(procedure.name): the note could not be built (\(error)).")
        }
    }

    /// CPT suggestions and refusals for the parse's procedure + laterality.
    /// Advisory by design: the reviewing surgeon approves every code.
    public static func coding(from parse: ScribeParse) -> (suggestions: [CPTSuggestion], refusals: [String]) {
        guard let procedure = parse.procedure else {
            return ([], ["Coding waits on a procedure. Choose one from the \(ProcedureLibrary.all.count) library procedures in the procedure picker on the review screen."])
        }
        return CPTAssist.suggest([CPTInput(procedure: procedure, laterality: parse.fragments.laterality)])
    }

    /// Teaching copy: the dictation scrubbed under the surrogate mode
    /// (deterministic fakes in reserved fictional ranges) plus the audit
    /// report. The scrub runs on the original narrative because identifiers
    /// live in the prose — the structured fields the review screen edits
    /// carry clinical facts, not identities.
    ///
    /// `augmenting` is mission 2.6's acceptance gate: an accepted-only
    /// NER provider (`NERLink.acceptedSpans`) adds exactly the model
    /// spans the surgeon stood behind; nil — every caller without
    /// acceptances — is byte-for-byte the original rules-only output.
    /// `knownNames` (mission 4.1) is the practice roster's feed: every
    /// rostered name is scrubbed as a personName. The default empty
    /// set is today's bytes exactly — the roster only WIDENS de-ID
    /// coverage, never narrows it.
    public static func teachingCopy(from parse: ScribeParse,
                                    augmenting provider: (any NERProvider)? = nil,
                                    knownNames: Set<String> = []) -> (scrubbed: String, report: String) {
        let result = DeIdentifier.process(parse.dictation, mode: .surrogate, profile: .teaching,
                                          knownNames: knownNames, augmenting: provider)
        return (result.scrubbed, result.redactionReport())
    }

    /// Release-risk grade of the teaching copy, so the output screen can
    /// badge the artifact without re-parsing the report string. Same
    /// `augmenting` and `knownNames` contract as `teachingCopy` — the
    /// badge can never disagree with the copy it grades.
    public static func teachingRiskGrade(from parse: ScribeParse,
                                         augmenting provider: (any NERProvider)? = nil,
                                         knownNames: Set<String> = []) -> DeIdRiskGrade {
        DeIdentifier.process(parse.dictation, mode: .surrogate, profile: .teaching,
                             knownNames: knownNames, augmenting: provider).riskGrade
    }

    /// What releasing THIS parse's teaching copy requires from a human —
    /// the de-ID release doctrine ("residual-PII release is acknowledged,
    /// never ignored") as a value the export and copy surfaces gate on.
    /// Grades A/B are ready; grades C/D demand an explicit acknowledgment
    /// of the residual review-candidate count before the artifact leaves
    /// the machine. Same `knownNames` contract as `teachingCopy`.
    public static func teachingReleaseGate(from parse: ScribeParse,
                                           augmenting provider: (any NERProvider)? = nil,
                                           knownNames: Set<String> = []) -> TeachingReleaseGate {
        let result = DeIdentifier.process(parse.dictation, mode: .surrogate, profile: .teaching,
                                          knownNames: knownNames, augmenting: provider)
        switch result.releaseRequirement {
        case .none:
            return .ready
        case .acknowledgement(let count, let grade):
            return .acknowledgementRequired(reviewCandidates: count, grade: grade, prompt: result.releasePrompt)
        }
    }

    /// True when starting a fresh note would discard unsaved work: any
    /// dictation, a parse, or approved codes are present. New Note is a
    /// global ⌘N keystroke — the app confirms before destroying clinical
    /// work, and this predicate is the single definition of "work to
    /// lose" that the confirmation keys off.
    public static func newNoteWouldDiscardWork(dictation: String, parse: ScribeParse?, approvedCodes: [CPTSuggestion]) -> Bool {
        let hasDictation = !dictation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return hasDictation || parse != nil || !approvedCodes.isEmpty
    }

    /// The full export document: the rendered note, the approved codes with
    /// their rationale, the teaching copy, and the De-ID report as the audit
    /// footer — one artifact that can be filed and re-audited as a whole.
    /// A refused note is exported as an explicit refusal line, never as a
    /// silently truncated document. `augmenting` carries the surgeon's
    /// accepted model candidates into the teaching copy (nil = today's
    /// bytes exactly); `knownNames` carries the practice roster the same
    /// way (empty = today's bytes exactly).
    public static func exportDocument(from parse: ScribeParse, approvedCodes: [CPTSuggestion],
                                      augmenting provider: (any NERProvider)? = nil,
                                      renderedNote: String? = nil,
                                      knownNames: Set<String> = []) -> String {
        // Swift allows no default for `inout`, so the optional-audit contract
        // is this delegate: call sites stay unchanged, and the throwaway log
        // changes nothing about the document bytes.
        var unusedAudit = AuditLog()
        return exportDocument(from: parse, approvedCodes: approvedCodes,
                              augmenting: provider, renderedNote: renderedNote,
                              knownNames: knownNames, audit: &unusedAudit)
    }

    /// The export document plus one `exportPerformed` entry on the caller's
    /// audit log. The entry carries counts only — procedures, codes, de-ID
    /// classes — so the audit trail stays PHI-free even though the dictation
    /// is full of identifiers. The appended entry does not feed the document:
    /// the returned string is byte-identical to the no-audit overload.
    /// `renderedNote` (wave-2 review, F4): when non-nil, the note section
    /// carries EXACTLY that rendering — the one rendering the review surface
    /// showed and the sign seam froze — instead of re-deriving the plain
    /// text; nil keeps today's bytes exactly (the deterministic floor).
    public static func exportDocument(from parse: ScribeParse, approvedCodes: [CPTSuggestion],
                                      augmenting provider: (any NERProvider)? = nil,
                                      renderedNote: String? = nil,
                                      knownNames: Set<String> = [],
                                      audit: inout AuditLog) -> String {
        var sections: [String] = []
        switch note(from: parse) {
        case .success(let built):
            sections.append(renderedNote ?? built.renderedPlainText())
        case .failure(let refusal):
            sections.append("NOTE NOT BUILT — " + refusal)
        }
        let codeLines = approvedCodes.isEmpty
            ? ["none — no codes approved at export"]
            : approvedCodes.map { "\($0.rendered) — \($0.rationale)" }
        sections.append("Approved CPT codes:\n" + codeLines.joined(separator: "\n"))
        let teaching = teachingCopy(from: parse, augmenting: provider, knownNames: knownNames)
        sections.append("Teaching copy (de-identified dictation):\n" + teaching.scrubbed)
        // The audit timestamp is operational (the moment of export), unlike
        // every other engine input which is caller-supplied for determinism;
        // it lives only in the side-channel log, never in the document.
        let previousHash = audit.entries.last?.entryHash ?? AuditLog.genesisPreviousHash
        audit.append(preBuilt: exportAuditEntry(
            for: parse, approvedCodes: approvedCodes,
            augmenting: provider,
            previousHash: previousHash, timestamp: Date()))
        return sections.joined(separator: "\n\n") + "\n\n" + teaching.report
    }

    /// Build — WITHOUT appending — the single `exportPerformed` entry an
    /// export will commit to the store. Splitting construction from commit
    /// is what keeps the on-disk chain truthful: the app prepares the
    /// entry, writes the exported file, and only commits the entry after
    /// the write succeeded, so a failed write is never recorded as a
    /// performed export. `previousHash` must name the store head at
    /// prepare time; `AuditLogStore.append(contentsOf:)` re-proves the
    /// chain (and refuses if the head moved) at commit time. `augmenting`
    /// keeps the audit's de-ID class counts truthful about accepted model
    /// candidates (nil = today's counts exactly).
    public static func exportAuditEntry(
        for parse: ScribeParse,
        approvedCodes: [CPTSuggestion],
        augmenting provider: (any NERProvider)? = nil,
        knownNames: Set<String> = [],
        previousHash: String,
        timestamp: Date
    ) -> AuditEntry {
        let deid = DeIdentifier.process(parse.dictation, mode: .surrogate, profile: .teaching,
                                        knownNames: knownNames, augmenting: provider)
        let deidClasses = Set(deid.findings.map(\.kind.rawValue)).sorted().joined(separator: "+")
        let detail = "procedures=\(parse.procedure == nil ? 0 : 1);codes=\(approvedCodes.count);deidClasses=\(deidClasses.isEmpty ? "none" : deidClasses)"
        return AuditEntry(
            kind: .exportPerformed,
            timestamp: timestamp,
            detail: detail,
            previousHash: previousHash,
            entryHash: AuditLog.hash(kind: .exportPerformed, timestamp: timestamp, detail: detail, previousHash: previousHash))
    }

    // MARK: - Refusal derivation

    /// The refusals implied by the state itself (an edit rejection rides on
    /// top of these inside `apply`). Derived fresh on every transition so
    /// the review screen's banners always match what note(from:) would do.
    private static func derivedRefusals(procedure: SurgicalProcedure?,
                                        fragments: OpNoteFragments,
                                        catalog: ProcedureCatalog) -> [String] {
        var refusals: [String] = []
        if procedure == nil {
            refusals.append("No procedure in the library was recognized in this dictation. Choose the intended procedure from the \(catalog.available.count) library procedures in the procedure picker.")
        }
        if let procedure, procedure.laterality == .required, normalizedSide(fragments.laterality) == nil {
            refusals.append("\(procedure.name) requires a side. Set Left, Right, or Bilateral in the laterality picker before the note can build.")
        }
        return refusals
    }

    /// The parse with one rejection refusal appended and nothing else
    /// touched — the "returns parse unchanged + refusal" contract.
    private static func rejected(_ parse: ScribeParse, because reason: String) -> ScribeParse {
        var copy = parse
        copy.refusals.append(reason)
        return copy
    }

    private static let validSides = ["left", "right", "bilateral"]

    /// Normalize a side to its canonical lower-case form, or nil when the
    /// value is absent or not exactly one of the three accepted sides —
    /// mirroring the builder's validation so engine and core can never
    /// disagree about what counts as a side.
    private static func normalizedSide(_ side: String?) -> String? {
        guard let trimmed = side?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              validSides.contains(trimmed) else { return nil }
        return trimmed
    }

    /// A free-text field value: trimmed, and nil when empty — clearing a row
    /// restores the honest "Not dictated" gap the note renders, instead of
    /// persisting a blank that reads like dictated content.
    private static func editableField(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

// Mission 3.3 (Wave 3 — Surgical Depth) — safety interlocks. The exit
// demo is one sentence: attempt a wrong-side sequence; the app stops
// you. Everything here is that sentence, made structural:
//
// - **Bilateral confirmation at the coding step.** A case whose
//   procedure or codes imply bilateral surgery carries an explicit
//   left/right/bilateral confirmation the surgeon records at the coding
//   step. An unconfirmed bilateral case cannot be signed — the refusal
//   names the gap, it never infers a side.
// - **Implant unit/count validation.** Implant fields are validated for
//   unit and count sanity: a nonsense quantity, unit, or line count is
//   a named refusal, never a guess, never a silent correction.
// - **Per-procedure never-events checklists.** Every library procedure
//   carries its never-events list; the signing flow walks it; an
//   unchecked never-event blocks the signature.
// - **Wrong-side stops hard.** A confirmation that contradicts the
//   documented laterality is the never-event itself: the refusal names
//   both sides and refuses to proceed. The app never guesses which
//   side is correct.
//
// Doctrine, same as the rest of the core: every interlock is a named
// refusal with a sentence, surfaced to the surgeon, never auto-resolved
// — interlocks INFORM the signature, they never bypass it (the surgeon
// still signs everything). Pure and Sendable end to end: no clock, no
// randomness, no network. The signing gate composes the EXISTING
// machinery — ScribeEngine's parse, the builder's laterality rules,
// CPTAssist's renderings — and duplicates none of it.

// MARK: - Never events

/// One never-event on a procedure's pre-signing checklist: a stable id
/// the walkthrough records, and the sentence the surgeon reads and
/// reviews. The sentence is the deterministic core's clinical
/// vocabulary — data the surfaces render verbatim, not chrome.
public struct NeverEvent: Sendable, Codable, Equatable, Identifiable {
    public let id: String
    public let sentence: String

    public init(id: String, sentence: String) {
        self.id = id
        self.sentence = sentence
    }
}

/// The per-procedure never-events checklists. Every one of the fifty
/// library procedures carries a non-empty list, derived from exactly
/// the flags the library already declares — the catalog adds no second
/// opinion about what a procedure is. Order is fixed: the base events,
/// then side, then implants, then tourniquet, so checklists and refusal
/// lists are deterministic by construction.
public enum NeverEventCatalog {
    /// The checklist for one procedure, in fixed catalog order.
    public static func events(for procedure: SurgicalProcedure) -> [NeverEvent] {
        var events: [NeverEvent] = [
            NeverEvent(
                id: "wrong-patient",
                sentence: "Wrong patient — this case, its dictation, and the note about to be signed are one patient's record."),
            NeverEvent(
                id: "wrong-procedure",
                sentence: "Wrong procedure — the procedure named in the note is the procedure that was performed."),
        ]
        // Wrong side is a never-event exactly when the procedure has a
        // side at all; a midline procedure (laterality .none) cannot be
        // operated on the wrong side.
        if procedure.laterality != .none {
            events.append(NeverEvent(
                id: "wrong-side",
                sentence: "Wrong side — the operative side documented in the note is the side confirmed for this patient."))
        }
        if procedure.requiresImplantFields {
            events.append(NeverEvent(
                id: "implants-verified",
                sentence: "Implants — every implanted device is documented with a plausible size, unit, and count."))
        }
        if procedure.requiresTourniquetField {
            events.append(NeverEvent(
                id: "tourniquet-time",
                sentence: "Tourniquet — tourniquet time is documented in minutes and is not negative."))
        }
        return events
    }
}

// MARK: - The walkthrough and its confirmation

/// The explicit left/right/bilateral confirmation recorded at the
/// coding step when a case implies bilateral surgery. An act, never an
/// inference: it exists only because the surgeon made it. `surgeon` is
/// the Mac user at the coding step (the same convention the
/// augmentation acceptance trail follows); the signing dialog's named
/// surgeon remains the authoritative signature. `at` is caller-supplied
/// data — the core never reads a clock.
public struct LateralityConfirmation: Sendable, Codable, Equatable {
    /// Canonical side: left, right, or bilateral.
    public let side: String
    public let surgeon: String
    public let at: Date

    public init(side: String, surgeon: String, at: Date) {
        self.side = side
        self.surgeon = surgeon
        self.at = at
    }
}

/// What the surgeon stands behind at signing: the never-events reviewed
/// (by stable catalog id) and the coding-step laterality confirmation.
/// Frozen verbatim onto the signed record — the interlock evidence the
/// signature carries.
public struct InterlockWalkthrough: Sendable, Codable, Equatable {
    public let lateralityConfirmation: LateralityConfirmation?
    public let checkedNeverEventIDs: [String]

    public init(lateralityConfirmation: LateralityConfirmation? = nil,
                checkedNeverEventIDs: [String] = []) {
        self.lateralityConfirmation = lateralityConfirmation
        self.checkedNeverEventIDs = checkedNeverEventIDs
    }
}

// MARK: - The signing preview

/// The interlock state the surfaces render: what the checklist is,
/// whether bilateral is implied, what side the note documents, what
/// confirmation is recorded, and the refusal (if any) the current
/// confirmation state would produce. Derived by the same functions the
/// signing gate uses, so what the surgeon reads is what the store will
/// enforce.
public struct SigningPreview: Sendable, Equatable {
    /// The derived procedure's name, or nil when no procedure is in the
    /// derivation — the note-willingness refusal owns that case, and
    /// the interlocks add nothing to it.
    public let procedureName: String?
    /// The never-events the signing flow walks, in catalog order.
    public let events: [NeverEvent]
    /// True when the procedure/codes imply bilateral surgery.
    public let bilateralImplied: Bool
    /// The canonical documented side (left/right/bilateral), or nil.
    public let documentedSide: String?
    /// The confirmation recorded at the coding step, if any.
    public let confirmation: LateralityConfirmation?
    /// The refusal the current confirmation state produces — a
    /// wrong-side stop or a not-required finding — or nil when the
    /// confirmation state is clean. Rendered verbatim; the gate
    /// reproduces the same sentence at signing.
    public let confirmationRefusal: String?
}

// MARK: - The interlocks

/// Mission 3.3's interlock core: the never-events catalog, implant
/// unit/count validation, the bilateral confirmation rule, and the
/// signing gate that walks all three. Pure functions over the existing
/// engine outputs — no parallel derivation, no state, no I/O.
public enum SafetyInterlocks {

    // MARK: Bilateral implication

    /// True when the case implies bilateral surgery: the documented
    /// laterality is bilateral, or a coding rendering carries the
    /// bilateral (-50) modifier. Both signals name the same fact one
    /// layer apart; checking both keeps a hand-entered rendering honest.
    public static func bilateralImplied(parse: ScribeParse,
                                        codeRenderings: [String]) -> Bool {
        if normalizedSide(parse.fragments.laterality) == "bilateral" { return true }
        return codeRenderings.contains { $0.contains("-50") }
    }

    // MARK: Implant unit/count validation

    /// The plausible documented implant-volume range in cc, inclusive.
    /// Breast implants run ~80–800 cc, tissue expanders higher; the
    /// bounds are the honest outside envelope, not a fitting guide.
    static let plausibleImplantVolumeCC = 50.0...2000.0

    /// Validate implant records for unit and count sanity. Every
    /// refusal is a sentence naming the offending field; nothing is
    /// coerced, dropped, or "fixed" — a nonsense value stays visible
    /// until the dictation is corrected. `laterality` is the
    /// documented side (nil/none when the case documents no side).
    public static func implantRefusals(_ implants: [ImplantRecord],
                                       laterality: String?) -> [String] {
        var refusals: [String] = []
        for implant in implants {
            // Unit/quantity sanity: the parser's size field is a bare
            // positive decimal number (the cc/mL unit was required in
            // the sentence for the record to exist at all). Anything
            // else — letters inside the number, zero, negatives — is a
            // nonsense quantity or unit, and the gate refuses it.
            guard let volume = Double(implant.size), volume > 0 else {
                refusals.append(
                    "Implant size \"\(implant.size)\" is not a valid implant volume in cc — refusing rather than guessing the quantity or the unit. Correct the dictated implant size and re-parse.")
                continue
            }
            guard plausibleImplantVolumeCC.contains(volume) else {
                refusals.append(
                    "Implant size \(implant.size) cc is outside the plausible implant-volume range (\(Int(plausibleImplantVolumeCC.lowerBound))–\(Int(plausibleImplantVolumeCC.upperBound)) cc) — refusing rather than guessing. Correct the dictated implant size and re-parse.")
                continue
            }
        }
        // Count sanity: how many distinct implant lines the documented
        // side can carry. One line covers a shared size; a unilateral
        // case can document at most one device line, a bilateral case
        // at most two (one per side). More is count nonsense, and the
        // interlock refuses to pick which line is real.
        let side = normalizedSide(laterality)
        let allowedLines = side == "bilateral" ? 2 : 1
        if implants.count > allowedLines {
            let sidePhrase = side.map { "a \($0) case" } ?? "a case with no side documented"
            refusals.append(
                "\(implants.count) distinct implant lines are documented for \(sidePhrase) — at most \(allowedLines) \(allowedLines == 1 ? "is" : "are") plausible. The interlock refuses to choose which line is real; reconcile the implant dictation before signing.")
        }
        return refusals
    }

    // MARK: The signing preview

    /// Derive the interlock state the surfaces render — the same
    /// derivation the signing gate enforces, so preview and gate can
    /// never disagree. `codeRenderings` carries the coding renderings
    /// in view at the calling surface (suggestions plus approvals on
    /// the review screen; the record's approved renderings at signing).
    public static func signingPreview(parse: ScribeParse,
                                      codeRenderings: [String],
                                      confirmation: LateralityConfirmation?) -> SigningPreview {
        guard let procedure = parse.procedure else {
            return SigningPreview(procedureName: nil, events: [], bilateralImplied: false,
                                  documentedSide: nil, confirmation: nil,
                                  confirmationRefusal: nil)
        }
        let implied = bilateralImplied(parse: parse, codeRenderings: codeRenderings)
        let side = normalizedSide(parse.fragments.laterality)
        return SigningPreview(
            procedureName: procedure.name,
            events: NeverEventCatalog.events(for: procedure),
            bilateralImplied: implied,
            documentedSide: side,
            confirmation: confirmation,
            confirmationRefusal: confirmationRefusal(bilateralImplied: implied,
                                                     documentedSide: side,
                                                     confirmation: confirmation))
    }

    // MARK: The signing gate

    /// The named refusals that block signing, in fixed order: unchecked
    /// never-events (catalog order), unknown checked ids (walkthrough
    /// order), implant unit/count findings (record order), then the
    /// laterality-confirmation finding. Empty means the walkthrough
    /// stands behind the signature. The gate composes the same engine
    /// outputs the note builder already ruled on — it adds the
    /// surgeon's explicit walkthrough, never a second opinion about the
    /// clinical content.
    public static func signingRefusals(parse: ScribeParse,
                                       approvedCodeRenderings: [String],
                                       walkthrough: InterlockWalkthrough) -> [String] {
        guard let procedure = parse.procedure else { return [] }
        var refusals: [String] = []

        // The never-events walk: every event on the procedure's
        // checklist must be explicitly reviewed; a checked id the
        // catalog does not carry is refused — the walkthrough confirms
        // what this procedure's checklist says, nothing else counts.
        let events = NeverEventCatalog.events(for: procedure)
        let checked = Set(walkthrough.checkedNeverEventIDs)
        for event in events where !checked.contains(event.id) {
            refusals.append(
                "Never-event unchecked: \(event.sentence) Review every never-event on \(procedure.name)'s checklist in the sign sheet — an unchecked never-event blocks the signature.")
        }
        let known = Set(events.map(\.id))
        for id in walkthrough.checkedNeverEventIDs where !known.contains(id) {
            refusals.append(
                "Checked item \"\(id)\" is not on \(procedure.name)'s never-events checklist — the walkthrough cannot confirm events this procedure does not carry. Review the checklist as cataloged.")
        }

        // Implant unit/count validation, exactly where the builder
        // rules: only a procedure that declares implant fields carries
        // them into the note.
        if procedure.requiresImplantFields, let implants = parse.fragments.implants {
            refusals.append(contentsOf: implantRefusals(
                implants, laterality: normalizedSide(parse.fragments.laterality)))
        }

        // The laterality confirmation: demanded when bilateral is
        // implied, exact when present.
        refusals.append(contentsOf: confirmationRefusals(
            procedureName: procedure.name,
            bilateralImplied: bilateralImplied(parse: parse, codeRenderings: approvedCodeRenderings),
            documentedSide: normalizedSide(parse.fragments.laterality),
            confirmation: walkthrough.lateralityConfirmation))
        return refusals
    }

    // MARK: - Confirmation rule (one truth)

    /// The confirmation findings for a walkthrough: wrong-side stop,
    /// unconfirmed bilateral, or a stale confirmation — at most one,
    /// in that precedence. A confirmed side that CONTRADICTS the
    /// documented laterality is the wrong-side never-event itself and
    /// outranks everything: it stops hard, whichever case it occurs on.
    private static func confirmationRefusals(procedureName: String,
                                             bilateralImplied: Bool,
                                             documentedSide: String?,
                                             confirmation: LateralityConfirmation?) -> [String] {
        guard let refusal = confirmationRefusal(bilateralImplied: bilateralImplied,
                                                documentedSide: documentedSide,
                                                confirmation: confirmation) else { return [] }
        return [refusal]
    }

    /// The single confirmation finding for the current state, or nil
    /// when clean. Shared by the preview (what the coding step and
    /// sign sheet render) and the gate (what signing enforces).
    static func confirmationRefusal(bilateralImplied: Bool,
                                    documentedSide: String?,
                                    confirmation: LateralityConfirmation?) -> String? {
        guard let confirmation else {
            guard bilateralImplied else { return nil }
            return "Bilateral confirmation required: this case's procedure and codes imply bilateral surgery, and no left/right/bilateral confirmation has been recorded at the coding step. Confirm the operative side in the coding section of the review screen — an unconfirmed bilateral case cannot be signed."
        }
        let confirmed = confirmation.side
        // Wrong-side stop: the recorded confirmation contradicts the
        // side the derivation documents. This is the never-event —
        // refuse hard, name both sides, never reconcile silently.
        if let documented = documentedSide, confirmed != documented {
            return "WRONG-SIDE STOP — the note documents \(documented) but the recorded laterality confirmation says \(confirmed). Wrong-side is a never-event; signing is refused until the side is reconciled on the review screen. The app will not guess which side is correct."
        }
        // A confirmation on a case that does not imply bilateral is a
        // stale act riding the record — surfaced, never carried into a
        // signature silently.
        guard bilateralImplied else {
            return "Laterality confirmation not required: this case does not imply bilateral surgery, yet a \(confirmed) confirmation is recorded. Clear the confirmation in the coding section so the walkthrough states only what this case demands."
        }
        return nil
    }

    // MARK: - Side vocabulary (the engine's three sides, nothing else)

    private static let validSides = ["left", "right", "bilateral"]

    /// Normalize a documented side to its canonical form, or nil when
    /// absent or not exactly one of the three accepted sides — the same
    /// rule the engine, builder, and coding pass enforce.
    private static func normalizedSide(_ side: String?) -> String? {
        guard let trimmed = side?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              validSides.contains(trimmed) else { return nil }
        return trimmed
    }
}

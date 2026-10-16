// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

// Wave-2 review fix (F2/F3, report findings 2 and 3) — the augmentation
// acceptance SESSION: the check-gated state machine that owns the
// acceptance lifecycle (report → accept → re-review → reconcile). The
// app's ScribeModel holds and forwards to it, never decides — the same
// doctrine every other derivation decision already follows.
//
// What went wrong before (the red-team's HIGH finding): acceptance was
// keyed by the suggestion's `pass:field` id, so a re-review that quoted
// a different current value or proposed a different value under the
// SAME id left the old acceptance masquerading as acceptance of a new
// proposal — model text stayed in the note with `.deterministic`
// provenance and no live acceptance record, and the gate was
// structurally blind to it.
//
// The doctrine here:
// - ACCEPTANCE IS AN OVERRIDE IDENTITY (field + the note value the
//   suggestion quoted + the value it proposed) — the same triple the
//   pipeline verifies. The id is display bookkeeping, never identity.
// - A NEW REPORT NEVER RE-KEYS AN ACCEPTANCE. Acceptances whose
//   identity the new report does not carry are ORPHANED: dropped from
//   the accepted set (they no longer stand behind anything) while
//   their overrides keep riding the derivation — the note never
//   changes silently under the surgeon — and the G5 gate FAILS the
//   orphan trail until the surgeon resolves it (accept supersedes,
//   reject reverts). Nothing reverts, nothing re-applies, silently.
// - RECONCILE NEVER DROPS SILENTLY: an acceptance whose override the
//   pipeline refused (the note changed under it) leaves the accepted
//   set and the riding trail, and the drop is RETURNED so the caller
//   surfaces it (notice + undo point). The model forwards; the session
//   decides.

/// The surgeon's field-by-field acceptance session for one derivation
/// state. Pure value semantics: same inputs, same state — the app
/// drives it from the review surface, the checks drive it directly.
public struct AugmentationSession: Equatable {

    /// One acceptance's identity: the field, the note value the
    /// suggestion quoted (the override's old value), and the value it
    /// proposed (the override's new value). A re-review's suggestion
    /// carries a DIFFERENT identity under the same `pass:field` id —
    /// and that difference is exactly the desync this type closes.
    public struct Identity: Hashable, Sendable {
        public let field: NoteField
        public let oldValue: String
        public let newValue: String

        public init(field: NoteField, oldValue: String, newValue: String) {
            self.field = field
            self.oldValue = oldValue
            self.newValue = newValue
        }

        public init(suggestion: FieldSuggestion) {
            self.init(field: suggestion.field,
                      oldValue: suggestion.currentValue,
                      newValue: suggestion.proposedValue)
        }

        /// The identity of an override record (its old/new note-field
        /// payloads), or nil when the override is not a note-field
        /// override.
        public init?(override: PipelineOverride) {
            guard case .noteField(let field, let newValue) = override.newValue,
                  case .noteField(let oldField, let oldValue) = override.oldValue,
                  field == oldField else { return nil }
            self.init(field: field, oldValue: oldValue, newValue: newValue)
        }

        /// A stable string rendering (undo-state storage and the
        /// model's published bookkeeping). The separator is not
        /// escaped: keys are session-internal currency, never parsed
        /// back — content round-trips through the override records.
        public var key: String {
            "\(field.rawValue)|\(oldValue)|\(newValue)"
        }
    }

    /// The report the acceptances were made against (replaced only
    /// through `replaceReport`).
    public private(set) var report: AugmentationReport?

    /// The accepted suggestions, keyed by override identity. Only
    /// identities still live in the current report stay here —
    /// `replaceReport` orphans the rest.
    private var accepted: [Identity: FieldSuggestion] = [:]

    /// The override records riding the derivation, in application
    /// order: one per live acceptance, PLUS any orphaned by a
    /// re-review — an orphan keeps applying (the note the surgeon
    /// reviewed must not change silently) and the G5 gate fails it
    /// (Rule 4) until the surgeon resolves it.
    public private(set) var ridingOverrides: [PipelineOverride] = []

    public init(report: AugmentationReport? = nil) {
        self.report = report
    }

    // MARK: Reading acceptance

    /// The accepted suggestions still live in the current report, in
    /// the report's canonical order — the set the provenance stamps
    /// and the gate's accepted evidence are built from.
    public var acceptedSuggestions: [FieldSuggestion] {
        guard let report else { return [] }
        return report.suggestions.filter { suggestion in
            accepted[Identity(suggestion: suggestion)] != nil
        }
    }

    /// The accepted identities as stable keys (the undo timeline's and
    /// the model's published bookkeeping).
    public var acceptedIdentities: Set<String> {
        Set(acceptedSuggestions.map { Identity(suggestion: $0).key })
    }

    public func isAccepted(_ suggestion: FieldSuggestion) -> Bool {
        accepted[Identity(suggestion: suggestion)] != nil
    }

    // MARK: Mutating acceptance

    /// Accept one suggestion: its override joins the riding trail. An
    /// acceptance SUPERSEDES any orphaned override on the same field
    /// whose value the suggestion quotes as current — the surgeon is
    /// accepting a proposal built on top of the orphaned value, so the
    /// newest acceptance (and its provenance trail) replaces the old.
    public mutating func accept(_ suggestion: FieldSuggestion, surgeon: String, at: Date) {
        let identity = Identity(suggestion: suggestion)
        supersedeOrphan(quoted: suggestion)
        accepted[identity] = suggestion
        if !ridingOverrides.contains(where: { Identity(override: $0) == identity }) {
            ridingOverrides.append(contentsOf:
                AugmentationAcceptance.overrides(for: [suggestion], surgeon: surgeon, at: at))
        }
    }

    /// Reject (or un-accept) one suggestion: its override leaves the
    /// trail. Rejecting a pending suggestion that quotes an orphaned
    /// value resolves the orphan too — the trail reverts to what the
    /// deterministic core stands behind, never a value with no
    /// acceptance behind it.
    public mutating func reject(_ suggestion: FieldSuggestion) {
        let identity = Identity(suggestion: suggestion)
        accepted.removeValue(forKey: identity)
        var next = ridingOverrides
        next.removeAll { override in
            guard let ridingIdentity = Identity(override: override) else { return false }
            if ridingIdentity == identity { return true }
            // The orphan this pending suggestion was quoted against.
            return overrideQuotes(override, field: suggestion.field, value: suggestion.currentValue)
        }
        ridingOverrides = next
    }

    /// A new report landed. Acceptances whose identity the new report
    /// does not carry are ORPHANED — dropped from the accepted set,
    /// never re-keyed — and returned so the caller surfaces them;
    /// their overrides keep riding (the gate fails the orphan trail;
    /// the note does not change under the surgeon).
    @discardableResult
    public mutating func replaceReport(_ report: AugmentationReport) -> [FieldSuggestion] {
        let previous = accepted
        self.report = report
        accepted = [:]
        var orphaned: [FieldSuggestion] = []
        for (identity, suggestion) in previous {
            let stillLive = report.suggestions.contains { Identity(suggestion: $0) == identity }
            if stillLive {
                accepted[identity] = suggestion
            } else {
                orphaned.append(suggestion)
            }
        }
        return orphaned
    }

    /// Drop acceptances whose overrides the pipeline refused (the note
    /// changed under them) and remove the refused overrides from the
    /// riding trail — nothing re-applies silently. Returns the dropped
    /// acceptances so the caller surfaces the drop (notice + undo
    /// point). Applied overrides stay ridden — orphans included: their
    /// resolution is the surgeon's, not reconcile's.
    @discardableResult
    public mutating func reconcile(appliedOverrides: [PipelineOverride]) -> [FieldSuggestion] {
        let appliedIdentities = Set(appliedOverrides.compactMap(Identity.init(override:)))
        var dropped: [FieldSuggestion] = []
        for (identity, suggestion) in accepted where !appliedIdentities.contains(identity) {
            accepted.removeValue(forKey: identity)
            dropped.append(suggestion)
        }
        ridingOverrides.removeAll { override in
            guard let identity = Identity(override: override) else { return false }
            return !appliedIdentities.contains(identity)
        }
        return dropped
    }

    /// Restore an undo-timeline state (⌘Z/⌘⇧Z, a version restore): the
    /// override records carry the acceptance content verbatim (field +
    /// old + new); the identity keys name which of them the surgeon
    /// had accepted. The report is NOT restored — it belongs to the
    /// review surface's own state — so only identities live in the
    /// current report count as accepted afterward.
    public mutating func restore(ids: Set<String>, overrides: [PipelineOverride]) {
        ridingOverrides = overrides.filter { override in
            guard let identity = Identity(override: override) else { return false }
            return ids.contains(identity.key)
        }
        accepted = [:]
        guard let report else { return }
        for suggestion in report.suggestions {
            let identity = Identity(suggestion: suggestion)
            if ridingOverrides.contains(where: { Identity(override: $0) == identity }) {
                accepted[identity] = suggestion
            }
        }
    }

    /// Drop the report, every acceptance, and the whole riding trail
    /// (a fresh parse, a new note, a case open).
    public mutating func reset() {
        report = nil
        accepted = [:]
        ridingOverrides = []
    }

    // MARK: The gate

    /// The G5 verdict on the current state — the exact computation the
    /// app's `ScribeModel.agentOutputGateVerdict` forwards to. Nil
    /// when there is no report or no note: the deterministic floor
    /// never blocks a release.
    public func gateVerdict(note: ProvenancedNote?,
                            appliedOverrides: [PipelineOverride]) -> AgentOutputGate.Verdict? {
        guard let report, let note else { return nil }
        let live = acceptedSuggestions
        return AgentOutputGate.inspect(AgentOutputGate.Evidence(
            note: AugmentationAcceptance.stampedNote(
                note, accepted: live, appliedOverrides: appliedOverrides),
            suggestions: report.suggestions,
            accepted: live,
            appliedOverrides: appliedOverrides))
    }

    // MARK: Private

    /// Remove any riding override on `field` whose applied value is
    /// `value` (the orphan a newer proposal quotes as current), and
    /// any override already carrying this identity. The acceptance
    /// that replaces them records its own honest old/new trail.
    private mutating func supersedeOrphan(quoted suggestion: FieldSuggestion) {
        var next = ridingOverrides
        next.removeAll { override in
            Identity(override: override) == Identity(suggestion: suggestion)
                || overrideQuotes(override, field: suggestion.field, value: suggestion.currentValue)
        }
        ridingOverrides = next
    }

    /// True when the override applies `value` to `field` (its new
    /// payload) — the shape of an orphan a proposal builds on.
    private func overrideQuotes(_ override: PipelineOverride, field: NoteField, value: String) -> Bool {
        guard case .noteField(let overrideField, let newValue) = override.newValue else { return false }
        return overrideField == field && newValue == value
    }
}

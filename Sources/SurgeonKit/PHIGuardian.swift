// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

// Mission 5.1 (Wave 5 — Trust): the PHI Guardian — the scrub surface as
// a first-class destination. The surgeon walks a document
// candidate-by-candidate: a side-by-side BEFORE/AFTER over the full
// text, an accept/reject decision on every finding, and surrogate
// editing for the value fakes the core rendered.
//
// The doctrine this layer answers to:
//
// - THE CORE OWNS EVERY DECISION THE SURFACE RENDERS. Candidates, their
//   classes, their rendered replacements, the risk grade, and surrogate
//   EDITABILITY all come from `DeIdentifier.process` — this file holds
//   zero detection and zero replacement logic (check-pinned: no
//   detection pattern, exactly one core scrub call).
// - REFUSE, DON'T GUESS. An unknown candidate id, a non-editable
//   rendering, or an empty surrogate edit refuses: nothing is recorded,
//   nothing changes, the caller is told.
// - THE SURGEON SIGNS EVERYTHING. Every accept, reject, and surrogate
//   edit is recorded (candidate id, action, when) — none silent — and
//   the whole trail replays byte-exact over a fresh walk.
// - THE SEAL IS DETERMINISTIC. SHA-256 over the final text plus the
//   decision records with timestamps deliberately absent: replaying the
//   same decisions re-seals identically at any later instant. No RNG,
//   no clock, no network (ADR-003).

import CryptoKit
import Foundation

/// What the surgeon did with one walk candidate.
public enum PHIGuardianAction: String, Codable, Sendable, Equatable {
    /// Accept the candidate: the core's rendering stands in the AFTER.
    case kept
    /// Reject the candidate: the original bytes return to the AFTER.
    case restored
    /// Re-author the value surrogate the core rendered.
    case surrogateEdited
}

/// One recorded decision — the surgeon's signature on a candidate.
/// Carries the candidate id (class + offsets — never the original text),
/// the action, the edited surrogate when the action is `.surrogateEdited`
/// (a fictional value by design), and the caller-supplied instant.
public struct PHIGuardianDecision: Equatable, Sendable {
    public let candidateID: String
    public let action: PHIGuardianAction
    public let editedSurrogate: String?
    public let instant: Date

    public init(candidateID: String, action: PHIGuardianAction,
                editedSurrogate: String? = nil, instant: Date) {
        self.candidateID = candidateID
        self.action = action
        self.editedSurrogate = editedSurrogate
        self.instant = instant
    }
}

/// One walkable finding: the original span (UTF-8 offsets into the
/// document — NERLink's coordinate system), the rendering the core
/// produced for it (verbatim bytes of the core's scrubbed output), and
/// whether that rendering is an editable value surrogate.
public struct PHIGuardianCandidate: Equatable, Sendable, Identifiable {
    public let id: String
    public let kind: DeIdKind
    public let original: String
    public let rendered: String
    public let documentLowerBound: Int
    public let documentUpperBound: Int
    public let surrogateEditable: Bool

    /// Stable identity: class + document offsets, the same vocabulary as
    /// NERLink's suggestion ids. Carries no text — safe to log.
    static func identify(kind: DeIdKind, lower: Int, upper: Int) -> String {
        "phig:\(kind.rawValue):\(lower):\(upper)"
    }
}

/// One BEFORE or AFTER run: verbatim document text, or one candidate's
/// effective rendering. `candidateID` nil means the run is verbatim.
public struct PHIGuardianSegment: Equatable, Sendable {
    public let text: String
    public let candidateID: String?
}

/// A document prepared for the walk: the full candidate list in
/// document order, the core's own scrubbed output (the zero-decisions
/// AFTER), and the core's grade/report for the artifact header.
public struct PHIGuardianWalk: Equatable, Sendable {
    public let document: String
    public let candidates: [PHIGuardianCandidate]
    public let coreScrubbed: String
    public let riskGrade: DeIdRiskGrade
    public let redactionReport: String

    /// The BEFORE side as segments: every candidate's original span
    /// marked, verbatim text between them.
    public var segments: [PHIGuardianSegment] {
        PHIGuardian.segments(document: document, candidates: candidates) { $0.original }
    }
}

/// The finished artifact: the walked AFTER text, the complete decision
/// trail, the core's risk grade, and the deterministic seal.
public struct PHIGuardianArtifact: Equatable, Sendable {
    public let before: String
    public let after: String
    public let decisions: [PHIGuardianDecision]
    public let riskGrade: DeIdRiskGrade
    public let seal: String
}

public enum PHIGuardian {

    /// Walk a document under the SAME pipeline the teaching copy scrubs
    /// with: surrogate mode, teaching profile, the practice roster, and
    /// the surgeon-accepted NER augmentation. Every candidate, rendering,
    /// grade, and editability bit comes from that one core call.
    public static func walk(document: String,
                            knownNames: Set<String> = [],
                            augmenting provider: (any NERProvider)? = nil) -> PHIGuardianWalk {
        let result = DeIdentifier.process(document, mode: .surrogate, profile: .teaching,
                                          knownNames: knownNames, augmenting: provider)
        let utf8 = document.utf8
        let candidates = result.renderings.map { rendering -> PHIGuardianCandidate in
            let finding = rendering.finding
            let lower = utf8.distance(from: utf8.startIndex, to: finding.range.lowerBound)
            let upper = utf8.distance(from: utf8.startIndex, to: finding.range.upperBound)
            return PHIGuardianCandidate(
                id: PHIGuardianCandidate.identify(kind: finding.kind, lower: lower, upper: upper),
                kind: finding.kind,
                original: finding.original,
                rendered: rendering.rendered,
                documentLowerBound: lower,
                documentUpperBound: upper,
                surrogateEditable: DeIdentifier.rendersSurrogateValue(kind: finding.kind))
        }
        return PHIGuardianWalk(document: document, candidates: candidates,
                               coreScrubbed: result.scrubbed,
                               riskGrade: result.riskGrade,
                               redactionReport: result.redactionReport())
    }

    /// The deterministic seal: SHA-256 over the AFTER text plus every
    /// decision record (id, action, edited surrogate) — timestamps
    /// deliberately absent, so the same decisions re-seal byte-identical
    /// whenever they are replayed. Record separators are control
    /// characters no candidate id or surrogate value can contain.
    static func seal(after: String, decisions: [PHIGuardianDecision]) -> String {
        var canonical = after
        for decision in decisions {
            canonical += "\u{1e}\(decision.candidateID)\u{1f}\(decision.action.rawValue)\u{1f}\(decision.editedSurrogate ?? "")"
        }
        return SHA256.hash(data: Data(canonical.utf8))
            .map { String(format: "%02x", $0) }.joined()
    }

    /// Shared BEFORE/AFTER segmentation: verbatim gaps between the
    /// candidates' document offsets, each candidate rendered through
    /// `rendering` (original for BEFORE, effective for AFTER).
    static func segments(document: String, candidates: [PHIGuardianCandidate],
                         rendering: (PHIGuardianCandidate) -> String) -> [PHIGuardianSegment] {
        var segments: [PHIGuardianSegment] = []
        let bytes = Array(document.utf8)
        var cursor = 0
        func verbatim(_ upper: Int) {
            guard cursor < upper else { return }
            segments.append(PHIGuardianSegment(
                text: String(decoding: bytes[cursor..<upper], as: UTF8.self), candidateID: nil))
        }
        for candidate in candidates {
            verbatim(candidate.documentLowerBound)
            segments.append(PHIGuardianSegment(text: rendering(candidate), candidateID: candidate.id))
            cursor = candidate.documentUpperBound
        }
        verbatim(bytes.count)
        return segments
    }
}

/// One walk in progress: the walk data plus every decision recorded so
/// far. A value type — the surface owns one, applies decisions through
/// it, and publishes what it returns. All text derivation lives here.
public struct PHIGuardianSession: Equatable, Sendable {
    private let walk: PHIGuardianWalk
    public private(set) var decisions: [PHIGuardianDecision] = []

    public init(walk: PHIGuardianWalk) {
        self.walk = walk
    }

    /// Accept the candidate: the core's rendering stands. The default
    /// posture needs no record; the surgeon's explicit confirmation gets
    /// one (every decision recorded, none silent).
    @discardableResult
    public mutating func keep(_ candidateID: String, at instant: Date) -> Bool {
        guard walk.candidates.contains(where: { $0.id == candidateID }) else { return false }
        decisions.append(PHIGuardianDecision(candidateID: candidateID, action: .kept, instant: instant))
        return true
    }

    /// Reject the candidate: the original bytes return to the AFTER.
    @discardableResult
    public mutating func restore(_ candidateID: String, at instant: Date) -> Bool {
        guard walk.candidates.contains(where: { $0.id == candidateID }) else { return false }
        decisions.append(PHIGuardianDecision(candidateID: candidateID, action: .restored, instant: instant))
        return true
    }

    /// Re-author the value surrogate the core rendered. Refuses — records
    /// nothing, changes nothing — when the candidate is unknown, its
    /// rendering is pinned by the core's rules (not a value surrogate),
    /// or the new value is empty/whitespace.
    @discardableResult
    public mutating func editSurrogate(_ candidateID: String, to newValue: String, at instant: Date) -> Bool {
        guard let candidate = walk.candidates.first(where: { $0.id == candidateID }),
              candidate.surrogateEditable,
              !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        decisions.append(PHIGuardianDecision(candidateID: candidateID, action: .surrogateEdited,
                                             editedSurrogate: newValue, instant: instant))
        return true
    }

    /// The last recorded decision per candidate, in document order — the
    /// effective state the AFTER text renders.
    public var effectiveDecisions: [PHIGuardianDecision] {
        let lastByID = Dictionary(decisions.map { ($0.candidateID, $0) },
                                  uniquingKeysWith: { _, latest in latest })
        return walk.candidates.compactMap { lastByID[$0.id] }
    }

    /// The rendering that stands for one candidate after the decisions:
    /// the original after a restore, the edited surrogate after an edit,
    /// otherwise the core's own rendering.
    public func effectiveRendering(_ candidate: PHIGuardianCandidate) -> String {
        let last = decisions.last { $0.candidateID == candidate.id }
        switch last?.action {
        case .restored: return candidate.original
        case .surrogateEdited: return last?.editedSurrogate ?? candidate.rendered
        default: return candidate.rendered
        }
    }

    /// The effective decision standing on one candidate, if any.
    public func effectiveDecision(on candidateID: String) -> PHIGuardianDecision? {
        decisions.last { $0.candidateID == candidateID }
    }

    /// The AFTER text: the core's scrub with the surgeon's decisions
    /// applied, segment by segment over the full document. With zero
    /// decisions this is byte-identical to the core's scrubbed output.
    public var after: String {
        afterSegments.map(\.text).joined()
    }

    /// The AFTER side as segments, candidates marked at their effective
    /// renderings.
    public var afterSegments: [PHIGuardianSegment] {
        PHIGuardian.segments(document: walk.document, candidates: walk.candidates,
                             rendering: effectiveRendering)
    }

    /// The finished artifact, seal included.
    public var artifact: PHIGuardianArtifact {
        PHIGuardianArtifact(before: walk.document, after: after, decisions: decisions,
                            riskGrade: walk.riskGrade,
                            seal: PHIGuardian.seal(after: after, decisions: decisions))
    }

    /// Replay a recorded decision trail over a fresh walk of the same
    /// document: the artifact (AFTER text, seal, decisions) reproduces
    /// byte-exact. A record the session would refuse (unknown id,
    /// non-editable rendering, empty edit) is refused again and drops
    /// out — replay re-validates, never trusts.
    public static func replay(_ walk: PHIGuardianWalk,
                              decisions: [PHIGuardianDecision]) -> PHIGuardianArtifact {
        var session = PHIGuardianSession(walk: walk)
        for decision in decisions {
            switch decision.action {
            case .kept:
                session.keep(decision.candidateID, at: decision.instant)
            case .restored:
                session.restore(decision.candidateID, at: decision.instant)
            case .surrogateEdited:
                if let edited = decision.editedSurrogate {
                    session.editSurrogate(decision.candidateID, to: edited, at: decision.instant)
                }
            }
        }
        return session.artifact
    }
}

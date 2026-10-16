// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: Apache-2.0

// Mission 2.6 — the NER link layer: where a neural provider's output
// becomes review-candidates the SURGEON adjudicates. Everything the
// mission's doctrine requires is encoded here, on the deterministic
// side of the seam:
//
// - SUGGESTION-ONLY, ALWAYS. A model span becomes a `DeIdSuggestion`
//   — display data with provenance — and nothing else. It reaches a
//   document exclusively through `AcceptedSpansProvider`, which the
//   caller may build ONLY from spans the surgeon accepted; an empty
//   acceptance set yields the byte-for-byte rules-only output (the
//   ADR-004 parity contract, restated at this layer).
// - THE RULES FLOOR WINS, ALWAYS. Novelty is decided by the seam's own
//   merge (`DeIdentifier.detect(text:augmenting:)`): a span overlapping
//   ANY rules finding is not a candidate at all — the model can neither
//   demote a rules candidate nor trade spans with it. This layer never
//   reimplements that resolver; it only reads the merge's outcome.
// - PROVENANCE REUSES MISSION 2.1's VOCABULARY. A suggestion is born
//   `.deterministic`; `.modelAssisted` is stamped exclusively by
//   `NERLink.resolve` for surgeon-ACCEPTED model candidates — the first
//   legitimate production writer of that origin in the codebase, and
//   the only one (source-pinned by NERLinkChecks).
// - NO NETWORK, NO CLOCK, NO RANDOMNESS. The link layer is pure: same
//   text, same provider, same suggestions — every time.

import Foundation

/// Who flagged a de-ID candidate: the deterministic rules, or the
/// neural model proposing something the rules missed.
public enum DeIdSuggestionSource: String, Sendable, Equatable {
    /// A rules finding (`DeIdentifier.detect`) — always applied by the
    /// existing pipeline, never demotable, displayed as the floor.
    case rules
    /// A NOVEL model span (no overlap with any rules finding) — a
    /// suggestion until the surgeon accepts it.
    case model
}

/// One de-ID candidate shown on the review surface: the span text AT
/// the offsets (ground truth by construction), its class, who flagged
/// it, the model's confidence when the model flagged it, and the
/// provenance origin (`.deterministic` at birth — acceptance is the
/// only event that stamps `.modelAssisted`).
public struct DeIdSuggestion: Sendable, Equatable {
    public let original: String
    public let kind: DeIdKind
    /// UTF-8 byte offsets into the source text — the seam's coordinate
    /// system, and the stable identity of the span.
    public let lowerBound: Int
    public let upperBound: Int
    public let source: DeIdSuggestionSource
    /// The provider's own confidence for model-flagged spans (nil for
    /// rules — the rules do not guess).
    public let modelConfidence: Double?
    public let origin: FieldProvenance

    public init(original: String, kind: DeIdKind, lowerBound: Int, upperBound: Int,
                source: DeIdSuggestionSource, modelConfidence: Double?,
                origin: FieldProvenance = .deterministic) {
        self.original = original
        self.kind = kind
        self.lowerBound = lowerBound
        self.upperBound = upperBound
        self.source = source
        self.modelConfidence = modelConfidence
        self.origin = origin
    }

    /// Stable identity for acceptance bookkeeping: source-namespace plus
    /// offsets. Rules candidates carry a `rules:` id that no acceptance
    /// path consumes; model candidates carry the `model:` id the
    /// accepted-spans wrapper matches by.
    public var id: String {
        switch source {
        case .rules: return "rules:\(lowerBound):\(upperBound)"
        case .model: return Self.modelSpanID(lowerBound: lowerBound, upperBound: upperBound)
        }
    }

    /// The id of the model span at these offsets — the key the accepted
    /// set and `AcceptedSpansProvider` agree on.
    public static func modelSpanID(lowerBound: Int, upperBound: Int) -> String {
        "model:\(lowerBound):\(upperBound)"
    }
}

/// The link layer's three pure operations: propose (suggestions from
/// rules + novel model spans), adjudicate (stamp origins for accepted
/// model candidates), and apply (an accepted-only provider for the
/// ADR-004 `process(augmenting:)` path).
public enum NERLink {

    /// The combined candidate list for one text, in document order.
    ///
    /// Rules findings are labeled `.rules`; model spans appear ONLY
    /// where the seam's merge found the rules silent (any span
    /// overlapping a rules finding was discarded by the merge — rules
    /// always win — so what remains here is exactly the recall the
    /// model adds on top of the floor). `provider: nil` — the honest
    /// artifact-absent posture — returns the rules-only list.
    public static func suggestions(for text: String,
                                   augmenting provider: (any NERProvider)?) -> [DeIdSuggestion] {
        let utf8 = text.utf8
        let rules = DeIdentifier.detect(text: text)
        func offsets(_ range: Range<String.Index>) -> (Int, Int) {
            (utf8.distance(from: utf8.startIndex, to: range.lowerBound),
             utf8.distance(from: utf8.startIndex, to: range.upperBound))
        }

        var suggestions = rules.map { finding -> DeIdSuggestion in
            let (lower, upper) = offsets(finding.range)
            return DeIdSuggestion(original: finding.original, kind: finding.kind,
                                  lowerBound: lower, upperBound: upper,
                                  source: .rules, modelConfidence: nil)
        }

        if let provider {
            // The merge is the seam's; this layer only reads its verdict.
            // Novel findings (post-validation, post-resolution, provably
            // non-overlapping with every rules finding) are the model's
            // additions; the provider's raw spans supply the confidence
            // for display — matched by offsets, never trusted for text
            // or class (the finding AT the offsets is the ground truth).
            let merged = DeIdentifier.detect(text: text, augmenting: provider)
            let spans = provider.findPII(text)
            for finding in merged
            where !rules.contains(where: { $0.range.overlaps(finding.range) }) {
                let (lower, upper) = offsets(finding.range)
                let confidence = spans.first {
                    $0.lowerBound == lower && $0.upperBound == upper
                }?.confidence
                suggestions.append(DeIdSuggestion(
                    original: finding.original, kind: finding.kind,
                    lowerBound: lower, upperBound: upper,
                    source: .model, modelConfidence: confidence))
            }
        }

        // Document order, deterministically: by start, then longest
        // span, then class name. (Rules findings may legitimately
        // overlap each other — the resolver settles that at scrub time.)
        return suggestions.sorted {
            if $0.lowerBound != $1.lowerBound { return $0.lowerBound < $1.lowerBound }
            if $0.upperBound != $1.upperBound { return $0.upperBound > $1.upperBound }
            return $0.kind.rawValue < $1.kind.rawValue
        }
    }

    /// Stamp provenance for the surgeon's decisions: every ACCEPTED
    /// model candidate becomes `.modelAssisted` — the one legitimate
    /// production write of that origin — and nothing else changes.
    /// Rules candidates are returned untouched whatever the accepted
    /// set claims (the floor is not accept/reject-able here).
    public static func resolve(_ suggestions: [DeIdSuggestion],
                               accepted: Set<String>) -> [DeIdSuggestion] {
        suggestions.map { suggestion in
            guard suggestion.source == .model, accepted.contains(suggestion.id) else {
                return suggestion
            }
            return DeIdSuggestion(
                original: suggestion.original, kind: suggestion.kind,
                lowerBound: suggestion.lowerBound, upperBound: suggestion.upperBound,
                source: .model, modelConfidence: suggestion.modelConfidence,
                origin: .modelAssisted)
        }
    }

    /// Build the provider that carries a model into `DeIdentifier
    /// .process(augmenting:)`: the base provider filtered to exactly
    /// the spans the surgeon accepted (matched by offsets). An empty
    /// accepted set produces a provider the seam ignores — call sites
    /// pass nil instead when nothing is accepted, and the checks pin
    /// both postures byte-identical.
    public static func acceptedSpans(from provider: any NERProvider,
                                     accepted: Set<String>) -> any NERProvider {
        AcceptedSpansProvider(base: provider, accepted: accepted)
    }
}

/// The acceptance gate as a provider: returns ONLY the base provider's
/// spans whose offsets the surgeon accepted. Spans the rules already
/// own can never reach the accepted set through the suggestion surface
/// — and even a crafted id for an overlapping span changes nothing,
/// because the seam's merge discards it again on the far side (the
/// rules floor is enforced twice, by construction).
public struct AcceptedSpansProvider: NERProvider, Sendable {
    public let name = "accepted-model-spans"

    private let base: any NERProvider
    private let accepted: Set<String>

    public init(base: any NERProvider, accepted: Set<String>) {
        self.base = base
        self.accepted = accepted
    }

    public func findPII(_ text: String) -> [NERSpan] {
        base.findPII(text).filter {
            accepted.contains(DeIdSuggestion.modelSpanID(lowerBound: $0.lowerBound,
                                                         upperBound: $0.upperBound))
        }
    }
}

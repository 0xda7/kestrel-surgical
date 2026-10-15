// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: Apache-2.0

// The NER provider seam (docs/inference-plan.md §3, v1 NER): the plug point
// a future ONNX Runtime provider (OpenMed's token-classification exports)
// will occupy. MedKit-bound like DeIdentifier itself: Foundation-only,
// UI-free, free of Kestrel app types, staged for extraction into the
// standalone `kestrel-medkit` package.
//
// Doctrine encoded here (the seam never gets to bend it):
// - THE RULES FLOOR WINS, ALWAYS. A provider AUGMENTS the deterministic
//   detectors and never overrides them: at every overlap the rule finding
//   keeps the span and the model span is discarded. A model can only ever
//   ADD recall on text the rules found nothing in.
// - LOW CONFIDENCE ROUTES TO HUMANS. Below 0.5 a model span becomes a
//   review candidate, never a replacement — the DNI-typo doctrine applied
//   to models: a probably-real identifier that might be wrong is for the
//   human to adjudicate, not to silently scrub or silently keep.
// - HOSTILE MODEL OUTPUT IS DATA, NOT TRUST. Spans with out-of-bounds,
//   inverted, or mid-scalar UTF-8 offsets, or non-finite confidence, are
//   dropped without a crash and without corrupting the rules findings.
// - BYTE-EXACT PARITY AT nil. `detect(text:augmenting: nil)` returns the
//   rules pipeline verbatim — the contract that lets the ONNX mission land
//   without re-proving today's behavior.

import Foundation

/// One model-proposed identifier span, with confidence (0...1).
///
/// Offsets are UTF-8 byte offsets into the input string — the coordinate
/// system token classifiers emit — and must land on scalar boundaries to
/// count; anything else is hostile or broken output and is dropped.
///
/// Public since the v1 NER mission (ADR-004): this is the currency of the
/// SurgeonKit→MedKitNER seam.
public struct NERSpan: Sendable, Equatable {
    public let text: String
    public let kind: DeIdKind
    public let lowerBound: Int      // UTF-8 offset into the input
    public let upperBound: Int
    public let confidence: Double

    public init(text: String, kind: DeIdKind, lowerBound: Int, upperBound: Int, confidence: Double) {
        self.text = text
        self.kind = kind
        self.lowerBound = lowerBound
        self.upperBound = upperBound
        self.confidence = confidence
    }
}

/// The plug point for neural PII detection. The rules engine is the floor;
/// a provider AUGMENTS it and never overrides it (`DeIdentifier.detect(
/// text:augmenting:)` decides; see the doctrine above). A provider runs
/// locally against embedded artifacts or a locally configured endpoint —
/// nothing behind this protocol may touch the network on its own.
public protocol NERProvider: Sendable {
    var name: String { get }
    func findPII(_ text: String) -> [NERSpan]
}

/// The deterministic floor: DeIdentifier's rule detectors exposed as a
/// provider with confidence 1.0 — used for parity testing and as the
/// identity default when no model provider is configured.
struct RulesNERProvider: NERProvider {
    let name = "rules-v0"

    func findPII(_ text: String) -> [NERSpan] {
        let utf8 = text.utf8
        return DeIdentifier.detect(text: text).map { finding in
            NERSpan(
                text: finding.original,
                kind: finding.kind,
                lowerBound: utf8.distance(from: utf8.startIndex, to: finding.range.lowerBound),
                upperBound: utf8.distance(from: utf8.startIndex, to: finding.range.upperBound),
                confidence: 1.0)
        }
    }
}

extension DeIdentifier {
    /// Detection with an optional neural provider merged in. Rules findings
    /// keep priority at every overlap (existing resolver semantics); model
    /// spans convert to findings only where rules found nothing.
    ///
    /// With `provider: nil` this returns exactly what the rules pipeline
    /// alone produces — byte-for-byte — so the seam is a strict superset of
    /// today's behavior. The output is a candidate list in the same shape
    /// `process` consumes (it resolves overlaps itself); model-vs-model
    /// overlaps are pre-resolved here with the same resolver the rules use.
    static func detect(text: String, augmenting provider: (any NERProvider)?) -> [DeIdFinding] {
        merge(rules: detect(text: text), proposedBy: provider, in: text)
    }

    /// The one merge the seam performs: proposed spans that overlap ANY
    /// rules finding (including rules review candidates — a span the rules
    /// already own, for any verdict, is not available to the model) are
    /// discarded; the novel remainder is resolved among itself and
    /// appended. Shared by `detect(text:augmenting:)` and
    /// `process(_:augmenting:)` so caller-level rules findings (the
    /// known-names roster) enjoy the same floor protection.
    static func merge(rules: [DeIdFinding],
                      proposedBy provider: (any NERProvider)?,
                      in text: String) -> [DeIdFinding] {
        guard let provider else { return rules }
        let proposed = provider.findPII(text).compactMap { finding(from: $0, in: text) }
        let novel = proposed.filter { span in
            !rules.contains(where: { span.range.overlaps($0.range) })
        }
        var merged = rules
        merged.append(contentsOf: resolveOverlaps(novel))
        return merged
    }

    /// Converts one provider span to a finding, or nil when the span is
    /// hostile/broken (out of bounds, inverted, empty, mid-scalar, or
    /// non-finite confidence). The finding carries the text AT the span —
    /// ground truth by construction, never the model's claim about it.
    private static func finding(from span: NERSpan, in text: String) -> DeIdFinding? {
        guard span.confidence.isFinite,
              span.lowerBound >= 0, span.lowerBound < span.upperBound
        else { return nil }
        let utf8 = text.utf8
        guard let lower = utf8.index(utf8.startIndex, offsetBy: span.lowerBound, limitedBy: utf8.endIndex),
              let upper = utf8.index(utf8.startIndex, offsetBy: span.upperBound, limitedBy: utf8.endIndex),
              lower.samePosition(in: text.unicodeScalars) != nil,
              upper.samePosition(in: text.unicodeScalars) != nil
        else { return nil }
        let kind: DeIdKind = span.confidence < 0.5 ? .reviewCandidate : span.kind
        return DeIdFinding(kind: kind, range: lower..<upper, original: String(text[lower..<upper]))
    }
}

# Mission — NER provider seam (rules-backed today, ONNX-ready tomorrow)

Repo: `~/KimiK3_Nvidia/kestrel-surgical` (branch `main`, clean)
Date: 2026-10-13 · Executor: atomic agent · Supervisor gate: build green, checks all green, parity exact.

## Purpose

`docs/inference-plan.md` commits to NER v1 via OpenMed's ONNX artifacts
under ONNX Runtime. That runtime adds a package dependency and model
downloads — a separate, network-dependent mission. THIS mission builds the
seam it will plug into, with the current deterministic detectors as the
floor, so that: (a) today's behavior is bit-for-bit unchanged, (b) a model
provider can be added later behind one protocol, (c) the doctrine is
structurally enforced — RULES WIN overlaps against model findings, always.

## Deliverable — `Sources/SurgeonKit/NERProvider.swift` (Apache-2.0, MedKit-bound)

```swift
/// One model-proposed identifier span, with confidence (0...1).
struct NERSpan: Sendable, Equatable {
    let text: String
    let kind: DeIdKind
    let lowerBound: Int      // UTF-8 offset into the input
    let upperBound: Int
    let confidence: Double
}

/// The plug point for neural PII detection. The rules engine is the floor;
/// a provider AUGMENTS it and never overrides it (resolveOverlaps decides).
protocol NERProvider: Sendable {
    var name: String { get }
    func findPII(_ text: String) -> [NERSpan]
}

/// The deterministic floor: wraps DeIdentifier's rule detectors as a
/// provider with confidence 1.0 — used for parity testing and as the
/// default when no model provider is configured.
struct RulesNERProvider: NERProvider { ... }

extension DeIdentifier {
    /// Detection with an optional neural provider merged in. Rules findings
    /// keep priority at every overlap (existing resolver semantics); model
    /// spans convert to findings only where rules found nothing.
    static func detect(text: String, augmenting provider: (any NERProvider)?) -> [DeIdFinding]
}
```

Rules of the seam (all enforced by checks):
- `detect(text:)` with `provider: nil` must return EXACTLY what today's
  `detect(text:)` returns — byte-for-byte parity, checked over the entire
  G2 corpus if it exists in the tree, else over a 10-passage fixed set you
  author (synthetic).
- Model spans map by the same `DeIdKind` vocabulary; a span with an offset
  outside the text's bounds is DROPPED (hostile/broken model output must
  never crash or corrupt).
- Confidence below 0.5 → the span becomes a `reviewCandidate`, not a
  replacement (low-confidence model output routes to humans, consistent
  with the DNI-typo doctrine).

## Checks (register all)

1. `testNilProviderIsBitForBitParity` — fixed 10-passage set; parity exact.
2. `testRulesWinOverlapsAgainstModelSpans` — scripted fake provider
   (defined inside the checks, deterministic) proposes a span overlapping a
   rule-found SSN with a different kind → the rule finding survives, the
   model span is discarded.
3. `testLowConfidenceModelSpanBecomesReviewCandidate` — fake provider span
   confidence 0.3, no rule overlap → appears as reviewCandidate, original
   kept, reported.
4. `testOutOfBoundsModelSpanIsDropped` — fake provider returns an impossible
   range → no crash, no finding.
5. `testHighConfidenceNovelSpanIsAccepted` — confidence 0.9, no overlap,
   valid range → finding of the proposed kind.

## Definition of Done

1. `swift build` zero errors, no new warnings; checks ALL green.
2. `DeIdentifier.process` public behavior unchanged (existing checks
   untouched and green — parity is the point of the mission).
3. Journal appended (include your view: anything the ONNX mission must
   know about this seam); NO commit.

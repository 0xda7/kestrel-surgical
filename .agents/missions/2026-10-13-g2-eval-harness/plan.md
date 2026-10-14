# Mission — G2 De-ID Evaluation Harness (recall we can publish)

Repo: `~/KimiK3_Nvidia/kestrel-surgical` (branch `main`, clean, supervisor
will have committed the 50-procedure library; base ≥ `6839bd3`)
Date: 2026-10-13 · Executor: atomic agent · Supervisor gate: `swift run surgeon-checks` all green.

## Purpose

`evals/eval-strategy.md` promises "de-ID recall ≥ 97%, residual-PII 0" at
1.0. Today nothing measures that. This mission builds the measurement
machine: a deterministic synthetic corpus + a harness that scores the REAL
`DeIdentifier` per identifier class, reports recall/precision/throughput,
and detects residual PII in scrubbed output. The 400-passage density matrix
is a Sprint-5 milestone; this mission lands the machine at ~120 passages
and the checks that make every planted identifier a regression net.

## Doctrine

- **Deterministic corpus, zero randomness.** Passages are built from fixed
  template × value tables — same corpus every run, forever. (The harness
  must never call `random()`: benchmark data has to be reproducible to be
  evidence.)
- **All synthetic.** Fictional names (a fixed roster of invented names),
  555-01xx phones, 900-90-xxxx SSNs, example.com mail, fictional streets.
  Nothing may resemble a real person.
- **Ground truth by construction.** Every planted identifier is recorded
  with its class and exact span; recall is measured against those records —
  not against a second parser.
- **Honesty over flattery.** Classes the detectors don't yet own (e.g.
  unlabeled person names) are REPORTED, not hidden; the report separates
  "covered classes" (expected recall 100% by construction) from
  "not-yet-covered" lists. The harness never massages a number.

## Deliverable 1 — `Sources/SurgeonKit/DeIdEvalHarness.swift` (Apache-2.0, MedKit-bound)

```swift
/// One planted identifier with its class and the exact substring planted.
struct GroundTruthEntry: Sendable, Equatable { let text: String; let kind: DeIdKind }

/// Scored result for one class over the corpus.
struct ClassScore: Sendable, Equatable {
    let kind: DeIdKind
    let planted: Int        // ground-truth entries of this class
    let detected: Int       // findings of this class that match a planted entry
    var recall: Double      // detected / planted (1.0 when planted == 0)
}

/// One passage: synthetic text plus what was planted in it.
struct EvalPassage: Sendable, Equatable { let text: String; let planted: [GroundTruthEntry] }

/// The whole corpus, built from fixed tables. Deterministic; ~120 passages.
enum DeIdEvalCorpus {
    static var passages: [EvalPassage]
    /// Classes the current detector set is expected to own end-to-end.
    static var coveredClasses: [DeIdKind]
}

enum DeIdEvalHarness {
    /// Scores the REAL DeIdentifier over the corpus in the given mode.
    static func evaluate(mode: DeIdMode = .mask) -> DeIdEvalReport
    /// True when every scrubbed passage still contains a planted identifier
    /// verbatim (a leak). Zero is the release requirement.
    static func residualLeaks(mode: DeIdMode = .mask) -> [String]
}

struct DeIdEvalReport: Sendable, Equatable {
    let passages: Int
    let scores: [ClassScore]        // sorted by planted desc
    let totalCharacters: Int
    let elapsedMilliseconds: Int    // measured; information only, never a gate
    /// One human-readable block, identical every run: per-class planted/
    /// detected/recall, worst class named, coverage disclaimer line for
    /// classes not yet detector-owned.
    func renderedReport() -> String
}
```

Corpus construction (all in fixed tables inside this file):
- 6 carrier templates (operative-note fragment, clinic note fragment,
  referral letter fragment, teaching-vignette fragment, phone-note fragment,
  discharge summary fragment) — each with slots.
- Value tables: 12 invented two-word names with honorifics; SSNs in the
  900-90-xxxx shape; 555-01xx phones and 555-02xx faxes; example.com emails;
  fictional IPv4s 10.x.x.x; fictional streets ("450 Riveview Avenue" style);
  ZIPs "12345"; labeled NPI (use the classic valid 1234567893 and one
  labeled-invalid 1234567894 planted as an expected REVIEW candidate);
  dates across all supported formats INCLUDING Spanish long-form; labeled
  MRN/patient IDs; lot/serial labels; ages (two ≥ 90, several under).
- Cover every `DeIdKind` the detectors own. `personName` coverage is
  honorific+roster based (the knownNames mechanism) — plant roster names
  AND pass the roster through as `knownNames` the harness supplies, because
  that is the documented v0 name mechanism.
- ~120 passages via template × slot permutations from the fixed tables.

## Deliverable 2 — checks (in SurgeonChecks.swift, `// MARK: - G2 eval harness`, ALL registered)

1. `testEvalCorpusIsDeterministic` — build passages twice; identical.
2. `testEvalCorpusSizeMeetsV0Target` — ≥ 120 passages; every passage has ≥ 1
   planted entry; total planted ≥ 400.
3. `testCoveredClassRecallIsPerfectByConstruction` — for every class in
   `coveredClasses`, recall == 1.0 in mask mode. A miss here is a regression
   net catching a detector change.
4. `testResidualLeaksAreZeroInMaskMode` — `residualLeaks().isEmpty`.
5. `testReportIsDeterministicAndNamesWorstClass` — renderedReport() twice
   identical; contains "recall" and the word "worst".
6. `testSurrogateModeLeaksAreZero` — residualLeaks(mode: .surrogate) empty.

## Definition of Done (verify yourself, in order)

1. `swift build` zero errors, no new warnings.
2. `swift run surgeon-checks` ALL green (89 + 6 = 95 if the library mission
   landed before you; assert nothing about counts — just all green).
3. Any detector gap the corpus EXPOSES (a covered-class miss) is a mission
   failure: fix the corpus-compat boundary or surface it as BLOCKED with the
   exact class and passage — never weaken a detector to pass.
4. Journal appended; NO commit.

# Mission — Patient communications: instruction sheets + consent explainers, EN/ES from day one

Repo: this worktree (branch `factory/comms`, base = `main` @ e7acbbc)
Date: 2026-10-13 · Executor: atomic agent · Supervisor gate: checks all green in THIS worktree.

## Purpose

Epic E5 (Sprint 6) pulled forward: deterministic patient-communication
generation — pre-op and post-op instruction sheets and plain-language
consent explainers per procedure, **English and Spanish together from day
one** (the product spec mandates EN/ES; i18n debt starts at zero).
Deterministic templates over per-procedure data — no LLM, no network.

## Doctrine

- Reading level ~6th grade by construction: short sentences (≤ 15 words
  average per sheet, enforced by check), everyday vocabulary, no clinical
  jargon without a plain-language gloss in the same sentence.
- EN and ES are FIRST-CLASS PAIRS: same fields, same structure, same
  reading-level constraints; a check enforces parity (every EN section has
  its ES counterpart, same count and same field coverage).
- Refusal doctrine: procedures without comms data produce a refusal naming
  what's missing — never a generic sheet. Coverage is explicit data.
- No medical advice beyond instructions: content is generic peri-operative
  guidance (rest, wound care, when to call the office) authored as fixed
  template data in this mission; sheets carry "your surgeon's instructions
  override this sheet" in both languages, always.

## Deliverable 1 — `Sources/SurgeonKit/PatientComms.swift` (LicenseRef-Commercial)

```swift
enum CommsLanguage: String, Sendable, Equatable, CaseIterable { case en, es }

struct InstructionSheet: Sendable, Equatable {
    let procedureName: String        // display name in the sheet language
    let language: CommsLanguage
    let preOp: [String]              // instruction lines, pre-operative
    let postOp: [String]
    let warningSigns: [String]       // call-the-office triggers
    let overrideNotice: String       // the always-present override line
}

struct ConsentExplainer: Sendable, Equatable {
    let procedureName: String
    let language: CommsLanguage
    let goal: String                 // one sentence, plain language
    let whatHappens: [String]        // numbered steps, plain language
    let risks: [String]              // common risks, plain language
    let alternatives: [String]
}

enum PatientComms {
    /// nil + refusal when the procedure has no comms data.
    static func instructionSheet(procedureID: String, language: CommsLanguage) -> Result<InstructionSheet, String>
    static func consentExplainer(procedureID: String, language: CommsLanguage) -> Result<ConsentExplainer, String>
    /// Which procedures carry comms data (explicit, checkable).
    static var coveredProcedureIDs: [String]
}
```

Data: comms content for **12 procedures** (the 10 original + DIEP flap +
tissue expander). Author both languages yourself as fixed tables; Spanish
must be real Spanish (not machine-literal) — simple, correct, formal-usted.

## Deliverable 2 — app surface (minimal, territory-safe)

- `Sources/KestrelSurgicalApp/CommsView.swift` (NEW file only): reachable
  from OutputView via a "Patient sheet" button for the note's procedure;
  language toggle EN/ES; the rendered sheet with Copy and Export .txt
  (same save-panel pattern as OutputView).
- OutputView gains exactly one toolbar button wired to CommsView — keep the
  edit minimal; MainWindow nav is untouched.

## Deliverable 3 — checks (ALL registered)

1. `testCommsCoverageIsExplicit` — coveredProcedureIDs == 12 known ids;
   an uncovered procedure refuses in both languages with a message naming
   the missing data.
2. `testEnglishSpanishParity` — for every covered procedure: same section
   counts (preOp/postOp/warningSigns; goal/steps/risks/alternatives) in
   both languages; override notice present in both.
3. `testReadingLevelShortSentences` — every EN and ES sheet: average
   sentence length ≤ 15 words across preOp+postOp.
4. `testConsentExplainerAlwaysListsAlternatives` — non-empty alternatives
   in both languages for every covered procedure.
5. `testSheetsAreDeterministic` — same procedure+language → identical sheet.

## DoD

1. `swift build` zero errors, no new warnings; checks ALL green (103 + 5).
2. Spanish reviewed for correctness (journal notes any term choices).
3. Journal appended; NO commit.

# Mission — G1 op-note evaluation: note quality we can publish

Repo: this worktree (branch `factory/g1-eval`, base = `main` @ e7acbbc)
Date: 2026-10-13 · Executor: atomic agent · Supervisor gate: `swift run surgeon-checks` all green in THIS worktree.

## Purpose

G2 made de-ID measurable. This mission makes NOTE GENERATION measurable the
same way: a deterministic fixture set of dictations with ground-truth
structured fields, a harness scoring the real `DictationParser` +
`OpNoteBuilder` pipeline (field extraction accuracy, note-structure
completeness), and checks that turn every fixture into a regression net.
The eval-strategy target ("G1 note-structure completeness ≥ 95%") becomes a
number the product prints.

## Doctrine

- Deterministic fixtures: fixed tables, no randomness, all synthetic.
- Ground truth by construction: each fixture carries the exact expected
  fragments and (where parseable) the expected rendered sections.
- Honesty: report field-level precision/recall per field type; fixtures that
  exercise KNOWN gaps (fields v0 does not extract, e.g. specimen weight,
  aspiration volume) are marked `expectedGaps` and reported as such — never
  silently dropped, never counted against the core, never "fixed" by
  weakening a parser check.

## Deliverable 1 — `Sources/SurgeonKit/OpNoteEvalHarness.swift` (LicenseRef-Commercial)

API (adapt names if the code demands, keep the contract):

```swift
struct NoteFixture: Sendable, Equatable {
    let procedureID: String
    let style: FixtureStyle            // terse, verbose, noisy (G1's three)
    let dictation: String
    let expectedFragments: OpNoteFragments   // laterality, ebl, implants...
    let expectedGaps: [String]          // field names deliberately not v0
}
enum FixtureStyle: String, Sendable, Equatable { case terse, verbose, noisy }

struct FieldScore: Sendable, Equatable { let field: String; let planted: Int; let correct: Int; var recall: Double }

struct NoteEvalReport: Sendable, Equatable {
    let fixtures: Int
    let fieldScores: [FieldScore]       // per field across fixtures
    let structureCompleteness: Double   // mandatory sections present / expected
    let refusedCorrectly: Int           // fixtures that MUST refuse and did
    func renderedReport() -> String     // deterministic, names worst field
}

enum OpNoteEvalHarness {
    static var fixtures: [NoteFixture]
    static func evaluate() -> NoteEvalReport
}
```

Fixture set: **15 procedures × 3 styles = 45 fixtures**. Choose the 15 to
span: all laterality kinds, implant procedures, tourniquet procedure,
component-coded (cpt nil) procedures, Spanish-date dictations (one noisy
fixture uses "21 de octubre de 2026"), bilingual labels ("pre op
diagnosis"). Every fixture must parse to `expectedFragments` exactly under
the CURRENT parser (author the dictations to what the parser verifiably
supports; expectedGaps list what it does not).

## Deliverable 2 — checks (`// MARK: - G1 note eval`, ALL registered)

1. `testNoteFixturesAreDeterministic` — two builds identical; 45 fixtures;
   every style present for every chosen procedure.
2. `testFieldRecallIsPerfectOnCoveredFields` — for every field with
   planted > 0 that is NOT in any fixture's expectedGaps: recall == 1.0.
3. `testStructureCompletenessMeetsTarget` — ≥ 0.95 (report the exact value;
   by construction covered fixtures must be 1.0).
4. `testRefusalFixturesRefuse` — fixtures whose dictation is deliberately
   ambiguous laterality parse to nil laterality / builder refuses; count
   them in the report (≥ 2 fixtures).
5. `testReportRendersWorstFieldAndGaps` — report names the worst field and
   lists expected gaps verbatim.

## DoD (verify yourself, in order)

1. `swift build` zero errors, no new warnings; checks ALL green (103 + 5).
2. Journal appended with: chosen 15 procedures, any parser gap discovered
   (BLOCKED if a covered field cannot reach recall 1.0 — never weaken).
3. NO commit.

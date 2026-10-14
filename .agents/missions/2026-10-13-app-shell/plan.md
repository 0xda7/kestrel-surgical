# Mission — Kestrel Surgical App Shell v0.1: the window a surgeon sees

Repo: `~/KimiK3_Nvidia/kestrel-surgical` (you are on `main`, clean tree, commit `14468a9`)
Date: 2026-10-13 · Operator: Northlatch Labs · Executor: atomic agent
Supervisor gate: `swift build` clean, `swift run surgeon-checks` ALL green
(currently 75 checks, 0 failures — your work must grow that number, never break it).

## Purpose

Kestrel Surgical has a deterministic, check-gated core (`Sources/SurgeonKit/`:
ProcedureLibrary, DictationParser, OpNoteBuilder, DeIdentifier v0.3, CPTAssist).
This mission builds the product around it: a SwiftUI app window that walks a
surgeon through **Dictate/Type → Review → Output**, and the deterministic
state machine that drives it. Everything logic-shaped goes in `SurgeonKit`
where the check gate can reach it; views stay thin.

## Non-negotiable doctrine (violations = mission failure)

1. **Never guess.** The core's refusal behavior (ambiguous laterality,
   unknown procedure, missing side for CPT) must SURFACE in the UI as
   actionable refusals — never be silently resolved by the app layer.
2. **No network, no LLM calls, no new dependencies.** System frameworks only
   (SwiftUI, Foundation, CryptoKit, UniformTypeIdentifiers for export).
3. **No PHI anywhere.** All example/fixture content is synthetic (Dr. Synth,
   555-01xx, example.com — the reserved fictional ranges already in use).
4. **No work left undone:** no TODO comments, no placeholder views, no dead
   code, no unimplemented buttons. If a button exists, it works.
5. **License headers** on every new file, exactly as existing files carry
   them (`LicenseRef-Commercial` for product code).
6. **Style = this repo:** doc comments explain WHY (constraints, hazards),
   not what; names carry meaning; compile-time literals where possible.

## Deliverable 1 — `Sources/SurgeonKit/ScribeEngine.swift` (product code)

A pure, Sendable, deterministic state machine the views bind to. Exact shape:

```swift
/// One step of the scribe flow.
enum ScribeStep: Equatable, Sendable { case dictate, review, output }

/// Everything the review screen shows for one parse: fragments to edit,
/// the matched procedure (or the refusal), CPT suggestions, and refusals.
struct ScribeParse: Equatable, Sendable { ... }

/// Deterministic scribe flow: dictation text → parse → edits → export.
/// The engine is the single source of truth; views render, never decide.
enum ScribeEngine {
    static func begin(dictation: String) -> ScribeParse
    /// Apply one field edit from the review screen (validated: an edit can
    /// clear a refusal, never create an invalid state silently).
    static func apply(_ edit: ScribeEdit, to parse: ScribeParse) -> ScribeParse
    /// Build the note; nil + reason when the core refuses (laterality etc.).
    static func note(from parse: ScribeParse) -> Result<OpNote, String>
    /// CPT suggestions + refusals from the parse's procedure + laterality.
    static func coding(from parse: ScribeParse) -> (suggestions: [CPTSuggestion], refusals: [String])
    /// Teaching copy: surrogate-scrubbed dictation + redaction report.
    static func teachingCopy(from parse: ScribeParse) -> (scrubbed: String, report: String)
    /// The full export document: rendered note, approved codes, de-ID report.
    static func exportDocument(from parse: ScribeParse, approvedCodes: [CPTSuggestion]) -> String
}
```

Design notes (binding):
- `ScribeEdit` covers: set laterality (left/right/bilateral only — anything
  else is rejected and returned as a refusal), set preop/postop diagnosis,
  set complications/dressing/disposition, set EBL/tourniquet (Int, ≥ 0).
- `begin` uses `DictationParser.parse`; unmatched procedure is a refusal the
  review screen must show with the library's known names offered as choices.
- `Result<OpNote, String>` refusal strings are user-readable sentences
  explaining WHAT is missing and WHERE to fix it — no error codes.

## Deliverable 2 — `Package.swift` change + `Sources/KestrelSurgicalApp/`

- New executable target `KestrelSurgicalApp` (depends on SurgeonKit),
  macOS 13+. `swift run KestrelSurgicalApp` must build.
- `KestrelSurgicalApp.swift`: `@main App`, window titled "Kestrel Surgical",
  1000×680 default size, standard window chrome.
- `MainWindow.swift`: a three-step flow with a step indicator
  (1 Dictate · 2 Review · 3 Output), forward/back navigation with keyboard
  shortcuts (⌘→ / ⌘←), and navigation that RESPECTS refusals (cannot advance
  to Output while the note refuses; the refusal is visible, not hidden).
- `DictateView.swift`: TextEditor for the dictation, live procedure-match
  indicator (matched name / "no library match" warning), a synthetic sample
  button (loads a synthetic verbose dictation — the Dr. Synth fixture), and
  Parse → Review button.
- `ReviewView.swift`: parsed fields as editable rows (diagnoses, laterality
  picker segmented Left/Right/Bilateral, EBL, tourniquet, complications,
  dressing, disposition), procedure picker (the 10 library procedures by
  name) when unmatched, refusal banners in warning style, CPT suggestion
  cards (code, modifiers, rationale, per-code Approve toggle, refusal list),
  and the note preview updating live.
- `OutputView.swift`: final note (monospaced selectable text), approved CPT
  codes list, teaching copy block (scrubbed text + redaction report + risk
  grade badge colored green/yellow/orange/red), and buttons: Copy Note,
  Copy Teaching Copy, Export .txt (NSSavePanel, plain text, includes the
  redaction report as the audit footer).
- Views are thin: state lives in an `@Observable`-free simple ObservableObject
  (`ScribeModel`) that forwards to `ScribeEngine` — no business logic in views.

## Deliverable 3 — checks (in `Sources/surgeon-checks/SurgeonChecks.swift`)

Add a `// MARK: - Scribe engine` section with AT LEAST these checks, and
**register every one** in `__checkSet` (a check that is not registered does
not run — this repo treats that as a defect):

1. `testScribeBeginParsesVerboseDictation` — begin() on the verbose fixture:
   matched procedure, fields populated, no refusals for laterality.
2. `testScribeRefusesUnknownProcedureWithGuidance` — unknown procedure →
   refusal string listing that the library has procedures to choose from.
3. `testScribeEditLateralityClearsRefusal` — required-laterality procedure
   parsed without a side refuses; applying `.setLaterality("left")` clears
   it and the note builds.
4. `testScribeEditRejectsInvalidLaterality` — `.setLaterality("both")` is
   rejected (returns parse unchanged + refusal), never silently accepted.
5. `testScribeCodingSurfacesCPTRefusals` — component-coded procedure →
   coding() returns the human-coder refusal.
6. `testScribeTeachingCopyIsScrubbedAndReported` — teaching copy contains no
   original identifier and the report line with a risk grade.
7. `testScribeExportDocumentContainsNoteCodesAndAudit` — export contains the
   rendered note, each approved code rendered (e.g. `19325-50`), and the
   "De-ID report" footer.
8. `testScribeFlowIsDeterministic` — full flow run twice → identical
   parse, note, teaching copy, and export bytes.

## Definition of Done (verify each yourself, in order, before declaring done)

1. `swift build` — zero errors; no NEW warnings from your files.
2. `swift run surgeon-checks` — ALL green; count > 75 (your 8 registered).
3. `swift run KestrelSurgicalApp` compiles (GUI launch is verified by the
   supervisor, not you — do not claim it visually works).
4. Every new file has the license header; fixtures are synthetic.
5. No TODOs, no placeholders, no commented-out code, no dead buttons.
6. Append `.agents/missions/2026-10-13-app-shell/journal.md`: what you built,
   decisions taken, anything deviated from this plan AND WHY.
7. Do NOT git commit — the supervisor reviews, gates, and commits.

## Context you need (verified facts about this repo)

- `SurgeonKit` public surface: `ProcedureLibrary.all/.find`, `DictationParser.parse(_:)->DictationParse{procedure,fragments}`, `OpNoteFragments` (var fields, memberwise init), `OpNoteBuilder.build(procedure:dictated:)throws->OpNote` (throws `OpNoteError.missingLaterality`), `OpNote.renderedPlainText()`, `DeIdentifier.process(_:mode:profile:knownNames:)`, `DeIdMode.{mask,redact,hash,dateShift,surrogate}`, `DeIdResult.{scrubbed,findings,riskGrade,redactionReport()}`, `CPTAssist.suggest(_:)->(suggestions,refusals)`, `CPTInput`, `CPTSuggestion{code,modifiers,rationale,rendered}`.
- Check runner API lives in `Sources/surgeon-checks/CheckRunner.swift`
  (XCT-compatible names; register checks in `__checkSet` at the bottom of
  SurgeonChecks.swift).
- Existing synthetic verbose fixture lives in SurgeonChecks (`verboseDictation`).

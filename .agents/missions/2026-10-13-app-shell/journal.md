# Mission journal — App Shell v0.1 (2026-10-13)

Executor: atomic agent · Mode: inline (no workflow launched; the plan itself is the
execution graph, gated by `swift build` + `surgeon-checks`)

Assistant-workflow: inline
Assistant-duration: ~10m converged, estimated 45m
Assistant-verification: swift build passed: zero errors, zero warnings from the new/modified mission files (only pre-existing CheckRunner.swift optional-coercion warnings remain)
Assistant-verification: swift run surgeon-checks terminal passed: Executed 83 checks, 0 failures (75 pre-existing green + 8 new scribe checks, all registered in __checkSet)
Assistant-verification: swift build target KestrelSurgicalApp passed: product binary .build/debug/KestrelSurgicalApp produced; GUI launch intentionally not claimed (supervisor gates that)

## What was built

**Deliverable 1 — `Sources/SurgeonKit/ScribeEngine.swift`** (new, LicenseRef-Commercial)
- `ScribeStep`, `ScribeEdit`, `ScribeParse` (all public, Sendable; ScribeParse Equatable),
  and the `ScribeEngine` enum with the exact mandated shape: `begin`, `apply`, `note`,
  `coding`, `teachingCopy`, `exportDocument` (plus the small additive
  `teachingRiskGrade` — see decisions).
- Refusal model: `parse.refusals` is DERIVED state, recomputed from procedure +
  fragments on every `begin`/`apply`, so banners can never drift from what
  `note(from:)` would do. A rejected edit returns the parse unchanged with a
  refusal appended; a valid edit recomputes, which is how a correct edit clears
  the refusal it addresses. All refusal strings are user-readable sentences
  naming what is missing and where on the review screen to fix it.
- `note(from:)` maps `OpNoteError.missingLaterality` to a wrong-site-hazard
  sentence; unmatched procedure maps to a no-procedure sentence. `coding(from:)`
  forwards to `CPTAssist.suggest` so component-coded refusals ("human coder")
  surface verbatim. `teachingCopy` scrubs the original dictation under
  `.surrogate` + teaching profile. `exportDocument` = rendered note + approved
  codes with rationale + teaching copy + the De-ID report as the final line
  (a refused note exports as an explicit "NOTE NOT BUILT" line, never a silent
  truncation).

**Deliverable 2 — `Package.swift` + `Sources/KestrelSurgicalApp/`** (6 new files)
- `KestrelSurgicalApp.swift`: `@main` App, window "Kestrel Surgical",
  `.defaultSize(1000×680)`.
- `ScribeModel.swift`: `@MainActor ObservableObject` (macOS 13 — deliberately not
  `@Observable`). Holds step/dictation/parse/approvedCodes; every transition
  forwards to ScribeEngine. Navigation gate: `outputBlocker` exposes the note
  refusal; `advance()` refuses review→output while it is non-nil, and the UI
  shows the string beside the disabled forward button (⌘→/⌘← shortcuts).
- `MainWindow.swift`: step indicator (1 Dictate · 2 Review · 3 Output with
  done/current/checkmark states) + nav bar with the visible blocker.
- `DictateView.swift`: TextEditor, live match indicator running the same
  `DictationParser.matchProcedure` the engine will use (indicator can never
  disagree with the parse), synthetic sample loader, Parse → Review button.
- `ReviewView.swift`: editable rows (diagnoses, laterality segmented
  Left/Right/Bilateral with a per-procedure library-rule footnote, EBL,
  tourniquet, complications, dressing, disposition), procedure picker with the
  10 library names when unmatched, refusal banners, CPT suggestion cards with
  per-code Approve toggles + coding refusals, and a live monospaced note
  preview (or the refusal that blocks it).
- `OutputView.swift`: final note (monospaced, selectable), approved codes list,
  teaching copy block with scrubbed text + report + risk-grade badge
  (A/B/C/D → green/yellow/orange/red), Copy Note, Copy Teaching Copy, and
  Export .txt via NSSavePanel (write failure surfaces as an alert, cancel is
  a no-op; the export is the engine's document with the De-ID report footer).

**Deliverable 3 — checks**: `// MARK: - Scribe engine` section in SurgeonChecks.swift
with the 8 mandated checks, all registered in `__checkSet`.

## Decisions taken (and why)

1. **`public` added to existing SurgeonKit types** (SurgicalProcedure + members,
   LateralityKind, ProcedureLibrary.all/find, DictationParse, DictationParser
   .parse/.matchProcedure, OpNoteFragments + vars, ImplantRecord, OpNote +
   renderedPlainText, CPTSuggestion + members, DeIdRiskGrade). The app is a
   separate target; internal access would force `@testable import` in product
   code (debug-only, unacceptable). Mechanical keyword-only diff — no behavior
   change; verified via `git diff` to contain nothing else.
2. **`extension String: @retroactive Error {}`** in ScribeEngine.swift: the
   mandated `Result<OpNote, String>` shape requires String to conform to Error.
   Documented as existing for exactly that signature; `@retroactive` keeps the
   build warning-free.
3. **Manual Equatable conformances** for SurgicalProcedure (by id — values come
   from the one immutable library where id is the checked-unique key),
   ImplantRecord and OpNoteFragments (field by field), because synthesized
   conformance cannot live outside the declaring file. ScribeParse/ScribeEdit
   synthesize normally in ScribeEngine.swift.
4. **`ScribeEdit.selectProcedure(id:)`** added beyond the plan's enumerated
   cases: the plan mandates the unmatched-procedure picker, and the only honest
   path for it is an engine edit (views never decide). The plan's list said
   "covers", and unknown ids are refused — same doctrine as parsing.
5. **`ScribeEngine.teachingRiskGrade(from:)`** (additive): lets the output badge
   read the grade without string-parsing the report line in a view.
6. **Sample dictation** = the verbose Dr. Synth fixture plus a synthetic contact
   line (SSN 555-01-2345, phone (555) 010-2345 — reserved fictional ranges), so
   the teaching-copy screen has real identifiers to scrub. Fixture is synthetic
   end to end.
7. **Approved codes re-filter on every edit** (and reset on re-parse): an
   approval always names a code the current parse still suggests, so a side or
   procedure change can't leave a stale approval in the export.
8. **Numeric fields** (EBL/tourniquet) parse through the engine; non-numeric or
   negative input either snaps back (field is engine state) or surfaces as a
   refusal banner — never a silent value.

## Deviations

- None beyond the additive decisions recorded above. The exact engine shape,
  all three views, the 8 checks (exact names), registration, license headers,
  no-commit, and the journal were executed as written.

## Gate evidence

- `swift build` → Build complete! (zero errors; zero new warnings — the four
  remaining warnings are pre-existing in CheckRunner.swift, present before this
  mission and untouched by it).
- `swift run surgeon-checks` → **Executed 83 checks, 0 failures** (was 75; the 8
  new scribe checks all green and registered).
- `.build/debug/KestrelSurgicalApp` product produced by `swift build`
  (`swift run KestrelSurgicalApp` compiles); visual GUI verification left to
  the supervisor per the plan.
- No TODOs, no placeholders, no commented-out code, no dead buttons; headers
  on all 7 new files (LicenseRef-Commercial).
- Nothing committed — tree left dirty for supervisor review.

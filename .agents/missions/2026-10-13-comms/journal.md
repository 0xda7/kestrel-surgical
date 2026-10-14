# Journal — Patient communications: instruction sheets + consent explainers, EN/ES (E5 pulled forward)

Date: 2026-10-13 · Executor: atomic agent · Worktree: `kestrel-surgical-wt-comms` (branch `factory/comms`, base `main` @ e7acbbc) · NOT COMMITTED (supervisor gates the merge).

## What shipped

1. **`Sources/SurgeonKit/PatientComms.swift`** (new, LicenseRef-Commercial) —
   `CommsLanguage` (en/es), `InstructionSheet`, `ConsentExplainer`, and the
   `PatientComms` enum: `instructionSheet(procedureID:language:)`,
   `consentExplainer(procedureID:language:)`, `coveredProcedureIDs`.
   Deterministic fixed tables for **12 procedures** (the original ten plus
   `free-flap-breast` = DIEP and `tissue-expander-breast`), each authored
   EN and ES line for line. `plainText()` on both artifacts renders the
   Copy/Export document (localized headings, numbered explainer steps).
2. **App surface** — `Sources/KestrelSurgicalApp/CommsView.swift` (new):
   EN/ES segmented toggle, rendered sheet + consent explainer, orange
   refusal label when uncovered, Copy + Export .txt (same NSSavePanel
   pattern as OutputView, `patient-sheet-<id>-<lang>.txt`). OutputView
   gained exactly one "Patient Sheet" action-bar button + `.sheet`
   presentation, disabled when the parse has no procedure. MainWindow
   nav untouched.
3. **Checks** — 5 registered in `__checkSet` (see Evidence).

## Evidence (supervisor gate)

- `swift build` — **Build complete!**, zero errors. Clean-build warnings:
   5 diagnostics, ALL pre-existing in `Sources/surgeon-checks/CheckRunner.swift`
   (untouched by this mission; verified via `git status` — only OutputView
   + SurgeonChecks modified, both new files untracked). **No new warnings**
   from the four files this mission touched.
- `swift run surgeon-checks` — **Executed 108 checks, 0 failures**
   (103 baseline + 5 new; the 5 new all `ok`):
  - `testCommsCoverageIsExplicit` — coveredProcedureIDs == exactly the 12
    pinned ids (Set + count), every covered id resolves in
    ProcedureLibrary; `brow-lift` and `latissimus-flap-breast` (IN the
    library, NOT covered) plus `not-a-procedure` refuse in both languages,
    refusal names the procedure id and the missing data.
  - `testEnglishSpanishParity` — all 12 × both artifacts: language field
    correct, preOp/postOp/warningSigns + goal/whatHappens/risks/
    alternatives counts equal EN↔ES, override notice non-empty in both.
  - `testReadingLevelShortSentences` — every sheet, both languages:
    average sentence length across preOp+postOp ≤ 15 words (measured by
    splitting on `.!?` and whitespace-word counts).
  - `testConsentExplainerAlwaysListsAlternatives` — non-empty (and
    non-blank) alternatives in both languages for all 12.
  - `testSheetsAreDeterministic` — same procedure+language → equal
    artifacts on every call; coverage list order stable (sorted).

## Decisions taken (and why)

- **Line-for-line EN/ES authoring.** Each procedure's ES bundle is
  written 1:1 against the EN bundle (same section, same line index), so
  the parity check holds by construction instead of by repair. Drafting
  each language independently would have made parity a whack-a-mole.
- **Override notice injected, not stored per bundle.** One fixed pair of
  constants (`OverrideNotice.english/.spanish`) is injected at sheet
  construction — the doctrine line can never drift or go missing from an
  individual procedure's table.
- **`coveredProcedureIDs` sorted.** Dictionary key order is unstable, so
  the public list sorts; `testSheetsAreDeterministic` pins the stability
  and `testCommsCoverageIsExplicit` pins the exact set.
- **Refusal message is English (like all core refusals)** and names the
  procedure id + the missing artifact ("No instruction-sheet data
  exists for 'X'"). UI chrome stays EN; the refusal is operator-facing,
  the sheets are patient-facing.
- **Sheets avoid "flap" entirely** ("the new breast"); the consent
  explainer introduces and glosses it once ("this tissue (the flap)").
  No clinical term appears without a same-sentence gloss anywhere:
  anesthesia, blood thinners, drains, ligament, septum, cartilage,
  compression garment, prosthesis, expander, cortisone shot, blood
  clots, numbness — all glossed in both languages.
- **Reading level measured per sentence over the whole sheet** (avg over
  preOp+postOp), matching the plan's wording; authored well under the
  cap (~8–10-word average) so the check is doctrine, not luck.
- **Consent explainers end with "Talk with your surgeon about other
  options"** as the 4th alternative — non-empty by construction, and it
  routes questions back to the human, matching the no-advice doctrine.

## Spanish review — term choices (DoD 2)

Full 12-bundle ES read-through done before the gate. Formal **usted**
throughout; imperative forms (Descanse, No levante, Llame). Choices worth
recording:

- "the office" → **el consultorio** (medical office; "oficina" reads as a
  business office). Also used in the ES warning-signs heading.
- "bra" → **sostén** (neutral LatAm/Spain; avoided "brasier"/"sujetador"
  regionalisms). "support bra" → "sostén de soporte suave sin aro".
- "healing" → **la curación**; "wound" → **la herida**; "cut (incision)" →
  **el corte**; "stitches" → **puntos** (not "sutura").
- "numbness" → **adormecimiento (pérdida de sensación)** — glossed every
  occurrence, EN mirrors with "(loss of feeling)".
- "fever" thresholds: ES carries only Celsius ("Fiebre de más de
  38.3 °C"); EN keeps °F with °C in parentheses.
- "emergency services" → **emergencias** (no 911/112 country pin).
- Regional lean LatAm-neutral where forced: **tina** (bath; Spain
  "bañera"), **livianas** (lightweight; Spain "ligeras"), **cuarto del
  hospital** (room; Spain "habitación"), **piscina** (pool; also Spain).
  All four are mutually intelligible; flagged here if a regional pass
  is ever wanted.
- "flap" → **colgajo** (standard reconstructive term), glossed "(un
  pequeño globo)" only for the expander; DIEP flap keeps its name
  ("colgajo DIEP").
- "tissue expander" → **expansor de tejido**; fills → **llenados**.

## Notes for future missions

- Comms coverage is 12/50 procedures; the other 38 refuse by name. The
  deliberate next slice is the same pattern over the spine table — the
  parity + reading-level checks already exist, so growing coverage is
  pure data authoring plus the count pin (12) in
  `testCommsCoverageIsExplicit`.
- The Export filename embeds procedure id + language
  (`patient-sheet-abdominoplasty-es.txt`) — deterministic, no timestamps.
- CommsView renders refusal text verbatim; if comms data ever moves to a
  per-procedure authored JSON/plist, keep `coveredProcedureIDs` the
  single source of truth for the UI's enable state.

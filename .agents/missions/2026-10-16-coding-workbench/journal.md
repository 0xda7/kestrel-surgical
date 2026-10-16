# Mission journal — Coding Workbench + G3 Golden Set, Mission 3.2 (2026-10-16)

Executor: atomic agent (delegated worker) · Mode: delegated implementation
(the plan is the execution graph; gate = `swift build` + `swift run
surgeon-checks`, all green — 358/0 registered, 346/0 committed tree ×2).

Assistant-workflow: goal (run e3d4bec3-9e6b-48fc-bbfa-80b3569786c9)
Assistant-duration: ~35m worker + ~10m orchestrator preflight (baseline), estimated 60m
Assistant-verification: swift build passed (SurgeonKit, KestrelSurgicalApp, surgeon-checks targets, `nice -n 15 … -j 2`): zero errors, zero warnings from new code (pre-existing CheckRunner 94/113/133 + CasesView 63 + Wave2ReviewChecks flatMap diagnostics untouched, environment)
Assistant-verification: registered gate run: Executed 358 checks, 0 failures (346 baseline + 12 CodingWorkbenchChecks); standalone (registry reduced to the suite only): Executed 12 checks, 0 failures
Assistant-verification: mutation drills ×3, each a real registered gate run — (a) G3 fixture expectation broken (bilateral 50→52) → red: testG3GoldenSetShippedEngineIsPerfect, 8 assertions (bilateral recall/precision 0.667, overall 0.933, invented 1, missed 1, report lines); (b) the bilateral warning match silenced → red ×2: testBilateralWarningFiresWithTheCoresOwnSentence (XCTUnwrap nil) + testBundlingWarningFiresWithTheCoresOwnSentence (bilateral slice nil); (c) the claim export's audit commit skipped → red: testClaimExportAuditedWriteThenCommit (write-before-commit source pin) — every restoration diff-proven byte-identical, restored-green registered run re-observed at 358/0
Assistant-verification: final committed-tree gate TWICE with main.swift reverted byte-identical (suite unregistered per parallel-merge protocol, `git diff` empty): Executed 346 checks, 0 failures both runs

## What landed

**`Sources/SurgeonKit/CodingWorkbench.swift`** (new, 263 lines) — the
workbench CORE, all logic behind the check gate:

- **Search** (`CodingWorkbench.search`): deterministic containment match
  over the derivation's catalog (name, synonyms, CPT code; case- and
  diacritic-insensitive via canonical folding, no locale input);
  favorites first with stable catalog order (the sort key carries the
  enumerated index — `sorted(by:)` is not documented stable, so
  determinism never rides it); empty query = the whole catalog,
  favorites first. A component-coded row carries the core's own
  no-code refusal sentence — asked of CPTAssist itself, never copied.
- **Favorites** (`CodingFavoritesStore` + pinned key
  `com.northlatch.kestrel-surgical.coding-favorites`): UserDefaults-
  injected (FirstLaunchStore pattern), stores catalog procedure ids
  ONLY — no PHI ever; written back sorted so persisted bytes are
  stable; stored data reads back verbatim (never normalized away).
- **Named warnings** (`CodingWorkbenchWarnings.warnings`): bilateral
  and bundling warnings whose sentences are BYTE-EXACT slices of the
  core's own rationale bits (split "; ", the bits naming modifier
  50 / modifier 59); the two pinned refusal kinds map by their pinned
  sentence text; anything unrecognized still surfaces as
  `.engineRefusal` — never dropped, never invented.
- **Claim bundle** (`ClaimBundleComposer`): deterministic .txt — title,
  generated-at (instant injected), one `rendered — rationale` line per
  approved code in order, closing count line (byte-shape check-pinned);
  `auditEntry` builds the `claimBundleExported` entry
  (counts/labels-only detail) WITHOUT appending; `exportBlocker`
  returns SafetyInterlocks' own confirmation refusal verbatim — the
  coordination point, zero new rule text.

**`Sources/SurgeonKit/CPTEvalHarness.swift`** (new, 364 lines) — the G3
golden set, G2/G4 doctrine (fixed table, zero randomness, synthetic
throughout, ground truth by construction from the library's own data,
honesty over flattery): 15 fixtures across six classes — bilateral
(incl. the demo shape and a padded-input normalization case),
sideModifier (left AND right, LT/RT), noLaterality, bundling
(three multi-procedure shapes incl. side+59 and 50+59),
lateralityRefusal ×2, componentRefusal + a mixed suggest-and-refuse
case. Scores the REAL `CPTAssist.suggest`. Recall AND precision per
class + overall + worst class; refusal sentences expected EXACT
(array-equal); a suggestion where a refusal was expected counts as an
invented code. `renderedReport()` mirrors G2's block shape, no wall
time.

**`Sources/SurgeonKit/AuditLog.swift`** (+5) — one additive
`AuditEventKind.claimBundleExported` case.

**`Sources/KestrelSurgicalApp/CodingWorkbenchView.swift`** (new, 351
lines) — the coding step's surface, opened from the review screen's
coding section: the engine's suggestions FIRST (rendered code, the
rationale sentences prominent, approve toggles riding the existing
model API), named bilateral/bundling warning banners (the core's
sentences verbatim), the coding-step bilateral confirmation (the SAME
`interlockPreview`/`confirmLaterality`/`clearLateralityConfirmation`
APIs the review screen renders — coordination, not duplication),
catalog search with per-row favorite stars, and the audited claim
export: save panel → write → commit-only-after-write; a live
confirmation refusal stops the export with SafetyInterlocks' own
sentence before any bytes leave.

**`Sources/KestrelSurgicalApp/ScribeModel.swift`** (+92) — favorites
published state round-tripping the store on `.standard`; `codingWarnings`;
`workbenchSearch`; `PreparedClaimBundle` +
`prepareClaimBundleExport()`/`commitClaimBundleExport(_:)` mirroring
the note's write-then-commit exactly (prepare touches no store; commit
appends only after the write succeeded; store refusal is a notice,
never a lost file).

**`Sources/KestrelSurgicalApp/ReviewView.swift`** (+17) — the coding
section gains the "Coding workbench…" button + sheet; the existing
inline suggestions/refusals rendering is untouched.

**`Sources/SurgeonKit/AppChrome.swift`** (+51) — 17 new keys, EN + ES
(same punctuation class, ES reads Spanish; ChromeParity audits the
table and the app layer).

**`Sources/surgeon-checks/CodingWorkbenchChecks.swift`** (new, 468
lines) — 12 checks: G3 perfect + deterministic; bilateral and bundling
warning pins (byte-exact slices, recomputed from the same rationale so
a rewritten copy cannot pass); never-invent/never-drop negative space;
search favorites-first + name/synonym/code/case + empty-query + custom-
catalog (no parallel path); favorites round-trip + catalog-ids-only +
verbatim preservation; refuse-don't-guess at the workbench seam (the
invented-99999 approval refused, its refusal surfaced as a warning);
claim-bundle byte shape; claim-export audit write-then-commit (store-
level: prepared-not-committed appears nowhere, exactly one entry,
detail counts/labels only, hash re-derivation, chain verifies; source
pin: the view writes before it commits); renders-never-re-derives
source pins (no modifier logic in the workbench core, no engine calls
in the app sheet); export coordination with SafetyInterlocks (blocker
== the interlock preview's sentence byte-equal; confirmed bilateral
and no-interlock cases export).

## The shipped engine's G3 numbers (verbatim gate output)

```
G3 CPT eval — recall/precision by case class
fixtures: 15 · expected suggestions: 15 · expected refusals: 4
class              planted produced recall precision
bilateral          3        3        1.000 1.000
sideModifier       3        3        1.000 1.000
noLaterality      2        2        1.000 1.000
bundling           6        6        1.000 1.000
lateralityRefusal  0        0        1.000 1.000
componentRefusal   1        1        1.000 1.000
overall recall: 1.000 · overall precision: 1.000
worst class: bilateral (recall 1.000 / precision 1.000)
refusals exact: 4/4 · invented codes: 0 · missed suggestions: 0
```

(Recall is 1.000-by-definition on the two refusal classes' suggestion
side — they plant no suggestion pairs; their honesty lives on the
"refusals exact" line, the G2 notCovered doctrine.)

## Verification trail

Every run from inside the worktree, `nice -n 15`, `-j 2`, one build at
a time (operator resource law; a sibling mission builds in
kestrel-surgical-wt-lifecycle on this machine — every launch waited
for `ps aux | grep swift` to go clear first). No command was
pipe-masked: every build/gate captured its own exit code.

1. Baseline BEFORE any edit (orchestrator preflight, 08:41–08:44):
   `swift build -j 2` clean, then `swift run surgeon-checks` TWICE:
   **346 checks, 0 failures** both times.
2. Implementation; `swift build -j 2` (09:03): zero errors, zero
   warnings from new code (all warnings pre-existing: CheckRunner
   94/113/133, CasesView 63, Wave2ReviewChecks flatMap).
3. First registered run (09:03): **358 executed, 1 failure** —
   testSearchFavoritesFirstDeterministicNoParallelPath caught a REAL
   defect in the CHECK's own ground truth: the library carries eleven
   flap/reconstruction rows, so querying "flap" cannot uniquely find a
   custom named "Practice flap". Fix: the custom-catalog assertion
   queries the unique phrase "practice flap". → registered run 2
   (09:05): **Executed 358 checks, 0 failures**.
4. Standalone (registry reduced to
   `SurgeonChecks.__codingWorkbenchCheckSet` only, 09:06): **Executed
   12 checks, 0 failures**. main.swift then restored (`git checkout --`).
5. Drills (each a real registered run; sabotage applied, red observed,
   file restored byte-identical from a pre-drill copy, diff-verified):
   - (a) 09:06 — G3 fixture expectation 50→52 → red:
     testG3GoldenSetShippedEngineIsPerfect (8 assertions: bilateral
     recall 0.667, precision 0.667, overall 0.933 ×2, invented 1,
     missed 1, both report lines).
   - (b) 09:07 — the bilateral warning match deleted → red ×2:
     testBilateralWarningFiresWithTheCoresOwnSentence (XCTUnwrap nil)
     and testBundlingWarningFiresWithTheCoresOwnSentence (bilateral
     slice nil — the bundling fixture also expects the 50 sentence).
   - (c) 09:09 — `model.commitClaimBundleExport(prepared)` deleted
     from the export path → red: testClaimExportAuditedWriteThenCommit
     (the write-before-commit source pin; an un-audited PHI exit is
     drill-red, not silent).
   - Restored-green re-observation (09:12, registered): **Executed 358
     checks, 0 failures**.
6. Final committed-tree gate ×2 (suite unregistered, main.swift
   reverted byte-identical, `git diff -- Sources/surgeon-checks/
   main.swift` empty): **346 checks, 0 failures** BOTH runs (09:10,
   09:11).

## Artifacts for the supervisor merge (protocol)

main.swift untouched by the committed tree. STATUS.md untouched.
Registration line — append after `        SurgeonChecks.__procedureManagerCheckSet,`
in the registry array in Sources/surgeon-checks/main.swift:

        SurgeonChecks.__codingWorkbenchCheckSet,

Post-registration expectation on this tree: **358 checks, 0 failures**
(346 existing + the 12 CodingWorkbenchChecks above; verified in this
worktree, runs 3/5 of the trail).

Paste-ready STATUS line:

Last update: 2026-10-16 (morning+, MISSION 3.2 — CODING WORKBENCH + G3
GOLDEN SET) — **the coding step's own surface: catalog search with
favorites first (no-PHI ids, local-only), the engine's modifier logic
rendered as its own sentences beside named bilateral/bundling warnings,
the audited write-then-commit claim-bundle export that refuses while a
bilateral case is unconfirmed (SafetyInterlocks' own sentence —
coordination, never duplication), and the G3 golden harness: the
shipped engine scores recall 1.000 / precision 1.000, refusals exact
4/4, zero invented codes.** Gate: **358 checks, 0 failures** expected
on merged main (346 + 12 CodingWorkbenchChecks); the committed tree
verified 346/0 TWICE (suite unregistered per protocol). Journal:
.agents/missions/2026-10-16-coding-workbench/.

## Honest boundary

- No GUI walkthrough ran (no GUI in this harness): the sheet's every
  action renders check-gated core output (search, warnings, claim
  bytes, the audit sequence, the interlock APIs); chrome parity is
  audited by the existing ChromeParity suite over the new file. The
  human wave drill owns the visual pass.
- The claim export's write-then-commit SEQUENCE at the app layer is
  source-pinned (write before commit in CodingWorkbenchView) and the
  store-level behavior is check-pinned on the real AuditLogStore; a
  live save-panel interaction is not automatable here.
- G3 refusal classes show planted 0 on the suggestion side (they are
  refusal fixtures); their exactness is the "refusals exact: 4/4" line,
  and a suggestion-where-refusal-expected counts as an invented code.

## Decisions the spec left open (with the evidence)

- **ICD search = the catalog's codes only.** The plan names "CPT/ICD
  search"; the library carries CPT codes only — no ICD data exists in
  the catalog, and inventing a diagnosis-code mapping would create a
  parallel data source the deterministic core never owned (the exact
  thing the mission forbids). The search covers the codes the catalog
  actually carries; when the library gains ICD rows, search reaches
  them through the same one path. Recorded permissively, per the
  no-invention doctrine.
- **Claim export refuses while the interlock preview carries a live
  confirmation refusal** (unconfirmed or contradicted bilateral):
  exporting an unconfirmed-bilateral claim is the wrong-side hazard
  leaving the app. The refusal sentence is SafetyInterlocks' own,
  returned by `exportBlocker` — coordination with 3.3's rule, zero new
  rule text; a confirmed bilateral case exports (the demo sequence:
  warnings fire → confirm → export).
- **Favorites key on procedure ids** (not CPT codes): ids are stable
  across code edits and unique per row; the no-PHI invariant is
  check-pinned (stored values are catalog identifiers only, a foreign
  stored string preserved verbatim on read).
- **Refusal-kind names map by the pinned sentence text** the engine
  produces; an unrecognized refusal surfaces unnamed (.engineRefusal)
  rather than being guessed into a class — the loud-error preference.

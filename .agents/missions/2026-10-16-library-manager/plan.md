# Mission plan — Procedure Library Manager (Mission 3.1, Wave 3)

Exit demo: add a practice-specific procedure; it flows through note +
codes.

## Objective (from the Master Build Plan, Wave 3 — Surgical Depth)

Practice-custom procedure CRUD with structured field schemas; the 50
built-ins immutable (check-pinned); customs flow through parse → note
→ codes (comms refuse honestly without authored data); JSON
import/export (schema-validated, future-schema refuses, no PHI);
versioned edits (append, never destroy); deprecate semantics (hidden
from new cases, old cases intact); manager UI, EN/ES.

## Architecture (decided at preflight, executed as written)

1. **`ProcedureCatalog`** — the one value the core resolves against:
   built-ins + active customs; `.standard` default preserves every
   pre-3.1 byte. No parallel path: the parser, the edit seam, and the
   pipeline consume customs through the same loops.
2. **`PracticeProcedureStore`** — the case store's discipline for
   practice data: AES-GCM sealed files (magic `KSPRX01`), injected
   key, flock, atomic writes, slug-id keys (no PHI), built-in/duplicate/
   collision refusals with sentences, quarantine-not-delete, wrong-key
   refuses whole. Append-only version lists; deprecate appends a
   flagged copy.
3. **`ProcedureExchange`** — schema-1 JSON codec: deterministic
   export of the current payload + deprecation state; strict import
   (malformed / missing / unknown-field / future-version / invalid /
   built-in claims refuse; nothing written).
4. **Pipeline threading** — customs ride `ParseStageInput` /
   `PipelineInput` (`customProcedures: [SurgicalProcedure]?`), so
   replays are byte-exact and old recordings decode unchanged.
5. **App** — `ProcedureLibraryController` (one owner: store + records
   + active catalog + surfaced refusals), `ProcedureStoreKeychain`,
   Settings ▸ Procedures pane (AppChrome EN/ES, no bare literals),
   scribe model + review picker consume the catalog.
6. **Checks** — `ProcedureManagerChecks` (10): immutability,
   versioning, sealed-at-rest, round-trip, bad-schema refusals,
   flows-through-product, deprecate semantics, replay determinism,
   standard byte-identity, chrome/local-only.

## Acceptance mapping

| Criterion | Check / evidence |
| --- | --- |
| 1 add/edit/deprecate + schemas + sealed store; built-ins refuse | testBuiltInProceduresRefuseEveryMutation, testEditsAndDeprecationsAppendVersionsNeverDestroy, testStoreIsSealedAtRestWithNoPHIInKeys |
| 2 custom flows through parse → note → codes; comms refuse | testCustomProcedureFlowsThroughParseNoteCodesAndCommsRefuses |
| 3 JSON round-trip, future-schema refuses, no PHI | testCustomProcedureRoundTripsThroughJSON, testBadSchemaImportsRefuseWithSentences |
| 4 versioning append + deprecate hides/keeps | testEditsAndDeprecationsAppendVersionsNeverDestroy, testDeprecateHidesFromNewCasesAndOldCasesStayIntact |
| 5 manager UI EN/ES via AppChrome, no literals | testManagerChromeAndPaneReadTheTableAndStoreIsLocalOnly (+ ChromeParity over allCases) |
| 6 suite ≥8, existing gate preserved, run twice | 10 checks; 285/0 twice committed-tree; 295/0 registered; 10/0 standalone |
| 7 drills ×3 | (a) built-in guard off → red; (b) future-schema accepted → red; (c) old-case note re-resolution broken → red |
| 8 protocol | no STATUS.md / main.swift edits in the committed tree; journal at .agents/missions/2026-10-16-library-manager/ |
| 9 one commit | feat(library): mission 3.1 — practice procedure manager, import/export, versioning |

## Resource law

`nice -n 15 swift build -j 2`, staggered against sibling mission
builds (one was running at start; this mission built after it
cleared).

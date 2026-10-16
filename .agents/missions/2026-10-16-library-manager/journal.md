# Mission journal — Procedure Library Manager, Mission 3.1 (2026-10-16)

Executor: atomic agent (delegated worker) · Mode: delegated implementation
(the plan is the execution graph; gate = `swift build` + `swift run
surgeon-checks`, all green — 285/0 on the committed tree, twice)

Assistant-workflow: goal (run f627f56b-6776-450c-8da6-beca5badf26a)
Assistant-duration: ~35m converged, estimated 90m (04:52 → 05:22 UTC)
Assistant-verification: swift build passed (`nice -n 15 swift build -j 2`, staggered against the sibling release build that was running at mission start): zero errors, zero warnings from new code (pre-existing CheckRunner/CasesView warnings untouched)
Assistant-verification: committed tree with the suite UNREGISTERED (main.swift byte-identical to HEAD, `git diff --exit-code` proven): Executed 285 checks, 0 failures — run TWICE, both runs 285/0
Assistant-verification: with the suite locally registered (temporary main.swift edit, reverted byte-identical before the commit): Executed 295 checks, 0 failures (285 existing + 10 ProcedureManagerChecks)
Assistant-verification: standalone (registry reduced to the Procedure Manager suite only): Executed 10 checks, 0 failures
Assistant-verification: mutation drill ×3, each a real gate run — (a) the built-in guard disabled (`if false` in front of the built-in-id refusal) → 1 red (ProcedureManagerChecks.testBuiltInProceduresRefuseEveryMutation), 295/1; (b) import validation weakened (`schemaVersion >= 1` accepts future schemas) → 1 red (ProcedureManagerChecks.testBadSchemaImportsRefuseWithSentences), 295/1; (c) note build re-resolving procedures through the built-in library only (a parse holding a deprecated custom refuses to build — exactly the "deprecate breaks old case" defect) → 2 red (ProcedureManagerChecks.testDeprecateHidesFromNewCasesAndOldCasesStayIntact + testCustomProcedureFlowsThroughParseNoteCodesAndCommsRefuses), 295/2 — restored green (295/0) after each, and 285/0 twice on the final committed tree

## What was built

The exit demo end to end: **add a practice-specific procedure; it flows
through note + codes.** A practice's own procedures live beside the
fifty built-ins and flow through the SAME deterministic core — parse
recognition, note build, CPT suggestions — with comms refusing honestly
(authorized tables only, never a generic sheet). The 50 built-ins are
immutable, check-pinned; practice data is sealed with the case store's
encryption; edits append versions forever; deprecation hides from new
cases without touching old ones.

**`Sources/SurgeonKit/ProcedureCatalog.swift`** (new) — the one value
the core resolves procedures against: `ProcedureLibrary.all` plus the
practice's ACTIVE customs. `.standard` (no customs) is the default at
every seam, so the pre-3.1 product's bytes are pinned by check.
Deprecated customs are absent at the LOADER (the controller builds the
catalog from `activeCustoms()`) — hidden from new-case creation with no
second recognition path anywhere.

**`Sources/SurgeonKit/PracticeProcedureStore.swift`** (new) — the
sealed store and the exchange codec. AES-GCM sealed files under a
versioned magic prefix (`KSPRX01`), injected `SymmetricKey` (checks
inject their own; the app's lives in the Keychain), `flock`
inter-process lock, atomic writes, slug-id file names (validated
`^[a-z0-9][a-z0-9-]{2,63}$` — ids are file keys, never names, no PHI in
keys by construction), and refuse-don't-guess throughout: a wrong key
REFUSES WHOLE and touches nothing (the case store's rule); a file the
key opens but cannot decode is quarantined (moved, never deleted) with
a sentence in `lastRecoveryNotes` while survivors load; built-in-id
writes, duplicate ids, and name/synonym collisions (against built-ins
AND customs, using the library's own case/whitespace/dash key fold)
each refuse with a sentence and write nothing. Records are append-only
version lists (`number`, full `SurgicalProcedure` payload, `author`,
`createdAt`, `deprecated`): `add` writes version 1, `edit` appends the
next version (inheriting the deprecation flag — content and lifecycle
are separate concerns), `deprecate` appends a flagged copy of the
current payload (never destroys; deprecating an already-deprecated
procedure refuses — history is never padded). The codec
(`ProcedureExchange`, schema 1) exports the CURRENT payload plus
deprecation state as deterministic pretty JSON — structured fields
only; the format has no field that could carry patient data — and
validates imports strictly: malformed JSON, missing fields, UNKNOWN
fields (detected by a JSONSerialization pre-pass — a
KeyedDecodingContainer cannot see keys its own CodingKeys don't know),
a future `schemaVersion`, invalid payloads, and built-in claims each
refuse with a sentence; nothing is written on any refusal.

**`Sources/SurgeonKit/ProcedureLibrary.swift`** (+23 lines) — additive
only: a public `SurgicalProcedure.init` (constructibility is not
mutability; the fifty rows are untouched static data) and
`LateralityKind: CaseIterable` for the manager's picker. The built-in
table's immutability is enforced by the STORE (id refusals) and pinned
by check (count 50, unique ids, endpoints).

**`Sources/SurgeonKit/DictationParser.swift`** (+15) —
`matchProcedure(_:catalog:)` and `parse(_:catalog:)`: the SAME
longest-match loop now iterates `catalog.available`; default
`.standard` is byte-identical to before.

**`Sources/SurgeonKit/ScribeEngine.swift`** (+18/−9) —
`begin(dictation:catalog:)` and `apply(_:to:catalog:)` with
`.standard` defaults; `selectProcedure` validates against the catalog;
the count-bearing refusal sentences derive from `catalog.available.count`
(byte-identical under `.standard` — pinned by check).
`note(from:)`/`coding(from:)` are UNCHANGED (their no-procedure
sentences name the built-in library, which stays true; stated below).

**`Sources/SurgeonKit/AgentPipeline.swift`** (+49/−34) —
`ParseStageInput` and `PipelineInput` gain an OPTIONAL
`customProcedures: [SurgicalProcedure]?`: customs ride INSIDE the
recorded input, so derivations that used them replay byte-exactly,
while pre-3.1 recordings (no such field) decode unchanged and behave
identically (both pinned by check). The parse step threads the catalog
into `begin`/`apply`; `commsRefusalWithoutProcedure(catalog:)` derives
its count from the derivation's own catalog (byte-identical default).

**`Sources/KestrelSurgicalApp/ProcedureKeychain.swift`** (new) — the
store's Keychain item, the CaseKeychain pattern verbatim (own service
`…procedure-store`, account `procedure-store-key-v1`; no plaintext-key
fallback, ever).

**`Sources/KestrelSurgicalApp/ProcedureLibraryController.swift`**
(new) — the app's one owner of practice procedures: the sealed store,
the published records (deprecated included) and the ACTIVE catalog the
scribe flow consumes; add/edit/deprecate/import/export with every
refusal sentence surfaced verbatim (`lastActionRefusal`), slug id
generation, and the honest no-store state (Keychain refusal → the
sentence, built-ins alone).

**`Sources/KestrelSurgicalApp/ProcedureManagerPaneView.swift`** (new) —
Settings ▸ Procedures: the record list with per-version history and
the deprecation badge, the add/edit form (every schema field; empty
CPT = the honest nil refusal), deprecate, and JSON import/export
through the system panels. Every string reads AppChrome (EN/ES table,
parity-audited); the pane decides nothing — it renders the store's
truth and forwards the operator's say-so.

**`Sources/KestrelSurgicalApp/ScribeModel.swift`** (+33) — the shared
controller's catalog streams into the model (`procedureCatalog`), the
derivation's `PipelineInput` carries the customs (nil when empty), and
the review picker (`ReviewView`, +5) iterates
`model.procedureCatalog.available` — built-ins first, active customs
after, deprecated hidden: that IS the deprecate-hides-from-new-case
semantic.

**`Sources/KestrelSurgicalApp/ModelManagerPaneView.swift`** (+8) —
`SettingsTabsView` gains the third tab (Procedures), wired through
`KestrelSurgicalApp` (+15: one `ProcedureLibraryController`, one
truth, shared by the scribe model and the Settings pane).

**`Sources/SurgeonKit/AppChrome.swift`** (+94) — 31 new keys (manager
intro, fields, buttons, history/badge/deprecation strings, refusal
prefix) in BOTH the EN and the ES tables; the parity audit covers them
via `allCases`, and the suite re-audits the mission's keys plus the
pane's no-bare-literals discipline directly.

**`Sources/surgeon-checks/ProcedureManagerChecks.swift`** (new) — 10
checks: built-in immutability (add/edit/deprecate/import refusals +
the fifty intact); append-only versioning (history survives edits and
deprecations; inherited deprecation on edit; double-deprecate refuses;
not-found refusal); sealed at rest (magic prefix, no plaintext names
in bytes, slug file keys, wrong key refuses whole and touches
nothing); JSON round-trip (value-equal both ways, deprecation state
included, duplicate-id import refuses at the store); bad-schema
refusals (malformed, missing, unknown-field, future-version, empty
name/code, non-slug id, built-in-name collision — nothing ever
written); custom-flows-through-the-product (recognition by name AND
synonym, note builds with its fields, the edit seam accepts it,
coding suggests 43180 with the same rationale shape, required-
laterality and nil-code refusals hold for customs identically, comms
REFUSES with the authored-data sentence naming the id); deprecate
semantics (hidden from the active catalog and fresh parses; a parse
already holding it still builds notes and codes, LT modifier and all;
a seeded pipeline derivation still builds); replay determinism
(customs-carrying logs byte-identical and replayable; old-shape
inputs decode to nil and derive like the standard catalog); standard-
catalog byte-identity (pinned "50 library procedures" sentences, same
parses); chrome/local-only (the pane reads the table, no bare
literals, EN/ES pairs audited, no network constructs in the store).

## Stated boundaries

- **Comms refuse, correctly.** Patient comms are authored procedure by
  procedure; a practice custom has no authored data, so the comms
  stage refuses with the standing sentence ("No instruction-sheet
  data exists for '<id>' … refuses rather than emit a generic sheet").
  That refusal is the acceptance criterion's stated correct behavior;
  no comms data was authored for customs and none should be.
- **`ScribeEngine.note(from:)`/`coding(from:)` keep their built-in-
  library count in their no-procedure sentences.** Those sentences
  ("choose from the 50 library procedures…") remain true (the fifty
  are always choosable); the catalog-dependent surfaces (parse
  recognition, select-procedure validation, derived refusals, the
  pipeline's comms wait) derive their counts from the derivation's
  own catalog.
- **Version timestamps are store-side real dates** (as in the case
  store); the DERIVATION core stays clock-free — customs ride the
  recorded pipeline input, never a clock read.
- **Export carries the current payload + deprecation state, not the
  version history.** History is practice-local (sealed); a re-imported
  record starts at version 1 of the same current truth. The format
  has no PHI-carrying field at all.
- **No un-deprecate operation.** Deprecation is terminal this mission
  (an edit inherits it); restoring a deprecated procedure is deferred
  work for a future mission, noted here.
- **`MedicalVocabulary.contextualStrings` does not include customs**
  (it is a static recognition-bias hint for ASR; parse recognition —
  the correctness path — does include customs). Deferred.
- **The store has no manifest** (CaseStore's rebuild machinery exists
  for PHI-case recovery; the procedure store's files are
  self-describing once decrypted, damaged files quarantine with a
  note, and nothing is ever deleted). The discipline — sealed content,
  no-PHI keys, atomic writes, lock, refuse-don't-guess — is the case
  store's and is check-pinned.

## Drill evidence

| Drill (defect injected) | Red check(s) | Gate |
| --- | --- | --- |
| (a) built-in guard disabled — a built-in id would be accepted | ProcedureManagerChecks.testBuiltInProceduresRefuseEveryMutation | 295/1 |
| (b) import validation weakened — future-schema files accepted (`schemaVersion >= 1`) | ProcedureManagerChecks.testBadSchemaImportsRefuseWithSentences | 295/1 |
| (c) note build re-resolves procedures through the built-in library only — a parse holding a (deprecated) custom refuses to build | ProcedureManagerChecks.testDeprecateHidesFromNewCasesAndOldCasesStayIntact, testCustomProcedureFlowsThroughParseNoteCodesAndCommsRefuses | 295/2 |

Each restored (files byte-restored, `git diff` clean against the
pre-drill state) and re-run green: 295/0 after each drill; final
committed-tree runs 285/0 twice.

## Gate evidence

- `nice -n 15 swift build -j 2` — Build complete!, zero warnings from
  new code.
- Committed tree, suite unregistered (main.swift byte-identical to
  HEAD, `git diff --exit-code` proven): **285/0**, run TWICE.
- Suite transiently registered: **295/0** (285 + 10).
- Standalone (registry = the new suite only): **10/0**.
- STATUS.md and Sources/surgeon-checks/main.swift: untouched in the
  committed tree (verified `git diff --exit-code` before the commit).

## Paste-ready STATUS entry

Last update: 2026-10-16 (early hours, MISSION 3.1 — PROCEDURE LIBRARY
MANAGER) — **the practice's own procedures: add, edit (versioned,
append-only), deprecate, and import/export, sealed like the case store
— and a custom flows through parse → note → codes exactly like a
built-in, with comms refusing honestly until data is authored.**
`ProcedureCatalog` + `PracticeProcedureStore` + `ProcedureExchange`
(SurgeonKit): AES-GCM-sealed practice data (own Keychain key, slug-id
file keys — no PHI in keys), the fifty built-ins immutable
(check-pinned; built-in-id writes, duplicate ids, and name/synonym
collisions refuse with sentences), edits append versions forever
(deprecate appends a flagged copy — hidden from new cases, old cases
intact), JSON import/export is schema-validated (future schemas and
unknown fields refuse; nothing written on refusal), and the
deterministic core consumes customs through the SAME
recognition/note/coding path (catalog defaults keep every pre-3.1
byte; pipeline recordings carry customs and replay exactly). Manager
UI: Settings ▸ Procedures, EN/ES via AppChrome. New
ProcedureManagerChecks suite (10 checks), registered centrally per the
parallel-merge protocol. Gate: **295 checks, 0 failures** expected on
merged main (285 + 10), supervisor's own run. Worker evidence: 285/0
twice on the committed tree + 295/0 transient-registered + 10/0
standalone; drills ×3 (built-in guard disabled → red; future-schema
import accepted → red; note re-resolution breaking a deprecated
custom's old case → red). Journal:
.agents/missions/2026-10-16-library-manager/.

## Suite registration line

    SurgeonChecks.__procedureManagerCheckSet,

# Mission journal — Practice Settings, Mission 4.1 (2026-10-16)

Executor: goal worker subagent (run ae7b3591-0087-4212-b152-785e17550d67,
Wave 4 — Practice Operations). One worker, one worktree, one build at a
time (staggered against the three sibling lines, `nice -n 19 swift build
-j 2` throughout).

Assistant-workflow: goal (run ae7b3591-0087-4212-b152-785e17550d67)
Assistant-duration: 35m converged, estimated 120m
Assistant-verification: swift run surgeon-checks terminal passed: baseline 346/0 twice; transient-registration suite run 357/0 twice with main.swift restored byte-exact (git-status-proven); final clean-tree gate 346/0 twice on the committed-tree shape (unpiped exit codes)
Assistant-verification: mutation drills ×3, each a real gate run with the transient registration — (i) roster feed severed (ScribeModel.teachingCopy drops knownNames) → RED testRosterFeedsDeIdentifierKnownNamesEndToEnd ("ALL SIX teaching seam call sites… found 5"); (ii) PHI in keys (roster file named after the surgeon) → RED testPracticeStoreIsSealedAtRestWithNoPHIInKeys ("'Quinn Harlow.srg'") + a second-order CRUD red; (iii) role bypass (surgeon may edit shared) → RED testTemplateGovernanceDerivesFromRoles ("a surgeon uses shared templates — editing them is the admin's role") — each restored byte-exact via git checkout, green after

## What landed

- **The practice settings store** (`Sources/SurgeonKit/PracticeSettingsStore.swift`):
  the practice profile (name + contact — operational data, no PHI) and
  the surgeon roster, both sealed with the case store's discipline —
  AES-GCM with magic prefix `KSPRA01`, atomic writes, advisory flock,
  quarantine that keeps rather than deletes. Roster files are UUID keys
  (`<uuid>.srg`) — never a name; the profile sits at one fixed name-free
  path (`profile.prac`); there is no manifest. Wrong key refuses WHOLE
  and touches nothing (the case store's two-phase rule: every-file auth
  failure is the wrong key's signature; partial failure quarantines the
  damaged file while survivors load, reported, never silent).
- **The roster feeds de-identification end to end.**
  `PracticeSettingsStore.knownNames()` is the roster's one duty toward
  the deterministic core; `ScribeEngine.teachingCopy` /
  `teachingRiskGrade` / `teachingReleaseGate` / `exportDocument` (both
  overloads) / `exportAuditEntry` each gained a `knownNames: Set<String>
  = []` parameter threaded into their `DeIdentifier.process` calls —
  default empty is byte-for-byte today's output. The app wiring is real:
  `KestrelSurgicalApp` creates one `PracticeSettingsController` and
  injects `practiceRosterNames: { practice.knownNames }` into the scribe
  model; `ScribeModel` passes it into every teaching surface, and
  `NoteExporter`'s two direct engine gate calls now read the model's
  roster-aware wrapper so the gate, the badge, and the copy can never
  disagree. Check-pinned at every level: store→seam scrub, findings
  widening, app-wiring source pins.
- **Roles** (`PracticeRole`: exactly `admin` / `surgeon`) ride the sealed
  roster — the vocabulary mission 4.2's admin console gate consumes.
- **Template governance** on the existing encrypted template store:
  `CaseTemplate` gained `ownerID: String?` and `visibility:
  TemplateVisibility?` (nil/nil = every pre-4.1 shape; synthesized
  Codable optionals decode legacy files unchanged and legacy saves write
  the same JSON keys — no behavior break). `PracticeTemplateGovernance`
  derives permissions from roles: an admin edits shared templates; a
  surgeon uses them and edits only their own; legacy nil-owner counts as
  shared; built-ins refuse for everyone with the product's own sentence.
  Governance-enforcing overloads on `CaseStore` (`saveTemplate(… as
  actor:)`, `deleteTemplate(id: as actor:)`) refuse through named
  sentences and write nothing.
- **The Practice tab** (`PracticePaneView`, EN/ES through 17 new
  `AppChrome` keys): profile section (name, contact, save), roster
  section (rows with role labels + remove, add row with role picker),
  refusal sentences rendered verbatim as data, the honest no-store
  posture when the Keychain refuses. `SettingsTabsView` gained the tab
  with a minimal diff (one property, one tab line) for the supervisor's
  overlap resolution.
- **`PracticeSettingsChecks`** — 11 checks: profile sealed round-trip;
  sealed at rest + no-PHI keys (UUID filenames, probes in no file byte,
  real ciphertext); wrong-key + tamper quarantine; roster CRUD
  determinism and refusals (blank, duplicate case-insensitive, unknown
  id — nothing written); the roster→de-ID feed pin (end to end + source
  pins); the deterministic-floor byte-pin + grade/gate/export coherence;
  the role vocabulary; the governance matrix; governance fields
  round-trip + legacy decode; chrome EN/ES parity + pane discipline;
  ADR-003 local-only source scan.

## Honest notes

- **The first feed check was wrong, and the suite said so.** The initial
  "findings are a strict superset" assertion failed for a REAL reason:
  without the roster, "Harlow" alone surfaces as a review candidate
  (flagged, left in text); rostered, the full "Quinn Harlow" span
  becomes an actual personName scrub that SUBSUMES it. Raw findings are
  therefore not a superset — actual SCRUBS are. The check now states the
  invariant precisely: every floor scrub still happens with the roster,
  the rostered personName is present, and unresolved review candidates
  never grow. The red run (357/1) is retained in the work log; the
  refined check is green twice.
- **The floor byte-pin was captured before any source edit** — a scratch
  print run through the surgeon-checks binary on the unmodified
  main-tree build (main.swift edited transiently, restored byte-exact,
  `git status --porcelain`-proven), then frozen as a literal in the
  checks. One fixture iteration along the way: a 7-digit phone is not a
  rules finding, so the fixture's phone became 10-digit (with an SSN)
  before the pin was frozen — the final pin carries real rules findings.
- One accidental full gate run happened when a script asserted on an
  already-restored file — it counted as a second baseline run (346/0,
  exit 0), not as waste.
- The `ScribeEngine` seam deliberately keeps `knownNames` defaulted
  empty everywhere: every pre-existing caller (including
  `DeIdEvalHarness` and the whole 346-check gate) is byte-identical
  behavior — the roster only widens, never narrows, proven by the
  byte-pin and the widening check together.

## Verification record (all runs on this worktree, `nice -n 19`, unpiped exit codes)

- Baseline build: exit 0. Baseline gate #1: `Executed 346 checks, 0
  failures`, exit 0. (Baseline gate #2 — the accidental-but-real run:
  `Executed 346 checks, 0 failures`, exit 0.)
- Implementation build: green after two compile-error rounds (a name
  collision with `ProcedureManagerChecks.testStoreIsSealedAtRestWithNoPHIInKeys`
  — renamed; findings live on `DeIdResult`, not the teachingCopy tuple).
- Transient registration (suite standalone, TWICE): `Executed 357
  checks, 0 failures`, exit 0 — run 1 (after the widening refinement;
  the pre-refinement run was 357/1 with the named red above) and run 2.
  main.swift restored byte-exact (`git status --porcelain` clean of it).
- Committed (87bedab), then drills on the committed tree with the
  transient registration in place (a first D1 attempt ran WITHOUT it —
  346/0, the suite never executed, a protocol catch not a pass; redone
  properly):
  - **D1 roster feed severed** (`ScribeModel.teachingCopy` drops
    `knownNames:`): first attempt stayed GREEN — the source pin was
    `contains`, satisfied by the five other call sites. WEAK CHECK,
    strengthened: the pin now counts all six teaching seam call sites
    exactly. Re-run: `357 checks, 1 failures` — RED
    `testRosterFeedsDeIdentifierKnownNamesEndToEnd` ("ALL SIX teaching
    seam call sites in the scribe model pass the roster … found 5").
    Restored; the strengthened check rides the amend.
  - **D2 PHI in keys** (roster file named after the surgeon —
    `entryURL(entry.name)`): `357 checks, 2 failures` — RED
    `testPracticeStoreIsSealedAtRestWithNoPHIInKeys` ("roster filenames
    must be random UUIDs — never names — got 'Quinn Harlow.srg'",
    "no part of a surgeon's name may appear in a file key") plus the
    honest second-order RED `testRosterCRUDIsDeterministic…` (an
    id-keyed update can no longer find its name-keyed file). Restored.
  - **D3 role bypass** (governance lets a surgeon edit shared
    templates): `357 checks, 1 failures` — RED
    `testTemplateGovernanceDerivesFromRoles` ("a surgeon uses shared
    templates — editing them is the admin's role"; "one surgeon does
    not edit another surgeon's template"). Restored.
- Final clean-tree double gate (registration removed byte-exact,
  drills restored, tree == commit + the strengthened check):
  `Executed 346 checks, 0 failures`, exit 0 — twice, unpiped exit codes.

## Artifacts for the supervisor merge (protocol)

main.swift untouched by the committed tree. Registration line — append
after `    SurgeonChecks.__procedureManagerCheckSet,` in the registry
array:

    SurgeonChecks.__practiceSettingsCheckSet,

Post-registration expectation on this tree: 346 + 11 = **357 checks, 0
failures** (verified twice above via the transient registration; the
clean-tree gate without registration stays 346/0).

Paste-ready STATUS line for STATUS.md (the supervisor pastes, dated):

    Last update: 2026-10-16 (evening, MISSION 4.1 — PRACTICE SETTINGS;
    Wave 4 — Practice Operations) — **practice profile + surgeon roster
    sealed in their own store (encrypted content, UUID keys — no PHI in
    keys, defense in depth for operational data), the roster FEEDS
    DeIdentifier.knownNames END TO END: a rostered surgeon's name is
    scrubbed from teaching copy (check-pinned store→seam→app-wiring,
    no-roster floor byte-pinned to pre-4.1 output, roster proven to
    only widen scrubs), admin/surgeon roles ride the roster, and
    template governance fields land on the existing encrypted template
    store (owner/visibility; admin edits shared templates, a surgeon
    uses them and edits only their own; legacy templates decode nil/nil
    — no behavior break), plus a Practice tab in Settings (EN/ES).**
    Gate: **357 checks, 0 failures** expected on merged main (346 +
    11); suite standalone green twice via transient registration
    (byte-exact restore, git-diff-proven), clean-tree gate 346/0 twice,
    drills ×3 each a named red then restored green (D1 needed the
    strengthened six-call-site pin — the first, weak pin stayed green
    and was replaced before handoff). Journal:
    .agents/missions/2026-10-16-practice-settings/.

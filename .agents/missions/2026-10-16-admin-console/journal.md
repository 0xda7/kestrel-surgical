# Mission journal — Admin Console (Audit-Chain Viewer, Usage Stats, Compliance Bundles), Mission 4.2 (2026-10-16)

Executor: atomic agent (delegated worker) · Mode: delegated implementation
(the plan is the execution graph; gate = `swift build` + `swift run
surgeon-checks`, all green — 346/0 on the committed tree, twice; 356/0
with the suite registered, twice; 10/0 standalone; drills ×3 each a
named red)

Assistant-workflow: goal (run 1280c951 worker)
Assistant-duration: ~35m converged, estimated 120m (15:42 → 16:16 UTC)
Assistant-verification: baseline gate on the clean worktree BEFORE any change: Executed 346 checks, 0 failures
Assistant-verification: swift build passed (SurgeonKit, KestrelSurgicalApp, surgeon-checks targets, `nice -n 19 swift build -j 2`, staggered vs sibling worktrees): zero errors, zero warnings from new code (pre-existing CheckRunner 94/113/133 + CasesView 63 + Wave2ReviewChecks 344 diagnostics and the onnxruntime ld deployment-target notice untouched, environment)
Assistant-verification: with the suite locally registered (temporary main.swift edit, reverted before commit): Executed 356 checks, 0 failures — run TWICE (346 existing + 10 AdminConsoleChecks); standalone (registry reduced to the admin suite only): Executed 10 checks, 0 failures
Assistant-verification: mutation drill ×3, each a real registered gate run — (a) the viewer repaired (`_ = store.recoverInterruptedAppend()` planted in report()'s damaged branch) → 2 red (testTheConsoleNeverRepairsOrExtendsTheChain — the source pin AND the runtime byte-snapshot; testHealthIndicatorIsHonestOnADamagedChain — the repair rewrote the crash-window fixture under the check's feet) — removed, green restored (356/0); (b) the stats invented a model call (`modelTotal + 1`) → 2 red (testStatsMatchAPlantedTrailExactly — 3≠4; testHealthIndicatorIsHonestOnADamagedChain — the fresh store's zeroed-stats assertion caught it too) — removed (green proven by the post-(c) run on the identical reverted tree, drill markers grep-proven absent); (c) the compliance export skipped its own audit commit (the append dropped) → 3 red (testComplianceExportIsAuditedThroughTheWriteThenCommitDoctrine — no exportPerformed entry in the trail; testComplianceExportFromAFreshStoreStatesFreshFacts — the fresh trail's first entry missing; testTheConsoleNeverRepairsOrExtendsTheChain — the one-append pin) — restored green (356/0)
Assistant-verification: final committed tree (suite unregistered, main.swift byte-identical to HEAD, git-diff-proven): Executed 346 checks, 0 failures — run TWICE

## What was built

**`Sources/SurgeonKit/AdminConsole.swift`** (new) — the console core,
one file.

- **The role gate (mission 4.1's vocabulary)**: `PracticeRole`
  (admin, surgeon — 4.1's role STORE lands on its own branch; this is
  the console's side of the seam the supervisor wires at merge) and
  `AdminConsoleGate.access(role:)` — `.admin` opens, every other role
  AND the absence of one refuse with one stable sentence
  (`AdminConsoleGate.refusalSentence`); the gate FAILS CLOSED.
  `PracticeRoleSource` is the one seam the app reads the role through
  (shipped default: the single-user operator is admin until 4.1's
  roster says otherwise — see Decisions).
- **The viewer (show-only)**: `AdminConsole.report()` — ONE
  `AuditLogStore.load()` derives everything the surface shows.
  `AuditViewerRow` renders each entry's kind identifier, canonical
  ISO-8601 UTC timestamp, and detail VERBATIM. The health indicator is
  the load's own verdict: `.verified(entryCount, headHash)` with the
  anchor's own facts, `.fresh` for a never-written store (never dressed
  as verified), `.damaged(findingCount, firstFinding)` with the store's
  refusal sentence forwarded verbatim — plus, when the damage is the
  interrupted-append crash window, `recoveryPlan()`'s read-only
  diagnosis as a second finding (stated, never acted on). A damaged
  store renders NO partial rows and NO partial stats.
- **Usage stats, content-free by construction**: `AuditUsageStats`
  derives total entries, counts per kind, export-family events per UTC
  day (exportPerformed + teachingCopyExported + patientSheetExported —
  the kinds the audit vocabulary itself labels exports), and model-call
  counts + per-day — from entry KINDS and TIMESTAMPS ONLY; no stat
  reads a detail (check-pinned by canary trails), nothing samples the
  clock. One deterministic `rendered()` for the bundle.
- **The compliance export, doctrine-ordered**:
  `exportComplianceBundle(to:)` proves the chain first (an unprovable
  store refuses the WHOLE export — nothing written, nothing recorded,
  the store's finding forwarded), prepares its own `exportPerformed`
  entry against the loaded head (`artifact=complianceBundle;files=3;
  entries=N` — labels and counts only), writes the three txt files —
  `audit-chain.txt` (`AuditLog.rendered()`, the store's own
  deterministic rendering, the chain as it stood), `manifest.txt`
  (condition, entry count, head, anchor format, file list — store
  facts only, no clock), `usage-summary.txt` (the stats rendering) —
  and ONLY after every write succeeded commits the entry
  (`AuditLogStore.append(contentsOf:)` re-proves and refuses if the
  head moved). Every refusal is a named sentence
  (`ComplianceExportRefusal`): storeUnprovable, writeFailed (a failed
  write is never a performed export), auditCommitFailed (files landed,
  the trail does not record it — reported, never silent).

**`Sources/KestrelSurgicalApp/AdminConsolePaneView.swift`** (new) —
the surface: Settings ▸ Admin (the minimal-diff choice — the Settings
shell is already tabbed). `AdminConsoleController` gates FIRST (a
refused role never even loads the trail), mirrors the core's report,
and drives the export's folder panel (NSOpenPanel, directories; this
layer picks the destination, the core writes and audits). The pane:
health section (verified/fresh/damaged with the finding count and the
store's first finding sentence verbatim), stats section, the live
viewer (chronological, monospaced, text-selectable, the trail's own
strings as data), Refresh, and Export Compliance Bundle…. NO repair
control exists anywhere on the surface. Every user-facing string reads
AppChrome; export outcomes surface as an alert, never silent.

**`Sources/SurgeonKit/AppChrome.swift`** (modified, minimal) — 24 new
keys (Settings ▸ Admin section: tab title, intro, health labels +
formats, stats labels, viewer labels, export button/help/done/refused
titles, refresh, gate-refused title), EN/ES both, parity-audited by the
existing ChromeParity gate (no bare literals, punctuation-class parity,
no English drift into ES — automatic).

**`Sources/KestrelSurgicalApp/ModelManagerPaneView.swift`** (modified,
3 lines) — `SettingsTabsView` gains the fourth tab
(`AdminConsolePaneView()` under `.settingsAdminTab`, lock.shield icon);
the doc comment names the pane order.

**`Sources/surgeon-checks/AdminConsoleChecks.swift`** (new, 10 checks)
— see below.

## The check suite (10 checks, unregistered per the parallel-merge protocol)

1. `testViewerRendersTheStoredTrailVerbatim`: 5 planted entries
   (mixed kinds, both days) render one row each; kinds are the trail's
   stable identifiers; timestamps pinned LITERALLY
   ("2026-01-01T00:00:00Z" / "2026-01-02T00:00:00Z" — the chain's own
   canonical form); details byte-for-byte, including a canary the
   viewer must render verbatim (it is the trail's data) while no stat
   ever quotes it.
2. `testHealthIndicatorIsHonestOnADamagedChain` — healthy → verified
   with the anchor's own count/head; EDITED entry → damaged, first
   finding == the store's chainBreak sentence (literal-pin "chain
   fails verification"), no partial rows, zeroed stats; TRUNCATED tail
   → "disagrees with its anchor"; DELETED entries file → "file is
   missing"; the interrupted-append crash window → findingCount == 2
   (the load refusal + the recoverable-shape diagnosis); never-written
   → fresh, never verified.
3. `testStatsMatchAPlantedTrailExactly` — 8 planted entries over two
   named days; every number hand-computed: totals, per-kind counts,
   export family (4), exports by day (2/2), model calls (3, 1/2);
   the rendering quotes the pinned lines deterministically and never a
   detail's payload.
4. `testStatsAreContentFreeDetailsNeverInfluenceNumbers` — two trails,
   identical kinds+timestamps, different details (one all-canary):
   IDENTICAL stats and identical usage-summary bytes — no content byte
   can reach a number or a bundle file; the viewer still renders the
   canary detail verbatim.
5. `testComplianceExportIsAuditedThroughTheWriteThenCommitDoctrine` —
   happy path: 3 txt files, audit-chain.txt == the pre-export
   rendering byte-for-byte, manifest states the store's own facts,
   usage-summary == the stats rendering, and the trail's LAST entry is
   the export's own `exportPerformed` (detail pinned
   "artifact=complianceBundle;files=3;entries=3"); an unwritable
   destination (a file where a directory is needed) records NOTHING;
   a damaged store refuses the whole export — nothing written, the
   store bytes untouched (snapshotted).
6. `testComplianceExportFromAFreshStoreStatesFreshFacts` — a
   never-written store exports its honest emptiness: manifest says
   fresh, the chain file is the empty rendering, the export's own
   entry is the trail's first; head = genesis hash.
7. `testRoleGateAdmitsOnlyTheAdminRole` — admin granted; surgeon and
   nil refused with the one stable sentence; the instance seam answers
   like the type gate; the pane gates through
   `AdminConsoleGate.access(role: roleSource.currentRole())` and never
   invents a role of its own (source-pinned).
8. `testTheConsoleNeverRepairsOrExtendsTheChain` — RUNTIME: byte
   snapshots of the store directory are IDENTICAL after reporting over
   a healthy store (twice), a damaged store, and the interrupted-append
   crash window — no repair, no append, not a touched anchor. SOURCE:
   no recovery entry point or repair routing exists in the console or
   the pane; the ONE `store.append(` the console performs is the
   compliance export's audited commit (count-pinned).
9. `testConsoleChromeLivesInTheTableAndThePaneIsWired` — the tab
   title spot-pinned ("Admin"/"Administración"); the surface keys
   carry both languages; Settings carries the pane under the table's
   key; the pane reads the REAL store (`AuditLogStore
   .defaultDirectory()` — the same trail everything else audits into);
   the four sections + refresh render through `chrome.s(...)`; the
   export button drives the core's `exportComplianceBundle(to:)`.
10. `testConsolePathCarriesNoNetworkConstructs` — no URLSession/
    CFNetwork/NWConnection/Network-import/getaddrinfo/socket anywhere
    in the console core or the pane (ADR-003's local-only discipline).

## Honest boundary

- **No GUI walkthrough ran** (no GUI in this harness): every action
  the pane performs (gate → load → render; export → panel → write →
  audit; refresh) is the check-pinned core; the chrome is parity-gated
  by ChromeParity (the pane file joined the app sources its scans
  read automatically). The human wave drill owns the visual pass.
- **Mission 4.1 coordination (the role store)**: 4.1's practice
  settings (profile, roster, roles) had NO commits on its branch when
  this mission finished — no role store exists on main. The console
  gates on the API as instructed: the `PracticeRole` vocabulary +
  `AdminConsoleGate` are check-pinned (admin → open; surgeon/nil →
  refused, fail-closed), and the app reads the role through the one
  `PracticeRoleSource` seam. **The supervisor wires the union at
  merge: feed 4.1's role store into `PracticeRoleSource.currentRole`
  (one closure, one place) — nothing else in the console changes.**
  Until then the shipped source returns the single-user operator
  default (admin) — this Mac's one user is the practice's
  administrator until a roster says otherwise.
- **The compliance export refuses a damaged store by design**: the
  bundle's first file claims a verified chain, so a store that cannot
  prove itself has nothing honest to bundle — the export refuses with
  the store's own finding, nothing written, nothing recorded. (A
  fresh store DOES export: its emptiness is a fact the store itself
  states, and the manifest says fresh.)
- The compliance export writes a FOLDER of txt files (zip-free, per
  the mission spec); the destination is operator-chosen via the
  folder panel.

## Decisions the spec left open (with the evidence)

- **Settings tab, not a window** — the mission allowed either; the
  Settings shell was already tabbed (Inference/Models/Procedures), so
  the fourth tab is the minimal diff. No new window, no menu changes,
  no shortcut-catalog changes.
- **Shipped role default = admin** — fail-closed on nil at the GATE,
  but the shipped `PracticeRoleSource` returns `.admin` because the
  product is single-user on one Mac and the operator IS the
  administrator until 4.1's roster lands. The gate itself (the
  enforcement) is check-pinned independent of the source; the
  supervisor rewires one closure at merge. Alternative (refuse until
  4.1 merges) would ship a console that can never open — against the
  mission's own exit demo.
- **findingCount** — the load refusal is finding 1; the
  interrupted-append diagnosis (when that is the shape) is finding 2.
  The count is "how many distinct findings the console can state",
  not a fabricated total.
- **The manifest carries no timestamp** — facts from the store only,
  so the same trail exports the same bytes (determinism pinned by
  check 4's identical-bytes assertion); the export's instant lives in
  the trail's own `exportPerformed` entry, where it is hash-committed.
- **Export family = the three export-labeled kinds** — the audit
  vocabulary itself already names them (exportPerformed,
  teachingCopyExported, patientSheetExported); noteCopied is a copy,
  modelCall/modelDownload are model events — counted separately, not
  as exports.

## Artifacts for the supervisor merge (protocol)

(a) Paste-ready STATUS.md line (the supervisor owns STATUS.md — this
mission did not touch it):

Previous: 2026-10-16 (afternoon, MISSION 4.2 — ADMIN CONSOLE; review fix round folded in) — **the practice's audit chain, shown as the store itself proves it: a live verbatim viewer, an honest health indicator, content-free usage stats, and an audited compliance bundle.** Settings ▸ Admin (role-gated on mission 4.1's vocabulary — `PracticeRole` + `AdminConsoleGate`, fail-closed on a non-admin or absent role; 4.1's role store arrives via its branch, the supervisor wires the one `PracticeRoleSource` seam at merge): the viewer renders every stored entry's kind, canonical UTC timestamp, and detail VERBATIM (show-only — no repair control exists, check-pinned by source scan AND runtime byte-snapshots across healthy/damaged/crash-window stores); the health indicator is `load()`'s own verdict — verified with the anchor's facts, fresh named fresh, damaged with the finding count and the store's first finding sentence forwarded verbatim (no partial rows, no partial stats over an unproven chain); usage stats derive from entry KINDS and TIMESTAMPS ONLY (exports by kind over UTC days, model-call counts — canary-proven content-free: trails differing only in details produce identical numbers and identical bundle bytes); the compliance export is a zip-free folder of three txt files (the chain via `AuditLog.rendered()`, the manifest facts, the usage summary) written through the audited-export doctrine — prove, prepare, write ALL files, and ONLY then commit the export's own `exportPerformed` entry; a failed write is never recorded, and a damaged store refuses the whole export with its own finding (nothing written, nothing recorded). New AdminConsoleChecks suite (11 checks — incl. viewer-renders-verbatim, health honesty on three damage shapes + the crash window, stats-correctness vs a planted trail, the content-free canary proof, the write-then-commit doctrine, the role gate, show-only runtime+source pins, and the review round's typed-format-slot scan) — UNREGISTERED per parallel-merge protocol, registration line in the mission journal; gate 346/0 twice on the committed tree + 357/0 registered twice + 11/0 standalone; drilled ×4 (viewer repairs → 2 red; stats invent a call → 2 red; export unaudited → 3 red; review round: `String(files)` replanted into the %1$ld slot → the format-slot check red) — restored green each time. Journal: .agents/missions/2026-10-16-admin-console/.

(b) Suite registration line — append to the registry in
`Sources/surgeon-checks/main.swift` (the parallel-merge protocol), as
the line directly following the procedure-manager suite's entry:

    SurgeonChecks.__adminConsoleCheckSet,

(c) Post-registration expectation: 357 checks, 0 failures (verified in
this worktree, registered fix-round runs 1–3 of the trail below;
346 existing + 11 AdminConsoleChecks; the pre-review round's 10-check
registration read 356/0 twice — the fix round added the eleventh
check).

## Supplement 1 — review fix round (folded into the one commit)

The review round filed one P2 (two reviewers): the export-done alert
passed `String(files)` into `adminExportDoneFormat`'s `%1$ld` integer
slot — a String where a number belongs renders garbage in the alert
(EN and ES alike). Repaired in `AdminConsolePaneView.swift:129`
(`files`, the Int, is passed directly); the pane's other four
`String(format:)` sites were re-audited line-by-line and pass typed
arguments correctly.

Durable regression evidence: a new check,
`testPaneFormatSlotsReceiveTypedArguments`, scans every
`String(format: chrome.s(.key), …)` callsite in the pane (depth-aware,
nested calls stay whole) against BOTH languages' templates — all
slots positional, distinct-slot count equal to the argument count, and
no String-wrapped or literal argument reaching a numeric slot. The
drill replanted the shipped defect (`String(files)` back into the
%1$ld slot) and the check went RED alone (357 executed, 1 failure);
the fix restored, 357/0 twice, then main.swift reverted byte-exact and
the unregistered committed tree read 346/0 twice. The suite now holds
11 checks.

# Mission journal — Data Lifecycle, Mission 4.4 (2026-10-16)

Executor: goal worker (run 497b418e, worker stage; supervisor context
handed off complete — baseline, conventions, and seams all preflighted
before implementation began).

Assistant-workflow: goal (run 497b418e-aa9a-46db-9fbe-70835ecaf495)
Assistant-duration: ~120m implementation + validation across one worker
session (initial build ~85m + the delegated-task reconciliation pass:
File ▸ Data section, backup-location display, retention application
wiring, drill (i) as specified, transient runs ×2)
Assistant-verification: baseline 346/0 on the clean tree BEFORE edits;
TRANSIENT registration run TWICE — 357/0 and 357/0 (346 + 11) — with
main.swift reverted BYTE-EXACT after (git-diff exit-code-proven);
suite-only standalone registry run 11/0 (eleven ok lines, earlier
pass); final gate 346/0 run TWICE on the committed-tree shape with
main.swift unregistered. Drills ×4, each a REAL gate run with the suite
transiently registered — (i-a) restore made to MERGE instead of swap →
2 RED (testBackupRoundTripsThroughRestoreOnARealStore,
testRestoreRefusesToMergeAndIsAllOrNothing); (i-b) the first checksum
gate skipped (restore tolerates a partially-verified backup) → 2 RED
(testBackupIsSealedCopyThenVerifyAndNeverTorn,
testCorruptBackupRefusesWithTheChecksumFinding — which also proved the
defense-in-depth: the staged-copy re-verify STILL refused and rolled
back, but the check demands the operator-facing checksum finding up
front, not a rollback message after staging); (ii) retention silently
enabled by default → 1 RED
(testRetentionIsOffByDefaultAndNothingAutoDeletes); (iii) wipe audit
gate removed → 1 RED (testUnauditedWipeRefusesAndDestroysNothing) —
every sabotage reverted, 357/0 green restored after each (0 SABOTAGE
markers remain, grep-proven).

## What landed

- **Backup** (`CaseDataLifecycle.createBackup`): a timestamped, sealed
  backup of the whole case store directory (manifest + sealed case
  files + version journals + templates + quarantine) into
  `~/Library/Application Support/Kestrel Surgical/Backups/`, copied into
  a hidden staging directory, checksummed AS WRITTEN (SHA-256 per file,
  `backup-manifest.json`), re-read and re-verified, then renamed to its
  final `case-store-<timestamp>` name — a running app never sees a torn
  backup, and only verified directories are ever offered for restore.
  The whole copy runs under the store's OWN flock (`case-store.lock`,
  the same inode every CaseStore mutation takes) — serialized with
  writers, check-pinned behaviorally (a lock-holding probe blocks the
  backup; released, it seals).
- **Restore** (`restore(from:)`): all-or-nothing, refuses to merge.
  Every backup byte is re-verified against the checksum manifest BEFORE
  anything is touched — corrupt file → refusal naming the file + both
  digests; torn backup (listed file missing / unlisted file present) →
  refusal; the live store is byte-identical after every refusal
  (check-pinned). The swap runs under the lock behind a kept
  `Backups/restore-safety/<ts>/` copy of the pre-restore state; the
  staged copies are re-verified a second time before the live store
  loses a byte (drill i-b exercised this layer live); a failed swap
  rolls back from the safety copy and refuses. The restored store loads
  through the ordinary `load()` path with a clean recovery report,
  sealing intact (wrong key still refuses).
- **Secure wipe**: case deletion (sealed record + its `.history`
  journal + manifest row, named by the store's own constants) and
  whole-store wipe (everything but the lock file, quarantine included)
  overwrite each file in place — three fsynced passes (zeros, ones,
  SecRandom random) across the full length, then unlink. Honest
  guarantee stated plainly in OPERATOR-MANUAL §5 AND the Data tab: the
  bytes the volume serves no longer hold the old content; SSD
  wear-leveling means no software can promise every physical cell;
  FileVault is the real at-rest control.
- **Audited destruction, always**: every wipe passes an audit gate
  FIRST — an audit trail that cannot prove its state makes the wipe
  REFUSE with nothing touched (drill-proven). Backup, restore, case
  wipe, store wipe, and retention runs append audit entries (counts and
  labels only — no case ids, check-pinned). Five additive
  `AuditEventKind` cases; existing rawValue pins untouched.
- **Retention** (`CaseRetentionPolicy` at
  `retention-policy.json`): OFF by default — a missing file IS the off
  state; nothing archives, nothing deletes, no audit entry is written
  (check-pinned byte-identical store after a disabled run). Explicit
  enable only (the Data tab's Save is the only writer). Once enabled,
  the policy APPLIES — at launch and the moment it is saved, both sites
  gated on the explicit enable (source-pinned): that is the honest
  "auto" in auto-archive. Expiry from MANIFEST FACTS ONLY — a row whose
  index date is old purges even when the record was signed moments ago
  (check-pinned); drafts never auto-touched; purge re-reads the row
  under the lock and refuses non-archived (no stale-fact decisions);
  archived/purged counts reported in the UI and the audit entry;
  invalid windows refuse on save; a damaged policy refuses on load,
  never resets.
- **Surfaces**: File ▸ **Data** section — Back Up Case Store, Restore
  Backup… (open panel rooted at Backups/, then the all-or-nothing
  confirmation on the main window), Securely Wipe Case Store… (its own
  confirmation) — and Settings ▸ Data (fourth tab): Back up now + the
  backups LOCATION shown verbatim, Restore… per sealed backup behind a
  confirmation, Retention controls + the run report, Secure wipe (case
  picker + Delete behind a confirmation; whole-store wipe behind its
  own), the honesty note. One controller, one truth, two surfaces. 38
  new AppChrome keys, EN/ES parity-audited per key; no bare chrome
  literals (the parity scan covers the new pane).
- **OPERATOR-MANUAL §5** rewritten (the old "back up both; restore by
  copying back" claim is now the product's actual behavior; surfaces
  named as the UI shows them) and four §8 troubleshooting rows added
  (checksum refusal, unoffered torn backup, retention-off,
  unaudited-wipe refusal).
- **DataLifecycleChecks** (11 checks): round trip on a real store,
  sealed/never-torn, all-or-nothing + no-merge, corrupt-checksum
  refusal, case wipe (files/journal/row + purge gate), whole-store
  wipe, unaudited-wipe refusal, off-by-default + nothing-auto-deletes,
  explicit-enable manifest-facts-only, backup-writer serialization, and
  the source/truth pins (multi-pass loop + fsync + lock + local-only,
  manual claims, both surfaces, chrome pairs).

## Honest notes

- The store lock file (`case-store.lock`) is deliberately excluded from
  backups and survives a whole-store wipe: it is coordination, not
  data, and keeping its inode stable is what makes the flock
  serialization hold across a restore.
- Restore's rollback path (safety-copy restore after a failed swap) is
  best-effort by construction — the failure path of a failure path; the
  safety copy itself is never touched by it, and the refusal names
  where the safety copy lives.
- Drill (i-b) taught something worth keeping: skipping the FIRST
  checksum gate cannot produce a corrupt restore (the staged re-verify
  refuses and rolls back), but the checks went red anyway — the
  operator is owed the exact checksum finding BEFORE anything stages,
  not a rollback sentence after. Two layers, and the message order is
  part of the contract.
- Deferred (out of mission scope, pre-existing): OPERATOR-MANUAL §10
  still says "179 checks" — stale since earlier waves; a docs-only fix
  for the supervisor whenever convenient.
- `STATUS.md` and `Sources/surgeon-checks/main.swift` were NOT touched
  (protocol); the registration line below is the supervisor's to apply.

## Artifacts for the supervisor merge (protocol)

main.swift untouched by the committed tree. Registration line — append
after `    SurgeonChecks.__procedureManagerCheckSet,` in the registry
array:

    SurgeonChecks.__dataLifecycleCheckSet,

Post-registration expectation on this tree: 357 checks, 0 failures
(transient-registered run TWICE: 357/0, 357/0; suite-only registry run
11/0; main-side merged count will be 346 + 11 = 357).

Paste-ready STATUS line:

Last update: 2026-10-16 (evening, MISSION 4.4 — DATA LIFECYCLE; WAVE 4)
— **sealed timestamped backups (copy-then-verify, staged then renamed —
a running app never sees a torn one), all-or-nothing restore behind a
kept pre-restore safety copy (corrupt/torn backups refuse with the
exact checksum finding and a byte-identical live store; restore never
merges; the staged copies re-verify before the live store loses a
byte), secure wipe with the honest SSD/FileVault truth stated in the
manual AND the UI (three fsynced overwrite passes; every wipe is
operator-initiated and audited — an unprovable audit trail makes the
wipe refuse), and retention off by default, explicit-enable-only,
manifest-fact-driven (nothing auto-deletes; an enabled policy applies
at launch and on save, both gated on the explicit enable; drafts never
touched; damaged policies refuse, never reset)** — File ▸ Data (Back
Up, Restore Backup…, Securely Wipe Case Store…) + Settings ▸ Data
(backup location shown, restore per sealed backup, retention controls
+ run report, wipe controls); DataLifecycleChecks (11 checks) proves
the round trip on a real store through the ordinary load() path,
torn/corrupt refusals, no-merge, off-by-default/explicit-enable, the
unaudited-wipe refusal, and backup serialization behind the store's own
flock; gate 346/0 TWICE on the branch (suite unregistered per the
parallel-merge protocol; transient-registered 357/0 TWICE + standalone
11/0, main.swift byte-exact, git-diff-proven); drills ×4 (merge-restore
→ 2 red; first-checksum-gate skipped → 2 red — the staged re-verify
still refused, but the operator is owed the checksum finding up front;
retention silently on → 1 red; unaudited wipe → 1 red), green restored
after each. Journal: .agents/missions/2026-10-16-data-lifecycle/.

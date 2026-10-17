# Mission journal — PS-3 — THE EYES: photo protocols + face de-ID (2026-10-16)

Executor: atomic agent (sole implementer, inline — no subagents per the
economy law). Worktree /Users/admin/KimiK3_Nvidia/kestrel-surgical-wt-ps3-eyes,
branch factory/ps3-eyes, fast-forwarded to main a9755023.

Round 2 (2026-10-16, later): reviewer ACCEPTed, but machine evidence
evidence-PS-3-r1.json recorded passed=false — both gates carried the 3
dist ReleaseChecks failures (no dist/ bundle existed in this worktree).
Fix: `./make-app.sh` built the untracked dist bundle; every gate re-run
green. Ledger below. Commit amended in place (same subject, one commit).

Assistant-workflow: inline
Assistant-duration: ~95m converged, estimated 60m (round 1 ~60m to
22:29; round 2 ~35m: dist build + full re-verification + journal/commit
repair)
Assistant-verification: transient-registered full gate (round 2,
dist built): 483/0 TWICE, plus 3 further green runs after the drill —
474 baseline + 9 PhotoGuardChecks; the round-1 3-failure dist baseline
is gone (bundle built this round)
Assistant-verification: standalone PhotoGuardChecks run (round 1):
9/0 (registry temporarily only the new suite; main.swift then restored
byte-exact, cmp-proven against the pre-transient backup)
Assistant-verification: committed-shape gate (suite unregistered,
main.swift cmp-proven byte-exact against git HEAD) round 2 TWICE:
474/0, 474/0 — the supervisor's checks now fully green, not merely the
stated 474/3 baseline
Assistant-verification: PHI-LEAK DRILL (round 2, below): walk-gate
removed → PhotoGuardChecks.testNothingExportsWithoutTheWalkWhenFacesArePresent
RED (483/1, the only failure — named) → gate restored byte-exact (cmp
vs git HEAD) → 483/0 green
Assistant-verification: every build `nice -n 19 swift build -j 2`
(release bundle via make-app.sh at `nice -n 10 -j 2`), one build at a
time in this worktree (sibling lanes staggered — queued behind the
ps4 build)

## What shipped

PART 1 — PHOTO PROTOCOLS:
- `SurgeonKit/PhotoProtocolCatalog.swift`: per procedure class, the
  named angle set as DATA — breast FR/LOBL/ROBL/LLAT/RLAT (5),
  rhinoplasty FR/LLAT/RLAT/LOBL/ROBL/BASE (6), face FR/LPRO/RPRO/
  LOBL/ROBL (5), hand BDORS/BPALM (2). Angle = stable de-identified
  FILE code + AppChrome display key (10 named angles, codes shared
  across classes by design: FR is frontal everywhere). Unknown class
  refuses BY NAME (`unknownClassRefusal`), never guesses.
- `KestrelSurgicalApp/PhotoCaptureSheet.swift`: pick protocol → guided
  checklist (one row per angle, filed-count check-offs) → files import
  (NSOpenPanel, `allowsMultipleSelection = true`) or camera
  (AVFoundation still capture via `CameraStillCapture`, gated on
  `AVCaptureDevice.authorizationStatus(for: .video)`; denial renders
  the honest refusal sentence `.photoCaptureCameraRefused` — nothing
  captured, no guess). One content-free audit entry per filing action
  after files land: `photosCaptured` with detail
  `protocol=<id>;count=<n>`.
- `SurgeonKit/CasePhotoCustody.swift`: per-case custody — photos land
  as AES-GCM sealed files under `<case-store>/<caseID>/photos/` (the
  CASE's own directory, beside its sealed record), under a per-case
  photo key sealed in `photo-key.env` with the store's master key (the
  same `CaseStoreKeychain`/`StoreKeyCustody` 0600-file pattern). Names
  follow the de-identified grammar `<ANGLE>-<UTC yyyyMMdd-HHmmss>Z
  [-seq].photo` — never a patient name. Sealed at rest, 0600, atomic.
- `CaseDataLifecycle.secureWipeCase` now wipes the case's photos with
  the case (each sealed photo overwritten then removed, the emptied
  directory dropped): photos never outlive their case.

PART 2 — FACE-AWARE DE-ID (PHI Guardian extension):
- `SurgeonKit/PhotoDeIdentifier.swift`: `PhotoDeId.walk` runs
  VNDetectFaceRectanglesRequest (Apple Vision, on-device, no network —
  ADR-003) over photo bytes; faces become CANDIDATES with the text
  walk's id discipline (`photodeid:<i>:<geometry ×10k>`, no content).
  `applyMask` is deterministic software pixelation (downscale through
  a tiny software CGContext, redraw nearest-neighbor), two styles:
  eyes-only band (upper-middle strip of the face box) vs full-face.
  `PhotoDeIdExporter.export` is the only door out — THE WALK GATE:
  faces present without a decision → `.walkRequired` naming the
  photos; no face detected without manual verification →
  `.verificationRequired` (the honest sentence, never a silent pass);
  a restore decision returns the ORIGINAL bytes byte-equal; a mixed
  batch refuses WHOLE.
- `KestrelSurgicalApp/PHIGuardianPhotoWalkView.swift`: the Guardian's
  photo-walk surface — case picker, per-photo card (decrypted
  thumbnail + live masked preview when a mask decision stands), face
  count or the honest no-face sentence + verification toggle,
  per-photo decision (full-face / eyes band / keep original), export
  through a save panel via the gate. Wired into
  `PHIGuardianWorkspaceView` as a Document/Photos segmented switch
  (present in the empty state too, so photos are reachable without a
  dictation); the app root passes `cases` into the Guardian window.

CHROME: 46 new AppChrome keys, EN/ES both (parity gate absolute; the
registered ChromeParityChecks stayed green in every run). Honest
sentence pinned verbatim: EN "No face detected — verify manually." /
ES "No se detectó ningún rostro — verifique manualmente."

AUDIT INVENTORY LOCKSTEP (required, stated): the contract-mandated
`photosCaptured` kind could not be added without updating the
registered 5.2-vocabulary pins — otherwise the baseline gate would
have gone red. Three minimal lockstep edits: the pinned set and
classification map in `AuditCompletenessChecks.swift` (pinning the
kind to `testPhotoCustodyNeverTouchesTheAuditTrail`, which exists in
shipped check sources per the unregistered-suite rule that scanner
already follows), and one row in `docs/SECURITY.md`'s audit-chain
table. All three registered checks stayed green in every gate run.

## Gate ledger

Round 2 (dist bundle built via ./make-app.sh — final state):
- committed shape (unregistered, main.swift cmp-proven byte-exact
  vs git HEAD): 474/0, 474/0 (twice)
- registration applied via the supervisor's apply_registration.py
  (`REGISTERED SurgeonChecks.__photoGuardCheckSet,`) →
  transient-registered full gate: 483/0, 483/0 (twice)
- drill: 483/1 (the named check red — the ONLY failure), restore →
  483/0; three further transient runs after the drill: 483/0 each
- registration reverted: cmp vs git HEAD → byte-exact; worktree clean
- build: `nice -n 19 swift build -j 2` per run, clean (exit 0), one
  at a time; release bundle via `./make-app.sh` (universal arm64+
  x86_64, ad-hoc signed, dist/INSTALL.txt written — MAKEAPP_EXIT=0)

Round 1 (superseded posture — kept for history, no dist/ then):
- standalone PhotoGuardChecks: 9/0
- transient-registered full gate: 483/3, 483/3 (twice) — the 3 were
  the dist ReleaseChecks (testDistBundleIsStampedWithTheCurrentVersion,
  testDistBinaryIsUniversal, testInstallNotesKeepTheAdHocDistribution-
  Posture): no dist/ bundle existed in this worktree then
- drill: 483/4 (the named check red + the 3 dist), restore → 483/3
- committed shape (unregistered): 474/3, 474/3 (twice)
- the reviewer ACCEPTed on this posture; the machine verifier did
  not (failures must be 0) — round 2 closed that gap

## PHI-LEAK DRILL (journal, named red)

Round 2 (dist green, registration applied — 483 shape):

| Sabotage | Red check | Restore |
|---|---|---|
| THE WALK GATE deleted from `PhotoDeIdExporter.export` (the two guard blocks at PhotoDeIdentifier.swift:256-263 that refuse face-bearing-without-decision and unverified-no-face items) — export without the walk then succeeds | `PhotoGuardChecks.testNothingExportsWithoutTheWalkWhenFacesArePresent` RED — 483/1, the only failure, named at PhotoGuardChecks.swift:388 | `git checkout --` the file, cmp vs git HEAD byte-exact → 483/0 green |

Round 1 equivalent (same sabotage, no dist/): 483/4 → restore → 483/3.

## Honest notes / proven vs deferred

- **Vision's verdict on this machine: NO face in the drawn fixture.**
  The deterministic ellipse-face fixture drew cleanly, and Vision
  returned zero faces here — so the check pinned the REFUSAL-SENTENCE
  branch exactly as the contract allows ("skip honestly if Vision
  returns nothing in CI: the check must assert the refusal sentence
  path either way"). What is PROVEN on this machine: the no-face walk
  state, the refusal sentence pinned verbatim EN + non-empty ES, and
  the gate's verify-before-export refusal. What is NOT proven here:
  a live Vision detection (candidate ids/geometry branch) — the check
  holds both branches, so a machine where Vision fires gets that half
  proven automatically. Masking itself IS proven independently of
  Vision's verdict (walk-candidates-or-synthetic fixture): both styles
  change bytes, differ from each other, re-render deterministically,
  restore returns byte-equal originals, undecodable input throws.
- **Camera path is source-pinned only.** No camera exists headless;
  the permission gate, honest-refusal key, and capture-still plumbing
  are pinned by `testPhotoSurfacesAreWiredWithChromeInBothLanguages`;
  no live capture was performed or claimed.
- **The de-ID export leaves by operator choice** (NSSavePanel to a
  path they pick) — that is the export's point; the CASE's originals
  never leave their directory, and the chrome says so.
- **The round-1 3-failure dist baseline is RESOLVED, not excused**:
  `./make-app.sh` built the bundle this round (untracked, gitignored
  by design — mission 5.4's dist hygiene), and both gate shapes went
  0-failure twice. A fresh checkout must re-run `./make-app.sh` to
  reproduce the green dist checks (ReleaseChecks' own header says so).
- **One uncaptured 483/1 blip (round 2)**: the single gate run
  immediately after the drill-restore rebuild reported 1 failure with
  only the summary line captured (check name lost); the identical
  binary then ran 483/0 five consecutive times, twice to file. If a
  re-run ever hits a 1-failure gate, capture the FAIL name first.
- The app-layer photo custody reuses the same key-file the case store
  rides (`CaseStoreKeychain`), read again at controller init — one
  custody truth, no second key material introduced.
- No STATUS.md edit, no main.swift edit in the committed tree (both
  cmp-proven against pre-transient backups / git HEAD).

## Artifacts for the supervisor merge (protocol)

STATUS.md and Sources/surgeon-checks/main.swift were NOT touched by
the committed tree. To apply at merge:

(a) Suite registration line — append after
`    SurgeonChecks.__hardeningCheckSet,` in main.swift's registry
array:

    SurgeonChecks.__photoGuardCheckSet,

(b) Paste-ready STATUS line (one line, newest "Last update" entry):

    Last update: 2026-10-16 (PS-3 — THE EYES; PART 1+2) — **photo protocols + face-aware de-ID**: a PhotoProtocol catalog in SurgeonKit pins the named angle set per procedure class (breast 5: frontal/both obliques/both laterals; rhinoplasty 6: frontal/both laterals/both obliques/base; face 5: frontal/both profiles/both obliques; hand 2: bilateral dorsal/palmar) with unknown classes refusing BY NAME, and the PhotoCaptureSheet walks it as a guided checklist — NSOpenPanel multi-import or AVFoundation still capture (permission-gated, honest refusal sentence) — every photo filed under the CASE's own directory as an AES-GCM sealed, de-identified name (angle code + UTC timestamp, never a patient name) with the case's key envelope; per-case custody dies with the case (secure-wipe now overwrites the photos too); one content-free audit entry per filing (photosCaptured; protocol id; count — nothing else, never inside the jsonl). The PHI Guardian gained a photo-walk: Vision face detection (on-device, ADR-003) makes faces CANDIDATES — eyes-only band vs full-face pixelation per operator choice, reject restores ORIGINAL bytes byte-equal, no-face renders "No face detected — verify manually." and NOTHING exports without the walk when faces are present (unverified no-face photos refuse too — never a silent pass). 46 new AppChrome keys EN/ES; zero macOS alerts. PhotoGuardChecks (9 checks, unregistered per protocol; transient-registered 483/0 TWICE with the dist bundle built via ./make-app.sh — round 1's 3 dist-baseline failures resolved by building it; standalone 9/0; committed tree 474/0 TWICE); drill: walk-gate removed → testNothingExportsWithoutTheWalkWhenFacesArePresent RED (483/1, only failure) → restored byte-exact → 483/0 green. Journal: .agents/missions/2026-10-16-ps3-eyes/.

(c) Post-registration expectation on this tree: 483 checks, 0
failures (dist/ bundle built this round by ./make-app.sh — untracked
build output; a fresh checkout re-runs ./make-app.sh before the gate).

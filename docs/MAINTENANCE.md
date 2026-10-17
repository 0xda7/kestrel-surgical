# Maintenance Playbook — Kestrel Surgical

The handover document: what a future maintainer must know that is not
in the code. Written 2026-10-17 by the build supervisor at the end of
the rc1→rc12 arc. Read once before touching anything.

## The doctrine (violating any of these is a regression, gate or no gate)

1. **Determinism is the product.** Same inputs → byte-identical
   outputs, forever, across machines and timezones (proven: the gate
   runs the full derivation under UTC/Madrid/Honolulu and compares).
2. **The surgeon signs everything.** No model output, suggestion, or
   artifact enters a note without recorded human acceptance. The app
   refuses, records, surfaces — it never prescribes.
3. **Refuse, don't guess.** Ambiguity → a named sentence (EN/ES via
   AppChrome), never a crash, silent fallback, or default.
4. **Local-only.** No network in clinical paths; model assist rides the
   loopback engine behind recorded consent; model artifacts are
   operator-owned, SHA-256-pinned, refuse on drift.
5. **Fail-open-to-trial** for licensing; consent gates are recorded,
   never assumed.
6. **Every claim is pinned.** Docs that claim behavior name the check
   that proves it; the gate scans for drift in BOTH directions.

## The check gate

- `swift run surgeon-checks` — currently **537 checks, 0 failures**.
  Zero external dependencies. On a fresh clone: green by design (the
  dist-bundle checks and model-artifact checks SKIP with a printed
  notice when their subjects are absent — untracked build output and
  operator-owned artifacts are not cloneable).
- Suites are explicit: each `Sources/surgeon-checks/*Checks.swift` ends
  with a `CheckSet` whose `checks:` array must name every test, and the
  suite must be registered in `Sources/surgeon-checks/main.swift`.
  **A test not listed never runs** (this bit us once).
- Asserts come from `CheckRunner.swift`. **Never `import XCTest`** in
  surgeon-checks — ambiguous overloads break the build.
- Gates that matter run **twice**, on the exact release commit, reading
  the real exit code: `RC=${PIPESTATUS[0]}` — a piped `tail` lies
  about exit codes (this shipped a broken main once; see Traps).
- **Drills are mandatory** for behavior changes: sabotage the behavior
  → a NAMED check goes red → restore → green. If no check went red,
  your pin is weak (a substring `contains` once passed dead code).
  Record drill names in the journal and commit trailers.

## Release procedure (exact)

1. `VERSION` bump (semver; rc suffixes pre-1.0) + `CHANGELOG.md`
   section (outcome-first) + `STATUS.md` entry.
2. `./make-app.sh` (builds the universal bundle the ReleaseChecks
   verify; also bundles OPERATOR-MANUAL.md, KNOWN-ISSUES.md, the icon,
   the ONNX dylib).
3. Gate **twice** on the release commit (`PIPESTATUS`, never piped RC).
4. Commit with trailers: `Assistant-workflow:` / `Assistant-duration:`
   / `Assistant-verification:` (real commands + outcomes) /
   `Co-authored-by:`.
5. `git tag -a vX.Y.Z` → `git push origin main --tags` →
   `tools/publish-release.sh` (self-verifies the download).
6. Replace `/Applications/Kestrel Surgical.app` from `dist/`,
   `xattr -cr`, relaunch **only when the operator says so**.
   Never re-tag a published version; fix forward.

## The traps — each one shipped a defect before it became a rule

| Trap | What happened | The rule now |
|------|---------------|--------------|
| **Piped exit codes** | a merge tool read `tail`'s 0 instead of git's 1 and committed conflict markers to main | `PIPESTATUS[0]` / `set -o pipefail` everywhere an exit code matters |
| **Markdown conflict markers** | SECURITY.md carried unresolved markers through a 532-green gate (Swift-only markers break builds; markdown doesn't) | `testNoConflictMarkersAnywhere` sweeps every text file, every type |
| **The dist-bundle ghost** | fresh worktrees/clones have no `dist/` → 3 ReleaseChecks fail → lanes burned repair rounds on a phantom | preflights build the bundle; absent bundle = loud SKIP, never red |
| **Worktrees + amend-after-merge** | two missions amended their single commit after its merge; final work never reached main | `git branch --no-merged` + per-branch diff audits before declaring "all merged"; merged worktrees/branches deleted immediately |
| **Keychain under ad-hoc signing** | every rebuild changed the code identity → 6 password prompts; denial locked the stores out while the app still opened | keys live as 0600 files under `~/.kestrel-surgical/keys/` (StoreKeyCustody); no `SecItem` call may exist in the app target (pinned) |
| **macOS alerts are uncopyable** | the operator could not copy a single error sentence | zero `.alert(` in the app target (pinned absolute); InlineNotice everywhere |
| **Assumed permission** | readiness probes hardcoded `.granted` and reported ready on machines the OS would refuse | probes resolve live permission; pinned + drilled |
| **View `@State` for clinical facts** | VTE/nicotine attestations evaporated on remount; "recorded" was a rendering | clinical state lives in the model, rides the case lifecycle; pinned |
| **Per-call model loads** | the entity battery re-mapped ~1.8 GB of ONNX weights on every parse | sessions cached (`ClinicalEntityBattery.sessionCache`); pinned |

## Architecture map (60 seconds)

- `Sources/SurgeonKit/` — the deterministic core (Foundation/CryptoKit
  only): ScribeEngine, DictationParser, AgentPipeline, CaseStore +
  custody, AuditLogStore (sealed hash chain), SafetyGates (LA dosing,
  VTE, nicotine), PlasticCoding (ATT ladder, modifiers), Licensing,
  EULA, practice stores. No UI, no network.
- `Sources/MedKitNER/` — the model seam (ADR-004): OnnxNERProvider,
  ClinicalEntityBattery (3 detectors), checksum pins, tri-state refusal.
- `Sources/KestrelSurgicalApp/` — SwiftUI app: views, controllers,
  chrome (AppChrome EN/ES — parity is gate-enforced, zero bare
  literals), InlineNotice, SystemHealthPanel, FirstRunWizard,
  LADoseSheet, StoreKeyCustody.
- `Sources/surgeon-checks/` — the gate: 16 suites, `main.swift`
  registration, CheckRunner.
- `docs/` — CTM, RISK-FILE, VERIFICATION-PLAN, SECURITY, OPERATOR-
  MANUAL, KNOWN-ISSUES (last two ship in the bundle), ADRs.
- `evals/ground-truth/cases.json` — labeled engine fixtures, each
  `verifiedBy: null` until the certified coder audit.
- `tools/` — publish-release.sh (self-verifying), security-scan.sh.
- Mission tooling (AI lanes): `~/.atomic/workflows/kestrel-mission-
  serial.ts` (generation 8: pipefail-hardened merges, evidence-gated
  repairs, cross-lane mutex). Manifests pattern: `~/KimiK3_Nvidia/lane-*.json`.

## CI — current truth

The workflow (`.github/workflows/ci.yml`: checkout → make-app → swift
run surgeon-checks on macos-15) is correct and has never been green:
**the account's Actions billing/spending limit blocks macOS runners**
("recent account payments have failed or your spending limit needs to
be increased" — GitHub Settings ▸ Billing & plans). Every CI badge
since rc4 is red-not-running, NOT failing tests. Fix billing, push
anything, and expect green within minutes — the fresh-clone-skip rules
exist exactly so CI can pass on GitHub's machines. (macOS runners bill
at 10× the Linux rate; a private repo's free minutes deplete fast.
A self-hosted runner on the build Mac is the free alternative.)

## Verification state (read before making claims)

Machine-proven: 537/0, drills on every armor class, TZ-invariant
determinism, fresh-clone green, checksummed releases. **Not proven,
stated in-app:** board-certified constants sign-off (CTM table empty),
certified-coder audit (κ ≥ 0.8), external red-team, IEC 62304 review,
Developer-ID notarization (operator's cert, purchased, unimported),
human-factors walkthrough. No release note or sales sheet may say
"validated", "FDA-cleared", or "expert-reviewed" while these are open.

## Operator checklist (the signatures that turn delivered into validated)

1. GitHub billing → CI green (minutes).
2. Developer ID import → publisher notarizes/staples automatically.
3. Appoint the board-certified reviewer → sign the CTM table.
4. Commission the coder audit → sign the corpus `verifiedBy` fields.
5. Commission the external red-team + regulatory (SaMD/62304) review.
6. One scripted human-factors walkthrough with a practicing surgeon.

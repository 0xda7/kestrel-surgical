# Kestrel Surgical — Build Status & Plan

**The one document to open.** Updated by the lead engineer at every step.
Last update: 2026-10-15 (night) — **release-gate mission: 10 confirmed
audit findings fixed, gated, and drilled.** The shipped surface now tells
the truth its own docs state: (1) the inference endpoint validates
LOOPBACK-ONLY — every cloud/LAN/look-alike host is refused at the same
seam all reads/writes/probes go through, so "no cloud service can be
configured" is enforced, not just claimed (127.evil.com can no longer
wear the badge either); (2) a bare sentence-initial patient surname
("Vargas tolerated…") is flagged as a review candidate instead of
passing through clean, and grade C/D teaching copies cannot be exported
or copied without explicitly acknowledging the residual review-candidate
count (the doctrine made literal: "acknowledged, never ignored"); (3) the
audit store takes an inter-process flock around every load→append→anchor
(two `open -n` instances can no longer interleave the chain into a
brick) and the crash window between the entry fsync and the anchor
rewrite has an operator-initiated, verified, history-preserving repair
(re-anchor FORWARD only; truncation/lying anchors still refuse); (4) the
`exportPerformed` entry commits only AFTER the file write succeeded, so a
failed save is never recorded as a performed export; (5) patient-sheet
exports and clipboard copies write their own audit kinds — trail coverage
now matches what the docs claim; (6) ⌘N asks before destroying unsaved
dictation/parse/approvals; (7) the demo script states the engine's grades
(all five cases grade D with review candidates) instead of claiming
"fully de-identified"; (8) the bundle is UNIVERSAL (arm64+x86_64, built
on this Intel Mac — no Rosetta requirement on Apple Silicon) and carries
LICENSE-NOTICE.txt (Contents/Resources + repo root): commercial terms
state, full EULA still pending legal review per ADR-002/E8.1. Gate:
**175 checks, 0 failures** (+9 new, 1 extended; two NER fixtures moved to
a name-shape the rules still don't own — the first word of a bare
multiword name, since sentence-initial surnames are now rules-flagged).
Drilled live ×5: loopback refusal disabled → 2 red; recovery strictness
weakened → red; sentence-initial branch disabled → 2 red; prepared-entry
chaining broken → red; exclusive lock downgraded to shared → concurrency
check red. Restored green each time. All builds `-j2` under `nice`.

Previous: 2026-10-15 (evening) — ONNX NER v1 landed behind the seam at
166/0 (ADR-004; MedKitNER module, operator-owned hash-pinned OpenMed
artifact, tokenizer with byte-exact offsets, `process(augmenting:)`
byte-parity, primary path NOT switched — see below).

Previous: 2026-10-15 (later) — enterprise polish landed at 155/0 (docs
suite, EN/ES parity audit behind the gate, Help window, VoiceOver +
keyboard surface, PDF export in Output, demo kit, PerfChecks budgets).

## Current state (2026-10-15)
- **main: 175 checks, 0 failures** (was 166; +9 release-gate checks, 1
  extended; 2 NER fixtures re-based on a still-unowned name shape)
- Release-gate mission landed: loopback-only endpoint validation,
  sentence-initial surname flagging + grade-C/D release acknowledgment,
  audit inter-process lock + interrupted-append recovery (history
  preserved), write-then-commit export auditing, audit coverage for
  patient sheets and copies, ⌘N confirmation, demo-script truth,
  universal bundle + LICENSE-NOTICE
- **ONNX NER v1 behind the seam** (ADR-004): MedKitNER module, model
  artifact operator-owned + hash-pinned, app untouched (rules-only),
  `DeIdentifier.process(augmenting:)` parity-preserving
- Docs suite in `docs/`: USER-GUIDE (surgeon, 5-minute), OPERATOR-MANUAL
  (install/license recipe/audit/backup/troubleshooting — every command
  executed, the one pass-phrase-gated step marked), SECURITY (local-only
  claims tied to the checks that pin them), QUICKSTART (90 seconds),
  DESIGN-PARTNER-ONE-PAGER (eval numbers from gate output),
  DESIGN-PARTNER-DEMO (unattended ~10-minute walk-through)
- **License finding (docs-audit):** the license validator is core-side and
  check-gated, but the app layer never calls it — no license surface ships
  today; the app runs trial-equivalent regardless of a license file. The
  manual documents this plainly; app wiring is future work.
- Audit persistence (SurgeonKit `AuditLogStore`): append-only JSON-lines
  entries, fsynced write-ahead entry then atomically renamed anchor; load
  rehydrates entries verbatim so `verify()` judges stored bytes; tail
  truncation caught by the anchor; refuse-don't-reset on damage; PHI-free
  bytes by check. The on-disk trail now also receives the .txt export's
  `exportPerformed` entry (and now the PDF export's — both go through
  `performExport`)
- Knowledge UI wired (window + ⌘K from the scribe flow); provider pane
  wired (Settings, pinned default, fail-safe, loopback badge, probe)
- Enterprise-completion mission: **landed** (this line); the remaining
  1.0.0-rc1 assembly is listed below

## Older state

- 2026-10-15 (earlier, same day): audit-log persistence landed at 145/0
- 2026-10-15 (earlier, same day): knowledge UI + G4 abstention harness +
  provider pane landed at 138/0 (answer threshold recalibrated 0.5 → 0.6
  on G4 evidence)
- 2026-10-15 (earlier): knowledge-base core landed (`ed82304`), gated 125/0
  in the worktree pre-merge
- 2026-10-14: factory paused at operator request; knowledge line waited
  uncommitted in `../kestrel-surgical-wt-kb` until the operator freed the
  machine — landed 2026-10-15 (above).
- `main` before the knowledge/PDF lines: 119 checks, 0 failures.

Each finished line is: gated (`swift run surgeon-checks` all green), drilled
(deliberately broken → check must go red → restored), then merged to `main`
by the supervisor.

## Shipped and merged (main = 155 checks, 0 failures)

| Commit | What you got |
|---|---|
| `693f943` | Standalone repo (ADR-003: new app, new repo, zero entanglement with Kestrel Engineer) |
| `14468a9` | De-ID v0.3: 18 identifier classes, 5 modes, DNI check-letter, surrogates, CPT assist |
| `6839bd3` | App Shell v0.1: Dictate → Review → Output window |
| `3841f95` | Procedure library: 50 procedures |
| `43510b2` | G2 de-ID eval: recall 1.000 covered classes, 0 leaks, deterministic corpus |
| `34d12ea` | `.app` bundle + on-device-only voice dictation |
| `a652b14` | NER seam (ONNX plug point; rules always win) |
| `23897b4` | Hash-chained audit log + offline license (fail-open-to-trial) |
| `41e3cbc`+`b126271` | G1 note eval: 45 fixtures, completeness 1.000 |
| `fb53261`+`db64089` | Patient comms: instruction sheets + consent explainers, EN/ES, 12 procedures |
| `ed82304` | Knowledge base v0: 8-doc bundled corpus, deterministic cited retrieval, first-class abstention, dosage safety rail |
| `5b00828`+`c9b9676` | PDF composer (pinned-date, paginated, audit footer) + 3-step onboarding |
| (2026-10-15) | Knowledge UI (⌘K window, citations verbatim, abstention with reason) + G4 harness (70/30, hallucination 0) + provider pane (local endpoint config, fail-safe, probe). 138 checks |
| (2026-10-15) | Audit-log persistence: `AuditLogStore` file layer + app export wiring. 145 checks |
| (this line) 2026-10-15 | Enterprise polish: docs suite + README, EN/ES parity audit + chrome tables behind the gate, Help window (⌘?), VoiceOver labels + keyboard surface, PDF export wired into Output, demo kit (core `DemoCases` + `Demo/` + Load Demo… menu + scripts), PerfChecks budgets. 155 checks |
| (this line) 2026-10-15 | ONNX NER v1 behind the seam (ADR-004): MedKitNER module (ONNX Runtime 1.20.1 exact-pinned, the repo's first external dependency), in-repo Bert WordPiece tokenizer with original-text offsets, fail-closed label mapping, operator-owned hash-pinned OpenMed artifact, NERModelChecks suite, `process(augmenting:)` byte-parity overload. Primary path NOT switched. 166 checks |
| (this line) 2026-10-15 | Release-gate mission: loopback-only endpoints enforced at the validation seam; sentence-initial surname review candidates + grade-C/D release acknowledgment gate; audit store inter-process flock + verified interrupted-append recovery (history preserved); export audit commits after the file write; patient-sheet/copy audit kinds; ⌘N confirmation; demo-script grade truth; universal (arm64+x86_64) bundle + LICENSE-NOTICE. 175 checks |

## What the product does today

Surgeon opens **Kestrel Surgical.app**, dictates (on-device speech only) or
types → procedure recognized (50) → structured op note that refuses rather
than guesses → CPT suggestions with modifiers, refusals where a human must
decide → teaching copy (de-identified, risk-graded; grade C/D releases ask
for acknowledgment of the residual review candidates) → patient instruction
sheet and consent explainer in English or Spanish → export .txt or PDF with
audit footer; every export and clipboard copy lands in the on-disk
hash-chained audit trail (entries commit only after the file write
succeeds). Knowledge base (⌘K) answers with verbatim citations or abstains.
Help (⌘?) in both languages. Five synthetic demo cases ship in the app (Load
Demo…). Nothing ever leaves the Mac — enforced at the validation seam: the
only configurable endpoint is loopback, and every other host is refused.

## Remaining to 1.0 (after the line above)

1. ~~Knowledge-base UI wiring~~ — landed 2026-10-15
2. ~~Audit-log persistence~~ — landed 2026-10-15
3. ~~Enterprise polish (docs/UI/perf/demo)~~ — **landed 2026-10-15 (this line)**
4. ~~ONNX NER v1~~ — **landed behind the seam 2026-10-15 (ADR-004)**;
   remaining before any primary-path switch: a G2-hard corpus on which
   "beats the rule engine on recall" is even computable (the shipped
   engine already holds 1.000 on the current corpus), then the switch
   decision per inference-plan §4
5. Verification pass v1 — consumes the configured provider endpoint
   (docs/inference-plan.md §3); the pane and its validation are in, the
   pass itself is Sprint 4+ work
6. License surface in the app (read the two-line file, show entitlement;
   the validator, format, and signing recipe are landed and documented —
   OPERATOR-MANUAL §3)
7. Notarized installer — **blocked on Developer ID, an operator purchase, not code**
8. Pilot onboarding with a design partner (one-pager + unattended demo
   script are ready; needs the partner)

## Operator-owned facts

- **RESOURCE CEILING (operator rule, 2026-10-13): the factory never exceeds
  ~65% of the machine.** Enforced mechanically: (1) no build while the
  Kestrel engine/app is running — checked before every dispatch; (2) one
  factory line at a time, never parallel; (3) all builds compiled with
  `-j2` under `nice`, so the operator's foreground work always wins the CPU;
  (4) memory pressure checked before starting anything.
- Signing key for licenses: `~/KimiK3_Nvidia/KESTREL-SURGICAL-SIGNING-KEY.txt`
  (0600, encrypted PKCS#8 Ed25519, outside the repo, never commit; openssl
  prompts for its pass phrase when signing)
- Factory = atomic agent (`/usr/local/bin/atomic`, z.ai glm-5.3); supervisor = the ZCode session; gates = `swift run surgeon-checks`
- Repo: `~/KimiK3_Nvidia/kestrel-surgical` · CI: `.github/workflows/ci.yml` (runs the gate; local-only until you push)

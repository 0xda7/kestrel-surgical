# Kestrel Surgical — Build Status & Plan

**The one document to open.** Updated by the lead engineer at every step.
Last update: 2026-10-15 (later) — **enterprise polish landed.** Docs suite
(USER-GUIDE, OPERATOR-MANUAL, SECURITY, QUICKSTART, design-partner one-pager
+ unattended demo script), README refreshed to the shipped product; the
EN/ES chrome tables (onboarding, patient-sheet headings) moved from the app
layer into SurgeonKit behind a parity audit that catches empty keys,
punctuation-class drift, and English-leaked-into-Spanish; in-app Help
window (⌘?) rendering the same fixed EN/ES topics; VoiceOver labels and
hints on every previously unlabeled control, step strip reads as one
sentence; full keyboard surface (⌘N new note, ⌘⏎ advance, ⌘E export,
Escape cancels sheets); PDF export wired into Output (the recorded next
slice from the pdf-onboarding journal — composer was landed, now shipped);
demo kit (5 synthetic cases in the core + check-gated `Demo/` folder +
Load Demo… menu); performance budgets as failing checks (PerfChecks suite:
launch-path, parse, note-generation, full-pipeline, de-ID corpus). Gate:
**155 checks, 0 failures**, drilled live (empty ES string → parity red;
English sentence in ES help body → red; Demo/ file drift → red; corrupted
demo laterality → red; shrunk perf budget → red; restored green). One
honest finding recorded below (license surface). Machine verified idle
before builds; all builds `-j 2` under `nice`.

## Current state (2026-10-15)
- **main: 155 checks, 0 failures** (was 145; +10: 3 localized-table parity,
  2 demo, 5 perf)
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

## What the product does today

Surgeon opens **Kestrel Surgical.app**, dictates (on-device speech only) or
types → procedure recognized (50) → structured op note that refuses rather
than guesses → CPT suggestions with modifiers, refusals where a human must
decide → teaching copy (de-identified, risk-graded) → patient instruction
sheet and consent explainer in English or Spanish → export .txt or PDF with
audit footer; every export lands in the on-disk hash-chained audit trail.
Knowledge base (⌘K) answers with verbatim citations or abstains. Help (⌘?)
in both languages. Five synthetic demo cases ship in the app (Load Demo…).
Nothing ever leaves the Mac.

## Remaining to 1.0 (after the line above)

1. ~~Knowledge-base UI wiring~~ — landed 2026-10-15
2. ~~Audit-log persistence~~ — landed 2026-10-15
3. ~~Enterprise polish (docs/UI/perf/demo)~~ — **landed 2026-10-15 (this line)**
4. ONNX NER v1 (needs artifact download + one package dependency; separate mission)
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

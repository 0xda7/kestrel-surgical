# Kestrel Surgical — Build Status & Plan

**The one document to open.** Updated by the lead engineer at every step.
Last update: 2026-10-14 — **FACTORY PAUSED at operator request** (operator is
using the machine; no builds while Kestrel is in use — standing rule).

## Current state (2026-10-14)
- PDF/onboarding line: agent running in wt-pdf
- Enterprise-completion mission QUEUED: .agents/missions/2026-10-14-enterprise-completion/plan.md
  (docs suite, UI polish, perf checks, demo kit, provider pane) -> then 1.0.0-rc1 assembly
- main: 125/125 checks; xattr distribution posture committed (1e40236)

## Older state

- Knowledge-base mission: **finished by the factory, sitting uncommitted** in
  `../kestrel-surgical-wt-kb` — will be gated and merged when the operator
  frees the machine.
- PDF/onboarding mission: **stopped mid-run** at operator request; partial
  work is harmless in `../kestrel-surgical-wt-pdf`, will be re-run.
- `main` = 119 checks, 0 failures; all shipped work listed below is safe and
  committed.

Each finished line is: gated (`swift run surgeon-checks` all green), drilled
(deliberately broken → check must go red → restored), then merged to `main`
by the supervisor.

## Shipped and merged (main = 119 checks, 0 failures)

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

## What the product does today

Surgeon opens **Kestrel Surgical.app**, dictates (on-device speech only) or
types → procedure recognized (50) → structured op note that refuses rather
than guesses → CPT suggestions with modifiers, refusals where a human must
decide → teaching copy (de-identified, risk-graded) → patient instruction
sheet and consent explainer in English or Spanish → export with audit
footer. License check is offline and fails open to trial. Nothing ever
leaves the Mac.

## Remaining to 1.0 (after the two lines above)

1. Knowledge-base UI wiring (the core is the line in flight)
2. Audit-log persistence (file layer; anchors the chain head — journaled)
3. ONNX NER v1 (needs artifact download + one package dependency; separate mission)
4. Notarized installer — **blocked on Developer ID, an operator purchase, not code**
5. Design-partner one-pager + pilot onboarding

## Operator-owned facts

- **RESOURCE CEILING (operator rule, 2026-10-13): the factory never exceeds
  ~65% of the machine.** Enforced mechanically: (1) no build while the
  Kestrel engine/app is running — checked before every dispatch; (2) one
  factory line at a time, never parallel; (3) all builds compiled with
  `-j2` under `nice`, so the operator's foreground work always wins the CPU;
  (4) memory pressure checked before starting anything.
- Signing key for licenses: `~/KimiK3_Nvidia/KESTREL-SURGICAL-SIGNING-KEY.txt` (0600, outside the repo, never commit)
- Factory = atomic agent (`/usr/local/bin/atomic`, z.ai glm-5.3); supervisor = the ZCode session; gates = `swift run surgeon-checks`
- Repo: `~/KimiK3_Nvidia/kestrel-surgical` · CI: `.github/workflows/ci.yml` (runs the gate; local-only until you push)

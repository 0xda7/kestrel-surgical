# Kestrel Surgical — Build Status & Plan

**The one document to open.** Updated by the lead engineer at every step.
Last update: 2026-10-15 — **knowledge UI + provider pane landed.** Knowledge
query window (cited answers, abstention with reason), G4 abstention harness
(100 fixed questions; hallucination 0/30, correct source 70/70 — and it
caught a real v0 gap: answer threshold recalibrated 0.5 → 0.6 on its
evidence), and the provider pane (⌘, — local OpenAI-compatible endpoint for
verification passes only, protocol-level per docs/inference-plan.md §3 /
ADR-003 §4). Gate: **138 checks, 0 failures**, drilled (threshold → 0.5
red, endpoint default broken → 3 provider checks red, restored green).
Machine verified idle before builds; all builds `-j 2` under `nice`.

## Current state (2026-10-15)
- **main: 138 checks, 0 failures** (was 128; +10: 4 G4 harness, 1 knowledge
  suggestions, 5 provider)
- Knowledge UI wired (window + ⌘K from the scribe flow); suggested
  questions pinned in the core and check-gated answerable
- Provider pane wired (Settings scene): pinned default
  `http://127.0.0.1:8080/v1`, validated persistence at
  `com.northlatch.kestrel-surgical.inference-endpoint`, fail-safe to the
  default on any invalid stored value, loopback badge, protocol-level
  `GET /models` Test Connection. Configuration only — the deterministic
  core never calls a model; the verification pass that will consume the
  endpoint is future (Sprint 4+) work
- Knowledge-base core line: landed as `ed82304`; PDF/onboarding line merged
  as `5b00828`+`c9b9676` (the `wt-pdf` worktree and branch still exist —
  cleanup pending)
- Enterprise-completion mission QUEUED: .agents/missions/2026-10-14-enterprise-completion/plan.md
  (docs suite, UI polish, perf checks, demo kit) -> then 1.0.0-rc1 assembly

## Older state

- 2026-10-15 (earlier): knowledge-base core landed (`ed82304`), gated 125/0
  in the worktree pre-merge; journal at
  `.agents/missions/2026-10-13-knowledge-base/journal.md`
- 2026-10-14: factory paused at operator request; knowledge line waited
  uncommitted in `../kestrel-surgical-wt-kb` until the operator freed the
  machine — landed 2026-10-15 (above).
- `main` before the knowledge/PDF lines: 119 checks, 0 failures.

Each finished line is: gated (`swift run surgeon-checks` all green), drilled
(deliberately broken → check must go red → restored), then merged to `main`
by the supervisor.

## Shipped and merged (main = 138 checks, 0 failures)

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
| `ed82304` | Knowledge base v0: 8-doc bundled corpus, deterministic cited retrieval, first-class abstention, dosage safety rail (6 checks; gated 125/0 in worktree pre-merge) |
| `5b00828`+`c9b9676` | PDF export (pinned-date, paginated, audit footer) + 3-step onboarding (commit message: 128 checks green; main re-verified 128/0 on 2026-10-15) |
| (this line) 2026-10-15 | Knowledge UI (window, ⌘K, citations rendered verbatim, abstention with reason, core-pinned suggestions) + G4 harness (70 answerable/30 unanswerable; gate: hallucination 0) + provider pane (local endpoint config, validation, fail-safe, probe). Answer threshold recalibrated 0.5 → 0.6 on G4 evidence |

## What the product does today

Surgeon opens **Kestrel Surgical.app**, dictates (on-device speech only) or
types → procedure recognized (50) → structured op note that refuses rather
than guesses → CPT suggestions with modifiers, refusals where a human must
decide → teaching copy (de-identified, risk-graded) → patient instruction
sheet and consent explainer in English or Spanish → export with audit
footer. License check is offline and fails open to trial. Nothing ever
leaves the Mac.

## Remaining to 1.0 (after the two lines above)

1. ~~Knowledge-base UI wiring~~ — **landed 2026-10-15** (with the G4 harness
   and the provider pane)
2. Audit-log persistence (file layer; anchors the chain head — journaled)
3. ONNX NER v1 (needs artifact download + one package dependency; separate mission)
4. Verification pass v1 — consumes the configured provider endpoint
   (docs/inference-plan.md §3); the pane and its validation are in, the
   pass itself is Sprint 4+ work
5. Notarized installer — **blocked on Developer ID, an operator purchase, not code**
6. Design-partner one-pager + pilot onboarding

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

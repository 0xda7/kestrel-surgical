# Mission 2.3 — Augmentation Passes + G5 Agent-Output Gate

**Worktree:** `/Users/admin/KimiK3_Nvidia/kestrel-surgical-wt-augment` @ `factory/augment-passes`
**Base:** af7a25d (mission 2.6 merge) · **Date:** 2026-10-16 (late night)
**Scope:** docs/MASTER-BUILD-PLAN.md §2 + §5 G5 · Wave 2, mission 5 of 6.

## What landed

The "AI" finally touches the note — quarantined every step:

- **The ONE conformor.** `ModelAssistProvider` (mission 2.1's typed seam)
  gains its single requirement (`assist(_:) async ->
  Result<ModelAssistAnswer, EndpointCallError>`) and exactly ONE
  conformor: `EndpointModelAssist` (SurgeonKit), a thin adapter that
  routes every call through mission 2.2's `EndpointClient` —
  consent-gated before any socket, loopback-only through
  `InferenceProvider.validatedEndpoint`, content-free-audited on every
  attempt. The adapter holds no URL, session, or socket of its own
  (source-pinned); the pipeline still takes no provider (pinned).
- **Four typed passes** (`AgentAugmentation.swift`): field-extraction
  assist, dictation-vs-note discrepancy check, missing-field
  prompting, prose polish — each a kind + label + pure prompt composer
  in the pipeline's step vocabulary; the network half is the ONE
  provider, never a pass. Output is SUGGESTIONS ONLY: structured diffs
  (field, the note's own current value verbatim, proposed value,
  rationale) — never applied text.
- **Quarantined diff-accept** (ReviewView + ScribeModel +
  AugmentationController): per-suggestion cards (pass tag, field,
  current → proposed, rationale, Accept toggle, model-assisted tag on
  applied cards), EN/ES chrome (+16 `aug*` AppChrome keys, parity
  auto-swept), honest notice sentences rendered verbatim as data.
- **Acceptance rides the EXISTING 2.1 machinery:** accepted suggestions
  become `PipelineOverride` records (old value = the suggestion's
  verbatim quote; new = the proposal; who; caller-supplied when) fed
  into `AgentPipeline.run(overrides:)`; the pipeline verifies each old
  value against the note-build step's actual output and refuses a
  stale one (the acceptance then drops to pending — never silently
  re-applied). The field's provenance becomes `.modelAssisted` ONLY on
  acceptance, stamped by `AugmentationAcceptance.stampedNote` behind
  the pipeline-verified override — the SECOND legitimate production
  writer of that origin (beside NERLink; both seam scans updated to
  the two-writer truth, pinned by name).
- **G5 gate** (`AgentOutputGate.inspect`): a note containing
  UNACCEPTED model text fails (named field+pass); a model-touched
  field without `.modelAssisted` fails; orphan `.modelAssisted`
  without its verified acceptance trail fails; provenance completeness
  enforced. **AgentOutputChecks** (15 checks) proves every failure
  mode red and the honest paths green against a check-owned REAL mock
  loopback server (2.2's pattern — real TCP on 127.0.0.1, ephemeral
  port, recording requests).

## Design decisions (the honest ones)

1. **The gate's "unaccepted AI text" rule compares against the
   suggestion set it is handed** — the evidence carries the report's
   full suggestion list, the accepted subset, and the pipeline's
   verified override trail (`log.overrides`). A same-value duplicate
   from another pass that WAS accepted does not trip the rule (the
   value stands accepted); check-pinned.
2. **The note is the ground truth for current values.** The model's
   wire schema is `{field, value, why}` only; unknown keys (a
   hallucinated "current") are ignored by the decoder, and the
   suggestion's `currentValue` always comes from
   `AgentPipeline.renderedFieldValue` (made internal for exactly this
   reuse — one truth, no fork). Check-pinned with a poisoned fixture.
3. **Whole-payload refusal on ANY invalid entry** — unknown field,
   field outside the pass's allowed set (prose polish may not propose
   laterality), duplicate field, empty value/reason, invalid
   laterality vocabulary, no-op proposal. One bad entry poisons the
   batch: a model that hallucinated one field may have hallucinated
   the rest. No partial salvage, ever (drill-proven).
4. **The stamp lives at the presentation/signing layer, not in the
   pipeline.** `AgentPipeline.run` stays provider-less, clock-less,
   network-free, byte-replayable (existing pins untouched and green).
   Acceptance is the override record + the stamp TOGETHER — neither
   alone; the stamp requires an override the pipeline verified and
   recorded, so a refused acceptance stamps nothing (check-pinned).
5. **Refusal-ledger consistency is structural:** every pass outcome
   carries exactly one of (suggestions, honest sentence) — never both,
   never neither (`augAssertLedgerConsistent` across fixtures).
   Dead engine, no consent, timeout, refusal, malformed, and clean
   empty each surface a DISTINCT sentence; transport failures surface
   2.2's client sentences VERBATIM (the dead-engine sentence states
   the expected posture: "the product works fully without it").
6. **The model id is configuration, not a guess.** Pinned default
   `local` until mission 2.4's model manager owns selection through
   the same init parameter; an engine that rejects it answers its own
   honest HTTP status — refused, never guessed around. (ADR-003: the
   engine stays a protocol peer.)
7. **The accepting surgeon on the override trail is `NSFullUserName()`**
   (this Mac's user). The scribe surface has no signed-in identity;
   the case-signing dialog remains the authoritative name record, and
   mission 4.1's surgeon roster owns per-surgeon identity properly.
8. **Acceptance reconciliation:** after any parse edit the pipeline
   may refuse stale overrides (the note changed); the model drops
   those acceptances to pending and re-runs — the surgeon re-reviews
   against the new state. Nothing re-applies silently.
9. **Prompt shape:** fixed English system sentence (the JSON contract)
   + per-pass task line + the dictation verbatim + the listed fields
   with current values. Prompts travel ONLY to the validated loopback
   endpoint, consent-gated, audited content-free — the constitution's
   allowance, restated at this layer. Temperature 0.
10. **Sendable:** `EndpointModelAssist` is `@unchecked Sendable`
    (UserDefaults is documented thread-safe; the clock closure is pure
    caller-supplied data) — zero new-code warnings; the pre-existing
    CheckRunner/CasesView warnings are untouched.

## Verification trail

- **Baseline (untouched tree, staggered):** `nice swift run -j 2
  surgeon-checks` → **"Executed 275 checks, 0 failures"**, exit 0.
- **Full gate TWICE with transient registration** (backup → one
  registry line → run → byte-exact restore → `git diff --exit-code --
  Sources/surgeon-checks/main.swift` empty, both times):
  **"Executed 290 checks, 0 failures"** — run 1 AND run 2.
  275 existing + 15 AgentOutputChecks, all existing behavior
  preserved (deterministic floor byte-pinned in the new suite too).
- **Post-drill green:** after all four drills were restored,
  **"Executed 290 checks, 0 failures"** again; main.swift restored
  byte-exact after the drill runs as well.
- **Build:** `nice swift build -j 2` zero errors, zero new-code
  warnings (only the pre-existing onnxruntime/13.3 linker note and
  pre-existing CheckRunner/CasesView warnings).
- **Smoke launch:** `swift run KestrelSurgicalApp` — built and ran
  clean for 20+ s (then killed); no crash, no new surface warnings.
- **Operator resource law:** every build/check `nice -j 2`, one at a
  time, staggered behind the sibling model-manager line (polled
  `ps aux` before each; sibling idle at each start except one wait).
- **NOT RUN, stated honestly:** the live-engine demo — the operator's
  engine on 127.0.0.1:8080 is DOWN today. The gate proves every
  posture against the check-owned REAL mock loopback server (never a
  simulation of engine-up): consent-gating, loopback-only,
  content-free audit, dead engine, malformed, refusal, timeout. Run
  the live demo the day the engine is up: grant consent in Settings ▸
  Inference, dictate a messy note, Get AI Suggestions, accept/reject
  field-by-field. The interactive GUI click-through is a human demo
  step (per the wave convention); every path it exercises is
  check-pinned.

## Drills (mutation ×4, each a real edit → real gate run → named red → restore → green)

| # | Drill | Mutation | Named red check(s) | Result |
|---|---|---|---|---|
| a | **Quarantine removed** | G5 gate's unaccepted-text rule disabled (`if noteValue == …` → `if false && …`) | `AgentOutputChecks.testQuarantineIsLiteralNothingEntersUnaccepted`, `AgentOutputChecks.testUnacceptedModelTextFailsTheGate` | 290/2 → restored → green |
| b | **Provenance dropped** | `.modelAssisted` stamp skipped on acceptance (`if applied` → `if false && applied`) | `AgentOutputChecks.testAcceptanceRidesTheExistingOverrideMachinery`, `AgentOutputChecks.testUnacceptedModelTextFailsTheGate` | 290/2 → restored → green |
| c | **Consent bypassed** | the conformor self-grants consent before calling (`ModelConsentStore.grant` inserted in `assist`) | `AgentOutputChecks.testConsentGatesEveryAugmentationCallBeforeAnySocket` | 290/1 → restored → green |
| d | **Malformed-response partial apply** | the parser salvages valid entries instead of refusing the whole payload (7 `return refusePayload` → `continue`) | `AgentOutputChecks.testMalformedResponsesDegradeNeverPartiallyApply` | 290/1 → restored → green |

All drill mutations were reverted; the post-drill full gate is green
(290/0) and the drill-affected files are byte-identical to their
committed post-restore state.

## Deferred

- **Acceptance state in the undo timeline** — ⌘Z does not replay
  augmentation acceptances (mirrors 2.6's deferral of de-ID
  acceptance undo; the review-state candidate-adjudication workspace
  is mission 5.1's surface).
- **Per-surgeon identity on the acceptance trail** — NSFullUserName()
  today; mission 4.1's roster owns real identity (see decision 7).
- **Model-id selection UX** — pinned default `local` until mission
  2.4's model manager (see decision 6).
- **EN/ES help topic for the AI-suggestions section** — the section's
  chrome is fully bilingual; the help corpus update is copy work for a
  docs mission (same as 2.6's NER section).
- **Accepted-augmentation markers on the Output screen's rendered
  note** — the review surface shows the model-assisted tags and the
  gate verdict is check-pinned; per-field tags in the plain-text
  render await the 5.1 provenance-display surface.

## For the supervisor (parallel-merge handoff)

**main.swift registration line** (append after
`    SurgeonChecks.__endpointClientCheckSet,` in the registry array):

```
    SurgeonChecks.__agentOutputCheckSet,
```

**Paste-ready STATUS.md line** (top of the status list, following the
established one-line-per-mission convention):

```
Last update: 2026-10-16 (late night, MISSION 2.3 — AUGMENTATION PASSES + G5 AGENT-OUTPUT GATE) — the "AI" finally touches the note, quarantined every step: the typed model-assist seam (2.1) gains its ONE endpoint-backed conformor (EndpointModelAssist — every call through 2.2's EndpointClient: consent before any socket, loopback-only seam, content-free audit; the adapter opens no network path of its own, and the pipeline still takes no provider — both pinned), four typed augmentation passes (field-extraction assist, dictation-vs-note discrepancy check, missing-field prompting, prose polish) emit SUGGESTIONS ONLY — structured diffs quoting the note's own current values — and the review screen gains a quarantined diff-accept section (field-by-field Accept/Reject, EN/ES, honest dead-engine/refusal/malformed sentences rendered verbatim as data); acceptance rides the EXISTING 2.1 override machinery (PipelineOverride with the old value verified against the note-build step's actual output — a stale record is refused and drops to pending, never silently re-applied) and the field's provenance becomes .modelAssisted ONLY on acceptance (the SECOND legitimate writer of that origin, beside NERLink — both seam scans updated to the two-writer truth); G5 is now literal: AgentOutputGate fails any note carrying UNACCEPTED model text (named field+pass), any model-touched field missing provenance, and any orphan .modelAssisted without its verified acceptance trail — AgentOutputChecks (15 checks) proves every failure mode red against a check-owned REAL mock loopback server (2.2's pattern; the operator's engine is DOWN — live demo deferred and stated), malformed/refusal/timeout payloads refuse the WHOLE batch (no partial salvage, drill-proven), and the deterministic floor is byte-pinned (all passes absent/dead → pipeline identical to today, 275/0 behavior). Gate: 290 checks 0 failures TWICE (transient registration, byte-exact restore, git-diff-proven); baseline 275/0 verified first; drilled ×4 (gate rule deleted → 2 red; stamp skipped → 2 red; conformor self-grants consent → 1 red; parser salvages partial payload → 1 red) — restored green each time; smoke launch clean.
```

**Seam-check truth updates the supervisor should expect to merge:**
`AgentPipelineChecks.testModelSeamIsTyped…` (renamed to
`…WithExactlyOneEndpointConformor`: one conformor pinned by file,
mention-allowlist + AgentAugmentation/EndpointModelAssist/controller
+ new checks, two-writer origin scan),
`EndpointClientChecks.testClientGainsNoModelSeamConformor` (the
client still conforms to nothing; the seam protocol now carries the
assist requirement — pinned verbatim),
`NERLinkChecks.nerLinkModelAssistedHasExactlyOneProductionWriter`
(now TWO acceptance-gated writers: NERLink + AgentAugmentation, each
pinned to its acceptance gate in source).

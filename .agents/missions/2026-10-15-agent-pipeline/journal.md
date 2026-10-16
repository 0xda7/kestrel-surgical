# Mission journal — Agent Pipeline Framework, Mission 2.1 (2026-10-15)

Executor: atomic agent (delegated worker) · Mode: delegated implementation
(the plan is the execution graph; gate = `swift build` + `swift run
surgeon-checks`, all green at 240)

Assistant-workflow: goal-ledger amend-chain (run 3797168e-fa35-4d48-8f0b-ef53053d0966)
Assistant-duration: ~37m converged, estimated 90m (18:59 → 19:36)
Assistant-verification: swift build passed (SurgeonKit, KestrelSurgicalApp, surgeon-checks targets, `nice -j 2`): zero errors; zero warnings from new code (pre-existing CheckRunner/CasesView warnings untouched)
Assistant-verification: swift run surgeon-checks terminal passed: Executed 240 checks, 0 failures (228 existing + 12 AgentPipelineChecks), run TWICE
Assistant-verification: mutation drill ×3, each a real gate run — (a) runtime clock injected into the step-record labels → 5 red (testPipelineRunsFourTypedStagesThroughOneEntryPoint, testReplayReproducesTheDerivationByteExactly, testReplayLogBytesAreDeterministicAcrossRuns, testOverridesAreRecordedAndNeverSilent, testRestoredParseSeedsTheDerivationDeterministically); (b) override recording removed (`overrides: []` in the log) → 2 red (testOverridesAreRecordedAndNeverSilent, testApprovedCodesOverrideStaysWithinSuggestions); (c) disposition provenance dropped from ProvenancedNote → 2 red (testEveryNoteFieldCarriesDeterministicProvenance, testOverridesAreRecordedAndNeverSilent) — restored green (240/0) after each

## What was built

**`Sources/SurgeonKit/AgentPipeline.swift`** (new) — the whole framework:
- `PipelineStep<Input, Output>` — one typed, composable step: declared
  input type, declared output type, stage, label, pure transform. Steps
  compose only through matching types.
- The four steps, threading the EXISTING deterministic core (no logic
  duplicated): `dictationParseStep` (ScribeEngine.begin + the recorded
  review edits folded via ScribeEngine.apply, refusals included),
  `noteBuildStep` (ScribeEngine.note → `ProvenancedNote` or the refusal
  verbatim), `codeSuggestStep` (ScribeEngine.coding), `commsGenerateStep`
  (PatientComms sheet + explainer; uncovered procedures refuse).
- ONE entry point: `AgentPipeline.run(input:overrides:)` →
  `PipelineOutput` (derivation + replay log). `replay(_:)` re-runs a
  recorded log and proves it byte-identical (`ReplayVerdict`).
- Replay log: `ReplayLog` (input + four `PipelineStepRecord`s +
  applied overrides + final derivation), canonical JSON with sorted
  keys + ISO-8601 UTC + SHA-256 digests (`CanonicalJSON`); identical
  inputs → byte-identical logs; Codable round trip is a fixed point.
  No clock, no randomness inside the derivation — every timestamp is
  caller-supplied data replayed from stored values.
- Overrides: `PipelineOverride` (stage, oldValue, newValue, surgeon,
  at) + `OverridePayload` (.noteField / .cptSuggestions). The old
  value is VERIFIED against the step's actual output — a stale record
  refuses. Note-field overrides cover the five free-text sections +
  laterality (valid sides only); identity/numeric fields refuse at the
  seam; dictationParse/commsGenerate stages refuse at the seam.
  Approval overrides must quote the step's suggestions as old value
  and stay within them — an approval never invents a code. Every
  refusal surfaces a sentence; nothing is applied silently.
- Provenance: `FieldProvenance` (.deterministic / .modelAssisted),
  `NoteField` (one case per OpNote field — the completeness contract),
  `ProvenancedNote` (every field covered, canonical order). The model
  seam is TYPED ONLY: `ModelAssistProvider` — deliberately empty, no
  conformor anywhere (source-pinned), the pipeline takes no provider,
  and no production code writes `.modelAssisted`.

**`Sources/surgeon-checks/AgentPipelineChecks.swift`** (new) — the
12-check suite, registered in `main.swift`'s registry (see STATUS.md
for the list). Source scans read the real sources (no-conformor scan,
no-network scan over the pipeline file, app glue pins on
ScribeModel/CommsView).

**`Sources/KestrelSurgicalApp/ScribeModel.swift`** — the scribe flow
now invokes the derivation through the one entry point: `pipelineOutput`
(@Published), `editsSinceParse` (every attempted edit, rejections
included — the engine's refusal semantics are part of the derivation),
`restoredParseSeed` (undo/redo/version restores seed the parse stage;
`beginReview` discards stale seeds — a bug caught in self-review),
`commsLanguage` (re-runs the derivation deterministically), and the
derived accessors (`coding`, `notePlainText`, `outputBlocker`,
`pipelineComms`) all read the pipeline output. Behavior-identical to
the previous direct ScribeEngine paths (the pipeline threads the same
engine calls; the existing app checks stayed green untouched).

**`Sources/KestrelSurgicalApp/CommsView.swift`** — reads the comms
stage through `model.pipelineComms(procedureID:)`; no direct
`PatientComms` calls remain in the view; the language picker binds
`model.commsLanguage`.

**Conformances added to existing core types** (additive, for the
Codable replay log): `ScribeEdit`, `ScribeParse` (ScribeEngine.swift);
`OpNoteFragments`, `OpNote` += Equatable (OpNoteBuilder.swift);
`CPTSuggestion` (CPTAssist.swift); `CommsLanguage`, `InstructionSheet`,
`ConsentExplainer` (PatientComms.swift).

## Decisions taken (and why)

1. **`ModelAssistProvider` is deliberately EMPTY.** 2.1 wires no model
   capability; any method would be speculative 2.2/2.3 API. The seam is
   the type (plus the `.modelAssisted` origin); mission 2.2's endpoint
   client becomes the first conformor. Checks pin: no conformor exists,
   the entry point takes no provider, nothing writes `.modelAssisted`.
2. **An overridden note field keeps `.deterministic` provenance.**
   Provenance answers the mission's binary — model-touched or not —
   and a surgeon decision is not a model; the override record (who/
   when/old/new, in the log) is the human trail, a stronger statement
   than a flag. Widening the enum beyond the contract's two cases was
   out of scope.
3. **Overridable note fields = five free-text sections + laterality.**
   Identity fields (procedureName, implants) must come from the
   library/parser — renaming a procedure at the output seam would
   break library identity; numeric fields (EBL, tourniquet) are
   dictated facts, not free text. Both refuse loudly at the seam.
4. **`restoredParse` seeds the parse stage.** Undo/redo and version
   restores cannot be re-derived from an edit fold, so the app passes
   the restored review state as the fold's starting point; the log
   records the seed verbatim and replay reproduces it byte-exactly
   (pinned). A fresh parse (`beginReview`) always discards the seed.
5. **Comms language lives on the model.** The comms stage is part of
   the derivation, so its language input is derivation input; toggling
   it re-runs the pipeline (deterministic) rather than keeping a
   view-local side channel.
6. **`Date` resolution in the log is the ISO-8601 second.** Two
   overrides in one second remain distinct in-memory records applied
   in order; their encodes are identical. Documented on
   `CanonicalJSON`; no correctness impact (replay applies in order).
7. **Stated boundary:** the replay log and provenance live in the
   pipeline output today — no UI surface and no on-disk log
   persistence in this mission; both are 2.2+ decisions (2.2 brings
   the endpoint client and consent-gated audit entries).

## Verification trail

- `nice -n 10 swift build` (targets: SurgeonKit, KestrelSurgicalApp,
  surgeon-checks; `-j 2`): zero errors, zero new-code warnings.
- `nice -n 10 swift run surgeon-checks`: **Executed 240 checks,
  0 failures** — run twice, both green (228 existing untouched + 12
  new AgentPipelineChecks).
- Mutation drill ×3 (see the verification trailers above): each break
  was a real edit, each red was a real gate run, each restore a real
  green run.
- Operator resource law: every build/check `nice -n 10 … -j 2`, one at
  a time, never in parallel.
- Not run: the interactive GUI walkthrough of the pipeline (human demo
  step; every path it exercises is check-pinned, per the wave
  convention).

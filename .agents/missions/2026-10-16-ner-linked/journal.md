# Mission journal — NER v1 Linked, Mission 2.6 (2026-10-16)

Executor: atomic agent (delegated worker) · Mode: delegated implementation
(the plan is the execution graph; gate = `swift build` + `swift run
surgeon-checks`, all green at 240 existing + 12 new standalone)

Assistant-workflow: goal-ledger amend-chain (run 02b65204-daa0-4afc-8ff2-78952125ee36)
Assistant-duration: ~45m converged (03:14 → 03:57 UTC), incl. one sibling-build stagger wait
Assistant-verification: swift build passed (all targets, `nice -j 2`): zero errors; zero warnings from new code (pre-existing CasesView 'id' + ld onnxruntime-13.3 note untouched)
Assistant-verification: swift run surgeon-checks passed TWICE: "Executed 240 checks, 0 failures" both runs — the existing registry, count unchanged, incl. the reworded AgentPipelineChecks seam check
Assistant-verification: NERLinkChecks standalone green via TRANSIENT REGISTRATION, BYTE-EXACT RESTORE, GIT-DIFF-PROVEN (backup → append one registry line → run → restore → `git diff --exit-code Sources/surgeon-checks/main.swift` empty, before drills and again after): "Executed 252 checks, 0 failures", all 12 `ok NERLinkChecks.*` lines; the committed tree never touches main.swift
Assistant-verification: real-model numbers from the standalone run — suggest pass over a typical note ("augmentation-bilateral", 535 bytes): median 188 ms, worst 204 ms (fail thresholds 500/1500); NERModelChecks G2 subsample: rules alone 0.954, shipped 1.000, model-augmented 1.000
Assistant-verification: mutation drills ×3, each a real gate run under the transient registration — (a) auto-apply (AcceptedSpansProvider returns all spans, acceptance ignored) → 2 red (nerLinkModelCandidatesAreSuggestionOnlyUntilAccepted ×2 assertions: zero-acceptance byte-parity + teaching-copy parity; nerLinkAcceptedSpansScrubThroughTheSeamMergePath ×2: rejected-sibling-verbatim + empty-acceptance parity); (b) rules demoted (novelty filter stops discarding spans that overlap rules findings) → 4 red (nerLinkRulesAlwaysWinOnTheSuggestionSurface "a span the rules already own is never a model candidate" + 3 more); (c) absent-artifact crash (absent branch force-loads `try! OnnxNERProvider(directory:)`) → runner FATAL "ONNX NER artifact incomplete at …missing model.onnx, tokenizer.json, id2label.json", exit 132 — restored green (252/0) after each
Assistant-verification: launch smoke — app binary up 8s, no crash, no stderr (the NER probe hashes off-main by design)

## What was built

**`Package.swift`** — KestrelSurgicalApp target gains `"MedKitNER"`:
the ONNX NER provider now runs IN-PROCESS in the app, behind the
ADR-004 seam. SurgeonKit still links no model module (pinned by a
check); the app hands the provider to the link layer as
`any NERProvider` only.

**`Sources/SurgeonKit/NERLink.swift`** (new, the LINK layer,
Foundation-only) —
- `DeIdSuggestion` (span text AT the offsets, DeIdKind, UTF-8 offsets,
  source `.rules`/`.model`, modelConfidence, origin `FieldProvenance`)
  with stable `model:lower:upper` ids.
- `NERLink.suggestions(for:augmenting:)`: rules findings labeled
  `.rules` + the NOVEL model findings labeled `.model`. Novelty is the
  SEAM's verdict — it diffs `DeIdentifier.detect(text:augmenting:)`
  against the rules-only findings (the merge's own overlap resolver;
  nothing reimplemented). Provider nil → rules-only list, no crash.
  Confidence for display is matched by offsets from the provider's raw
  spans; text/kind always come from the finding at the offsets.
- `NERLink.resolve(_:accepted:)`: stamps `.modelAssisted` ONLY on
  surgeon-ACCEPTED model candidates — the FIRST legitimate production
  writer of that origin. Rules candidates are never stamp-able.
- `AcceptedSpansProvider`: the acceptance gate as a provider — the
  base provider filtered to exactly the accepted offsets. Scrubbing
  flows through the EXISTING `DeIdentifier.process(augmenting:)` merge
  path; no new scrub logic anywhere. Empty acceptance = nil at call
  sites = byte-parity (pinned).

**`Sources/MedKitNER/NERArtifact.swift`** (new) — the artifact state
surface: public `pinnedArtifactSHA256` (the three pins, same values as
NERModelChecks' private copy — double-pinned ON PURPOSE: the gate
stays an independent witness; the app surface owns its verification
source) and `OnnxNERProvider.artifactState(at:)` →
`.absent(path, missing)` / `.presentHashMismatch(path, files)` /
`.verified(path)` — hash-against-disk via CryptoKit, no fetch, no
session, pure.

**`Sources/SurgeonKit/ScribeEngine.swift`** — the teaching surfaces
gain `augmenting provider: (any NERProvider)? = nil` parameters:
`teachingCopy`, `teachingRiskGrade`, `teachingReleaseGate`,
`exportDocument` (both overloads), `exportAuditEntry`. Defaults are
nil → byte-for-byte today's behavior (pinned); the badge/report/export
can never disagree with the copy they describe.

**`Sources/KestrelSurgicalApp/NERModelController.swift`** (new) — one
controller, one truth: `ensureProbed()` (idempotent) probes the
artifact and loads the provider ONLY from `.verified`, off the main
actor (hashing ~260 MB + session creation behind an await; values
deterministic, only arrival async). No fetch, no download button, no
network symbol (pinned).

**`Sources/KestrelSurgicalApp/ScribeModel.swift`** — owns the
controller (objectWillChange forwarded like DictationController);
`deIdSuggestions` (cached per dictation — the NER pass runs once per
parse, lazily), `acceptedSuggestionIDs` + `toggleDeIdSuggestion`
(accept/reject; reset on fresh parse / new note / case open /
version restore), `acceptedAugmentingProvider` (nil unless non-empty
acceptance) threaded into teachingCopy / teachingRiskGrade /
exportDocument / prepareExport.

**`Sources/KestrelSurgicalApp/OutputView.swift`** — the teaching pane
gains the rules-vs-model agreement section: artifact state line
(absent honest / mismatch orange / verified green / load-failed
orange), model candidates as accept/reject cards (span, kind,
confidence, Model tag, Toggle — the ReviewView suggestionCard
pattern), rules findings as display-only rows (Rules tag — the floor
can't be demoted). `.task { ensureProbed() }` on appear.

**`Sources/KestrelSurgicalApp/ProviderPaneView.swift`** +
**`KestrelSurgicalApp.swift`** — Settings ▸ Inference gains the Neural
NER model section: tri-state + artifact path (monospaced) +
"operator installs per OPERATOR-MANUAL §7, the app never downloads
it" — the artifact UX, zero fetch. The pane shares the scribe model's
controller (one probe, one provider instance).

**`Sources/SurgeonKit/AppChrome.swift`** — 14 new keys × EN/ES
(nerSuggestHeading, nerRulesFloorNote, nerFlaggedByRules/Model,
nerAccept(+Help), nerModelNothingNew, nerModelSectionTitle,
nerModelVerifiedLine/AbsentLine/MismatchLine/LoadFailedLine,
nerModelPathCaption/PathLabel). Spanish is real (formal usted).

**`Sources/surgeon-checks/AgentPipelineChecks.swift`** —
`testModelSeamIsTypedButUnused` updated (content, count stays 12):
`ModelAssistProvider` stays conformor-free (OnnxNERProvider is a
NERProvider, NOT a ModelAssistProvider — deliberately), the pipeline
still takes no provider, and the `origin: .modelAssisted` scan now
allowlists exactly `SurgeonKit/NERLink.swift` — mission 2.6's one
legitimate writer, acceptance-gated, pinned by NERLinkChecks.

**`Sources/surgeon-checks/NERLinkChecks.swift`** (new, 12 checks,
UNREGISTERED per the parallel-merge protocol) — suggestion-only /
no-auto-apply (byte-parity at zero acceptance, at process AND at the
teaching surfaces); `.modelAssisted` only-on-acceptance (rules never
stampable, even crafted); accepted spans scrub through the seam merge
(rejected sibling verbatim; all-accepted == plain provider); rules
always win (overlap → no model candidate; crafted id changes
nothing — the floor enforced twice); hostile output is data not trust;
artifact absent honest + crash-free (nonexistent + half-installed
dirs); verification is hash-against-disk (real dir verified +
corrupted copy names the drifted file — SKIP-loud if absent);
structural pins (app target links MedKitNER, SurgeonKit does NOT,
controller loads only from verified, ScribeModel applies through the
wrapper); one production writer of `.modelAssisted`; chrome parity on
all 14 keys; real-model suggest-pass determinism + budget.

## Decisions taken (and why)

- **The standalone-run mechanism.** The protocol forbids committing a
  main.swift edit, and SwiftPM executable targets give the suite no
  other entry. Runs were done by TRANSIENT REGISTRATION with
  BYTE-EXACT RESTORE, GIT-DIFF-PROVEN: `cp main.swift /tmp/main.swift.bak`,
  append the one registry line, run, `cp` back, then
  `git diff --exit-code Sources/surgeon-checks/main.swift` (empty —
  verified before the drills and again after all three). The committed
  history contains zero main.swift/STATUS.md bytes; the journal carries
  the supervisor's registration line below.
- **Double-pinned hashes.** NERModelChecks keeps its private pins (the
  gate's independent witness — untouched, count-safe); MedKitNER
  publishes the same three values for the app surface. A drift between
  the two tables is a review finding, not a silent pass; NERLinkChecks
  pins the model.onnx value explicitly.
- **Confidence via offset lookup, not trust.** The merged finding at
  the offsets remains the ground truth for text and class; the
  provider's span only supplies the number shown next to the toggle.
- **ScribeEngine threading, not duplication.** Accepted candidates
  reach the document exclusively through
  `AcceptedSpansProvider` → `DeIdentifier.process(augmenting:)` — the
  ADR-004 merge path owns the scrub; the link layer owns only the
  gate. All new `augmenting:` parameters default to nil (parity).
- **Undo integration skipped (deferred).** Accept/reject state is not
  in ScribeUndoState: candidates belong to their dictation and reset
  on every transition that changes it; ⌘Z does not replay
  acceptances. Mission 5.1 (PHI Guardian) owns the full
  candidate-adjudication workspace.
- **No fetch anywhere.** The artifact UX is state + path + manual
  reference (OPERATOR-MANUAL §7). Zero network code in the new
  surfaces (source-pinned in a check).

## Deferred

- Acceptance state in the undo timeline (see above — 5.1's surface).
- Surfacing `.modelAssisted` per-candidate in the audit trail's
  export entries (the deidClasses counts already reflect accepted
  spans; per-span provenance in the audit detail awaits the 5.1
  workspace).
- A EN/ES help topic for the NER model section (the section's chrome
  is fully bilingual; the help corpus update is copy work for a
  docs mission).

## For the supervisor (parallel-merge handoff)

**main.swift registration line** (append after
`    SurgeonChecks.__nerModelCheckSet,` in the registry array):

```
    SurgeonChecks.__nerLinkCheckSet,
```

**Paste-ready STATUS.md line** (top of the status list, following the
established one-line-per-mission convention):

```
Last update: 2026-10-16 (MISSION 2.6 — NER v1 LINKED: MedKitNER in the app target, operator artifact UX, rules-vs-model agreement display) — the ONNX NER provider now runs in-process behind the ADR-004 seam (Package.swift: KestrelSurgicalApp links MedKitNER; SurgeonKit still links no model module — check-pinned), the operator-owned artifact surfaces honestly in Settings ▸ Inference AND the Output teaching pane (NERArtifactState: absent = "not installed, rules-only protection fully active"; present-but-wrong-hash = named refusal to load; verified = SHA-256 against disk — NO fetch anywhere, the operator places the file per OPERATOR-MANUAL §7), and model output is SUGGESTION-ONLY: NERLink (SurgeonKit, Foundation-only) turns novel model spans into DeIdSuggestions shown beside rules findings with provenance tags (Rules/Model + confidence); the surgeon accepts/rejects each model candidate, and ONLY acceptance lets a span reach a document — through AcceptedSpansProvider → the EXISTING DeIdentifier.process(augmenting:) merge (rules always win, nothing auto-applies, empty acceptance = byte-identical rules-only output at every surface, G5 doctrine); .modelAssisted provenance (mission 2.1's vocabulary) gains its FIRST legitimate production writer — the link layer, on surgeon acceptance only (AgentPipelineChecks seam check reworded to allowlist exactly that file; NERLinkChecks pins acceptance-gating). New NERLinkChecks suite (12 checks, UNREGISTERED here per the parallel-merge protocol — registration line in .agents/missions/2026-10-16-ner-linked/journal.md): suggestion-only/no-auto-apply, .modelAssisted-only-on-acceptance, accepted-spans-through-the-seam, rules-always-win (incl. crafted-acceptance defense), hostile-output-is-data, artifact absent/mismatch/verified tri-state, package-graph structural pins, one-writer scan, chrome parity ×14, real-model suggest budget (median 188 ms / worst 204 ms over a 535-byte note; fail 500/1500). Gate: 240 checks 0 failures TWICE (existing registry, count unchanged); NERLinkChecks standalone 12/0 (252/0 transient) — transient registration, byte-exact restore, git-diff-proven; drilled ×3 (auto-apply → 2 red; rules demoted → 4 red; absent-artifact force-load → fatal exit 132) — restored green each time. ScribeEngine's teaching surfaces gained nil-default `augmenting:` params (teachingCopy/RiskGrade/ReleaseGate/exportDocument/exportAuditEntry) — byte-parity at nil pinned. Smoke launch clean.
```

## Orchestrator verification supplement (post-worker audit, same day)

Independent re-verification of the worker's claims, on this checkout:

- `nice swift run -j 2 surgeon-checks` (existing registry, committed
  tree): **"Executed 240 checks, 0 failures"**, exit 0.
- Standalone suite re-run via the same transient-registration mechanism
  (backup → one registry line → run → byte-exact restore →
  `git diff --exit-code Sources/surgeon-checks/main.swift` empty):
  **"Executed 252 checks, 0 failures"**, all 12 `ok NERLinkChecks.*`.
- One cosmetic fix folded in before the final commit: a duplicated
  doc-comment line in `Sources/MedKitNER/NERArtifact.swift` removed
  (comment-only; both gate runs above bracket it).
- Protocol audit: `git diff 8edff22..HEAD -- STATUS.md
  Sources/surgeon-checks/main.swift` is EMPTY; `git status --porcelain`
  clean. Final commit: **6bae5dc** (amended from the worker's e40278a
  with the comment fix; same 13-file diff, +1464/−32).

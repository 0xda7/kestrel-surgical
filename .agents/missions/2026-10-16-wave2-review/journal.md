# Mission journal — Wave-2 Review Fix (Inline Supervisor Continuation), 2026-10-16

Executor: goal worker (run e8a40ba4, died at the provider's 5-hour quota
mid-write) + the supervisor inline (completion, checks, drills, closure).
Mode: inline continuation per the blocked-run protocol — completed work
reconciled, no duplicate execution.

Assistant-workflow: goal (run e8a40ba4-8993-4eff-bfc5-4cf9561192fc) + inline supervisor completion
Assistant-duration: ~50m worker + ~55m supervisor inline, estimated 90m
Assistant-verification: swift build passed (0 errors) after repairing the worker's half-applied F4 edit (a scrambled exportDocument overload) and two exclusivity violations in the new AugmentationSession
Assistant-verification: swift run surgeon-checks terminal passed: Executed 308 checks, 0 failures — run TWICE with the suite transiently registered (backup → register → run ×2 → byte-exact restore, git-diff-proven); 300/0 on the committed (unregistered) tree
Assistant-verification: mutation drills ×4, each a real gate run — (a) orphan-trail rule disabled → 1 red (w2F2EmptyReReviewOrphansTheTrailAndFailsTheGate); (b) copy-boundary guard removed → 1 red (w2F1SourcePinBoundariesConsultTheGateBlocker — after the pin was TIGHTENED, see F10 below); (c) reconcile made silent → 1 red (w2F3ReconcileReturnsDroppedAcceptancesNeverSilent); (d) sign ignores the reviewed rendering → 1 red (w2F4SignFreezesTheReviewedRendering) — restored green (308/0) after each, drill files byte-identical after reverts

## Finding map (docs/redteam/wave-2-report.md)

- **F1 (MED) — FIXED.** The gate verdict is consumed at every release
  boundary: Copy Note, teaching-release exports (txt/PDF), the patient
  sheet, and the sign seam each consult `agentOutputGateBlocker` and
  refuse with the sentences rendered (one workspace alert; the sign
  sheet shows the refusal inline and does not dismiss while blocked).
- **F2 (HIGH) — FIXED (worker + verified).** `AugmentationSession`
  keys acceptance by override identity (field+old+new); a re-review
  REPLACES the report orphans stale acceptances (never re-keys); the
  gate gains the orphan-trail rule — an applied note-field override no
  currently-accepted suggestion stands behind FAILS. Both red-team
  variants pinned by lifecycle checks.
- **F3 (MED) — FIXED (worker + verified).** `ScribeUndoState` carries
  the acceptance state (⌘Z restores); `reconcile` returns what it
  drops; the review surface renders drop/orphan notices (orange rows).
- **F4 (MED) — FIXED (worker + supervisor).** One rendering truth:
  `notePlainText` routes through the reviewed rendering; exports carry
  it (`renderedNote`); the SIGN seam freezes it (`CaseStore.sign(id:
  surgeon:renderedNote:)`) behind the same content hash; nil keeps
  today's bytes (deterministic floor pinned).
- **F5 (MED) — FIXED (worker + verified).** Caps at the acceptance
  seam (2,000/500) + forbidden-scalar scan; breaches refuse the whole
  payload.
- **F8 (LOW) — FIXED (worker + verified).** Refusal+suggestions is a
  refusal; entries discarded; our sentence, never the model's reason.
- **F10 (MED) — ADDRESSED.** The new suite is behavior-first; its one
  source pin is NAMED a source pin and was itself tightened during the
  drills when file-level containment proved too weak to catch a
  removed guard (a live demonstration of F10's point). `parse` made
  public so the interpretation seam is checkable at all — the
  internal-only seam is exactly why F5/F8 went untested.
- **F6/F7/F11 (LOW) — DOCUMENTED-ACCEPTED.** Interpolation is
  display-only and requires a hostile loopback endpoint the operator
  configures; the consent TOCTOU window is bounded to one in-flight
  call and fails closed on completion; the loopback edge forms fail
  closed by code analysis (the battery gap is an untested-but-guarded
  gap, not an open path).
- **F9 (LOW) — FIXED on main earlier** (STATUS current-truth line).

## Honest notes

- The worker died mid-edit; its `exportDocument` overload was
  scrambled (missing signature line, body lines pasted before `var
  sections`). The supervisor reconstructed it from the diff intent.
- Two supervisor edits needed repairs of their own during the session
  (a lost guard brace in CaseStore; a python string-replace that put
  the ES chrome entry inside the EN table — the runtime duplicate-key
  fatal caught it within one gate run). Recorded here because the
  gate catching its own author is the system working.

## Artifacts for the supervisor merge (protocol)

STATUS.md and Sources/surgeon-checks/main.swift were NOT touched by the
committed tree (git-diff-proven). To apply at merge:

(b) Suite registration line — append after
`    SurgeonChecks.__agentOutputCheckSet,` in the registry array:

    SurgeonChecks.__wave2ReviewCheckSet,

(c) Post-registration expectation on this tree: 308 checks, 0 failures
    (verified twice above). Main is ahead (321 baseline at merge time;
    expected merged count 321 + 8 = 329).

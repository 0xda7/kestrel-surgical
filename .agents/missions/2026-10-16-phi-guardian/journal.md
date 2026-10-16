# Mission journal — PHI Guardian workspace, Mission 5.1 (Wave 5 — Trust) (2026-10-16)

Executor: atomic agent (sole implementer, delegated contract; baseline
402/0 at 6c837231 given, not re-derived per the serial amendment).

Assistant-workflow: inline
Assistant-duration: ~40m converged (first source edit 10:48 to final
gate green 11:13 on this machine), estimated 45m
Assistant-verification: surgeon-checks terminal gate passed —
transient-registered full gate 412/0 TWICE (402 existing + 10
PHIGuardianChecks, /tmp/phig-gate-1.log, /tmp/phig-gate-2.log); suite
STANDALONE 10/0 (registry temporarily only the new suite); final
full gate 402/0 TWICE on the committed-tree shape with main.swift
reverted BYTE-EXACT (cmp-proven, /tmp/phig-final-1.log,
/tmp/phig-final-2.log); drills ×3, each a real full-gate run (below);
`nice -n 19 swift build -j 2` throughout, one build at a time; final
full `swift build` (all products incl. KestrelSurgicalApp) error-free.

## What landed

**`Sources/SurgeonKit/PHIGuardian.swift`** (new) — the walk layer,
Foundation+CryptoKit only, zero UI:

- `PHIGuardian.walk(document:knownNames:augmenting:)` — ONE
  `DeIdentifier.process(document, mode: .surrogate, profile:
  .teaching, …)` call: the teaching copy's own pipeline shape. Every
  candidate, rendering, grade, report, and surrogate-EDITABILITY bit
  comes from that call's result. No detection pattern, no replacement
  rule, no second engine (source-pinned by the suite).
- `PHIGuardianCandidate` — original span (UTF-8 offsets, NERLink's
  coordinate system), the core's rendered bytes, and a stable id
  `phig:<kind>:<lower>:<upper>` that carries NO text (safe to log).
- `PHIGuardianSession` (value type) — the walk plus the append-only
  decision trail. `keep` / `restore` / `editSurrogate`, each recording
  (candidate id, action, when — caller-supplied instants, so checks
  pin exact values). REFUSE-DON'T-GUESS: unknown id, non-editable
  rendering, or empty/whitespace edit → returns false, records
  nothing, changes nothing.
- `after` / `afterSegments` — the AFTER text rebuilt segment by
  segment (verbatim gaps + each candidate's effective rendering).
  Zero decisions ⇒ byte-identical to the core's scrubbed output.
- The SEAL — SHA-256 over (AFTER text + id/action/edited records)
  with timestamps DELIBERATELY ABSENT: same decisions ⇒ same seal at
  any later instant. `PHIGuardianSession.replay(walk, decisions:)`
  re-validates every record (a record the session would refuse drops
  out) and reproduces the artifact byte-exact.

**`Sources/SurgeonKit/DeIdentifier.swift`** (edited, additive +
one behavior-preserving refactor):

- The scrub loop now records `DeIdRendering` per finding — the exact
  bytes that stand in for it and where they sit in `scrubbed` — while
  appending the SAME piece sequence (byte-identity preserved; the
  byte-parity drills/evals in the existing gate stayed green).
  Review candidates ride their verbatim gaps and render their own
  original text. `DeIdResult` carries `renderings` alongside
  `findings` — the core now OWNS the alignment the walk renders from,
  so no surface re-derives a replacement.
- `rendersSurrogateValue(kind:)` — the pinned-vs-value-surrogate
  class list, factored out of `surrogate(for:)` (the switch's old
  pinned case became the guard; behavior identical — the existing
  determinism/fictional-range pins stayed green). Surrogate
  EDITABILITY is therefore the core's decision, never the surface's.

**`Sources/KestrelSurgicalApp/PHIGuardianWorkspaceView.swift`** (new)
+ wiring — the scrub surface as a first-class destination:

- `PHIGuardianWorkspaceView` in its own pinned WindowGroup
  (`WorkspaceWindowID.phiguard`, .defaultSize 1080×760), opened from
  the Output step's teaching section ("Open in PHI Guardian…"
  button). One scribe model, one roster, one acceptance gate: the
  walk reads `model.phiguardWalk`.
- Side-by-side BEFORE/AFTER over the FULL document (HSplitView,
  monospaced, candidates bold, the cursor's candidate underlined,
  text selectable). The walk bar: candidate counter, Previous/Next,
  original → rendering with class, Accept / Reject—restore-original
  buttons, standing-decision tag, and — for value surrogates only —
  the editable surrogate field + Apply (pinned renderings show the
  pinned note; a refused edit shows the honest refusal sentence).
- The decision trail renders EVERY record (index, candidate id,
  action, ISO-8601 UTC instant) plus the deterministic seal. The
  controller holds and publishes; the session does every derivation.

**Chrome**: 32 new AppChrome keys (phiguard*), EN/ES — audited
non-empty per key by the new suite; the repo-wide parity/dynamic-type/
dark-mode/VoiceOver scans cover the new files (ChromeParityChecks
stayed green in every full-gate run above).

**`Sources/surgeon-checks/PHIGuardianChecks.swift`** (new, 10 checks,
UNREGISTERED per the parallel-merge protocol):

1. `testWalkRidesTheSameCorePipelineByteForByte` — walk.coreScrubbed
   == `DeIdentifier.process`(same mode/profile/roster).scrubbed
   byte-exact; candidates align 1:1 with findings by index; grade and
   report are the core's; zero-decision AFTER == core scrubbed;
   review candidates render their originals (the diff-correctness-
   vs-the-core check).
2. `testCandidatesCarryStableOffsetIDsInDocumentOrder` — ids are
   class+offsets (NERLink vocabulary), unique, ordered,
   non-overlapping; the original provably lives at each candidate's
   offsets (UTF-8 slice equality); re-walk identical; the rostered
   name is walked as a personName through the core.
3. `testRejectionRestoresTheOriginalBytesEverywhere` — rejecting
   EVERY candidate returns the AFTER to the ORIGINAL document byte
   for byte; single-reject spot: original back, core surrogate gone,
   segment view == text view.
4. `testEveryDecisionRecordsCandidateIDActionAndWhen` — keep/restore/
   edit record id, action, instant, edited value in order; re-deciding
   appends (none silent); effective = LAST per candidate; ids carry
   no original text.
5. `testSurrogateEditsReSealDeterministically` — edit replaces the
   rendering and re-seals; replay reproduces the seal; replay at a
   +24h instant produces the SAME seal (the seal never reads the
   clock); twin session same-seal; superseded edit no longer renders.
6. `testSurrogateEditRefusesPinnedUnknownAndEmpty` — pinned
   rendering, review candidate, unknown id, whitespace, empty, and
   keep/restore on unknown ids ALL refuse with trail and AFTER
   untouched.
7. `testReplayReproducesArtifactsAndRevalidatesRefusals` — a mixed
   trail (keep, restore, edit-over-restore) replays to the WHOLE
   artifact equal; hand-crafted invalid records are refused again and
   drop out of the replayed artifact.
8. `testSegmentsJoinToBeforeAndAfterAndMarkCandidates` — BEFORE
   segments join to the document, AFTER segments to the AFTER; the
   same candidates marked in the same order; a restored run carries
   the original, an edited run the edited surrogate.
9. `testGuardianIsLocalOnlyWithNoParallelScrubLogic` — exactly ONE
   `DeIdentifier.process(` call in PHIGuardian.swift; no detection/
   label/replacement constructs; no network construct in the core or
   surface sources (ADR-003).
10. `testSurfacesAreWiredAndChromeCarriesBothLanguages` — the pinned
    window id + WindowGroup, the Output-step door, the roster-fed
    walk call in the scribe model, and all 32 chrome keys non-empty
    in EN and ES.

## Drills (each a real full-gate run, sabotage → named reds → restored)

- **(a) Rejection severed** (`effectiveRendering`'s `.restored` case
  returned the core's rendering instead of the original — the
  decision still recorded, the text silently unchanged) → 2 red:
  `PHIGuardianChecks.testRejectionRestoresTheOriginalBytesEverywhere`,
  `PHIGuardianChecks.testSegmentsJoinToBeforeAndAfterAndMarkCandidates`
  (/tmp/phig-drill-a.log, 412 executed / 2 failed; no pre-existing
  suite red) → reverted, full gate 412/0
  (/tmp/phig-drill-a-restore.log).
- **(b) Seal made non-deterministic** (the decision timestamp folded
  into the seal's canonical bytes) → 1 red:
  `PHIGuardianChecks.testSurrogateEditsReSealDeterministically`
  (/tmp/phig-drill-b.log, 412/1) → reverted, full gate 412/0
  (/tmp/phig-drill-b-restore.log).
- **(c) Parallel-engine drift** (the walk's core call switched from
  the teaching copy's surrogate mode to mask mode — the surface
  disagreeing with the copy it protects) → 1 red:
  `PHIGuardianChecks.testWalkRidesTheSameCorePipelineByteForByte`
  (/tmp/phig-drill-c.log, 412/1) → reverted, full gate 412/0
  (/tmp/phig-drill-c-restore.log).

## Honest notes (what is proven, what is deferred)

- **Decisions are session artifacts, replay-proven — not yet a disk
  store.** Every decision is recorded in the trail (id, action, when)
  and the suite proves record/replay/re-seal determinism, but the
  trail lives in the workspace session; persisting walks to the
  append-only audit trail (a `phiguardDecided` AuditEventKind, say)
  is deferred to a later mission. The EXPORT sign-off trail (release
  gate + audit log) is untouched and still the release authority.
- **The edited surrogate is surgeon-authored data.** The trail
  records it (replay needs it); the field's chrome instructs
  fictional values, but nothing syntactically prevents a surgeon
  typing real text into a field meant for fakes. Stated, not
  overclaimed.
- **Pinned renderings are deliberately NOT editable** (dates shift
  document-wide by the core's own offset contract; ZIP/age/NPI/
  address keep their class rules). `rendersSurrogateValue` in the
  core is the single source of that truth.
- **Review candidates walk as accept/reject decisions over their
  verbatim text** — both decisions leave the text unchanged (the
  core leaves review candidates in); the DECISION is the recorded
  adjudication. The release gate's acknowledgement flow is unchanged.
- **The six-site roster pin was left UNEDITED** (existing gate
  preservation). `PracticeSettingsChecks` pins exactly six inline
  `knownNames: practiceRosterNames()` teaching-seam sites in
  ScribeModel; the walk passes the SAME roster through a bound local,
  and `PHIGuardianChecks.testSurfacesAreWiredAndChromeCarriesBothLanguages`
  source-pins the walk's roster feed (`let roster =
  practiceRosterNames()` + `PHIGuardian.walk(document:
  parse.dictation, knownNames: roster,`) so a severed walk feed is
  still a red — in the new suite.
- The exit demo itself (clicking through the walk) is not automatable
  in this harness; what the demo rests on — alignment, restore,
  recording, editability, re-seal, replay, wiring, chrome — is what
  the 10 checks prove.

## Artifacts for the supervisor merge (protocol)

main.swift untouched by the committed tree (byte-exact vs 6c837231,
cmp-proven). Registration line — append after
`    SurgeonChecks.__licensingCheckSet,` in the registry array:

    SurgeonChecks.__phiguardCheckSet,

Post-registration expectation on this tree: 412 checks, 0 failures
(verified transient-registered twice above; main-side merged count
will be 402 + 10 = 412).

Paste-ready STATUS line:

Last update: 2026-10-16 (MISSION 5.1 — PHI GUARDIAN WORKSPACE; WAVE
5, TRUST) — **the scrub surface as a first-class destination: the PHI
Guardian window (pinned WorkspaceWindowID.phiguard, opened from the
Output step beside the teaching copy) walks the CURRENT dictation
candidate-by-candidate under the SAME core pipeline the teaching copy
scrubs with (surrogate mode, teaching profile, practice roster,
accepted-NER gate — one DeIdentifier.process call, check-pinned; the
core now records each finding's rendered bytes+span, so the surface
renders core output and never re-derives a replacement):
side-by-side BEFORE/AFTER over the full document with candidates
marked, accept/reject per candidate (rejection restores the original
BYTES — reject-everything provably returns the document byte-exact),
value-surrogate editing for the core's editable classes with pinned
renderings refused honestly, and every decision recorded (candidate
id, action, UTC when — none silent) with a deterministic SHA-256 seal
(timestamps excluded: replay re-seals identically at any later
instant; replay re-validates and drops records it would refuse)** —
PHIGuardianChecks (10 checks) pins walk-vs-core byte parity, stable
offset ids, rejection-restores-bytes, decision recording, surrogate
re-seal determinism, refusal discipline (pinned/unknown/empty),
artifact replay, segment/diff correctness, local-only + no-parallel-
scrub-logic source pins, and surface wiring + 32 EN/ES chrome keys;
gate 402/0 TWICE on the branch (suite unregistered per the
parallel-merge protocol; transient-registered 412/0 TWICE +
standalone 10/0, main.swift byte-exact, cmp-proven); drills ×3
(rejection severed → 2 red; seal timestamped → 1 red; walk switched
to mask mode → 1 red), green restored after each. Decision trails
are session artifacts, replay-proven — audit-trail persistence is
explicitly deferred. Journal:
.agents/missions/2026-10-16-phi-guardian/.

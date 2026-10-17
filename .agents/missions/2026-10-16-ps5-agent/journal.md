# Mission journal — PS-5 The Agent: the pre-op packet + the post-op guardian (2026-10-16)

Executor: sole implementer, inline (no workflow, no subagents — the
economy law).

Assistant-workflow: inline
Assistant-duration: 105m converged, estimated 120m (06:17–08:02 PDT wall clock, incl. two load-noise gate retries)
Assistant-verification: swift build -j 2 (under nice) passed — 0 errors on the final committed-tree shape (registration reverted byte-exact)
Assistant-verification: surgeon-checks terminal gate on the REGISTERED tree GREEN TWICE: Executed 504 checks, 0 failures (487 baseline + 17 AgentPacketChecks, both runs); registration then reverted with `git checkout --` (git-diff-proven empty)
Assistant-verification: surgeon-checks terminal gate on the COMMITTED tree (suite unregistered) GREEN TWICE: Executed 487 checks, 0 failures — the aad68408 baseline preserved exactly, with the new audit kinds, SECURITY.md row, and origin-writer pin extensions holding green
Assistant-verification: mutation drill, real gate run on the green baseline: the unsigned-export refusal guard in `PreOpPacket.exportPlainText` (`guard let signature else { return .failure(.unsignedPacket(...)) }`) replaced with a fallback signature so unsigned packets export → Executed 504 checks, 1 failure — exactly the named RED AgentPacketChecks.testUnsignedPacketExportRefusesByName; guard restored byte-identical, re-run green (504/0)
Assistant-verification: environment-contention observation, recorded honestly: two post-restore gate runs went red ONLY on HardeningChecks.perfNERRulesPassFitsMeasuredBudget (wall-clock p99 18.4 ms vs the 10 ms cap; median under cap; AgentPacketChecks 17/17 ok in both runs) while sibling mission lanes held load average 4.2–5.7; after the load settled, the identical tree re-ran green 504/0 with NER p99 3.85 ms — the red was machine contention, not code, and both contended runs' full outputs are cited below

## What landed (all in this worktree, branch factory/ps5-agent, one commit)

- `Sources/SurgeonKit/PreOpPacket.swift` — the packet: assembly from
  the practice library + procedure data ONLY (deterministic templates;
  no model call in the path, source-pinned). Three documents —
  pre-op orders (procedure-typed checklist DATA, every row carrying a
  source label; practice edits add/remove rows with their own
  `.practiceData` provenance, never mutating the defaults), the
  consent draft (the ConsentComposer engine's output), and the
  patient instruction sheet in the PATIENT'S language (the existing
  PatientComms machinery, byte-equal — pinned). Every document is a
  DRAFT with provenance markers until the surgeon signs; an unsigned
  packet's export REFUSES by name (`PreOpPacketExportRefusal
  .unsignedPacket`); only a roster entry with the surgeon role signs
  (an admin's attempt refuses by role). Audit entries prepared
  content-free for assembly, signature (roster id, never a name), and
  export (rides `exportPerformed` with an `artifact=preOpPacket`
  label — the compliance-bundle precedent, no new exit kind). The
  optional model-assist polish seam: a nil provider yields zero
  suggestions and a byte-identical packet (never required); only an
  EXPLICITLY applied suggestion writes `.modelAssisted` provenance,
  on exactly the document accepted — the augmentation discipline,
  packet edition. ADR-003: transport-free by source pin.
- `Sources/SurgeonKit/ConsentComposer.swift` — the consent template
  engine: per-class risk language as catalog data with source labels,
  the aesthetic-expectation sentence EXACTLY for aesthetic classes
  (named constant, pinned verbatim), deterministic byte-for-byte
  render, draft banner while unsigned. ARCHITECTURAL BAR, source-
  pinned: the file holds no morph/simulat/interpolat/animat/generat
  symbol — simulation-style output cannot enter the consent path.
- `Sources/SurgeonKit/FollowUpGuardian.swift` — the post-op guardian:
  a FollowUpSchedule per procedure class (day-1 / 1-week / 6-week
  touchpoints, offsets [1,7,42] with grace windows [0,2,7] — exact,
  pinned for every covered procedure), drain-removal triggers as
  procedure-typed data (abdominoplasty, reduction, free flap, tissue
  expander; absent where no drain is placed), photo-diary prompts
  aligned to the PS-3 protocol vocabulary (breast 5 / rhinoplasty 6 /
  face 5 / hand 2; classes PS-3 does not carry get NO prompt — never
  a guess), and red-flag ESCALATION PROMPTS as data (infection signs
  for every class; flap-compromise signs for flap-bearing classes).
  Overdue is a computed STATE from attested dates with the clock
  INJECTED (`now` is a parameter); the surgeon's attestation is the
  only completed state; nothing schedules itself (source-pinned: no
  timer/notification/network anywhere in the kit files).
- `Sources/SurgeonKit/AuditLog.swift` — three new audit kinds:
  `packetAssembled`, `packetSigned`, `touchpointAttested` (content-
  free by construction). The mission-5.2 doctrine path was followed
  exactly as its check prescribes: the pinned vocabulary inventory in
  AuditCompletenessChecks, the per-kind classification pins, and the
  SECURITY.md audit-chain row were updated in the same change.
- `Sources/SurgeonKit/AppChrome.swift` — 32 new keys (packet command,
  sheet, orders/consent/instructions headings, sign/export, refusal
  titles, follow-up headings/states/chips/show-only note), EN + ES.
- `Sources/KestrelSurgicalApp/PreOpPacketSheet.swift` — the packet
  surface: three selectable documents with provenance captions,
  surgeon-role roster picker, sign action, named-refusal banner
  (never an alert), export through the save panel with
  write-then-commit audit. No model call exists in the sheet
  (source-pinned).
- `Sources/KestrelSurgicalApp/CasesView.swift` — the packet command
  in the Cases header; per-row show-only due/overdue chips;
  CaseDetailView's follow-up section (touchpoint states, Record-done
  attestation, drain trigger, photo-diary prompt, escalation
  prompts).
- `Sources/KestrelSurgicalApp/ReviewView.swift` — the packet command
  beside the matched procedure (the same sheet, one path).
- `Sources/KestrelSurgicalApp/ScribeModel.swift` — packet state,
  assemble/sign/prepare-export/commit-export and touchpoint
  attestation, every write landing in the real audit trail
  content-free.
- `Sources/KestrelSurgicalApp/{CasesController,MainWindow,WorkspaceView,KestrelSurgicalApp}.swift`
  — follow-up headline computation from attested facts, and the
  practice-settings threading to both packet command surfaces.
- `Sources/surgeon-checks/AgentPacketChecks.swift` — 17 checks (list
  in the CheckSet below), no XCTest framework, CheckSet-listed,
  UNREGISTERED in main.swift per protocol.
- Baseline pin files updated (the doctrine path each check's own
  failure message prescribes; all stay green on the committed tree):
  `AuditCompletenessChecks.swift` (vocabulary + classification for
  the three new kinds), `AgentPipelineChecks.swift` +
  `NERLinkChecks.swift` (the `.modelAssisted` origin-writer pins
  extended from two files to three — PS-5's packet polish stamp is an
  acceptance-gated writer of `PacketProvenance`, a different type
  from the note's `FieldProvenance`, explicitly mandated by the
  contract's augmentation-discipline line), `docs/SECURITY.md` (one
  audit-chain table row naming the kinds and their driving pins).

## Artifacts for the supervisor merge (protocol)

STATUS.md and Sources/surgeon-checks/main.swift are UNTOUCHED by the
committed tree (git-clean; the registration was applied TRANSIENTLY
to execute the suite, then reverted byte-exact with
`git checkout --`). Registration line — append after
`        SurgeonChecks.__plasticCodingCheckSet,` in the registry array:

    SurgeonChecks.__agentPacketCheckSet,

Post-registration expectation on this tree: 504 checks, 0 failures
(all 17 AgentPacketChecks ok), provided dist/ has been built once via
./make-app.sh (the three ReleaseChecks dist-artifact checks pin the
untracked bundle; dist/ was already built in this worktree).

Paste-ready STATUS line:

    Last update: 2026-10-16 (late night, PS-5 — THE AGENT) — **the pre-op packet (orders + consent draft + patient-language instruction sheet, assembled from the practice library ONLY — deterministic, no model required; every document a provenance-marked DRAFT; unsigned export REFUSES by name; the surgeon signs, only a surgeon-role roster entry can) and the post-op guardian (day-1/1wk/6wk touchpoints per procedure class with exact pinned day offsets, procedure-typed drain-removal triggers, photo-diary prompts aligned to the PS-3 protocol vocabulary, and red-flag ESCALATION PROMPTS as data — infection + flap-compromise signs the surgeon records discussing, vocabulary-pinned to never claim diagnosis, never patient-facing; overdue computed from attested dates with the clock injected, a state never an alarm — nothing schedules itself); zero unaudited writes (packetAssembled / packetSigned / touchpointAttested content-free in the chain per the mission-5.2 doctrine, packet export rides exportPerformed with an artifact label); the consent template engine source-pinned free of morphing/simulation symbols; the optional model polish seam proven optional (nil provider = byte-identical; explicit acceptance is the only .modelAssisted writer); chrome EN/ES everywhere.** Gate 487/0 committed and 504/0 registered, green twice each (17/17 AgentPacketChecks); unsigned-refusal drill: guard removed → testUnsignedPacketExportRefusesByName RED → restored → green. Journal: .agents/missions/2026-10-16-ps5-agent/.

## The 17 checks (AgentPacketChecks)

testPacketAssemblyYieldsAllThreeDocumentsFromFixtureProcedure,
testUnsignedPacketExportRefusesByName,
testSignatureFlipsExportGreenAndDropsDraftBanners,
testPacketWritesAreAuditedContentFreeThroughTheRealStore,
testTouchpointAttestationWritesOneContentFreeAuditEntry,
testConsentEngineBarsSimulationStyleOutputFromConsentDocuments,
testConsentCarriesClassRiskLanguageAndAestheticExpectationSentenceExactly,
testPreOpOrdersAreProcedureTypedDataWithSourcesAndPracticeEditable,
testInstructionSheetIsInThePatientsLanguageViaCommsMachinery,
testFollowUpSchedulePinsExactTouchpointDaysPerClass,
testDrainRemovalTriggersAreProcedureTyped,
testPhotoDiaryPromptsAlignWithThePS3ProtocolVocabulary,
testOverdueIsComputedFromAttestedDatesWithInjectedNow,
testRedFlagsAreEscalationPromptsThatNeverClaimDiagnosis,
testNothingSchedulesItselfAndPromptsNeverReachPatients,
testModelPolishIsOptionalAndMarksModelAssistedOnlyOnAcceptance,
testPacketAndScheduleSurfacesAreSourcePinnedWithChrome.

## Drill evidence (what was sabotaged, the named red checks, green restored)

- Sabotage: `Sources/SurgeonKit/PreOpPacket.swift`,
  `exportPlainText()` — the guard `guard let signature else {
  return .failure(.unsignedPacket(procedureName: procedure.name)) }`
  replaced with a fallback signature (`signature ?? PacketSignature(
  surgeonID: "unsigned", surgeonName: "Unsigned", signedAt:
  assembledAt)`), so an unsigned packet exported instead of refusing.
- Named RED (real gate run on the green baseline): Executed 504
  checks, 1 failure — exactly
  `AgentPacketChecks.testUnsignedPacketExportRefusesByName`
  (/tmp/gate-drill.txt).
- Restored: guard byte-identical, rebuilt, gate re-run. Two runs
  under sibling-lane load (4.2–5.7) went red only on the wall-clock
  `HardeningChecks.perfNERRulesPassFitsMeasuredBudget` (p99 18.4 ms
  vs 10 ms cap; median under cap; AgentPacketChecks 17/17 ok in
  both) — environment contention, not code; after load settled the
  identical tree ran **Executed 504 checks, 0 failures** with NER
  p99 3.85 ms (/tmp/gate-post-drill3.txt).

## Machine evidence index (this machine, retained as /tmp files)

- /tmp/gate2.txt — registered tree, run 2: Executed 504 checks, 0
  failures (run 1 printed the same line in the task transcript).
- /tmp/gate-drill.txt — sabotage: 504 executed, 1 failure (the named
  red above).
- /tmp/gate-post-drill.txt, /tmp/gate-post-drill2.txt — restored tree
  under load: only the perf p99 check red, AgentPacketChecks 17/17 ok.
- /tmp/gate-post-drill3.txt — restored tree, settled: 504/0.
- /tmp/gate-committed1.txt, /tmp/gate-committed2.txt — committed tree
  (registration reverted): 487/0 twice.

## Deferred, with reasons (stated plainly — not claimed as done)

- App-side loopback wiring for the polish pass: the kit seam exists
  and its optionality/marking is check-pinned, but NO provider is
  constructed anywhere in the packet path (the sheet is
  source-pinned free of model calls). Reason: the contract makes the
  pass optional-behind-consent and the existing EndpointModelAssist
  provider is typed to the note-field seam (`FieldSuggestion`/
  `NoteField`), not packet documents; an adapter belongs to a future
  mission that wires the engine stack. The deterministic floor is
  complete without it.
- Follow-up attestation display-state is session-scoped in the app
  (`ScribeModel.followUpAttestations`); the DURABLE record of every
  attestation is the tamper-evident audit chain
  (`touchpointAttested`, content-free). Reload-from-trail-to-UI at
  launch is deferred: it needs a per-case attestation store (a
  CaseRecord Codable change), which belongs with the case-store
  mission, not bolted on here. The kit computation and the audit
  write are fully pinned.
- PS-3 photo-protocol alignment is by SHARED CONSTANT VOCABULARY
  (protocol ids breast/rhinoplasty/face/hand and angle counts
  5/6/5/2, mirrored from PS-3's PhotoProtocolCatalog data): PS-3 is a
  concurrent sibling lane and is NOT in this tree, so no compile-time
  link exists. When PS-3 merges, a follow-up check can tie the two
  constant tables; my check pins this side's constants and refuses
  unknown protocol ids.
- Baseline perf check sensitivity: `perfNERRulesPassFitsMeasuredBudget`
  is wall-clock (median + p99 caps measured 2026-10-16 on this
  machine). Under sibling-lane load ≥4 it can red on p99 alone with
  clean code — re-run on a settled machine before judging (this
  mission's evidence shows both directions).

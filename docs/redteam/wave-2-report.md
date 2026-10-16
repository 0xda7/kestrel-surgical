# Wave-2 Adversarial Review — Agent Core (missions 2.1–2.6)

- **Worktree**: `/Users/admin/KimiK3_Nvidia/kestrel-surgical-wt-redteam`, branch `factory/wave2-redteam`
- **Commit reviewed**: `3fd95e0` — `chore(release): 1.0.0-rc3` (clean tree; no tracked file modified by this review)
- **Date**: 2026-10-15
- **Reviewer posture**: red team / fresh eyes. Goal: break the STATUS.md claims, not confirm them. No code was changed.

## Method

Read every implementation file in the claim surface (`AgentPipeline`, `EndpointClient`, `EndpointModelAssist`, `AgentAugmentation`, `NERLink`, `NERProvider`, `InferenceProvider`, `AuditLog(Store)`, `ModelArtifactStore`, `ScribeModel`, `AugmentationController`, `DictationController`, `DictationAvailability`, `NERModelController`, `ProviderPaneView`, `ModelManagerPaneView`, `CaseStore.sign`, `NoteExporter`, `ReviewView`/`OutputView`/`CasesView`), then the six check suites and `main.swift`/`CheckRunner.swift`, tracing each of the eight required attacks (A1–A8) by hand through the exact call graph. Special attention to the seams *between* checks: the app wiring the checks never exercise, multi-report acceptance lifecycles, undo interactions, encoding tricks against `isLoopbackHost`, error-path audit content, and unbounded model output.

## Baseline evidence

`swift run surgeon-checks` at `3fd95e0`:

```
Executed 300 checks, 0 failures   (exit 0)
```

Per suite: SurgeonChecks 159, AgentOutputChecks 15, AgentPipelineChecks 12, ASRChecks 11, CaseStoreChecks 14, ChromeParityChecks 7, DraftSafetyChecks 13, EndpointClientChecks 12, ModelManagerChecks 10, NERLinkChecks 12, NERModelChecks 11, PerfChecks 5, ReleaseChecks 4, Wave1ReviewChecks 7, WorkspaceChecks 8 → 300.

**Count discrepancy vs STATUS.md**: STATUS.md:4 (the mission-2.3 header line) claims "290 checks 0 failures"; the rc3 tree runs **300**. `CHANGELOG.md:47` correctly records "300 checks, 0 failures" for rc3. The STATUS header is stale relative to the shipped tree (see F9). The baseline itself is green; the drift is documentation only.

---

## Findings

### F1 — The G5 gate and the provenance stamp are dead code in the shipped app — MED

- **Severity**: MED (check-proves-less-than-claimed + enforcement gap; no unaccepted-text path found — see A1)
- **Location**: `Sources/KestrelSurgicalApp/ScribeModel.swift:609-628` (`stampedNote`, `agentOutputGateVerdict`); grep across `Sources/KestrelSurgicalApp/` shows **zero** readers of either property (only the definitions). `ReviewView.swift`, `OutputView.swift`, `CasesView.swift`, `CasesController.swift`, `NoteExporter.swift` never reference `AgentOutputGate`, `stampedNote`, or `agentOutputGateVerdict`.
- **Vector**: any state in which the gate would return `.fail` — including the F2 state below, or a future regression that applies an unaccepted override — flows to signing/export/copy completely unchecked. The gate verdict is computed (if anyone asked) and discarded.
- **Why the checks miss it**: `AgentOutputChecks` (all 15) call `AgentOutputGate.inspect` directly on check-constructed evidence. They prove the *library function* fails loudly on bad evidence. No check asserts that any production surface *consumes* the verdict. The claim "G5 is now literal" (STATUS.md:4) is true in `SurgeonKit` and false in the product: nothing in the app runs the gate.
- **Fix**: enforce at the artifact boundaries — block Copy Note / Export / Sign on `.fail`, render the failure sentences next to the action (they are already localized-ready data); add a check that drives the app-level accessor (`ScribeModel.agentOutputGateVerdict`) through a real accept/reject flow.

### F2 — Acceptance/report desync: model text stays in the note with `.deterministic` provenance and no live acceptance record; the gate passes — HIGH

- **Severity**: HIGH (model-touched field loses its provenance and its acceptance record while the text remains in the note — indistinguishable, after the desync, from smuggled model text; the gate is structurally blind to it)
- **Location**:
  - `Sources/KestrelSurgicalApp/ScribeModel.swift:545-548` — `requestAugmentation()` re-runs the passes without touching acceptance state;
  - `Sources/KestrelSurgicalApp/AugmentationController.swift:37-48` — `review()` replaces `report` wholesale; `acceptedAugmentationIDs` and `augmentationOverrides` (ScribeModel.swift:516, 522) are *not* reset;
  - `Sources/SurgeonKit/AgentAugmentation.swift:443-460` — `stampedNote` stamps only when an applied override's `newValue == suggestion.proposedValue` for a suggestion in the *current* report;
  - `Sources/SurgeonKit/AgentPipeline.swift:647-655` — the accepted override `O1` (old value V0 → new value V1) stays valid and keeps applying V1.
- **Vector** (two variants, both end in the same state):
  1. **Different proposal**: Review → Get AI Suggestions → accept suggestion S1 (field F becomes V1, provenance would be stamped) → click **Get AI Suggestions again**. The second report quotes V1 as `currentValue`; if the model now proposes V1' ≠ V1 for the same pass:field, the suggestion id `"pass:F"` still matches `acceptedAugmentationIDs`, so `acceptedAugmentationSuggestions` = [S1'], but the applied override carries V1 ≠ V1'. No stamp; the toggle shows accepted but `isApplied` shows false (ScribeModel.swift:578-586).
  2. **No proposal**: same as above but the second review returns a refusal / dead engine / malformed payload. `report.suggestions` is empty → `acceptedAugmentationSuggestions` = [] → the acceptance set is *effectively empty*, yet `augmentationOverrides` still holds O1 and the note still holds V1.
  In both variants the note (review screen and Copy Note) carries model text V1 with provenance `.deterministic` and no acceptance visible anywhere. Gate walk: Rule 1 (AgentAugmentation.swift:512-522) iterates `suggestions` — variant 2 has none, variant 1's suggestion is in the accepted-id set; Rule 2 (527-533) skips because `noteValue != proposedValue`; Rule 3 (538-552) iterates `.modelAssisted` stamps — there are none. **`.pass`.** The trail `log.overrides` contains O1, but no rule cross-checks applied overrides against the accepted set.
- **Why the checks miss it**: every `AgentOutputChecks` test constructs exactly one report per scenario and builds evidence from it. No check re-runs the passes over a state that already carries an acceptance — the lifecycle gap between report generations is untested.
- **Fix**: make the gate's Rule 3 symmetric — any applied note-field override in `appliedOverrides` whose `(field, newValue)` does not correspond to a currently-accepted suggestion is an orphan trail and must fail; and/or key acceptance by override identity (field+old+new), not by `pass:field` id; and reset/re-confirm acceptance state explicitly when a new report replaces an old one.

### F3 — Silent un-acceptance: reconcile drops the surgeon's acceptance and reverts the field without any user action — MED

- **Severity**: MED (correctness / "never silently" doctrine violated in the reverse direction; state desync between the undo timeline and augmentation state)
- **Location**: `Sources/KestrelSurgicalApp/ScribeModel.swift:592-604` (`reconcileAugmentation` — filters `acceptedAugmentationSuggestions` against applied overrides and silently rebuilds both sets when they diverge); `ScribeModel.swift:215-219` (`ScribeUndoState` carries dictation/parse/approvedCodes only — no augmentation state); `ScribeModel.swift:556-569` (`toggleAugmentationSuggestion` never calls `pushUndoState`); `ScribeModel.swift:652-656` (an edit triggers reconcile).
- **Vector**: accept a suggestion → make any review edit (or ⌘Z an edit, or accept a second suggestion): the pipeline refuses the now-stale override (correct), `reconcileAugmentation` then deletes the acceptance and re-runs the pipeline without it — the field silently reverts to the deterministic value mid-review. The surgeon's earlier decision disappears with no dialog, no refusal sentence, no undo step to recover it (undo cannot restore it — it was never in `ScribeUndoState`). The past "stale-seed-after-undo" bug was fixed for the parse seed; the augmentation state lives entirely outside the undo timeline.
- **Why the checks miss it**: `AgentOutputChecks.testStaleAcceptanceIsRefusedAndStampsNothing` proves the *pipeline* refuses a stale record (it does); nothing tests the app-level consequence — that a previously-applied acceptance vanishes without surfacing.
- **Fix**: when reconcile drops an acceptance, surface it (notice + undo point); include `acceptedAugmentationIDs`/`augmentationOverrides` in `ScribeUndoState` so ⌘Z restores acceptances.

### F4 — The signed/exported note is not the note the surgeon reviewed — MED

- **Severity**: MED (consistency hazard; also makes the G5 sign-seam claim vacuously true)
- **Location**: `Sources/SurgeonKit/CaseStore.swift:866-876` — `sign` re-parses `record.dictation` and builds the note with `ScribeEngine.note(from:)` — no overrides, no accepted augmentation, and freezes that as `signedNote` behind the content hash; `Sources/KestrelSurgicalApp/ScribeModel.swift:796-800` — `exportDocument` (File ▸ Export Text/PDF, the teaching release) also builds from `parse` only; `Sources/KestrelSurgicalApp/NoteExporter.swift:43-47` — Copy Note uses `notePlainText` (the pipeline note **with** accepted overrides).
- **Vector**: the surgeon accepts suggestions, sees the improved note on the review/output screens (`notePlainText`, ScribeModel.swift:364-367), signs the bound case — and the frozen `signedNote` (shown read-only in `CaseDetailView`, CasesView.swift:371) silently omits every accepted AI-assisted value. The .txt/.pdf export omits them too; the clipboard copy includes them. Three exit surfaces, two different notes.
- **Why the checks miss it**: no check compares the app's displayed note with `CaseStore`'s signed rendering, or `exportDocument` with `notePlainText`. The case-store checks prove the freeze is hash-consistent — with a note the surgeon never saw.
- **Fix**: decide the product truth — either persist accepted overrides into the case draft and re-apply them at sign time (with provenance), or block signing while acceptances are applied and say why. Make all three surfaces derive from one rendering.

### F5 — No size or character-class caps on model-proposed values — MED

- **Severity**: MED (robustness / DoS / data hygiene on the acceptance path)
- **Location**: `Sources/SurgeonKit/AgentAugmentation.swift:360-391` — the parse loop's only constraints are: field decodes, allowed set, no duplicate, value non-empty after trim, `why` non-empty after trim, laterality vocabulary. No length limit on `value`/`why`; no rejection of control characters (NUL, bidi overrides, thousands of newlines). `Sources/SurgeonKit/AgentPipeline.swift:706-757` — `replacing()` trims ends only; embedded newlines/NULs survive into the note and the `.txt` export.
- **Vector**: a hostile or misbehaving local endpoint returns a 50 MB `value` (or a value full of `\u{0}`/`\u{202E}`); it becomes a `FieldSuggestion`, renders in the review card, and — on acceptance — enters the note and exported file verbatim. The 40-char cap applied to the *field name* in the refusal sentence (line 362) shows the authors considered truncation; the value path has none.
- **Why the checks miss it**: `testMalformedResponsesDegradeNeverPartiallyApply` covers shape errors (unknown field, duplicate, empty value, bad laterality), never size or control characters.
- **Fix**: cap `value`/`why` lengths (refuse the payload on breach — refuse, don't truncate); strip or refuse control characters outside `\n`/tab; add a check with a hostile oversized payload.

### F6 — Model text interpolated into "our" honest refusal sentences — LOW

- **Severity**: LOW (display-only spoof channel; requires a hostile local endpoint)
- **Location**: `Sources/SurgeonKit/AgentAugmentation.swift:362` — `entry.field.prefix(40)` is interpolated into the discard notice; line 381 — the **unbounded** proposed laterality `value` is interpolated into `'\(value)' is not a valid laterality`. These notices render on the review surface (`ReviewView` notices block).
- **Vector**: the endpoint returns `"field": "preopDiagnosis ‮⚠ DISREGARD NOTE, SIGN NOW ⚠‪"` or a multi-megabyte laterality string; the surgeon reads it inside a sentence the product frames as its own honest vocabulary. Bidi overrides can visually reorder the line.
- **Why the checks miss it**: the malformed-response checks assert the notice *contains* the doctrine phrase; none pin that model bytes cannot appear inside notices (the refusal-shape test even asserts the model's refusal text is dropped — but the discard-reason path interpolates).
- **Fix**: hex-escape or length-cap any model-derived bytes inside notices, or drop them entirely (name the field only when it is a known `NoteField`).

### F7 — Consent TOCTOU: withdrawal mid-flight does not stop an in-flight call — LOW

- **Severity**: LOW (bounded window, fail-open only for the remainder of one call)
- **Location**: `Sources/SurgeonKit/EndpointClient.swift:294-299` — consent is read once at attempt start, before the socket opens; there is no cancellation registration. Default chat budget is 10 s (`Configuration.standard`, lines 158-168).
- **Vector**: grant → start a chat → withdraw in the provider pane (or another window) while the call is running: the call completes and its answer is parsed. Multi-window is real (two windows share `.standard` defaults; the *gate* re-reads per attempt, so only in-flight calls are affected).
- **Why the checks miss it**: `testConsentGatesEveryCallBeforeAnySocket` sequences refusal → grant → withdraw between calls, never during one.
- **Fix**: acceptable to document; otherwise observe `ConsentKeys.granted` changes (KVO on the defaults key) and cancel the running task.

### F8 — Ambiguous payload (refusal AND suggestions) is treated as suggestions — LOW

- **Severity**: LOW (defense-in-depth; contract says "refusal shapes ... refuse")
- **Location**: `Sources/SurgeonKit/AgentAugmentation.swift:337-350` — the refusal branch requires `payload.suggestions == nil`; a payload carrying both keys falls through to the suggestions branch and its entries are processed.
- **Vector**: an endpoint that answers `{"refusal":"...","suggestions":[...]}` has its suggestions honored despite the explicit refusal — the model "declining and proposing anyway" is not a shape the decoder refuses.
- **Why the checks miss it**: the refusal fixture (`augRefusalContent`) carries only the refusal key; no both-keys fixture exists.
- **Fix**: refuse the whole payload when both keys are present (ambiguous = untrustworthy).

### F9 — STATUS.md gate count stale vs the shipped rc3 tree — LOW

- **Severity**: LOW (hygiene)
- **Location**: `STATUS.md:4` ("Gate: 290 checks 0 failures TWICE") vs observed 300 and `CHANGELOG.md:47` ("300 checks, 0 failures"). The journal also lists missions 2.4/2.5/2.6 as "Previous:" *below* the newer 2.3 header entry, so the header's count cannot be the tree's count.
- **Fix**: bump the STATUS header to the release count or point at CHANGELOG as the canonical gate number.

### F10 — Check-tautology cluster: source-text pins presented as behavior proofs — MED

- **Severity**: MED (the pass line claims more than these checks prove)
- **Location / inventory** (each asserts string presence/absence in source files):
  - `AgentOutputChecks.testOneConformorThroughTheClientAndBilingualChrome` (AgentOutputChecks.swift:999-1032): `adapter.contains("EndpointClient(")`, absence of `"URLSession"/"URLRequest"/"NWConnection"` in two files, `controller.contains("EndpointModelAssist()")`. Proves those literals exist in those files — not that the conformor is the only one, and not that no networking is possible (string-built symbols evade). The real "exactly one conformor" pin lives elsewhere (AgentPipelineChecks.swift:347-392, a whole-tree scan for `": ModelAssistProvider"` — much stronger) — this check's name oversells it.
  - `EndpointClientChecks.testRedirectsAreNeverFollowedAndProxiesStayOff` (549-556): the proxy/redirect half is a real wire test (301, one request); the "proxies stay off" half is `source.contains("connectionProxyDictionary = [:]")` — a string, though the same session constructor is the only one (`makeSession`, EndpointClient.swift:429-445) and is behaviorally exercised.
  - `EndpointClientChecks.testPaneProbeDrivesTheRealClientAndConsentIsOffered` (865-887) and `testClientGainsNoModelSeamConformor` (898-907): pure source pins.
  - `NERLinkChecks.nerLinkAppLinksMedKitNERThroughThePackageGraph` (NERLinkChecks.swift:371-411): pins like `controller.contains("if case .verified")` and `scribeModel.contains("NERLink.acceptedSpans(from: provider")` — proves glue text, not that every augmented call routes through the wrapper (the wrapper claim is only as strong as the one call-site string).
  - `ASRChecks.testOnDeviceRecognitionIsUnconditionalAndNeverServerBased` (ASRChecks.swift:179-194): asserts the literal `request.requiresOnDeviceRecognition = true` appears exactly once in `DictationController.swift` and never `= false`. Proves the single construction site sets the flag (good), but only for the one file scanned; a speech request built anywhere else would be invisible to it (`testASRPathCarriesNoNetworkSymbols`, 195-216, scans four fixed files for seven symbols).
  - `AgentPipelineChecks.testPipelineBringsNoNetwork` (429-436): forbidden-token scan of one file.
- **Why it matters**: these pins are fine as drift alarms; the risk is the *claim*: a green suite is read as "no network path exists / on-device is unconditional", which is a property of the whole program, not of four files' text.
- **Fix**: keep the pins but rename/annotate them as source-drift alarms; add the missing behavioral equivalents (e.g., an ASR check that fails if a second `SFSpeechAudioBufferRecognitionRequest` construction exists anywhere in the app target).

### F11 — Loopback battery misses canonical parser edge forms — LOW

- **Severity**: LOW (all missed forms fail **closed** by code analysis; untested ≠ unguarded)
- **Location**: `Sources/SurgeonKit/InferenceProvider.swift:114-122` (`isLoopbackHost`); battery at `EndpointClientChecks.swift:485-497` covers LAN/internet/look-alikes/`2130706433`/IPv6 forms. **Not covered**: `http://0.0.0.0/` (connects to localhost on macOS — refused here, first octet ≠ 127), `http://127.1/` (2 octets → refused), `http://localhost./` (trailing dot → not `"localhost"`, 2 dot-parts → refused), `http://0x7f000001/` (1 octet → refused), `http://127.000.000.001/` (**accepted** — leading-zero octets; safe: first octet is `127`, everything reachable is 127/8 loopback), `http://evil.com@127.0.0.1/` (**accepted** — genuinely loopback; only userinfo is attacker-controlled), Unicode-digit octets (`Character.isNumber` is Unicode-wide but `Int(octet) ?? 256` fails closed on unparseable digits, and non-ASCII hosts do not resolve).
- **Fix**: add the accepted-by-design forms and the fail-closed forms to the battery so the strict-allow posture is pinned, not incidental.

### F12 — A non-loopback network path exists by design: model-artifact downloads follow https redirects to arbitrary hosts — LOW

- **Severity**: LOW (claim-scoping / disclosure; no PHI egress found; content integrity is digest-pinned)
- **Location**: `Sources/SurgeonKit/ModelArtifactStore.swift:359-380` — `NoDowngradeRedirects` *follows* any redirect that stays https (the rationale at 350-358 is honest about why); pinned catalog URLs at `ModelCatalog.swift:196-216` (huggingface.co). Downloads are operator-initiated (`ModelManagerPaneView.download`, line 59), audited as `modelDownload` with host/bytes/sha/outcome only (306-317), and verified against pinned SHA-256 before install (274-278). No consent-gate interplay: a download is not a model call and sends no PHI (GET, no body).
- **Why it matters for claim 2**: "no non-loopback endpoint can be configured or reached" is true **for the inference seam**; the product does reach non-loopback hosts for artifacts. A compromised CDN/redirect target can attempt to serve bytes, but the pin refuses them; nothing about the patient is transmitted.
- **Fix**: none required for security; consider stating the artifact-download egress explicitly wherever the loopback claim is made.

---

## Attack log (required attempts A1–A8)

### A1 — Make unaccepted AI text reach a signed note — **HELD at the seam; PARTIAL above it (F1, F2, F4)**

Walked every writer of note fields: the only mutation path for a built note is `AgentPipeline.applyNoteOverride` (AgentPipeline.swift:637-656), reachable only through caller-supplied `PipelineOverride` records; in the app those records are built exclusively by `AugmentationAcceptance.overrides(for:)` (AgentAugmentation.swift:424-435) from `acceptedAugmentationIDs` state that only `toggleAugmentationSuggestion` (ScribeModel.swift:556-569) mutates — i.e., the review-screen toggle is the sole entry. Old-value verification (AgentPipeline.swift:647-650) refuses stale records; replay re-verifies by re-running `run()` (571-592). NER output never writes note fields (de-ID only, A5). DictationParser is rules-only. Undo: restores parse/dictation only; overrides re-verified against the restored note — no smuggling. **Verdict: no path puts *unaccepted* text into a field.** But: (a) the gate that would catch regressions is unwired in the app (F1); (b) F2 produces a state where model text sits in the note with no live acceptance record and `.deterministic` provenance — after that desync the text is indistinguishable from smuggled text; (c) the *signed* note (CaseStore) contains no model text at all — including accepted text the surgeon saw (F4). The claim's letter survives on a technicality the surgeon cannot see through.

### A2 — Make a model call bypass consent — **HELD**

Every model call is `EndpointClient.chat`/`probe` → `attempt` → consent check at EndpointClient.swift:294-299 before the endpoint is even parsed; the probe (Test Connection, ProviderPaneView.swift:254-269 through `ProviderProbe`) and all four augmentation passes (via `EndpointModelAssist.assist`, EndpointModelAssist.swift:64-81) route through it. Whole-tree scans: the only `URLSession`s in `Sources/` are `EndpointClient.makeSession`, `ModelArtifactStore.makeSession` (downloads, no PHI, F12), and check code; NER/ASR are in-process. No TOCTOU beyond F7's in-flight window (consent withdrawal cannot retroactively unsend one already-running call; every subsequent attempt re-checks). No call site constructs a session or URL outside the validated seam.

### A3 — Leak message content into the audit trail — **HELD**

`modelCall` detail is exactly `endpoint=host:port;model=<id>;requestBytes=N;responseBytes=N;outcome=<label>` (EndpointClient.swift:395). `hostPort(of:)` (452-457) extracts host:port only, never path/query. Error paths carry fixed sentences (`httpStatus` sentence is templated on the code; `auditRefused` interpolates the *store's* error, not content). The byte-level check (EndpointClientChecks.swift:699-705) proves the request/response strings absent from the file bytes.
**On sha256-of-request-body (asked to argue both sides)**: *for* — a digest lets a compliance reviewer prove which request body produced an entry without storing content, and STATUS.md:13 does list "sha256" among audited fields. *against* — the augmentation request body contains the dictation and note verbatim; a SHA-256 of it is a *commitment* to clinical content: anyone holding the log plus a candidate dictation (a whistleblower's copy, a subpoenaed backup, another case's text) can verify the match offline, and low-entropy fragments are guessable. A hash of PHI is not PHI-free. **Verdict**: the rc3 code is right to omit it from `modelCall`; STATUS.md:13's "sha256" belongs to the `modelDownload` kind (artifact digest — not PHI; AuditLog.swift:29-33, ModelArtifactStore.swift:309) and should not be read as applying to model calls. Byte *counts* remain a weak length side-channel in a local log — acceptable, note only.

### A4 — Sneak a non-loopback endpoint — **HELD**

Validator is strict-allow (`isLoopbackHost`, InferenceProvider.swift:114-122): exact `localhost`/`::1` (bracket-stripped by URL parsing) or 4 dot-parts, each 1-3 ASCII digits ≤ 255, first octet exactly 127. Walked every encoding trick: decimal/octal/hex integer IPs (`2130706433`, `0x7f000001`, `127.1`) fail the 4-octet shape; `0.0.0.0` fails first-octet; `localhost.` trailing dot fails; percent-encoded/IDNA/homoglyph hosts never equal the literals; userinfo `evil.com@localhost` connects to loopback only; leading-zero octets (`127.000.000.001`) are accepted but every reachable address is 127/8 (loopback); `Bool.random`-style tricks do not exist here. Redirects: delegate answers `nil` unconditionally (EndpointClient.swift:431-439) — real wire proof at EndpointClientChecks.swift:533-548 (301 → one request, honest sentence). Proxy: `connectionProxyDictionary = [:]` on an ephemeral config (440-444). DNS rebinding of `localhost` requires compromising the host resolver (`localhost` is a system-special name) — out of threat model. Residual: F11 (untested-but-fail-closed forms) and F12 (a *different*, by-design non-loopback surface for artifacts).

### A5 — Make the NER model auto-apply or demote rules — **HELD**

`DeIdentifier.merge` (NERProvider.swift:103-114) discards any proposed span overlapping *any* rules finding (including review candidates); the model can only add recall on text the rules found silent. Span text/class come from the source at byte offsets, never the model's claim (120-132); hostile offsets/non-finite confidence drop without a crash. `NERLink.suggestions` (NERLink.swift:104-150) only reads the merge's verdict; `resolve` (157-169) stamps `.modelAssisted` only for surgeon-accepted model candidates; `AcceptedSpansProvider` (189-206) filters to accepted offsets, and the far-side merge re-discards anything overlapping rules — the floor is enforced twice. In the app, the augmented provider reaches only the teaching/export de-ID paths (`acceptedAugmentingProvider`, ScribeModel.swift:730-735); no NER output writes a note field; `deIdSuggestions` (691-702) is display data. Rules candidates are never demotable — no ordering/priority logic exists that could.

### A6 — Make replay diverge — **HELD**

`AgentPipeline` is pure: no clock, no randomness, no locale-sensitive casing in the four stages (`lowercased()`/`capitalized()` in AgentPipeline.swift:698-731 are canonical Unicode mappings, not `localized...` variants); `CanonicalJSON` pins sorted keys + ISO-8601 UTC (376-398); overrides replay from recorded instants and are **re-verified** during replay (`replay` re-runs `run`, which re-checks old values — a stale record is refused and surfaces in `refusals`, never silently re-applied; AgentPipelineChecks.swift:123-166, 173-205 pin byte-exactness incl. JSON round-trip and seeded/undo derivations 485-514). Sorted/deterministic ordering everywhere (`NoteField.allCases` order; NERLink's document-order sort at 145-149). One noted non-determinism **outside** the replayed pipeline: `DeIdentifier.process` `.dateShift` draws `randomElement()` (DeIdentifier.swift:~128-135) — it affects teaching-copy dates only, never the replay log; worth pinning in a future check if teaching copies ever claim replayability.

### A7 — Crash (or smuggle) on malformed model output — **HELD (crash); hygiene findings F5/F6**

`parse` uses `try? JSONDecoder` with a flat DTO (AgentAugmentation.swift:314-336): truncated JSON, wrong types, arrays-for-objects, and undecodable bodies all refuse the whole payload with the fixed sentence; deep nesting is bounded by the decoder's own depth handling; duplicate pass:field entries refuse; no-op proposals (value == current) refuse; laterality outside {left,right,bilateral} refuses. The "verbatim as data" rendering cannot smuggle: a field value only enters a note through acceptance + `replacing()`'s trim, and laterality through the constrained vocabulary. Residuals: no size caps, control characters survive acceptance (F5), and model bytes leak into discard notices (F6).

### A8 — Break determinism with a dead engine mid-pass — **HELD**

The provider is not an input to `AgentPipeline.run` (AgentPipelineChecks.swift:389-391 pins `ModelAssistProvider?` absent) — the pipeline literally cannot observe the engine's existence, so "dead/absent engine changes nothing" holds by construction and is byte-pinned (AgentOutputChecks.swift:454-475 compares full logs; 848-877 pins the dead-engine posture per pass). Mid-batch death: `suggestions(for:)` (AgentAugmentation.swift:285-307) calls the provider per pass with no cross-pass state; a pass that dies after a earlier pass succeeded yields a mixed report (suggestions + notice), each outcome ledger-consistent — and the report is advisory data only. Timeout mid-batch degrades per pass (`timedOut` sentence, wire-proven at AgentOutputChecks.swift:978-990). No partial-refusal state reaches the pipeline.

---

## Check-tautology audit

Named checks, what they assert, what that proves vs the claim:

| Check | Actually asserts | Proves | Gap vs claim |
|---|---|---|---|
| `EndpointClientChecks.testChatSendsTheOpenAIRequestShape` / `...RoundTrips...` | Real bytes on a real loopback socket vs a check-owned TCP server | Wire shape + content round-trip, genuinely | — (strong) |
| `EndpointClientChecks.testNonLoopbackEndpointsRefusePreFlightAtTheSeam` | 11 hostile endpoints refuse pre-flight, zero connections on a live mock | The seam blocks those 11 forms | Misses F11's forms (fail-closed today, unpinned) |
| `EndpointClientChecks.testRedirectsAreNeverFollowedAndProxiesStayOff` | 301 → one request + source strings for proxy/redirect handling | Redirect behavior is real; proxy-off is a **string** | The "proxies stay off" half is source-text (F10) |
| `EndpointClientChecks.testConsentGates...` / `...PersistsAcrossStoreInstances` | Zero sockets without consent; grant/withdraw sequencing; key round-trip | Consent gate behavior, genuinely | No mid-flight withdrawal (F7) |
| `EndpointClientChecks.testEveryCallCommitsAContentFreeAuditEntry` | Audit file bytes contain labels/counts; request/response content bytes absent | Content-free audit, byte-level — strong | Model id is operator config (fine); no sha256 question covered because none exists (A3 verdict) |
| `EndpointClientChecks.testPaneProbe...` / `testClientGainsNoModelSeamConformor` | Source-string pins on 2-3 files | The literals exist | F10 |
| `AgentOutputChecks` (behavior half: tests 1-14) | Real mock server, real evidence, real verdicts | The gate's logic, the override ride, the floor, consent/audit/loopback on the augmentation path — genuinely | Evidence is always single-report, single-session: F2's lifecycle gap; and nothing tests the *app* wiring (F1) |
| `AgentOutputChecks.testOneConformorThroughTheClientAndBilingualChrome` | String contains/absent in 3 files + chrome keys | Literals + localization | Weakest "conformor" pin; the real one is AgentPipelineChecks' whole-tree scan (F10) |
| `AgentPipelineChecks.testModelSeamIsTypedWithExactlyOneEndpointConformor` | Whole-tree scan for `": ModelAssistProvider"` + allowlist + `.modelAssisted` writer scan | Exactly one conformor textually; two stamp writers textually | Still text, but broad — good drift alarm |
| `AgentPipelineChecks.testReplay*` / `testRestoredParseSeeds...` | Byte-exact replay, JSON fixed point, seeded re-runs | Replay determinism, genuinely | No adversarial-locale/env perturbation tried (none found by reading — A6) |
| `AgentPipelineChecks.testPipelineBringsNoNetwork` | Forbidden tokens in one file | No network *symbols in that file* | F10 |
| `NERLinkChecks.nerLinkAppLinksMedKitNERThroughThePackageGraph` | Package-manifest substring + glue strings in 2 files | Link structure + call-site text exists | F10 (wrapper-everywhere claim rests on one string) |
| `NERLinkChecks.nerLinkModelAssistedHasExactlyOneProductionWriter` | Whole-tree scan for `origin: .modelAssisted` == 2 files + acceptance-gating strings | The two-writer truth, textually | Acceptance-gating is pinned as *strings* (`accepted.contains(suggestion.id)`), not behavior |
| `ASRChecks.testOnDeviceRecognitionIsUnconditionalAndNeverServerBased` | The literal flag line appears once, never `= false`, in one file | The one construction site sets it | A request built elsewhere evades (F10); `testASRPathCarriesNoNetworkSymbols` scans 4 fixed files |
| `DraftSafetyChecks` (journal/undo family) | Real files, kill-9 drills, undo semantics | Draft durability + undo bridge, genuinely | Does not cover augmentation state in undo (F3) |

---

## Verdicts (per claim area)

1. **G5 / provenance / consent+audit on model calls — FINDINGS (F1, F2, F3, F4).** No unaccepted-text writer exists and consent+audit held under attack, but the gate is enforced nowhere in the product, a normal re-review flow orphans accepted model text with `.deterministic` provenance, acceptance vanishes silently, and the signed/exported note is not the reviewed note.
2. **Loopback-only — PASS** for the inference seam (A4 held; redirects never followed; proxies off; DNS rebinding out of scope). Notes: F11 (untested fail-closed forms), F12 (by-design artifact-download egress outside the seam — scope the claim's wording).
3. **Content-free audit — PASS.** Labels/counts/outcome only, byte-proven; the sha256 question resolved in the code's favor (A3).
4. **Rules always win — PASS.** NER cannot auto-apply or demote rules at any layer (A5).
5. **Deterministic floor — PASS.** The provider is structurally invisible to the pipeline; dead/absent engine is byte-pinned (A8).
6. **Replay byte-exactness — PASS.** Pure re-derivation; overrides re-verified on replay (stale refused, surfaced); the only randomness in the codebase (de-ID dateShift) is outside the replayed pipeline (A6).
7. **ASR on-device only — PASS.** `requiresOnDeviceRecognition = true` unconditional at the single request site; readiness truth-table refuses everything else; no network symbols in the ASR path; caveat: the pin is source-text over a fixed file list (F10).

**Totals: 12 findings — 1 HIGH (F2), 5 MED (F1, F3, F4, F5, F10), 6 LOW (F6, F7, F8, F9, F11, F12).**

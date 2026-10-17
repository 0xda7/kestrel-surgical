# Kestrel Surgical — Build Status & Plan

**The one document to open.** Updated by the lead engineer at every step.
Last update: 2026-10-17 (morning, THE SECOND POLISH PASS — workarounds found and killed) — **five reported-as-done behaviors that were views over nothing are now real and pinned: readiness probes resolve LIVE permission (the hardcoded .granted once said 'ready' on machines the OS would refuse — in both wizard and System Health); safety attestations are MODEL state (VTE factors + nicotine status survive view remounts and reset with a case open — 'recorded' was a rendering, not a record); the entity battery caches its ONNX sessions (per-parse construction reloaded ~1.8 GB of weights on every parse); the wizard's surgeon name seeds the practice profile (was dead data); the Dose Check records a content-free audit entry (doseChecked: agent, verdict, mg, ceiling — never patient data). AND the product is third-party testable: a fresh clone runs the full gate GREEN (dist checks skip loudly, the NER precedent), timezone invariance is PROVEN (the full derivation byte-identical under UTC/Europe/Madrid/Pacific/Honolulu), and README carries the verify-it-yourself path.** Gate 537/0 twice; drill: hardcoded-permission sabotage → testPolishPromisesAreKept RED → restored → green.

Last update: 2026-10-16 (late night, PS-5 — THE AGENT) — **the pre-op packet (orders + consent draft + patient-language instruction sheet, assembled from the practice library ONLY — deterministic, no model required; every document a provenance-marked DRAFT; unsigned export REFUSES by name; the surgeon signs, only a surgeon-role roster entry can) and the post-op guardian (day-1/1wk/6wk touchpoints per procedure class with exact pinned day offsets, procedure-typed drain-removal triggers, photo-diary prompts aligned to the PS-3 protocol vocabulary, and red-flag ESCALATION PROMPTS as data — infection + flap-compromise signs the surgeon records discussing, vocabulary-pinned to never claim diagnosis, never patient-facing; overdue computed from attested dates with the clock injected, a state never an alarm — nothing schedules itself); zero unaudited writes (packetAssembled / packetSigned / touchpointAttested content-free in the chain per the mission-5.2 doctrine, packet export rides exportPerformed with an artifact label); the consent template engine source-pinned free of morphing/simulation symbols; the optional model polish seam proven optional (nil provider = byte-identical; explicit acceptance is the only .modelAssisted writer); chrome EN/ES everywhere.** Gate 487/0 committed and 504/0 registered, green twice each (17/17 AgentPacketChecks); unsigned-refusal drill: guard removed → testUnsignedPacketExportRefusesByName RED → restored → green. Journal: .agents/missions/2026-10-16-ps5-agent/.

Last update: 2026-10-16 (PS-2 — DEVICE REGISTRY + DISCREPANCY RE-READER) — **the implant/device record as recall insurance + the highest-value safety AI, both deterministic: a per-case DeviceRegistry sealed with the case store's exact custody (AES-GCM `<caseID>.devices`, 0600 file-custody key, append-only content-free `deviceRecorded` audit entries — fields-count + hash, never the values), frozen with the signature (post-freeze mutation refused with the named sentence, writes nothing), a one-field Admin recall query over every case's registry (case-insensitive substring over manufacturer/catalog/lot/serial, show-only, one audited `recallQuery` with the result count — the "which patients?" answer machine), and the DiscrepancyReReader: 100% local rules comparing dictation vs signed-note device fields vs registry rows (cc/mL volumes at the interlock gate's 50 cc floor, clause-scoped sides, catalog-labeled tokens), surfacing the contract's own sentence ("Dictation says 300 cc right; note says 250 cc right — confirm which is true."), never auto-correcting, refusing missing sources BY NAME; device rows ride the note's structured fields (ScribeEdit.setDevices → OpNote.devices → the deterministic Devices: line) so signing freezes them like the note; Review's Devices section + re-read button + Note-menu command + Admin recall field, all chrome EN/ES (25 new keys: 13 devices* + 4 devicesReread* + 7 adminRecall* + 1 menuDeviceReread), selectable sentences, zero alerts, zero network symbols (ADR-003).** DeviceRegistryChecks (11 checks, registration line in the journal per protocol). Gate (r1 repair, 2026-10-17): registered 485/0 TWICE (11/11 DeviceRegistryChecks ok by name, transcripts kept) + committed tree 474/0, registration reverted byte-exact after the runs; the r1 collector also recorded committed 474/0 but one registered 485/1 with NO failing check named — that run is tallied in the journal with attribution unproven (the disclosed DraftSafetyChecks autosave-timing flake under sibling-lane load is the known candidate; "zero PS-2 failures" is not claimable without the name). Drills: volume rule deleted → 3 named red → restored green; recall made case-sensitive → 1 named red → restored green. Journal: .agents/missions/2026-10-16-ps2-device-registry/.

Last update: 2026-10-16 (PS-3 — THE EYES; PART 1+2) — **photo protocols + face-aware de-ID**: a PhotoProtocol catalog in SurgeonKit pins the named angle set per procedure class (breast 5: frontal/both obliques/both laterals; rhinoplasty 6: frontal/both laterals/both obliques/base; face 5: frontal/both profiles/both obliques; hand 2: bilateral dorsal/palmar) with unknown classes refusing BY NAME, and the PhotoCaptureSheet walks it as a guided checklist — NSOpenPanel multi-import or AVFoundation still capture (permission-gated, honest refusal sentence) — every photo filed under the CASE's own directory as an AES-GCM sealed, de-identified name (angle code + UTC timestamp, never a patient name) with the case's key envelope; per-case custody dies with the case (secure-wipe now overwrites the photos too); one content-free audit entry per filing (photosCaptured; protocol id; count — nothing else, never inside the jsonl). The PHI Guardian gained a photo-walk: Vision face detection (on-device, ADR-003) makes faces CANDIDATES — eyes-only band vs full-face pixelation per operator choice, reject restores ORIGINAL bytes byte-equal, no-face renders "No face detected — verify manually." and NOTHING exports without the walk when faces are present (unverified no-face photos refuse too — never a silent pass). 46 new AppChrome keys EN/ES; zero macOS alerts. PhotoGuardChecks (9 checks, unregistered per protocol; transient-registered 483/0 TWICE with the dist bundle built via ./make-app.sh — round 1's 3 dist-baseline failures resolved by building it; standalone 9/0; committed tree 474/0 TWICE); drill: walk-gate removed → testNothingExportsWithoutTheWalkWhenFacesArePresent RED (483/1, only failure) → restored byte-exact → 483/0 green. Journal: .agents/missions/2026-10-16-ps3-eyes/.

Last update: 2026-10-16 (night, PS-4 — CODING DEPTH) — **the plastic golden set: the 14000-series adjacent-tissue-transfer ladder as data with named clinical-constant cm tiers (10.0 / 10.1–30.0 / over-30 boundaries pinned per site family), Mohs repair stacking (one reconstruction per defect — flap/graft/layered-repair, graft part-thereof unit arithmetic, not-carried tables refuse honestly), and the modifier web with its reasons visible (-50 both shapes byte-identical, -58 staged, -76 repeat); ambiguity REFUSES by name — missing measurement asks for the measurement, two-way tier overlap states BOTH candidates, conflicting laterality never codes a side; the workbench renders rule sentences per suggestion and selectable refusal banners, chrome EN/ES.** Gate 474/0 committed and 487/0 registered, green twice each (13/13 PlasticCodingChecks; dist/ built once via ./make-app.sh — the ReleaseChecks artifact pins); tier drill: attLowTierCeilingCM2 10.0→9.9 → 4 named RED → restored → green. Journal: .agents/missions/2026-10-16-ps4-coding/.

Last update: 2026-10-16 (late night, PS-1 SAFETY CORE + THE COPYABILITY DOCTRINE) — **the local-anesthetic toxicity interlock: deterministic mg/kg math against published ceilings (lidocaine plain 4.5 / +epi 7.0 / tumescent 35 Klein / bupivacaine 2.5 / +epi 3.0 — each pinned verbatim by SafetyChecks), APPROACHING at 85%, HARD refusal at the ceiling with every number in the sentence, rendered in the Dose Check sheet (selectable text); the VTE gate (Caprini-class scoring over surgeon-attested factors, class + recorded conversation, prophylaxis stays the surgeon's call); the nicotine healing gate (flap/graft/implant + attested use = the recorded conversation, never a block). AND: zero macOS alerts remain in the app target — all nine error/notice alerts became the selectable InlineNotice banner (the operator's standing rule made doctrine, pinned absolute: FlowChecks.testNoMacOSAlertsAnywhereInApp).** Gate 474/0 twice; ceiling drill: 4.5→5.5 sabotage → testCeilingsArePinnedToPublishedValues RED → restored byte-identical → green.

Last update: 2026-10-16 (night+, PASS E — OPERATOR COMMAND) — **System Health in the Admin Console: the operator's one-glance surface — EULA consent, case-store custody, OpenMed 3 battery artifacts, dictation readiness, license state, engine reachability — every failure mode that bit a human this week now reports itself with its honest, copyable sentence before a human finds it (pinned: FlowChecks.testAdminConsoleCarriesSystemHealth).** Gate 464/0.

Last update: 2026-10-16 (night, PHASE 1 — THE HUMAN SHELL) — **the product you can survive first contact with: the case CTA opens AND navigates (and refuses honestly when the store can't run — the operator-observed invisible-open is dead); a four-step first-run wizard (language → surgeon identity → dictation probe with the one-click OS fix → engine probe with the pinned default) gated behind the EULA, recorded per machine, never nags; Help carries the REAL Operator Manual and an honest KNOWN-ISSUES list from the bundle (one source of truth — the same bytes as docs/, selectable text); FlowChecks (6) pins the CTA navigation compound-line, the Settings scene, overlay-not-sheet, the wizard gate, bundled documents, and 19-key chrome parity — drill-proven (CTA sabotage → named red, after strengthening a too-weak contains pin).** Gate 461/0.

Last update: 2026-10-16 (evening, OPENMED 3 CLINICAL-ENTITY BATTERY; WAVE 6 PASS 1) — **the OpenMed 3 detector family runs behind the ADR-004 seam: DiseaseDetect-SuperClinical-434M (INT8), AnatomyDetect-SuperClinical-141M (INT8), ChemicalDetect-TinyMed-135M (INT8) — three operator-owned, SHA-256-pinned ONNX artifacts beside the PII model, loaded through the same OnnxNERProvider. Every fresh parse runs the battery over the DICTATION (never the edited note) and surfaces labeled candidates (disease/anatomy/chemical) as review chips — read-only, surgeon's eye, nothing enters the note without the surgeon's act; absent or drifted artifacts refuse (tri-state, never a fallback) and the deterministic floor is untouched.** ClinicalEntityChecks (6 checks) pins checksums-vs-disk, absent/drifted refusal, the fresh-parse wiring, honest review chrome (EN/ES), and MedKitNER local-only. Gate 455/0.

Last update: 2026-10-16 (evening, MISSION — ENTERPRISE HARDENING) —

Last update: 2026-10-16 (MISSION 5.4 — OPEN-FINDING BURN-DOWN; WAVE 5) — **the backlog-emptying wave: every open finding closed or durably accepted** — wave-2's three accepted LOWs (F6/F7/F11) now live in SECURITY.md §Known accepted residuals (F11 upgraded from accepted-untested to PINNED: the loopback strict-allow edge forms driven through the real validation seam), F12 fixed by disclosing BOTH network surfaces beside the loopback claim (inference seam + operator-initiated, digest-pinned model-artifact downloads — the stale "one possible network operation" sentence is dead and pinned dead), the wave-debt sweep proven EMPTY (zero TODO/FIXME/HACK in Swift comments; the only raw hits are Spanish UI copy meaning "everything"), and dist hygiene landed WITHOUT history rewrite: the 54 MB ONNX dylib / 20 MB DMG / 11 MB binary are untracked (git rm --cached, blobs stay reachable in history), .gitignore carries dist/, ReleaseChecks re-pointed to the BUILT bundle, CI builds it first; mission 5.3 CLOSED BY EVIDENCE (rc3 lipo: x86_64+arm64 on app binary AND dylib; publish-release.sh notarization self-arming pinned) — BurnDownChecks (6 checks, unregistered per protocol; transient-registered 418/0 TWICE, standalone 6/0, committed tree 412/0 TWICE); drills ×4 (dist re-tracked → red; debt marker planted → red; egress disclosure deleted → red; notarytool line removed → red), green restored after each. Journal: .agents/missions/2026-10-16-burn-down/.

Last update: 2026-10-16 (MISSION 5.2 — AUDIT COMPLETENESS; WAVE 5) —
**every PHI exit is audited and now PROVEN audited: the exit inventory
(note .txt/PDF, claim bundle, patient sheet file+copy, compliance
bundle, clipboard note/teaching-copy copies, backups, restored
backups) is pinned end-to-end — each exit driven through its real
path and read back from the trail on disk; the audit vocabulary is
CaseIterable-pinned so a new exit kind fails the gate until it is
inventoried, driven, and documented; NO unaudited exit existed to fix
(the write-then-commit doctrine already held everywhere — this
mission closes the proof, and the repair story: the interrupted-append
repair recovers EVERY append depth the crash window can produce with
entry bytes preserved, a 51-trial seeded fuzz across 17 damage shapes
proves it refuses everything else with both files byte-identical and
accepts only an independently re-proved write-ahead predicate, and
repair stays operator-initiated (one call site, one button); SECURITY.md's
audit section now maps every claim to a named check and every exit
kind is named — claim-without-pin and pin-without-check are both gate
failures)** — AuditCompletenessChecks (14 checks) unregistered per
protocol: transient-registered 416/0 ×3, standalone 14/0, committed
gate 402/0 ×2 with main.swift byte-exact; drills ×3 (Copy Note
de-audited → red; doc pin removed → red; repair guard deleted → 2 red
incl. the pre-existing constitutional pin), green restored after
each. Journal: .agents/missions/2026-10-16-audit-complete/.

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

Last update: 2026-10-16 (evening, MISSION 4.3 — LICENSING; WAVE 4,
4 of 4) — **the licensing surface: dual-key offline validation
(production + PILOT public halves baked; a license signed by either
verifies and the entitlement block says WHICH anchor vouched —
licensee verbatim with its PILOT prefix, ISO-8601 UTC licensed-until,
seats as signed), Settings ▸ License (seventh tab: open-panel import
→ validate → persist → entitlement shown, refusal sentences rendered
verbatim, EN/ES), the first-use EULA sheet (the shipped template's
terms summarized faithfully as check-pinned data — headings verbatim,
the engineering-template disclaimer carried, LICENSE-NOTICE pointed
at; acceptance RECORDED per machine — version, UTC instant, name —
read back from disk before the no-dismiss sheet closes; consent, not
licensing, so fail-open-to-trial is untouched), and seats displayed
honestly, not enforced (no multi-user infra yet — stated plainly in
UI and journal)** — LicensingChecks (12 checks) proves pilot-key
acceptance through a generated public-test vector AND against the
operator's real pilot-license.txt when present (graceful skip
otherwise), byte-exact wrong-key refusal, the fail-open constitution
(pinned twice — the old suite's pin went red in the drill), EULA
first-use gating with damaged/version-mismatched records refusing,
and local-only source pins; gate 390/0 TWICE on the branch (suite
unregistered per the parallel-merge protocol; transient-registered
402/0 TWICE + standalone 12/0, main.swift byte-exact,
git-diff-proven); drills ×3 (expired-degradation deleted → 3 red
incl. the pre-existing constitutional pin; pilot key unbaked → 2 red;
EULA bypassable → 2 red), green restored after each. Journal:
.agents/missions/2026-10-16-licensing/.

Last update: 2026-10-16 (evening, WAVE 3 COMPLETE + WAVE 4 at 3 of 4)
— **four missions merged in one batch: 3.2 coding workbench + G3
golden set (bilateral/modifier/bundling shapes, recall/precision in
the gate), 4.1 practice settings (roster feeds de-ID end to end,
roles, template governance), 4.2 admin console (show-only chain
viewer, honest health indicator, audited compliance export), 4.4 data
lifecycle (sealed backups, all-or-nothing restore, retention
off-by-default).** Parallel-merge conflicts resolved as unions:
Settings is a six-tab shell; PracticeRole canonicalized in 4.1's
store. Remaining: 4.3 licensing (launches next), then Wave 5.

Last update: 2026-10-16 (afternoon+, MISSION 3.3 — SAFETY INTERLOCKS;
WAVE 3: 3 of 4 — 3.2 coding workbench + G3 NOT YET STARTED) — **bilateral confirmation, implant unit/count
validation, per-procedure never-events checklists — every interlock a
named refusal; wrong-side stops hard.** Worker died at the provider
quota mid-drill (its un-reverted sabotage found and observed red at
takeover); supervisor completed inline. Gate: **346 checks, 0
failures** expected on merged main (329 + 17). Journal:
.agents/missions/2026-10-16-safety-interlocks/.

Last update: 2026-10-16 (afternoon, WAVE-2 REVIEW FIX — inline supervisor
continuation) — **all red-team findings closed: F1 boundaries enforce
the gate, F2 (HIGH) orphan-trail rule + identity-keyed acceptance, F4
one rendering truth across sign/export/copy.** The goal worker died at
the provider's 5-hour quota mid-write; its partial F2/F3/F5 work was
completed inline (scrambled F4 overload reconstructed), the
Wave2ReviewChecks suite written (8 behavior-first confirmers, the
source pin named as a pin and tightened mid-drill), drills ×4 each a
named red. Gate: **329 checks, 0 failures** expected on merged main
(321 + 8), supervisor's own run. F6/F7/F11 documented-accepted with
reasons in the journal. Journal:
.agents/missions/2026-10-16-wave2-review/.

Current truth: main = v1.0.0-rc3, 300 checks 0 failures; wave-2 red-team filed 1 HIGH + 5 MED + 5 LOW (docs/redteam/wave-2-report.md) — fix mission dispatched.

Last update: 2026-10-16 (late night, MISSION 2.3 — AUGMENTATION PASSES + G5 AGENT-OUTPUT GATE) — the "AI" finally touches the note, quarantined every step: the typed model-assist seam (2.1) gains its ONE endpoint-backed conformor (EndpointModelAssist — every call through 2.2's EndpointClient: consent before any socket, loopback-only seam, content-free audit; the adapter opens no network path of its own, and the pipeline still takes no provider — both pinned), four typed augmentation passes (field-extraction assist, dictation-vs-note discrepancy check, missing-field prompting, prose polish) emit SUGGESTIONS ONLY — structured diffs quoting the note's own current values — and the review screen gains a quarantined diff-accept section (field-by-field Accept/Reject, EN/ES, honest dead-engine/refusal/malformed sentences rendered verbatim as data); acceptance rides the EXISTING 2.1 override machinery (PipelineOverride with the old value verified against the note-build step's actual output — a stale record is refused and drops to pending, never silently re-applied) and the field's provenance becomes .modelAssisted ONLY on acceptance (the SECOND legitimate writer of that origin, beside NERLink — both seam scans updated to the two-writer truth); G5 is now literal: AgentOutputGate fails any note carrying UNACCEPTED model text (named field+pass), any model-touched field missing provenance, and any orphan .modelAssisted without its verified acceptance trail — AgentOutputChecks (15 checks) proves every failure mode red against a check-owned REAL mock loopback server (2.2's pattern; the operator's engine is DOWN — live demo deferred and stated), malformed/refusal/timeout payloads refuse the WHOLE batch (no partial salvage, drill-proven), and the deterministic floor is byte-pinned (all passes absent/dead → pipeline identical to today, 275/0 behavior). Gate: 290 checks 0 failures TWICE (transient registration, byte-exact restore, git-diff-proven); baseline 275/0 verified first; drilled ×4 (gate rule deleted → 2 red; stamp skipped → 2 red; conformor self-grants consent → 1 red; parser salvages partial payload → 1 red) — restored green each time; smoke launch clean.

Previous: 2026-10-16 (small hours, MISSION 2.4 — MODEL MANAGER) —
**the check-pinned local model catalog with verified downloads, honest
hardware guidance, and G-gate badges that claim only evals that
exist.** `ModelCatalog` + `ModelArtifactStore` + `ModelHardwareGuidance`
(SurgeonKit): curated entries (3-8B instruct class + the OpenMed NER
artifact), sha256-verified atomic installs — a corrupt or
length-matched-but-wrong artifact is REFUSED, never repaired; downloads
are operator-initiated only, audited content-free (host, bytes, sha256);
VRAM/RAM guidance is honest about this CPU-only Mac (an impractical
model says so); badge truthfulness is check-pinned — a badge claiming an
eval that doesn't exist fails the gate. Settings is now a tabbed shell
(Inference + Models; supervisor resolved the 2.6 overlap by threading
the NER controller through). New ModelManagerChecks suite (10 checks),
registered centrally per the parallel-merge protocol. Gate: **285
checks, 0 failures** expected on merged main (275 + 10), supervisor's
own run. Worker evidence: 263/0 twice + 273/0 transient-registered +
10/0 standalone; drills ×3 (hash check disabled → red; badge claims
unevaluated status → red; length-matched corrupt accepted → red).
Journal: .agents/missions/2026-10-16-model-manager/.

Previous: 2026-10-16 (late night, MISSION 2.6 — NER v1 LINKED) —
**MedKitNER runs in the app: model suggestions merge into the review
surface as rules-vs-model agreement, suggestion-only until the surgeon
accepts; rules always win.** The NER artifact is operator-placed,
hash-verified from disk (no fetch, ever); absent artifact = full rules
protection with an honest message (no crash — drilled). Accepted
candidates reach the document ONLY through the ADR-004
`process(augmenting:)` seam and stamp `.modelAssisted` provenance —
the first and only legitimate writer of that origin (the
ModelAssistProvider seam itself stays conformor-free, check-pinned).
Real-model numbers from the standalone run: suggest pass over a
typical 535-byte note — median 188 ms, worst 204 ms; G2 subsample:
rules alone 0.954, shipped 1.000, model-augmented 1.000. New
NERLinkChecks suite (12 checks), registered centrally per the
parallel-merge protocol; merge conflicts with 2.2 (seam-check
allowlist + Provider pane) resolved by the supervisor keeping both
sides' sections. Gate: **275 checks, 0 failures** expected on merged
main (263 + 12), supervisor's own run. Drills ×3 (auto-apply → 2 red;
rules demoted → 4 red; absent-artifact force-load → FATAL caught) —
restored green each. Journal: .agents/missions/2026-10-16-ner-linked/.

Previous: 2026-10-16 (night, MISSION 2.5 — LIVE ASR) — **live
on-device dictation with pause/resume; EN+ES voice commands that
punctuate and control and NEVER transcribe as text (boundary-aware:
"periodontal", "comatose" pass through); medical vocabulary biasing —
all 50 procedure names + synonyms + 40 surgical terms wired into the
on-device request's contextualStrings (a hint, not a guarantee —
constraint stated in MedicalVocabulary); the dictated transcript feeds
the SAME pipeline input as typed text (one field, one
`AgentPipeline.run`).** New ASRChecks suite (11 checks) — registered
centrally by the supervisor per the parallel-merge protocol. Gate:
**251 checks, 0 failures** (240 + 11), run twice on the committed
tree plus 251/0 registered and 11/0 standalone; drilled ×3 (on-device
flag off → 1 red; URLSession in the ASR path → 1 red; commands-as-text
regression → 3 red) — restored green each time. Journal:
.agents/missions/2026-10-16-live-asr/.

Previous: 2026-10-16 (evening, MISSION 2.2 — ENDPOINT CLIENT: the
"AI" gets its transport) — **OpenAI-compatible chat client, consent
gate, content-free audit, and a Test Connection that drives the real
client, landed in SurgeonKit and wired through the existing provider
pane.** `Sources/SurgeonKit/EndpointClient.swift` speaks the exact
POST /v1/chat/completions wire shape (model, messages, temperature —
nothing else; NO streaming this mission) against any
standards-conformant local server, plus the GET /v1/models probe.
LOOPBACK-ONLY AT THE SEAM: every URL the client can form routes
through the existing `InferenceProvider.validatedEndpoint` (a new
`chatCompletionsURL` beside `modelsProbeURL`), the refusal sentence is
forwarded verbatim, and the session itself closes the two paths around
the seam — redirects are NEVER followed (a 3xx is its own honest
answer, one request on the wire) and the proxy dictionary is emptied
(a system proxy is a network path around the validated loopback
address). CONSENT GATE (the constitution's consent-gated model calls):
`ModelConsentStore` — pinned UserDefaults keys, injected defaults;
absent = refused (no socket, nothing composed), grant persists with
its recorded instant, withdrawal is immediate and total; the client
checks consent BEFORE the endpoint is even parsed. CONTENT-FREE AUDIT:
a new `modelCall` audit kind — every attempt (probe AND chat, success
AND failure) commits one entry carrying endpoint host:port, model id
(the probe carries the literal label `probe`), request/response byte
counts, and the outcome — labels and counts only; a call whose audit
entry cannot commit is REPORTED AS REFUSED, never as success, and
failed calls still audit their outcome (engine down = honest
`connection-refused` entry, zero response bytes). HONEST ERRORS:
connection refused, non-200 (code named), malformed body, and timeout
each a distinct sentence — refusals are sentences, never crashes.
PANE: the existing Settings pane's Test Connection now drives this
real client (the app layer performs no networking of its own —
source-pinned) and gains the consent decision (grant/withdraw, EN/ES
via eight new AppChrome keys; the client's core refusal sentences
render verbatim as data, the doctrine the probe URL already follows).
The operator's engine on 127.0.0.1:8080 is DOWN today, so the gate
proves the client against a CHECK-OWNED REAL mock loopback server
(real TCP on 127.0.0.1, ephemeral port, recording every request) spun
up inside the new **EndpointClientChecks** suite (12 checks): the wire
shape byte-for-byte; round-trip; an 11-host non-loopback battery
(LAN/internet/DNS tricks/look-alikes/IPv6 forms) refusing pre-flight
with the seam's own sentence while the live mock records ZERO
connections; redirects-never-followed + proxies-off (wire + source
pins); consent before any socket + persistence across store instances
+ withdrawal; the byte-level content-free proof reading the audit
FILE's raw bytes (exact wire-measured counts in, message content
provably absent); failed-call auditing; distinct error sentences; the
timeout bound; the pane source pins; and the 2.1 model seam STILL
EMPTY (no conformor — augmentation is 2.3; the 2.1 no-conformor scan
gained the endpoint suite in its allowlist, intent unchanged). Gate:
**252 checks, 0 failures** (240 + 12), run twice; drilled ×3 (seam
refusal disabled → 1 red; consent bypassed → 1 red; message content
leaked into the audit detail → 1 red) — restored green each time.
DEFERRED, stated plainly: the live Test Connection demo against the
operator's engine (it is down; the gate's mock is a real local server,
never a simulation of engine-up) — run it the day the engine is up.

Previous: 2026-10-15 (night, MISSION 2.1 — WAVE 2 OPENED: the agent
pipeline framework) — **typed pipeline steps, replay log, per-step
override, per-field provenance landed in SurgeonKit, wired into the
scribe flow.**
The four derivation stages of a note — dictation parse →
structured note → CPT suggestions → patient comms — are typed,
composable steps (`Sources/SurgeonKit/AgentPipeline.swift`: each step
declares input and output types, e.g. `PipelineStep<ParseStageInput,
ScribeParse>`) running through ONE entry point, `AgentPipeline
.run(input:overrides:)`. Every run records a REPLAY LOG — canonical
JSON step records (sorted keys, ISO-8601 UTC, SHA-256 digests over the
typed input/output bytes) plus the applied overrides plus the final
structured output — and `AgentPipeline.replay(_:)` re-runs the recorded
derivation and proves it byte-identical; the log itself is
deterministic (two runs of the same input, byte-identical — pinned,
including a caller-stamped override). The derivation is pure: no
clock, no randomness — override instants are caller-supplied data
replayed from stored values. OVERRIDES are first-class records —
stage, old value (VERIFIED against the step's actual output; a stale
record refuses), new value, who, when — recorded in the log, never
silent: every wrong override refuses loudly (stale old value, invented
CPT code, improvised laterality, identity fields, non-seam stages) and
changes nothing. Code approvals enter the derivation as the
codeSuggest override: an approval can never invent a code the core did
not suggest. PROVENANCE: every field of the structured note carries
`deterministic` vs `modelAssisted` (complete on every field, pinned
across all demo cases — all deterministic); the model-assist seam is
TYPED ONLY — `ModelAssistProvider` (deliberately empty; 2.2's endpoint
client conforms then) plus the `.modelAssisted` origin — with NO
conformor anywhere in the codebase (source-pinned), NO network in the
pipeline (source scan: no URLSession/socket/client constructs), and
the deterministic floor runs end-to-end with zero model over every
demo case. Comms still refuse uncovered procedures through the
pipeline — never a generic sheet. App wiring (minimal diff): ScribeModel
re-runs the pipeline on parse/edit/undo/language change — the scribe
flow's coding/note/output-blocker/comms all read the pipeline output
(undo/redo seeds the parse stage through a recorded `restoredParse`,
which replays byte-exactly; a stale-seed-after-undo bug was caught in
self-review and fixed — `beginReview` discards seeds); CommsView reads
the pipeline's comms stage and no longer calls PatientComms directly;
the comms language picker binds the model, re-running the derivation's
comms stage deterministically. New **AgentPipelineChecks** suite (12
checks): the single entry point + typed steps (app source-pinned);
replay byte-exactness; log-byte determinism + JSON round-trip
stability; override records (verbatim who/when/old/new, replayed
faithfully); approval override within suggestions; override refusals
surface; per-field provenance complete on every field; the model seam
typed but unused; deterministic floor end-to-end; the no-network scan;
comms refusal for uncovered procedures; restored-parse seeds replay
deterministically. Gate: **240 checks, 0 failures** (228 + 12), run
twice; drilled ×3 (runtime clock injected into the step records → 5
red; override recording removed → 2 red; disposition provenance
dropped → 2 red) — restored green each time. Stated boundary: the
pipeline output (log + provenance) lives in the run today — surfacing
it in the UI and persisting logs to disk are mission 2.2+ decisions;
the interactive replay demo is the human wave drill.

Previous: 2026-10-15 (later, WAVE 1 REVIEW residuals) — **both
residuals of the review fix closed.** (1) The store's recovery report
now carries STRUCTURED manifest facts — `manifestRebuilt`,
`healedCaseIDs`, `droppedIndexRowIDs` — populated by `loadUnlocked()`
and absorbed by the controller into the banner (localized lines:
index rebuilt / statuses healed / stale rows dropped), so a silent
manifest rebuild (one that quarantines nothing and replays no journal
entries) is no longer invisible; `recoveryFindings` includes them, and
load findings MERGE into the banner instead of being wiped by the
clean follow-up loads of the launch sequence (a latent clobber fixed
by the same change). (2) The duplicated quarantined-files line is
gone — the banner renders `recoveryLines` only; the render-once pin
counts the key's occurrences in the app layer (exactly one, in the
composer). New checks:
`CaseStoreChecks.testRecoveryReportCarriesStructuredManifestFacts`
(zero-byte manifest → rebuilt flagged; stale status → healed ids
named; phantom row → dropped ids named) and
`Wave1ReviewChecks.testRecoveryBannerRendersEachFactOnce`. Gate:
**228 checks, 0 failures** (226 + 2), run twice; drilled ×3 (manifest
facts ignored by the findings flag → red; duplicate line re-added →
red; store stops flagging the rebuild → red) — restored green each
time. Smoke launch clean.

Previous: 2026-10-15 (late, WAVE 1 REVIEW) — **all nine Wave-1 review
defects fixed, gated, and drilled.** (1, HIGH) G6 recovery is wired: the
cases controller runs the store's full `load()` on launch — the only
path that rebuilds a damaged manifest, quarantines tampered files, heals
statuses — and `search()` (the refresh path) now runs the SAME recovery
pipeline, so one damaged case file can never blank or refuse the list.
(2) Onboarding's language choice drives `ChromeLanguage` — the surgeon
finishes first launch onto the UI they chose. (3) Opening, creating, or
restoring a case over unsaved free-scribe dictation asks first
(`requestOpen`, the ⌘N protection extended). (4) Autosave performance:
the per-keystroke full-journal decrypt is gone — the journal tail is
cached per case behind an O(1) file-size probe (any foreign or torn
write changes the size and forces one full authenticated re-read), and
the journal is bounded CONTINUOUSLY (compaction to a 375 floor whenever
the 500 bound is crossed, amortized; not just on ⌘S) — a 1500-autosave
perf check now pins throughput and boundedness. (5) The rc2 tag was
renamed to `v1.0.0-rc2`, matching the rc1 convention STATUS documents.
(6) The ⌘N ambiguity with SwiftUI's system New Window item (which owns
⌘N in the .newItem placement) is resolved by REPLACING .newItem — New
Note owns ⌘N deterministically; multi-window remains served by the
knowledge/help/settings windows. (7) The case-row status tooltip and
every recovery line now render through the EN/ES table — the banner
composes localized structured facts. (8) Damaged journal entries are
SURFACED (`damagedEntryOrdinals` → the recovery banner), pinned by a
new store check. (9) A wrong-key session no longer reshapes the store:
load()/search() refuse with `.wrongKey`, byte-identical, nothing moved
— the old behavior moved every case file into quarantine with no path
back. Two live-caught bugs during the fix: an operator-precedence error
in manifest rebuild that quarantined the store's own furniture, and a
stale cache-after-compaction that re-triggered compaction per append.
Gate: **226 checks, 0 failures** (217 + 6 Wave1ReviewChecks + 3 store
checks, one rewritten), run twice; drilled ×4 (G6 unwired → red;
wrongKey removed → red; open guard removed → red; per-append full read
→ red) — restored green each time. Smoke launch clean. Not run: the
GUI ⌘N walk (System Events unauthorized in this environment — the
structural replace is pinned by check instead).

Previous: 2026-10-15 (night, WAVE 1 CLOSED) — **`1.0.0-rc2` stamped,
committed, and tagged `v1.0.0-rc2` (local; no remote).** VERSION →
`1.0.0-rc2`; dist re-packaged with make-app.sh under the operator
ceiling and verified: `CFBundleShortVersionString` = `CFBundleVersion` =
`1.0.0-rc2`, `lipo -info` = x86_64 + arm64, ad-hoc signed, INSTALL.txt
regenerated. CHANGELOG.md carries the wave's user-visible outcomes
(workspace/menus/shortcuts sheet; encrypted case lifecycle with G6
crash recovery; kill -9-safe autosave + versioned history + undo/redo;
full live EN/ES chrome with dynamic type, dark mode, and VoiceOver
pins; 179 → 217 checks). Gate re-run on the stamped bundle: **217
checks, 0 failures**. Wave 1 = missions 1.1–1.4 (commits `6320ab0`,
`4c4319d`, `81db48a`, `46ebd80`) plus this stamp. Next per the plan:
Wave 2 — Agent Core → `1.0.0-rc3`.

Previous: 2026-10-15 (night, mission 1.4 — wave 1 complete) — **Chrome
parity landed: dynamic type, dark mode, VoiceOver, full EN/ES chrome —
killing the "language choice ignored" finding.** The entire UI now
follows one live language choice: App menu ▸ Language (English/Español)
switches sidebar, menus, scribe flow (dictate/review/output), cases
surface and every sheet, knowledge, help, patient-comms chrome,
settings, and all dialogs IMMEDIATELY (ChromeLanguage controller,
reactive, persisted through the same FirstLaunchStore key onboarding
wrote — a relaunch comes back in the same language). Every user-facing
string lives in one keyed table (`AppChrome`, SurgeonKit, ~160 keys,
EN/ES) under the same parity audit as onboarding/comms/help (per-key
non-empty, punctuation-class parity, ES-not-English scan) plus verbatim
spot pins; WorkspaceChrome (sections/shortcuts) was already tabled and
now renders in the live language everywhere (sidebar included). A new
source-scan check refuses any bare string literal in a user-facing
SwiftUI position (Text/Button/Label/TextField/Toggle/Picker/Menu/
Section with a letter-start literal; universal exceptions: OK, native
language names, the product name) — a string pasted outside the table
is a string that drifts, and now it fails the gate. Dynamic type: only
semantic font styles (scan pins no `.system(size:)`/`Font.custom`).
Dark mode: only semantic colors (scan pins no Color.black/RGB
paints/white backgrounds). VoiceOver: every action-first control must
self-describe (text label, accessibilityLabel, or help within reach —
scan-pinned); the step indicator's accessibility sentence and the
shortcuts sheet's row labels render in the live language. Stated
boundary, honestly: engine refusal messages are the deterministic
core's check-pinned clinical vocabulary and remain English — chrome is
bilingual, core logic output is not chrome (translating the engine's
refusals is a core decision for a later mission, with its own checks).
Provider-pane probe results now localize their sentences while the URL
stays verbatim data. New **ChromeParityChecks** suite (7 checks): table
parity + determinism; no bare literals (the drift gate); the live
switch (persisted round-trip on a real defaults suite + source pins on
the menu, the controller, the environment injection, and the sidebar's
live-language titles); dynamic type; dark mode; VoiceOver describability;
verbatim spot pins. Gate: **217 checks, 0 failures** (210 + 7), run
twice; drilled ×3 (ES string emptied → 2 red; bare literal added to a
view → red; Language menu unwired → 2 red) — restored green each time.
Smoke launch: no crash. Not run: the interactive click-through of
switching language in the GUI (the wiring is source-pinned and the
table is parity-gated; the human demo is the wave drill). G5/G6: no
model calls or store changes in this mission — both gates re-ran green
as part of the full suite.

Previous: 2026-10-15 (night, mission 1.3) — **Draft safety landed:
autosave, crash recovery, versioned note history, undo/redo.** The exit
demo — kill -9 mid-dictation, relaunch loses nothing — is now the
store's architecture, not a hope: every save (created, autosave, manual,
restore, sign) appends one self-contained AES-GCM-sealed snapshot to a
per-case version journal (`<uuid>.history`, length-framed records,
fsync'd before the call returns — a change the UI showed is durable
before the next one begins, NO debounce). The case record carries the
sequence it has applied; recovery is a sequence rule, never a guess:
the journal's newest COMPLETE entry wins over a stale record,
deterministically, idempotently. A kill mid-append leaves one torn
trailing frame — dropped, reported (`tornTailDropped`), and discarded
at the complete boundary so the stream continues (both recovery paths
clear it; a drill proved appends bury themselves without that fix).
Autosave fires on every scribe change into the bound draft (store-side
unchanged no-op; frozen cases refuse — the signature is not editable),
plus a will-terminate flush for polite quits. Version history: every
case carries its full timeline (why-labeled: created/autosave/manual/
restore/sign); the History… sheet lists metadata (sequence, time, why,
characters — no content), previews any version byte-exact, and Restore
APPENDS a .restore version — restoring never destroys; frozen cases
refuse. Journals are bounded (compaction to the newest 500 on manual
save). Undo/redo: `ScribeHistory` (SurgeonKit, check-gated) holds the
fork rule (a new change truncates the redo tail) and oldest-first
capacity eviction; the app bridges it onto macOS's UndoManager
(register-while-undoing = the redo), so structural changes — review
edits, code approvals, version restores — ride the same ⌘Z/⌘⇧Z and
Edit menu as text editing; ⌘Z/⌘⇧Z are cataloged (system rows) and the
help topic teaches them. Two crash-era bugs found and fixed by the
checks themselves: journal appends crashed on first write (missing
file) and a torn frame's garbage length trapped Data's range check
(validated before indexing now). New **DraftSafetyChecks** suite (11
checks): per-change durability across a fresh store instance; the
kill-9-mid-append torn tail (dropped + reported + stream continues,
including append-without-recovery); the sequence rule over a stale
record (plus idempotence); timeline labels/sizes/content byte-exact;
restore appends and keeps the replaced content; bounded compaction;
autosave freeze/no-op semantics; journal bytes encrypted no-PHI;
undo/redo fork rule; capacity eviction + determinism; the app-layer
UndoManager bridge source-pinned. Gate: **210 checks, 0 failures**
(199 + 11), run twice; drilled ×3 (torn-tail discard removed → red;
sequence rule removed → red; fork rule removed → red) — restored green
each time. Smoke launch: no crash. G5: still no model calls in this
mission (Wave 2 brings the endpoint); nothing to gate. Not run: the
live kill -9 GUI walkthrough (the check suite replays its exact crash
windows against real sealed bytes on disk).

Previous: 2026-10-15 (night, mission 1.2) — **Case & session
management landed: the encrypted local case store, lifecycle, search,
templates, no-PHI keys — G6 in full.** `CaseStore` (SurgeonKit): every
case's content — title, dictation, approved codes, signed note — lives
only inside AES-GCM seals; the one plaintext file (manifest.json)
carries only UUIDs, statuses, and timestamps from a pinned vocabulary;
filenames are random UUIDs. The key is a 256-bit symmetric key born in
the macOS Keychain (`CaseStoreKeychain`, app layer) — checks inject
their own keys, and if the Keychain refuses, the store refuses (no
plaintext-key fallback, ever; the Cases surface shows the refusal
instead of a store that cannot protect PHI). Lifecycle is one way —
draft → signed → archived — and signing demands the deterministic core
be willing to build the note from the dictation (refusals forward
verbatim), a named surgeon, and freezes the record behind a SHA-256
content hash over dictation + rendered note + approved codes; signed
and archived cases refuse edits. Crash-mid-write recovery (G6): every
write atomic; the manifest is REBUILDABLE from the self-describing
encrypted case files, so a torn tmp file, truncated/zeroed/missing
manifest, or a manifest case-file mismatch costs no case — damage is
quarantined (moved, never deleted) and reported on screen (recovery
banner) and in `lastRecoveryReport`; a tampered or wrong-key case is
quarantined byte-exact while every other case stays intact and the
store stays usable; a future-schema manifest refuses loudly. Search
decrypts in memory across title/dictation/signed note and writes
nothing (the gate byte-compares the directory to prove there is no
plaintext index). Templates: 3 built-ins (blank, structured field
skeleton, synthetic Dr. Synth demo) + practice-custom templates stored
encrypted like cases; built-ins refuse mutation. Session: the open
case's id persists in the manifest and rebinds on relaunch (drafts
only — frozen cases never reopen into an editable scribe). App
surface: Cases is now the sidebar's front door (⌘1; scribe/knowledge/
help shift to ⌘2-4 — a deliberate catalog reorder the 1.1 check
forced), with New Case… ⌘⇧N (template picker seeds the dictation),
Save Draft ⌘S (bound-case save), Sign… / Archive / read-only View
sheets, a search field, and the recovery banner. Sheet-local
Return/Esc bindings are cataloged as the pattern they are. New
**CaseStoreChecks** suite (12 checks) — lifecycle one-way + freeze,
signing preconditions, cross-instance round-trip, encrypted-at-rest,
no-PHI keys/filenames/manifest, crash recovery (torn tmp, truncated/
zeroed/missing manifest), tamper quarantine + wrong-key refusal
(bytes untouched), search-writes-nothing, template CRUD + encryption,
session persistence, future-schema refusal. Gate: **199 checks, 0
failures** (187 + 12), run twice; drilled live ×3 (encryption
disabled → 8 red; recovery made a silent reset → red; signed-case
freeze removed → red) — restored green each time. Smoke-launched the
built app: no crash, `cases/` created, Keychain item created (the
live chain works). Not run: the interactive create→sign→archive
walkthrough in the GUI (human demo step; every path it exercises is
check-pinned). Known surface: the app's own chrome (Cases view
labels) is English — mission 1.4 sweeps EN/ES chrome.

Previous: 2026-10-15 (night, latest) — **Mission 1.1 (app scaffold)
landed: full menu suite, sidebar navigation, multi-window surface, state
restoration, shortcuts sheet.** The workspace window is now a
NavigationSplitView whose sidebar renders one check-gated catalog
(`WorkspaceSection`: Scribe ⌘1 · Knowledge ⌘2 · Help ⌘3 — the order IS the
⌘-number contract). The menu suite drives the whole app: File (New Note
⌘N, Load Demo ▸ all five synthetic cases + classic sample, Export ▸
.txt/PDF ⌘E, Patient Sheet…), Edit (Copy Note ⌘⇧C), Note (Continue ⌘⏎,
Back ⌘←), View (Toggle Sidebar ⌘\, the three sections), Window (Knowledge
Base ⌘K), Help (Help ⌘?, Keyboard Shortcuts ⌘/). The export/copy actions
were hoisted from OutputView into one shared `NoteExporter` so the menu
item and the on-screen button run the SAME audited sequence (prepare →
write → commit; teaching-release doctrine intact). Every keyboard
shortcut in the product is declared in one check-gated catalog
(`WorkspaceShortcutCatalog`, EN/ES) with its exact SwiftUI binding
signature — the new gate check reads the app layer's sources and proves
every cataloged binding exists and every binding that exists is
cataloged, so the ⌘/ sheet, the help topic, and the menus cannot
disagree about a single key. State restoration: selected section +
sidebar visibility persist through `WorkspaceStateStore` (atomic JSON,
schema-keyed, Application Support) — corrupt or future-schema files
REFUSE to restore (alert shown, deterministic initial state), unknown
section ids normalize; the snapshot is pinned to exactly three keys and
carries no PHI (drill-proven). Window-scene ids pinned as constants
(`WorkspaceWindowID`). Two pre-existing shortcut collisions the new gate
surfaced were fixed: onboarding's Next no longer duplicates ⌘→ (Return
now advances the sheet), and ⌘K/⌘E/⌘⏎ each live in exactly one place.
New **WorkspaceChecks** suite (8 checks): section catalog order/numbering
+ EN/ES parity; catalog completeness/uniqueness/localization + pinned
surface; source-level binding pin (two-way); shortcuts help topic
matches the catalog; state round-trip across store instances; corrupt /
wrong-schema / stray-section refusal semantics; no-PHI + exact-schema
persistence; sidebar-and-windows driven by the core catalogs. Gate:
**187 checks, 0 failures** (179 + 8), run twice; drilled live ×3
(⌘2 binding removed → red; store made to guess on corrupt bytes → 2
red; PHI string leaked into the snapshot → red) — restored green each
time. Smoke-launched the built app: no launch crash. G5/G6: this
mission adds no model calls and no case store — those gates land with
missions 2.2 / 1.2 / 1.3; this mission's share of the local-only
doctrine is the no-PHI snapshot invariant, drill-proven. Not run: the
interactive menu-driving walkthrough (a human demo step — the surfaces
are code-pinned, not driven headless here).

Previous: 2026-10-15 (night) — **1.0.0-rc1 assembled, committed,
and tagged `v1.0.0-rc1` (local only; the repo has no remote).** VERSION →
`1.0.0-rc1`; `make-app.sh` now accepts pre-release versions (the 0.3.0-era
rule refused `-rc1` — exactly the regression the new check pins) and
builds the universal bundle under the operator ceiling (`--jobs 2` under
`nice`). New **ReleaseChecks** suite (4 checks): VERSION must satisfy
make-app.sh's own validation rule; the dist bundle's Info.plist must be
stamped with the current VERSION; the shipped binary must stay universal
(lipo-verified); INSTALL.txt must keep the ad-hoc + `xattr -cr` posture.
Gate: **179 checks, 0 failures** (175 + 4), run twice — once pre-release
(0.3.0 dist) and once on the final stamped bundle. dist/ verified at
assembly: `lipo -info` = x86_64 + arm64, CFBundleShortVersionString =
CFBundleVersion = `1.0.0-rc1`, `codesign -dv` = adhoc and
`codesign --verify --deep --strict` OK, Resources/LICENSE-NOTICE.txt
present, INSTALL.txt regenerated by the script. `CHANGELOG.md` and
`RELEASE-NOTES-1.0.0-rc1.md` written (user-visible outcomes; known
limitations stated: trial-equivalent licensing, EULA in legal review,
no notarization until Developer ID, NER model behind the seam).

Previous: 2026-10-15 (night) — **release-gate mission: 10 confirmed
audit findings fixed, gated, and drilled.** The shipped surface now tells
the truth its own docs state: (1) the inference endpoint validates
LOOPBACK-ONLY — every cloud/LAN/look-alike host is refused at the same
seam all reads/writes/probes go through, so "no cloud service can be
configured" is enforced, not just claimed (127.evil.com can no longer
wear the badge either); (2) a bare sentence-initial patient surname
("Vargas tolerated…") is flagged as a review candidate instead of
passing through clean, and grade C/D teaching copies cannot be exported
or copied without explicitly acknowledging the residual review-candidate
count (the doctrine made literal: "acknowledged, never ignored"); (3) the
audit store takes an inter-process flock around every load→append→anchor
(two `open -n` instances can no longer interleave the chain into a
brick) and the crash window between the entry fsync and the anchor
rewrite has an operator-initiated, verified, history-preserving repair
(re-anchor FORWARD only; truncation/lying anchors still refuse); (4) the
`exportPerformed` entry commits only AFTER the file write succeeded, so a
failed save is never recorded as a performed export; (5) patient-sheet
exports and clipboard copies write their own audit kinds — trail coverage
now matches what the docs claim; (6) ⌘N asks before destroying unsaved
dictation/parse/approvals; (7) the demo script states the engine's grades
(all five cases grade D with review candidates) instead of claiming
"fully de-identified"; (8) the bundle is UNIVERSAL (arm64+x86_64, built
on this Intel Mac — no Rosetta requirement on Apple Silicon) and carries
LICENSE-NOTICE.txt (Contents/Resources + repo root): commercial terms
state, full EULA still pending legal review per ADR-002/E8.1. Gate:
**175 checks, 0 failures** (+9 new, 1 extended; two NER fixtures moved to
a name-shape the rules still don't own — the first word of a bare
multiword name, since sentence-initial surnames are now rules-flagged).
Drilled live ×5: loopback refusal disabled → 2 red; recovery strictness
weakened → red; sentence-initial branch disabled → 2 red; prepared-entry
chaining broken → red; exclusive lock downgraded to shared → concurrency
check red. Restored green each time. All builds `-j2` under `nice`.

Previous: 2026-10-15 (evening) — ONNX NER v1 landed behind the seam at
166/0 (ADR-004; MedKitNER module, operator-owned hash-pinned OpenMed
artifact, tokenizer with byte-exact offsets, `process(augmenting:)`
byte-parity, primary path NOT switched — see below).

Previous: 2026-10-15 (later) — enterprise polish landed at 155/0 (docs
suite, EN/ES parity audit behind the gate, Help window, VoiceOver +
keyboard surface, PDF export in Output, demo kit, PerfChecks budgets).

## Current state (2026-10-15)
- **main: 217 checks, 0 failures** (was 210; +7 ChromeParityChecks) —
  mission 1.4 (chrome parity) landed; **wave 1 complete** (1.1 scaffold,
  1.2 cases, 1.3 draft safety, 1.4 parity)
- App scaffold (1.1): sidebar workspace (catalog-driven), full menu
  suite, shared NoteExporter for menu + button paths, state restoration
  (refuse-don't-guess), shortcuts sheet (⌘/) generated from the
  check-gated keyboard catalog
- Case store (1.2): AES-GCM-encrypted local store (Keychain-held key),
  one-way lifecycle draft → signed → archived behind the core's
  willingness to build, SHA-256 content hashes, crash-mid-write
  recovery with quarantine (G6), no-PHI keys, in-memory search, 3
  built-in + encrypted custom templates, session binding across
  restart
- Release-gate mission landed: loopback-only endpoint validation,
  sentence-initial surname flagging + grade-C/D release acknowledgment,
  audit inter-process lock + interrupted-append recovery (history
  preserved), write-then-commit export auditing, audit coverage for
  patient sheets and copies, ⌘N confirmation, demo-script truth,
  universal bundle + LICENSE-NOTICE
- **ONNX NER v1 behind the seam** (ADR-004): MedKitNER module, model
  artifact operator-owned + hash-pinned, app untouched (rules-only),
  `DeIdentifier.process(augmenting:)` parity-preserving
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

## Shipped and merged (main = 179 checks, 0 failures)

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
| (this line) 2026-10-15 | ONNX NER v1 behind the seam (ADR-004): MedKitNER module (ONNX Runtime 1.20.1 exact-pinned, the repo's first external dependency), in-repo Bert WordPiece tokenizer with original-text offsets, fail-closed label mapping, operator-owned hash-pinned OpenMed artifact, NERModelChecks suite, `process(augmenting:)` byte-parity overload. Primary path NOT switched. 166 checks |
| (this line) 2026-10-15 | Release-gate mission: loopback-only endpoints enforced at the validation seam; sentence-initial surname review candidates + grade-C/D release acknowledgment gate; audit store inter-process flock + verified interrupted-append recovery (history preserved); export audit commits after the file write; patient-sheet/copy audit kinds; ⌘N confirmation; demo-script grade truth; universal (arm64+x86_64) bundle + LICENSE-NOTICE. 175 checks |
| (this line) 2026-10-15 | **1.0.0-rc1**: VERSION bumped, make-app.sh pre-release + operator-ceiling fixes, ReleaseChecks suite (4), dist re-stamped and re-verified, CHANGELOG.md + RELEASE-NOTES-1.0.0-rc1.md, tagged `v1.0.0-rc1` (local). 179 checks |
| (this line) 2026-10-15 | **Mission 1.1 — app scaffold**: catalog-driven sidebar workspace (Scribe ⌘1/Knowledge ⌘2/Help ⌘3), full menu suite (File/Note/View/Window/Help + Edit's Copy Note ⌘⇧C), multi-window surface with pinned scene ids, state restoration (atomic schema-keyed store; corrupt/future-schema refuses, stray ids normalize; no-PHI pinned + drilled), shortcuts sheet ⌘/ generated from the one keyboard catalog, NoteExporter hoist (menu + Output buttons run one audited sequence), two pre-existing shortcut collisions fixed, WorkspaceChecks suite (8). 187 checks |
| (this line) 2026-10-15 | **Mission 1.2 — case & session management**: `CaseStore` (AES-GCM per case, Keychain-held key, no plaintext-key fallback), one-way lifecycle with deterministic-core-gated signing + SHA-256 freeze, crash-mid-write recovery with byte-exact quarantine (G6), no-PHI keys (UUID filenames, pinned manifest vocabulary), in-memory search that writes nothing, built-in + encrypted custom templates, session binding across restart; Cases sidebar section (⌘1) with New Case ⌘⇧N / Save Draft ⌘S / Sign / Archive / View, recovery banner; CaseStoreChecks suite (12). 199 checks |
| (this line) 2026-10-15 | **Mission 1.3 — draft safety**: fsync'd per-change autosave into a per-case encrypted version journal (kill -9 mid-dictation loses nothing acknowledged), sequence-rule recovery (idempotent, torn tails dropped + reported + cleared so the stream continues), versioned note history with the History… sheet (restore appends, never destroys; frozen refuse), bounded journals (500, compacted on manual save), `ScribeHistory` undo/redo (fork rule, oldest-first eviction) bridged onto macOS UndoManager (⌘Z/⌘⇧Z structural + native text undo); DraftSafetyChecks suite (11). 210 checks |
| (this line) 2026-10-15 | **Mission 1.4 — chrome parity (wave 1 complete)**: `AppChrome` EN/ES table (~160 keys, parity-audited + spot-pinned), live language switch (App ▸ Language; ChromeLanguage controller, persisted, entire UI follows immediately), no-bare-literals drift gate on the app sources, dynamic type (semantic fonts only, pinned), dark mode (semantic colors only, pinned), VoiceOver describability (every action-first control self-describes, pinned); provider probe sentences localized; ChromeParityChecks suite (7). 217 checks |

## What the product does today

Surgeon opens **Kestrel Surgical.app**, dictates (on-device speech only) or
types → procedure recognized (50) → structured op note that refuses rather
than guesses → CPT suggestions with modifiers, refusals where a human must
decide → teaching copy (de-identified, risk-graded; grade C/D releases ask
for acknowledgment of the residual review candidates) → patient instruction
sheet and consent explainer in English or Spanish → export .txt or PDF with
audit footer; every export and clipboard copy lands in the on-disk
hash-chained audit trail (entries commit only after the file write
succeeds). Knowledge base (⌘K) answers with verbatim citations or abstains.
Help (⌘?) in both languages. Five synthetic demo cases ship in the app (Load
Demo…). Nothing ever leaves the Mac — enforced at the validation seam: the
only configurable endpoint is loopback, and every other host is refused.

## Remaining to 1.0 final (rc1 is assembled and tagged; these gate the final)

1. ~~Knowledge-base UI wiring~~ — landed 2026-10-15
2. ~~Audit-log persistence~~ — landed 2026-10-15
3. ~~Enterprise polish (docs/UI/perf/demo)~~ — landed 2026-10-15
4. ~~ONNX NER v1~~ — **landed behind the seam 2026-10-15 (ADR-004)**;
   remaining before any primary-path switch: a G2-hard corpus on which
   "beats the rule engine on recall" is even computable (the shipped
   engine already holds 1.000 on the current corpus), then the switch
   decision per inference-plan §4
5. Verification pass v1 — consumes the configured provider endpoint
   (docs/inference-plan.md §3); the pane and its validation are in, the
   pass itself is Sprint 4+ work
6. ~~License surface in the app~~ — **landed 2026-10-16 (mission 4.3): EULA
   flow, dual-key license import, entitlement surface**
7. Notarized installer — **blocked on Developer ID, an operator purchase, not code**
8. Pilot onboarding with a design partner (one-pager + unattended demo
   script are ready; needs the partner)
9. ~~1.0.0-rc1 assembly~~ — **landed 2026-10-15: tagged `v1.0.0-rc1`
   locally, dist verified, CHANGELOG + release notes written**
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

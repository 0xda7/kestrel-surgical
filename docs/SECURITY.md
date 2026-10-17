# Kestrel Surgical — Security & Privacy

*The architecture statements here are check-gated claims: `swift run surgeon-checks` fails if any of them regresses. Last verified 2026-10-16.*

## Local-only, by construction

- The deterministic core (`SurgeonKit`) is Foundation/CryptoKit only — no network capability exists in it. The op-note pipeline (parse → build → code → de-identify → export) never calls a model, never reads a clock for content, never touches the network.
- The app has exactly **two network surfaces** (both in Settings, both operator-facing):
  1. **The inference seam** — the Settings ▸ Inference Test Connection probe and consent-gated model calls. The endpoint defaults to a loopback address, invalid stored values fail safe to the default, and **validation refuses every non-loopback host** — cloud, LAN, and 127-prefixed look-alikes (`127.evil.com`) alike — so no address that is not this Mac can even be saved. Every model call additionally requires consent granted in the pane and commits a content-free `modelCall` audit entry (endpoint, model, byte counts — never content). Nothing in the product depends on the probe's outcome.
  2. **Model-artifact downloads** — Settings ▸ Models, operator-initiated only (the Download button). Fetches pull from the pinned catalog hosts (huggingface.co) over https, send no request body and nothing about any patient, and verify every byte against the catalog's pinned SHA-256 before install — a compromised CDN or redirect target can serve bytes, but the digest pin refuses them. Each download commits a `modelDownload` audit entry (host, bytes, digest, outcome).

  This **artifact-download egress** is stated beside the loopback claim so the claim is never read as "no bytes ever leave this Mac": model *files* cross the network when the operator asks for them; patient data never does. (Release publishing itself is operator tooling outside the app — `tools/publish-release.sh`.)
- Dictation is on-device only: the speech request sets `requiresOnDeviceRecognition` unconditionally and there is no server fallback anywhere in the code. No microphone → refusal → typing.
- No telemetry, no analytics, no crash reporting, no auto-update phone-home. Nothing is sent anywhere.

### Known accepted residuals (wave-2 report, reviewed 2026-10-16)

Three LOW findings were reviewed and **accepted rather than fixed** — recorded
here so the acceptance is durable, not buried in a mission journal:

- **F6 — model bytes inside our own discard notices.** When the endpoint proposes a malformed entry, the field name (capped at 40 characters) or an invalid laterality value (bounded by the 2,000-character payload cap, with control/bidi/zero-width scalars refused upstream) is interpolated into the refusal sentence on the review surface. Accepted: display-only, length-bounded, scalar-filtered, and reachable only from an endpoint the operator configured on this Mac.
- **F7 — consent withdrawal cannot stop an in-flight call.** Consent is checked before every attempt; a call already running when consent is withdrawn completes (bounded by the 10-second chat budget), is audited, and every later attempt refuses. Accepted: the exposure window is one call, and the seam fails closed afterwards.
- **F11 — loopback parser edge forms.** Integer-IP forms (`2130706433`, `0x7f000001`), short octet forms (`127.1`), `0.0.0.0`, and `localhost.` are refused; leading-zero octets (`127.000.000.001`) and userinfo (`user@127.0.0.1`) are accepted because every address they can reach is loopback. The full battery is pinned in the gate (`BurnDownChecks`), so the strict-allow posture is proven, not incidental.

## PHI handling

The dictation contains identifiers; the products of the app are engineered so identifiers never leave the machine and never reach artifacts unchanged:

- **Teaching copy** scrubs the dictation through the surrogate de-identifier before it is ever shown, and ships the redaction report beside it. Release is gated by the risk grade: a grade C/D copy cannot be exported or copied without explicitly acknowledging the residual review-candidate count (`testTeachingReleaseGateDemandsAcknowledgement`), and a bare sentence-initial patient surname ("Vargas tolerated…") is flagged as a review candidate rather than passed through (`testSentenceInitialSurnameIsAReviewCandidate`).
- **Exports (.txt, PDF)** carry the de-identification report as an audit footer; the PDF repeats the audit line on every page.
- **The audit log stores counts and labels only** (procedures, codes, de-ID classes) — PHI-free bytes, pinned by check (`testAuditStorePersistsPHIFreeBytesForRealExports`).
- **Fixtures and demo data are synthetic by construction**: the fictional Dr. Synth universe, the 555-01xx phone block, 900-90 SSN surrogates, reserved-style lot numbers. No real patient data exists in the repo, the checks, or the demo kit — enforced by the fixture corpus checks and the demo-case checks.

### Safe Harbor classes detected (18)

`ssn · phone · fax · email · ip · url · mrn · date · deviceSerial · zip · age (≥90) · personName · npi · streetAddress · patientID · nationalID (DNI/NIE/NSS, check-letter validated) · licenseNumber · reviewCandidate`

Five redaction modes: mask (labeled brackets), redact (fixed-width blocks), hash (stable per entity), dateShift (one offset per document, ≤30 days), and surrogate (deterministic fakes in reserved fictional ranges — 555-01xx phones, the 900-90 SSN block, example.com mail, RFC1918 addresses).

Evaluated: recall 1.000 over covered classes on the G2 corpus, zero residual leaks in mask mode (`testCoveredClassRecallIsPerfectByConstruction`, `testResidualLeaksAreZeroInMaskMode`). Release-risk grades A–D are deterministic.

## The refusal doctrine

Wherever the deterministic core is not certain, it refuses with a reason instead of guessing: ambiguous laterality parses to nil (wrong-site prevention), unrecognized procedures never map to the nearest match, dictated number-words are not trusted as quantities, component-coded procedures produce coding refusals, and the knowledge base abstains when the corpus cannot support an answer with citations (dosage questions always abstain — G4 harness, 70 answerable / 30 unanswerable, hallucination rate 0). A refusal always names the fix and where to make it.

## The audit chain

Every path data leaves the app writes an entry to a hash-chained log on disk (`~/Library/Application Support/Kestrel Surgical/audit/`): `entries.jsonl` (append-only) plus `anchor.json` (entry count + head hash, written atomically after a fsynced entry write). The exit inventory is itself check-gated — every row below is proven by a check that drives the real path and reads the trail afterwards, and the vocabulary is pinned so a new exit kind that is not inventoried, driven, and documented fails the gate (`testExitVocabularyIsCompleteAndStable`, `testEveryAuditKindIsClassifiedWithAnExistingPin`, `testSecurityDocNamesEveryExitKind`):

| Exit | Entry kind(s) | Pinned by |
|---|---|---|
| Note export .txt / PDF | `exportPerformed` | `testNoteFileExportsTxtAndPDFAreAuditedEndToEnd`, `testExportAuditEntryPreparesThenCommitsAfterWrite` |
| Claim bundle (.txt) | `claimBundleExported` | `testClaimBundleExportIsAuditedEndToEnd`, `testClaimExportAuditedWriteThenCommit` |
| Patient sheet (.txt + pasteboard copy) | `patientSheetExported`, `noteCopied` | `testPatientSheetFileAndCopyExitsAreAuditedEndToEnd` |
| Compliance bundle | `exportPerformed` | `testComplianceBundleExportIsInTheExitInventory`, `testComplianceExportIsAuditedThroughTheWriteThenCommitDoctrine` |
| Clipboard copies (note / teaching copy) | `noteCopied`, `teachingCopyExported` | `testClipboardExitsCommitAfterTheCopyInTheApp`, `testAuditEventVocabularyCoversCopiesAndPatientSheets` |
| Backup / restored backup | `storeBackedUp`, `storeRestored` | `testBackupAndRestoreExitsAreAuditedEndToEnd`, `testBackupRoundTripsThroughRestoreOnARealStore` |
| Loopback model traffic / artifact downloads | `modelCall`, `modelDownload` | `testEveryCallCommitsAContentFreeAuditEntry`, `testDownloadAuditIsContentFree` |
| Secure wipes / retention | `caseSecureWiped`, `storeSecureWiped`, `retentionApplied` | `testWipeCaseRemovesFilesJournalAndManifestRow`, `testWholeStoreSecureWipeRemovesEverythingButTheLock`, `testRetentionExplicitEnableUsesManifestFactsOnly` |
| Photo capture (per-case custody) | `photosCaptured` | `testPhotoCustodyNeverTouchesTheAuditTrail` |
| Pre-op packet writes (assemble / sign) + post-op touchpoint attestation | `packetAssembled`, `packetSigned`, `touchpointAttested` (signed-packet export rides `exportPerformed` with an `artifact=preOpPacket` label) | `testPacketWritesAreAuditedContentFreeThroughTheRealStore`, `testTouchpointAttestationWritesOneContentFreeAuditEntry` |
| Dose-check recording | `doseChecked` | `testDoseCheckRecordingIsContentFree` |
| Device registry records / recall query | `deviceRecorded`, `recallQuery` | `testDeviceRecordedAuditEntryIsContentFreeAndChainVerifies`, `testRecallQueryByLotSubstringReturnsExactMatchAndIsAudited` |
Entry details are counts and labels only, never note prose, never patient data — judged across every exit family at once, so a new exit kind inherits the discipline automatically (`testEveryExitDetailIsContentFreeLabelsAndCountsOnly`, `testAuditStorePersistsPHIFreeBytesForRealExports`). File exports commit their entry only **after** the bytes landed, so a failed write is never recorded as a performed export (`testExportAuditEntryPreparesThenCommitsAfterWrite`).

Properties (each drill-verified by a check that breaks it on purpose):

- Any **edit** to a stored entry breaks the chain → load refuses with the exact entry index (`testAuditStoreTamperDrillOnDiskEditIsDetected`).
- **Tail truncation** — a valid prefix of the chain, which hashes alone cannot see — is caught by the anchor: count/head mismatch (`testAuditStoreDetectsTailTruncationViaAnchor`).
- A **deleted entries file** with an anchor present refuses, and entries without an anchor refuse too — never recreated, never silently reset (`testAuditStoreMissingFilesAreFreshNeverSilentReset`).
- The store **refuses to extend** a log whose chain or anchor it cannot prove; the export still completes — the note is never hostage to the trail, and the refusal surfaces as a notice (`testAuditStoreRefusesToExtendBrokenOrUnchainedLogs`).
- One-sided edits, torn lines, and foreign anchor formats each refuse with their specific finding (`testAuditStoreRefusesCorruptAndTornLines`).
- **Concurrent instances serialize**: every load→append→anchor sequence holds an inter-process `flock` over the store (`audit.lock`), so two copies of the app (`open -n`) cannot interleave entry lines into a permanent chain break (`testAuditStoreSerializesConcurrentWriters`).
- **Interrupted append recovers without losing history**: the crash window between the fsynced entry write and the anchor rewrite leaves entries ahead of the anchor; load still refuses — load never repairs (`testRepairAcceptsEveryInterruptedAppendDepthPreservingBytes`) — but the app diagnoses exactly that shape and offers an operator-initiated repair that re-anchors **forward** to the verified tail, every stored entry surviving byte-for-byte, at every append depth the crash window can actually produce (`testAuditStoreRecoversInterruptedAppendPreservingHistory`, `testRepairAcceptsEveryInterruptedAppendDepthPreservingBytes`).
- **The repair refuses everything else — no repair-shaped hole**: a deterministic fuzz drives edits, mid-byte truncations, torn tails, deleted or injected lines, foreign and graft entries, anchor count drift both ways, lying heads, corrupt and foreign anchors, and one-sided deletions past the store; every one refuses with both files left byte-identical, and acceptance happens only when an independently re-proved predicate says the tail is the store's own write-ahead (`testRepairRefusesEveryFuzzedDamageShapeAndNeverMutates`). A chaining extension whose anchor head names its count is indistinguishable from the store's own write-ahead and is recovered — the anchor pins shape, not secrecy (below).
- **Repair is operator-initiated, never automatic**: no kit source outside the store names it, the app holds exactly one call site inside the explicit repair action, and load/append paths never invoke it (`testRepairIsOperatorInitiatedOnlyNeverAutomatic`).
- **The doc claims map to pins 1:1**: every claim here names its check, every named check exists, and every exit kind is named — drift in either direction fails the gate (`testSecurityDocClaimsEachNameAnExistingPin`, `testSecurityDocNamesEveryExitKind`).

The anchor pins shape, not secrecy: anyone with write access to the directory can rewrite both files together. The chain's guarantee is tamper-**evidence** for accidental damage and unilateral edits, backed by Time Machine/backup for tamper-resistance — documented honestly rather than oversold.

## Licenses fail open

License validation is offline Ed25519 over a two-line file. Invalid, malformed, expired, or absent licenses degrade to trial — clinical work is never blocked by a licensing fault (E8/S8.2). The validator is check-gated including the tampered-claims case. The app-side surface (Settings ▸ License: import, entitlement, fail-open-to-trial) landed with mission 4.3 and is check-pinned.

## What this product is not

- Not a medical device: advisory drafting plus deterministic structuring; the surgeon reviews and signs everything.
- Not a coding authority: CPT suggestions are advisory, derived only from documented facts, and attach only on approval.
- Not multi-user: single macOS user, per-machine state.

## Reporting

Security issues: opensource@northlatchlabs.com (see README for the current contact). Reports about the de-identifier (Apache-2.0, staged for extraction as `kestrel-medkit`) are especially welcome.

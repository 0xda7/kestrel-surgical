# Kestrel Surgical — Security & Privacy

*The architecture statements here are check-gated claims: `swift run surgeon-checks` (179 checks) fails if any of them regresses. Last verified 2026-10-15.*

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

Every artifact that leaves the app writes an entry to a hash-chained log on disk (`~/Library/Application Support/Kestrel Surgical/audit/`): `entries.jsonl` (append-only) plus `anchor.json` (entry count + head hash, written atomically after a fsynced entry write). Exports (.txt, PDF), patient-sheet exports, and clipboard copies of the note or teaching copy each record their own kind of entry — counts and labels only, no PHI. The `exportPerformed` entry is committed only **after** the exported file was written, so a failed write is never recorded as a performed export (`testExportAuditEntryPreparesThenCommitsAfterWrite`).

Properties (each drill-verified by a check that breaks it on purpose):

- Any **edit** to a stored entry breaks the chain → load refuses with the exact entry index.
- **Tail truncation** — a valid prefix of the chain, which hashes alone cannot see — is caught by the anchor (count/head mismatch).
- A **deleted entries file** with an anchor present refuses (never recreated, never silently reset).
- The store **refuses to extend** a log whose chain or anchor it cannot prove; the export still completes — the note is never hostage to the trail, and the refusal surfaces as a notice.
- One-sided edits, torn lines, and foreign anchor formats each refuse with their specific finding.
- **Concurrent instances serialize**: every load→append→anchor sequence holds an inter-process `flock` over the store (`audit.lock`), so two copies of the app (`open -n`) cannot interleave entry lines into a permanent chain break (`testAuditStoreSerializesConcurrentWriters`).
- **Interrupted append recovers without losing history**: the crash window between the fsynced entry write and the anchor rewrite leaves entries ahead of the anchor; load still refuses, but the app diagnoses exactly that shape and offers an operator-initiated repair that re-anchors **forward** to the verified tail — every stored entry survives byte-for-byte, and truncation or a lying anchor head is still never repaired (`testAuditStoreRecoversInterruptedAppendPreservingHistory`).

The anchor pins shape, not secrecy: anyone with write access to the directory can rewrite both files together. The chain's guarantee is tamper-**evidence** for accidental damage and unilateral edits, backed by Time Machine/backup for tamper-resistance — documented honestly rather than oversold.

## Licenses fail open

License validation is offline Ed25519 over a two-line file. Invalid, malformed, expired, or absent licenses degrade to trial — clinical work is never blocked by a licensing fault (E8/S8.2). The validator is check-gated including the tampered-claims case. *(The app-side license surface is future work — see OPERATOR-MANUAL §3.)*

## What this product is not

- Not a medical device: advisory drafting plus deterministic structuring; the surgeon reviews and signs everything.
- Not a coding authority: CPT suggestions are advisory, derived only from documented facts, and attach only on approval.
- Not multi-user: single macOS user, per-machine state.

## Reporting

Security issues: opensource@northlatchlabs.com (see README for the current contact). Reports about the de-identifier (Apache-2.0, staged for extraction as `kestrel-medkit`) are especially welcome.

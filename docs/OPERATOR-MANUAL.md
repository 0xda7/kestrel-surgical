# Kestrel Surgical — Operator Manual

*For whoever installs and maintains the app at a practice. Every command here was executed on the build machine (2026-10-15) except the one step that requires the license signing key's pass phrase, which only the operator knows — that step is marked.*

## 1. Install

1. Copy `Kestrel Surgical.app` from `dist/` (built by `make-app.sh`) to `/Applications`.
2. Clear the quarantine flag once (the app is ad-hoc signed; no Developer ID account is involved):

```bash
xattr -cr "/Applications/Kestrel Surgical.app"
```

3. Launch. First launch shows a three-screen onboarding (language, privacy, sample tour); it runs once per machine.

Requirements: macOS 13 or later; the app is universal (Apple Silicon and Intel both run natively — no Rosetta needed); microphone optional (typing always works).

## 2. First launch, in order

1. **Language** — English or Español. Change it any time: the help window (⌘?) has the same picker, and every patient sheet carries its own.
2. **Privacy** — plain words, no settings to change.
3. **See it work** — loads the synthetic sample dictation and drops the surgeon onto the Dictate step.

Onboarding state lives in `UserDefaults`: `com.northlatch.kestrel-surgical.onboarded` (true after completion) and `com.northlatch.kestrel-surgical.language`. To re-run onboarding for a demo, delete the `onboarded` key:

```bash
defaults delete com.northlatch.kestrel-surgical 2>/dev/null; true
```

(This clears the app's preference domain — onboarding returns on next launch. The audit trail on disk is untouched.)

## 3. Licenses — current state, honestly

The license **core** is landed and check-gated: an offline Ed25519 validator (`Sources/SurgeonKit/License.swift`) that reads a two-line license file and fails open to trial on anything invalid, absent, or expired — clinical work is never blocked.

The **app does not yet read a license file**. There is no license surface in the shipped app (verified 2026-10-15 by grep across `Sources/KestrelSurgicalApp/` — no `LicenseValidator` call). Wiring the file picker/entitlement display is recorded future work. Until then the app runs in trial-equivalent mode regardless of any license file on disk.

### Issuing a license (when the surface is wired)

The signing key is the operator's: `~/KimiK3_Nvidia/KESTREL-SURGICAL-SIGNING-KEY.txt` (0600, an encrypted PKCS#8 Ed25519 key, outside the repo, never committed). A license is two lines: the JSON claims, then the base64 signature over the claims line's exact UTF-8 bytes.

```bash
KEY=~/KimiK3_Nvidia/KESTREL-SURGICAL-SIGNING-KEY.txt
printf '%s' '{"product":"kestrel-surgical","licensee":"Pilot Clinic A","expiresAt":"2027-12-31T00:00:00Z"}' > claims.json
openssl pkeyutl -sign -inkey "$KEY" -rawin -in claims.json | base64 > sig.b64
{ cat claims.json; printf '\n'; cat sig.b64; } > license.txt
```

*This signing step prompts for the key's pass phrase — run it yourself; it was not executed for this manual.* The command shape was verified end-to-end on the build machine with a scratch Ed25519 key: sign claims → base64 → assemble → `openssl pkeyutl -verify` succeeds. The validator's handling of exactly this file shape is check-gated (`testValidLicenseIsAccepted`, including expired/malformed/tampered → trial).

Claims fields: `product` must be exactly `kestrel-surgical`; `expiresAt` is ISO-8601 UTC; `licensee` is free text shown to the surgeon.

### Pilot licenses (no pass phrase needed — added 2026-10-16)

For pilot-program licenses there is a dedicated **pilot signing key**:
`~/KimiK3_Nvidia/KESTREL-SURGICAL-PILOT-SIGNING-KEY.txt` (0600, unencrypted
PKCS#8 Ed25519, outside the repo, never commit). Unencrypted is deliberate:
issuing pilot licenses is scriptable with no operator interaction, and a
stolen pilot key grants nothing the app does not already grant (licenses fail
open to trial). The production key above stays pass-phrase-protected and is
the only one that signs paid licenses.

```bash
KEY=~/KimiK3_Nvidia/KESTREL-SURGICAL-PILOT-SIGNING-KEY.txt
printf '%s' '{"product":"kestrel-surgical","licensee":"PILOT — Practice Name","expiresAt":"2027-12-31T00:00:00Z"}' > claims.json
openssl pkeyutl -sign -inkey "$KEY" -rawin -in claims.json | base64 > sig.b64
{ cat claims.json; printf '\n'; cat sig.b64; } > license.txt
```

No pass-phrase prompt. The pilot key's raw public half (base64, for baking in
the app beside the production key in mission 4.3):
`W3ptLu2NN8E2m+t0eVYYKP7B9A2Y2a45QBaO9eYH1b8=`. A reference pilot license
signed and verified with this exact key lives at
`~/KimiK3_Nvidia/pilot-license.txt`.

## 4. The audit trail

Location: `~/Library/Application Support/Kestrel Surgical/audit/`

- `entries.jsonl` — one JSON entry per line, append-only. Entries carry counts and labels only (procedures, codes, de-ID classes, languages) — no PHI, by check.
- `anchor.json` — the entry count plus the chain head hash, rewritten atomically after every append.
- `audit.lock` — the inter-process lock; two instances of the app (someone used `open -n`) serialize their writes through it instead of corrupting the chain.

Entries are written for every artifact that leaves the app: exports (.txt and PDF both, via the Output step), patient-sheet exports and copies (Patient Sheet window), and clipboard copies of the note or teaching copy. The `exportPerformed` entry commits only after the exported file actually landed on disk. Load re-verifies the whole chain and judges the anchor against the file; any edit, truncation, or interrupted write refuses with an exact finding, and the app **never resets or extends** a log it cannot prove. A missing directory is reported as fresh (never as verified).

### The interrupted-write repair

If the app ever crashed (or the disk filled) in the instant between writing an audit entry and rewriting its anchor, every later load refuses with an anchor mismatch. That one damage shape has a verified, history-preserving repair: the audit notice in the app offers **Repair Interrupted Write**, which re-anchors forward to the file's actual verified tail — every stored entry survives byte-for-byte. The repair is offered only for exactly that shape; truncation, edited entries, and foreign anchors still refuse (and should be reviewed with Northlatch).

Reading the trail (one line per recorded action, `detail` carries the counts; the
files exist after the first export from the app):

```bash
tail -5 ~/Library/Application\ Support/Kestrel\ Surgical/audit/entries.jsonl
```

## 5. Backup / restore / secure wipe / retention

Everything user-authored lives in these places:

| What | Where |
|---|---|
| Case store (cases, journals, templates, manifest — sealed) | `~/Library/Application Support/Kestrel Surgical/cases/` |
| Sealed backups + pre-restore safety copies | `~/Library/Application Support/Kestrel Surgical/Backups/` |
| Retention policy (absent = off) | `~/Library/Application Support/Kestrel Surgical/retention-policy.json` |
| Audit trail | `~/Library/Application Support/Kestrel Surgical/audit/` |
| Preferences (language, onboarding, inference endpoint) | `defaults export com.northlatch.kestrel-surgical prefs.plist` |

### Back up (File ▸ Data ▸ Back Up Case Store, or Settings ▸ Data)

One command seals a timestamped backup of the whole case store directory
into `Backups/` (name like `case-store-2026-10-16-154233`). The copy is
made into a hidden staging directory, every written byte is re-read and
checksummed against the backup's own manifest (`backup-manifest.json`,
SHA-256 per file), and only a fully verified tree is moved to its final
name — a running app (or a Finder window) never sees a torn backup, and
only backups that verify are ever offered for restore. The audit trail
records each backup (file count, byte count, backup name).

### Restore (File ▸ Data ▸ Restore Backup…, or Settings ▸ Data — all-or-nothing)

Restore REPLACES the entire case store with the backup's contents — it
never merges. Before anything is touched, every file in the backup is
re-verified against the checksum manifest: a corrupt file refuses with
the file name and both digests, a torn backup (a listed file missing, or
an unlisted file present) refuses, and the live store is left exactly as
it was. A verified restore runs under the store's own inter-process
lock, keeps a safety copy of the pre-restore state under
`Backups/restore-safety/`, and re-verifies the restored bytes in place.
The restored store loads through the app's ordinary load path — there is
no special "restored" mode and nothing to repair afterward. Delete the
safety copy yourself once you trust the restore.

### Secure wipe — what is guaranteed, honestly

Case deletion (Settings ▸ Data ▸ Secure wipe) and whole-store wipe
(File ▸ Data ▸ Securely Wipe Case Store… or Settings ▸ Data)
overwrite every file in place with three fsynced passes (zeros, ones,
random) across its full length BEFORE removing it. That is the
guarantee: the bytes the volume serves for that file name no longer hold
the old content, and both commands are operator-initiated, confirmed,
and audited (file counts and pass counts in the audit trail — a wipe
whose audit trail cannot prove itself refuses to run). The honest limit:
on SSD/APFS storage, wear-leveling means no software can guarantee every
physical cell holding old copies is rewritten. FileVault volume
encryption is the real at-rest control for a lost or decommissioned Mac;
the multi-pass wipe is defense in depth on top, and this product states
that plainly rather than promising more.

### Retention (Settings ▸ Data — OFF by default)

Retention is off by default: no policy file exists on a fresh install,
and nothing archives or deletes anything until you explicitly enable it.
When enabled, expiry is computed from the store's manifest facts only
(each case's status and last-updated timestamp — never decrypted
content): signed cases older than the auto-archive window are archived
through the app's ordinary archive path, and archived cases older than
the purge window are securely wiped as above. An enabled policy applies
at launch and the moment you save it — that is the "auto" in
auto-archive, and it exists ONLY because you flipped the explicit
enable; a disabled or absent policy never runs anything. Every
retention run is audited with counts and reports what it archived and
purged. Saving an invalid window (less than one day) refuses; a damaged
policy file refuses and never resets itself.

Back up the audit trail and preferences as before (`cp -R` the `audit/`
directory; `defaults export` for preferences). Notes are exported by the
surgeon at Output — the app keeps no note database.

## 6. The inference endpoint setting

`com.northlatch.kestrel-surgical.inference-endpoint` in UserDefaults; default `http://127.0.0.1:8080/v1`; invalid stored values fail safe to the default. **Only loopback addresses on the Mac (localhost, 127.x.x.x, ::1) validate** — saving a cloud or LAN address is refused outright, so the product's "nothing leaves this Mac" posture is enforced by the validation seam, not just stated. The pane's Test Connection performs one `GET {endpoint}/models` — the app's only possible network touch, fired only on click. Reset:

```bash
defaults delete com.northlatch.kestrel-surgical inference-endpoint
```

## 7. The NER model artifact (operator-owned, never in the repo)

The de-identification NER model (ADR-004) is OpenMed's small PII
token-classification artifact, fetched once outside the repo. The check
gate exercises it behind the rules floor when present, and degrades with
an explicit SKIP line when absent; a present-but-changed artifact FAILS
the gate (hash pin). Fetch (every command executed 2026-10-15):

```bash
mkdir -p ~/KimiK3_Nvidia/models/OpenMed-PII-LiteClinical-Small-66M-v1-onnx-android
cd ~/KimiK3_Nvidia/models/OpenMed-PII-LiteClinical-Small-66M-v1-onnx-android
for f in model.onnx tokenizer.json tokenizer_config.json id2label.json config.json; do
  curl -sL -o "$f" "https://huggingface.co/OpenMed/OpenMed-PII-LiteClinical-Small-66M-v1-onnx-android/resolve/main/$f"
done
shasum -a 256 model.onnx tokenizer.json id2label.json
```

Expected (these are the gate's pinned hashes — any other output means the
upstream artifact moved; re-pin deliberately, with fresh eval numbers):

```
09d2eee113d30e44e8b4d8b43f53d3d93060002ea1331afd435086bf3ec81247  model.onnx
cb374d6bc042c22455946f4e09a89d29882a199fdaf8fb25be00dc8b8857a448  tokenizer.json
40f57c6fa3d84775c7d3cd58d6ef3c4736250261f08572cbbaef1290b577c898  id2label.json
```

~254 MB for `model.onnx` (fp32). Backup: copy the directory along with
the items in §5; restore by copying back — or simply re-fetch by this
recipe. The product itself does not require the artifact: the app runs
the deterministic rules engine either way.

## 8. Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| "App is damaged" on launch | quarantine flag on an ad-hoc build | `xattr -cr "/Applications/Kestrel Surgical.app"` |
| Dictation button refuses | mic/speech permission denied, or no on-device recognition | System Settings → Privacy → Microphone; typing always works |
| No library match indicator | procedure not named in dictation text | name it, or pick it on the review screen |
| Forward button disabled on review | the note refuses to build — reason shown beside the button | fix what the refusal names (usually laterality) |
| "Audit log needs attention" alert | audit chain tampered/interrupted | read the alert text (exact finding); if it offers **Repair Interrupted Write**, that is the verified recovery for a crash during an append and preserves the whole trail — otherwise contact Northlatch with the finding |
| Test Connection unreachable | no local server running at the endpoint | expected; nothing in the product depends on it |
| Onboarding reappears | `onboarded` default removed | complete it once; it will not return |
| Restore refuses with a checksum finding | the backup is corrupt or torn — the finding names the file and both digests | the live store was not touched; use an earlier backup, or back up again |
| A backup directory is not offered for restore | it does not verify against its checksum manifest (torn or foreign) | it is never a restore candidate; keep it for review or delete it |
| Retention did nothing | retention is OFF until explicitly enabled on Settings ▸ Data | enable it and set your windows; nothing deletes without that explicit enable |
| Wipe refused with "never destroyed unaudited" | the audit trail cannot prove its own state | fix the audit trail first (see the audit row above); the wipe refuses rather than destroy unaudited |

## 9. Updating

Replace the .app bundle (same `xattr` step), launch. The audit chain, preferences, and defaults survive; the app never writes onto an audit log it cannot prove, so an update never silently repairs or resets a damaged trail — damage found after an update was there before it.

## 10. Verifying a build (operator-facing)

From the repo root:

```bash
swift run surgeon-checks
```

The current build runs 532 checks (this manual ships in the bundle beside KNOWN-ISSUES; the gate count grows with each release — the number in CHANGELOG is the live one). The same command runs in CI on every push; where the
NER artifact (§7) is absent, the model-tier checks print an explicit SKIP
and everything else still runs.

## The safety gates (Review screen)

Three gates ride every note's review, attestable by the surgeon:

- **VTE assessment** — check the patient's Caprini-class factors; the
  score, class, and a recorded-conversation sentence enter the review.
  Prophylaxis remains the surgeon of record's decision, stated in the
  sentence.
- **Nicotine status** — for elective flap/graft/implant work with
  attested use, the healing-risk conversation is recorded in the note.
- **Dose Check…** — the local-anesthetic interlock: agent, weight,
  concentration, planned volume. The verdict is computed against
  published ceilings; at 85% it warns with the margin, at the ceiling
  it REFUSES with every number in the sentence. Copy the sentence into
  any record — it is selectable text.

## The device registry (Review ▸ Devices; Admin ▸ recall)

Enter implant/device rows before signing (manufacturer, catalog,
size/profile, lot, serial, side). Rows freeze with the signature. The
admin console's recall query finds every case matching a manufacturer,
catalog, lot, or serial — the "which patients?" answer in one query.
The **discrepancy re-reader** (Review / menu) compares dictation, note
fields, and registry rows and names any mismatch with both values —
it surfaces; the surgeon decides.

## Photos (Cases ▸ Photos…)

Standardized per-procedure angle sets (breast, rhinoplasty, face,
hand). Photos land under the case's encrypted custody as
de-identified files (angle code + timestamp). Faces are PHI: the PHI
Guardian's photo walk offers eyes-only or full masking with on-device
detection, and nothing exports without the walk when faces are
present. Rejecting a mask restores the original bytes.

## The pre-op packet (Cases ▸ Packet)

From procedure + practice profile: pre-op orders draft, the
procedure-specific consent draft (aesthetic classes carry the
expectation language), and the patient instruction sheet in the
patient's language. Everything is a DRAFT until the surgeon signs;
unsigned packets refuse export with a named sentence. Simulation-style
imagery is architecturally barred from consent documents.

## Post-op follow-ups (Cases list)

Per-procedure schedules (touchpoints, drain triggers) show due and
overdue states — display only. The surgeon attests completed
touchpoints; red-flag sentences (flap compromise, infection signs)
exist as escalation prompts to discuss and record — never diagnoses,
never alarms.

## System Health (Settings ▸ Admin)

EULA consent, case-store custody, battery artifacts, dictation
readiness, license state, engine reachability — six probes, one
glance, every sentence copyable. Re-probe on demand.

## First run

The wizard (language → your name → dictation check with the one-click
OS fix → engine check) runs once, recorded per machine. Settings is
⌘,. Every error sentence in the app is selectable text.

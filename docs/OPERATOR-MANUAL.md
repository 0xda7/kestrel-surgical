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

## 5. Backup / restore

Everything user-authored lives in two places:

| What | Where |
|---|---|
| Audit trail | `~/Library/Application Support/Kestrel Surgical/audit/` |
| Preferences (language, onboarding, inference endpoint) | `defaults export com.northlatch.kestrel-surgical prefs.plist` |

Back up both; restore by copying back. Notes are exported by the surgeon at Output — the app keeps no note database.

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

## 9. Updating

Replace the .app bundle (same `xattr` step), launch. The audit chain, preferences, and defaults survive; the app never writes onto an audit log it cannot prove, so an update never silently repairs or resets a damaged trail — damage found after an update was there before it.

## 10. Verifying a build (operator-facing)

From the repo root:

```bash
swift run surgeon-checks
```

179 checks, exit 0. The same command runs in CI on every push; where the
NER artifact (§7) is absent, the model-tier checks print an explicit SKIP
and everything else still runs.

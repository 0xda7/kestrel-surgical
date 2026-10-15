# Kestrel Surgical — Operator Manual

*For whoever installs and maintains the app at a practice. Every command here was executed on the build machine (2026-10-15) except the one step that requires the license signing key's pass phrase, which only the operator knows — that step is marked.*

## 1. Install

1. Copy `Kestrel Surgical.app` from `dist/` (built by `make-app.sh`) to `/Applications`.
2. Clear the quarantine flag once (the app is ad-hoc signed; no Developer ID account is involved):

```bash
xattr -cr "/Applications/Kestrel Surgical.app"
```

3. Launch. First launch shows a three-screen onboarding (language, privacy, sample tour); it runs once per machine.

Requirements: macOS 13 or later, microphone optional (typing always works).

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

## 4. The audit trail

Location: `~/Library/Application Support/Kestrel Surgical/audit/`

- `entries.jsonl` — one JSON entry per line, append-only. Entries carry counts and labels only (procedures, codes, de-ID classes) — no PHI, by check.
- `anchor.json` — the entry count plus the chain head hash, rewritten atomically after every append.

One entry is appended per export (.txt and PDF both). Load re-verifies the whole chain and judges the anchor against the file; any edit, truncation, or interrupted write refuses with an exact finding, and the app **never resets or extends** a log it cannot prove. A missing directory is reported as fresh (never as verified).

Reading the trail (one line per export, `detail` carries the counts; the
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

`com.northlatch.kestrel-surgical.inference-endpoint` in UserDefaults; default `http://127.0.0.1:8080/v1`; invalid stored values fail safe to the default. The pane's Test Connection performs one `GET {endpoint}/models` — the app's only possible network touch, fired only on click. Reset:

```bash
defaults delete com.northlatch.kestrel-surgical inference-endpoint
```

## 7. Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| "App is damaged" on launch | quarantine flag on an ad-hoc build | `xattr -cr "/Applications/Kestrel Surgical.app"` |
| Dictation button refuses | mic/speech permission denied, or no on-device recognition | System Settings → Privacy → Microphone; typing always works |
| No library match indicator | procedure not named in dictation text | name it, or pick it on the review screen |
| Forward button disabled on review | the note refuses to build — reason shown beside the button | fix what the refusal names (usually laterality) |
| "Audit log needs attention" alert | audit chain tampered/interrupted | read the alert text (exact finding); the log is never reset — contact Northlatch with the finding |
| Test Connection unreachable | no local server running at the endpoint | expected; nothing in the product depends on it |
| Onboarding reappears | `onboarded` default removed | complete it once; it will not return |

## 8. Updating

Replace the .app bundle (same `xattr` step), launch. The audit chain, preferences, and defaults survive; the app never writes onto an audit log it cannot prove, so an update never silently repairs or resets a damaged trail — damage found after an update was there before it.

## 9. Verifying a build (operator-facing)

From the repo root:

```bash
swift run surgeon-checks
```

155 checks, exit 0. The same command runs in CI on every push.

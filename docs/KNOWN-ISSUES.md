# Known Issues — Kestrel Surgical

The honest list. Every build ships with it; every entry carries what to
do about it. Empty sections mean exactly that — nothing known.

## Install & first run

- **Gatekeeper two-step on first launch.** The app ships ad-hoc signed
  (pilot channel): right-click → Open the first time, or run
  `xattr -cr "/Applications/Kestrel Surgical.app"`. Verify the DMG
  against `SHA256SUMS.txt` from the release page before installing.
  Ends when the operator's Developer ID certificate is imported — the
  publisher then signs, notarizes, and staples automatically.
- **macOS 13.3 or later** is required in practice (the ONNX Runtime
  dylib shipped in the bundle is built for 13.3).

## Dictation

- **Apple's on-device speech model must exist** before Dictate works:
  System Settings ▸ Keyboard ▸ Dictation → ON once (the model
  downloads). Until then the app says so after 8 silent seconds and
  offers the one-click settings button.

## AI assist (optional, local-only)

- Model-assisted passes need a local engine at
  `http://127.0.0.1:8080/v1` (Settings ▸ Inference ▸ Test Connection).
  The product is fully functional without it — the deterministic floor
  is the note's truth. The engine service definition lives at
  `~/Library/LaunchAgents/com.northlatch.kestrel-engine.plist`.

## Clinical-entity battery

- Detector chips (disease/anatomy/chemical) are candidates for review,
  not diagnoses: false positives and misses both happen; recall has not
  yet been benchmarked on a surgical corpus (next measured pass).
  Nothing enters the note without the surgeon's act.

## Verification debt

- An external, fresh-eyes red-team pass (wave 6) has not been run.
  455 automated checks ≠ a security audit.

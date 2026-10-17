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
  `~/Library/LaunchAgents/com.northlatch.kestrel-engine.plist`
  (currently stopped at the operator's request; `launchctl bootstrap`
  re-arms it).

## Clinical-entity battery & coding

- Detector chips (disease/anatomy/chemical) are candidates for review,
  not diagnoses: false positives and misses both happen; recall has not
  yet been benchmarked on a surgical corpus.
- Coding suggestions (including the plastic ladder and modifiers) are
  advisory, refuse on ambiguity, and attach only on surgeon approval.
- **Every clinical constant is machine-pinned but expert-UNVERIFIED**
  until the CTM sign-off table is signed (Settings ▸ Help → the
  verification plan names the seven external proofs; the ground-truth
  corpus stays `verifiedBy: null` until the certified coder audit).

## Verification debt

## CI

- **GitHub Actions has never run green — billing, not code.** The
  account's Actions spending limit blocks macOS runners (every badge
  since rc4 is red-not-running). Fix in GitHub Settings ▸ Billing &
  plans; the workflow itself is proven correct locally and the gate is
  fresh-clone green by design.


- 532 automated checks ≠ a security audit and ≠ clinical validation.
  The external verification plan (surgeon sign-off, coder κ ≥ 0.8,
  red-team, IEC 62304 review, notarization, human-factors walkthrough,
  cross-machine determinism replay) is open — tracked with owners in
  `docs/VERIFICATION-PLAN.md`.

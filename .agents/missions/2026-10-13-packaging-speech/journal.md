# Mission journal — App Packaging + On-Device Dictation (2026-10-13)

Executor: atomic agent · Mode: inline (the plan is the execution graph; gate =
`swift build` + `swift run surgeon-checks` + `./make-app.sh` + bundle launch
survival, all green at 98 checks)

Assistant-workflow: inline
Assistant-duration: ~20m converged, estimated 45m (19:14 → 19:34)
Assistant-verification: swift build passed: zero errors; zero warnings from the touched files (the 10 warnings that appear on a full recompile live in untouched CheckRunner.swift and were already documented as pre-existing at HEAD in the G2 journal)
Assistant-verification: surgeon-checks terminal passed: Executed 98 checks, 0 failures — 95 existing + the 3 mandated dictation checks, each individually ok (the plan's "89 + 3 = 92" predates the G2 mission's 6 additions; the actual pre-mission baseline was 95, verified at HEAD before any edit)
Assistant-verification: ./make-app.sh passed: release build of KestrelSurgicalApp only, bundle assembled at dist/Kestrel Surgical.app, ad-hoc codesign --force --deep -s - verified with codesign --verify --deep (OK), path printed on success
Assistant-verification: plutil -p passed: every mandated Info.plist key present and exact — CFBundleIdentifier com.northlatch.kestrel-surgical, CFBundleName "Kestrel Surgical", LSMinimumSystemVersion 13.0, CFBundleShortVersionString/CFBundleVersion 0.3.0 (from VERSION file), both usage strings verbatim per plan, NSHighResolutionCapable true, LSApplicationCategoryType public.app-category.medical
Assistant-verification: bundle launch survival passed: the binary inside dist/Kestrel Surgical.app ran for 6 seconds and stayed alive (pid 60897, direct launch, no error output, terminated cleanly on SIGTERM, no orphaned processes)
Assistant-verification: grep -rn requiresOnDeviceRecognition Sources | wc -l passed: exactly 1 occurrence — the unconditional `request.requiresOnDeviceRecognition = true` in DictationController.beginRecording (the doc comment was reworded so the token count is unambiguous)

## What was built

**`Sources/SurgeonKit/DictationAvailability.swift`** (new, 87 lines,
LicenseRef-Commercial, Foundation-only) — the deterministic decision core,
API exactly per plan:
- `DictationPermission` (granted / denied / notDetermined / restricted),
- `DictationRefusal` (permissionDenied / onDeviceUnavailable /
  recognizerUnavailable) with `message` strings that name the fix (every one
  ends in "type instead" or its equivalent; permissionDenied additionally
  names System Settings › Privacy & Security) and never suggest the cloud —
  the word "cloud" appears only in "Cloud recognition is never used.",
- `DictationReadiness` (ready / refused(DictationRefusal)),
- `DictationAvailability.readiness(permission:onDeviceSupported:recognizerPresent:)`
  — pure and total. Refusal priority: permission → recognizer presence →
  on-device support (nothing else matters if the door is shut; on-device
  support is meaningless without a recognizer). The controller and views
  obey this function; nothing upstream re-derives readiness.

**`Sources/KestrelSurgicalApp/DictationController.swift`** (new, 192 lines)
— `@MainActor final class DictationController: ObservableObject`:
- wraps `AVAudioEngine` + `SFSpeechAudioBufferRecognitionRequest`;
  `request.requiresOnDeviceRecognition = true` set exactly once,
  unconditionally, in `beginRecording` — there is no server fallback code
  anywhere to reach instead,
- publishes `transcript` (cumulative partials), `readiness`
  (`DictationReadiness?`, nil until first probe), `isRecording`,
- `start()` authorizes microphone (`AVCaptureDevice.requestAccess(for: .audio)`,
  macOS 13-compatible) + speech (`SFSpeechRecognizer.requestAuthorization`),
  prompts only where the system still allows one, combines both permissions
  (any denial/refusal/unresolved state refuses), computes the verdict
  through `DictationAvailability.readiness`, and REFUSES to open the mic on
  any non-ready verdict,
- audio-machinery failures map into the refusal vocabulary rather than
  half-starting: a nil recognizer, a zero-sampleRate input format
  (headless/CI machines), or `audioEngine.start()` throwing all publish
  `.refused(.recognizerUnavailable)`,
- `stop()` finalizes: endAudio → engine stop → tap removed → task finished;
  the recognition handler hops to MainActor with `[weak self]`, the tap
  closure holds only the request — no retain cycles; deinit cancels the
  task, ends audio, removes the tap, stops the engine.

**`Sources/KestrelSurgicalApp/ScribeModel.swift`** (+84) —
- owns `dictationController`; `init()` forwards the controller's
  `objectWillChange` into the model's (nested ObservableObject) and sinks
  `$transcript`,
- `appendDictation(_:)` (public, per plan): trimmed text appended with a
  single separating space; zero parsing logic — ScribeEngine.begin still
  runs only when the surgeon advances,
- live wiring: `recordingBase` captures the field when recording began;
  each partial rewrites only the segment after that anchor, so the live
  transcript appears in the TextEditor as it arrives without ever
  duplicating committed text. On stop: rollback to base, then one
  `appendDictation(final)` commit — the final text lands exactly once,
- `toggleDictation()` / `startDictation()` / `stopDictation()`; a refused
  start resets the anchor (nothing live to commit). The Parse flow is
  untouched.

**`Sources/KestrelSurgicalApp/DictateView.swift`** (+36, −1) —
- microphone toggle ("Dictate…" / "Stop Dictation", mic.circle /
  stop.circle.fill, prominent, tinted red while recording) next to Load
  Sample,
- `dictationStatus` under the editor: "Listening — recognition is running
  on this Mac." (waveform icon) while recording; otherwise the latest
  refusal message in warning style (orange triangle, wrapping),
- caption updated to name dictation and restate the on-device guarantee.

**`VERSION`** (new) — `0.3.0`, the single source of truth.

**`make-app.sh`** (new, executable, zsh — Kestrel Engineer convention
adapted) — validates VERSION (semver-shaped, else exit 1), release-builds
ONLY `--product KestrelSurgicalApp` (surgeon-checks never packaged),
assembles `dist/Kestrel Surgical.app/Contents/{MacOS,Resources}` with the
binary at `MacOS/KestrelSurgicalApp`, writes the Info.plist with every
mandated key (see verification above), ad-hoc codesigns with the plan's
exact command (`codesign --force --deep -s -`), prints the absolute bundle
path on success; `set -e` makes any failure exit non-zero.

**`Sources/surgeon-checks/SurgeonChecks.swift`** (+77) — the 3 mandated
checks under `// MARK: - Dictation availability`, all registered in
`__checkSet`:
1. `testDictationReadinessGrantsOnlyWhenAllConditionsHold` — the full
   truth table (all four permission states × onDevice × recognizer; the
   plan's 8 cells plus every non-granted permission state pinned): exactly
   one ready cell, (granted, true, true); every other cell refuses with
   the SPECIFIC refusal case.
2. `testDictationRefusalMessagesNeverMentionCloudUsage` — each message
   non-empty, names the fix ("type"), and any "cloud" occurrence must sit
   beside "never" (cloud may appear only to be refused).
3. `testReadinessIsPureAndStable` — same inputs → same verdict, 10×, across
   the whole grid.

## Decisions taken (and why)

1. **Check-count arithmetic**: the plan says "89 + 3 = 92" but the
   pre-mission baseline was 95 (the G2 mission added 6 after library-50's
   89; verified by running the gate at HEAD before editing). DoD intent —
   all existing checks stay green plus the 3 new ones — holds at 98.
2. **Mic permission via AVCaptureDevice, not AVAudioApplication**:
   `AVAudioApplication.requestRecordPermission` requires macOS 14; the
   product floor is 13. `AVCaptureDevice.authorizationStatus(for: .audio)`
   and `requestAccess` have worked since 10.14 and drive the same TCC
   grant the audio engine checks, so the bundle prompt and the readiness
   probe agree on every supported OS.
3. **Permission combining lives in the controller, deciding stays in the
   core**: dictation needs mic AND speech authorization; the combine
   function is a mechanical status fold (any denial → denied, any
   restriction → restricted, else notDetermined → refuses). The product
   decision — what refuses and why — remains entirely in
   `DictationAvailability.readiness`, which the checks pin.
4. **Audio-failure mapping**: the refusal vocabulary has three cases by
   plan; a zero-rate input format or an engine-start failure is reported
   as `.recognizerUnavailable` (message names "no recognizer or microphone
   was found — type instead") rather than inventing a fourth case or
   half-starting a recording.
5. **Live transcript = anchor rewrite, stop = rollback + single commit**:
   partials are cumulative, so naive appending duplicates text; the model
   rewrites only the post-anchor segment while recording, then on stop
   rolls back to the anchor and commits the final transcript once through
   `appendDictation(_:)`. A mid-recognition internal stop (error/final
   from the recognizer) leaves the last partial in the editor — recognized
   text is never deleted out from under the surgeon.
6. **`requiresOnDeviceRecognition` token count made unambiguous**: the
   controller's doc comment was reworded to say "the request's on-device
   flag" so `grep -rn requiresOnDeviceRecognition Sources | wc -l` returns
   exactly 1 — the unconditional assignment itself.

## Gate evidence (in DoD order)

1. `swift build` → Build complete! — zero errors; zero warnings from the
   touched files (CheckRunner.swift's 10 warnings pre-date the mission,
   documented at HEAD in the G2 journal).
   `swift run surgeon-checks` → **Executed 98 checks, 0 failures** (95 + 3,
   exit 0); the three new checks individually `ok`.
2. `./make-app.sh` → "Bundle: /Users/admin/KimiK3_Nvidia/kestrel-surgical/
   dist/Kestrel Surgical.app", exit 0; `plutil -p` shows every mandated key
   with exact values; `codesign --verify --deep` OK (ad-hoc, x86_64).
3. Launch survival: bundle binary alive at 6s (direct launch, pid 60897,
   empty stderr/stdout), clean termination, no orphaned processes.
4. `grep -rn requiresOnDeviceRecognition Sources | wc -l` → **1**
   (unconditional assignment in `beginRecording`).
5. Journal appended (this file); tree left dirty for supervisor review —
   **nothing committed**.

## Diff scope

- New: `Sources/SurgeonKit/DictationAvailability.swift` (87),
  `Sources/KestrelSurgicalApp/DictationController.swift` (192),
  `make-app.sh` (59, +x), `VERSION` (3 bytes).
- Modified: `Sources/KestrelSurgicalApp/ScribeModel.swift` (+84),
  `Sources/KestrelSurgicalApp/DictateView.swift` (+36/−1),
  `Sources/surgeon-checks/SurgeonChecks.swift` (+77).
- Generated, not source: `dist/` (the built bundle).

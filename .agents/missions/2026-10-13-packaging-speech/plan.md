# Mission — App packaging + on-device dictation (voice into the scribe)

Repo: `~/KimiK3_Nvidia/kestrel-surgical` (branch `main`, clean; base ≥ library-50 commit)
Date: 2026-10-13 · Executor: atomic agent · Supervisor gate: build green, checks all green, `.app` bundle produced, launch survival.

## Purpose

Two things a surgeon product needs next: a double-clickable `.app` bundle
(SwiftPM executables have no bundle, and Speech/mic permissions require
one), and voice dictation that NEVER leaves the machine — Apple's on-device
speech recognition only, with a hard refusal to fall back to server
recognition. The privacy doctrine is absolute here: if on-device recognition
is unavailable, the app says so and the surgeon types — it never silently
uses the cloud.

## Deliverable 1 — `Sources/SurgeonKit/DictationAvailability.swift` (product code)

The deterministic decision core for dictation readiness (the controller and
views obey it; they never decide):

```swift
enum DictationPermission: Sendable, Equatable { case granted, denied, notDetermined, restricted }

enum DictationReadiness: Sendable, Equatable {
    case ready
    case refused(DictationRefusal)
}
enum DictationRefusal: Sendable, Equatable {
    case permissionDenied          // "Microphone/speech permission denied — type instead."
    case onDeviceUnavailable       // "On-device recognition unavailable for this locale — type instead. Cloud recognition is never used."
    case recognizerUnavailable
    var message: String { ... }    // user-readable, names the fix, never suggests the cloud
}

enum DictationAvailability {
    /// Pure function: (permission, onDeviceSupported, recognizerPresent) → verdict.
    static func readiness(permission: DictationPermission,
                          onDeviceSupported: Bool,
                          recognizerPresent: Bool) -> DictationReadiness
}
```

## Deliverable 2 — `Sources/KestrelSurgicalApp/DictationController.swift`

`@MainActor final class DictationController: ObservableObject`:
- Wraps `AVAudioEngine` + `SFSpeechAudioBufferRecognitionRequest`;
  `request.requiresOnDeviceRecognition = true` — set once, never conditional.
- Publishes `transcript: String` (partial results) and `readiness`.
- `start()` asks authorization (mic + speech), computes readiness through
  `DictationAvailability`, and REFUSES to start on any non-ready verdict.
- `stop()` finalizes; the transcript is appended into the scribe dictation
  field by `ScribeModel.appendDictation(_:)` (add this method — it forwards
  to the engine's begin on demand; no parsing logic in the model).
- No third-party frameworks; no retain cycles (task cancellation on stop/deinit).

## Deliverable 3 — UI wiring

- `DictateView`: a microphone toggle button (record/stop) shown with its
  readiness state; refusal messages rendered in warning style under the
  field; live transcript appears in the dictation TextEditor as it arrives.
- `ScribeModel`: `appendDictation(_:)` + dictation controller wiring; the
  Parse flow is unchanged (transcript is just text).

## Deliverable 4 — `make-app.sh` (repo root, executable)

Pattern copies the Kestrel Engineer convention, adapted:
1. `swift build -c release --product KestrelSurgicalApp` (and
   `--product surgeon-checks` is NOT packaged).
2. Assemble `dist/Kestrel Surgical.app/Contents/{MacOS,Resources}`:
   binary → `MacOS/KestrelSurgicalApp`; `Info.plist` with:
   - CFBundleIdentifier `com.northlatch.kestrel-surgical`, bundle name
     "Kestrel Surgical", LSMinimumSystemVersion `13.0`, CFBundleShortVersionString `0.3.0`
   - `NSMicrophoneUsageDescription`: "Kestrel Surgical uses the microphone
     only for on-device dictation of operative notes. Audio never leaves
     this Mac."
   - `NSSpeechRecognitionUsageDescription`: "Speech recognition runs
     exclusively on this Mac to transcribe your dictation. Nothing is sent
     to any server."
   - `NSHighResolutionCapable` true; application category medical.
3. Ad-hoc codesign (`codesign --force --deep -s - dist/Kestrel Surgical.app`)
   — Developer ID acquisition is a separate operator track.
4. Print the bundle path on success; exit non-zero on any failure.
5. Version comes from a single `VERSION` file at repo root (create it,
   `0.3.0`) read by the script and used in Info.plist.

## Checks (register all; deterministic parts only)

1. `testDictationReadinessGrantsOnlyWhenAllConditionsHold` — the 8-cell
   truth table: ready only for (granted, true, true); every other cell
   refuses with the SPECIFIC refusal case.
2. `testDictationRefusalMessagesNeverMentionCloudUsage` — each refusal
   message is non-empty and none contains "cloud" as a solution (they may
   mention cloud only to say it is never used).
3. `testReadinessIsPureAndStable` — same inputs → same verdict, 10×.

## Definition of Done (verify yourself, in order)

1. `swift build` zero errors, no new warnings; checks ALL green (89 + 3 = 92).
2. `./make-app.sh` runs clean and produces `dist/Kestrel Surgical.app`
   with the Info.plist keys above (verify with `plutil -p`).
3. Launch survival of the BUNDLE binary (run the executable inside the
   .app for 6 seconds; it must stay alive) — GUI interaction is the
   supervisor's.
4. `requiresOnDeviceRecognition` appears exactly once and unconditionally.
5. Journal appended; NO commit.

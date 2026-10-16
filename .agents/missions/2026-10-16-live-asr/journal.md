# Mission journal — Live ASR (On-Device Dictation, Voice Commands, Medical Vocabulary), Mission 2.5 (2026-10-16)

Executor: atomic agent (delegated worker) · Mode: delegated implementation
(the plan is the execution graph; gate = `swift build` + `swift run
surgeon-checks`, all green — 240/0 on the committed tree, twice)

Assistant-workflow: goal (run d196d04a-52db-4084-a69d-1e52d12519d3)
Assistant-duration: ~25m converged, estimated 90m (20:08 → 20:33)
Assistant-verification: swift build passed (SurgeonKit, KestrelSurgicalApp, surgeon-checks targets, `nice -n 15 … -j 2`): zero errors, zero warnings from new code (pre-existing CasesView/ld warnings untouched)
Assistant-verification: swift run surgeon-checks terminal passed: Executed 240 checks, 0 failures on the committed tree — run TWICE after main.swift was reverted byte-identical to HEAD (suite unregistered per protocol)
Assistant-verification: with the suite locally registered (temporary main.swift edit, reverted before commit): Executed 251 checks, 0 failures (240 existing + 11 ASRChecks); standalone (registry reduced to the ASR suite only): Executed 11 checks, 0 failures
Assistant-verification: mutation drill ×3, each a real gate run — (a) on-device flag switched off (`requiresOnDeviceRecognition = false`) → 1 red (testOnDeviceRecognitionIsUnconditionalAndNeverServerBased); (b) `let _ = URLSession.shared` injected into the ASR path → 1 red (testASRPathCarriesNoNetworkSymbols); (c) SpeechCommandProcessor returned its input unchanged (commands transcribe as text) → 3 red (testVoiceCommandsPunctuateAndNeverTranscribe, testSpanishVoiceCommandsPunctuateAndNeverTranscribe, testStopDictationRequestsStopAndNeverTranscribes) — restored green (251/0) after each

## What was built

**`Sources/SurgeonKit/VoiceCommands.swift`** (new) — the pure voice-command
core. `SpeechCommandProcessor.process(_:) -> SpeechCommandOutcome(text:stopRequested:)`,
one entry point, deterministic, stateless; `commandPhrases` exposes the
vocabulary for checks. EN+ES in one combined table (the recognizer locale
varies): "new paragraph"/"nuevo párrafo" → paragraph break; "period"/"punto"
→ "."; "comma"/"coma" → ","; "stop dictation"/"stop dictating"/"detener
dictado" → stopRequested, phrase removed. Word-boundary, case-insensitive
matching (longest-phrase-first) so clinical words containing command
substrings — "periodontal", "periodical", "comatose" — pass through
untouched; inserted punctuation glues the way typing would ("release
comma left" → "release, left"). The pinned invariant: a command phrase
NEVER survives into text.

**`Sources/SurgeonKit/MedicalVocabulary.swift`** (new) — recognition
biasing: `contextualStrings` built deterministically (deduplicated,
sorted, byte-stable) from every ProcedureLibrary name and synonym (all
fifty procedures) plus a curated 40-term common surgical/anatomical list.
The doc comment states the honest boundary (see "Honest boundary" below).

**`Sources/SurgeonKit/DictationAvailability.swift`** (modified, one
word) — `DictationRefusal` gains `CaseIterable` so the new gate check
iterates EVERY refusal case; no behavior change.

**`Sources/KestrelSurgicalApp/DictationController.swift`** (modified) —
- `request.contextualStrings = MedicalVocabulary.contextualStrings` in
  `beginRecording` (biasing, wired into every request the controller
  opens).
- `isPaused` published state + `pauseRecording()` (engine paused, request
  OPEN — no endAudio, no finished task) and `resumeRecording()` (a
  paused engine restarts through `start()`; if the engine refuses to
  restart the session ends honestly via `stop()` — never a half-live
  state). `stop()` clears `isPaused`. Illegal transitions are guarded
  no-ops. The on-device doctrine line is untouched.

**`Sources/KestrelSurgicalApp/ScribeModel.swift`** (modified) — the
command boundary: a private `applyVoiceCommands(to:)` helper (one line,
delegating to the check-pinned processor) is applied on BOTH transcript
paths — live partials (`liveTranscriptArrived`) and the final commit
(`stopDictation`) — so the surgeon watches punctuation appear as it is
spoken, command words never land in the field, and a spoken "stop
dictation" finalizes the session with the phrase absent from the
committed text. The transcript still lands in `self.dictation` — the
SAME field typed text fills and the pipeline consumes; no parallel
path. Also `pauseOrResumeDictation()`, the pause toggle's entry point
(mirroring `toggleDictation`'s style).

**`Sources/SurgeonKit/AppChrome.swift`** (modified) — four new keys ×
EN/ES: `dictatePause`, `dictateResume`, `dictatePausedStatus`,
`dictateVoiceCommandHint` (the voice-command hint names every command
in both languages). ChromeParity passes (both languages, no bare
literals).

**`Sources/KestrelSurgicalApp/DictateView.swift`** (modified) —
pause/resume button beside the record control (visible while
recording, label/help/accessibility from the chrome table), paused
status under the field (secondary style, honest copy), and the
voice-command hint line under the editor hint.

**`Sources/surgeon-checks/ASRChecks.swift`** (new) — the ASRChecks
suite, 11 checks: EN command punctuation/never-transcribe; ES command
punctuation/never-transcribe; stop command requests stop + never
transcribes (EN, ES, "stop dictating") and plain speech passes through
verbatim; boundary awareness (periodontal/periodical/comatose
untouched); scribe-flow source pin (both transcript paths through the
one processor; `dictation: dictation` feeds `AgentPipeline.run` — the
same-input invariant); on-device doctrine pin (exactly one
unconditional `= true` line, never `= false`); no-network-symbol scan
of the whole ASR path; medical vocabulary (every library name and
synonym present, ≥40 curated terms, deduplicated, deterministic,
wired into the request); pause semantics (pause body has no
endAudio/.finish, resume restarts the engine, stop clears the flag);
honest degradation (every refusal message ends in typing + the
availability truth table's refusal cells); new chrome present in both
languages and actually read by the view.

## Verification trail

Every run from inside the worktree, `nice -n 15`, one at a time, `-j 2`
builds (operator resource law; machine idle ~90% before each run).

1. `swift build -j 2`: zero errors; zero warnings from new code.
2. Baseline before any edit (orchestrator's pre-change runs): **240
   checks, 0 failures**, twice.
3. Suite locally registered (temporary main.swift edit): **Executed 251
   checks, 0 failures** (240 + 11 ASRChecks, first combined run green).
4. Standalone (registry reduced to `SurgeonChecks.__asrCheckSet` only):
   **Executed 11 checks, 0 failures**.
5. Drill A: flag off → **FAIL ASRChecks.testOnDeviceRecognitionIsUnconditionalAndNeverServerBased
   (251 executed, 1 failure)** → restored → 251/0.
6. Drill B: URLSession injected → **FAIL ASRChecks.testASRPathCarriesNoNetworkSymbols
   (251 executed, 1 failure)** → restored (grep: 0 URLSession) → 251/0.
7. Drill C: processor passthrough → **FAIL ×3:
   testVoiceCommandsPunctuateAndNeverTranscribe,
   testSpanishVoiceCommandsPunctuateAndNeverTranscribe,
   testStopDictationRequestsStopAndNeverTranscribes (251 executed, 3
   failures)** → restored → 251/0.
8. main.swift reverted (`git checkout --`; `git diff HEAD --stat` on it:
   0 lines). Final regression gate on the committed tree: **Executed
   240 checks, 0 failures — TWICE**.
9. `git status --porcelain`: exactly the 8 intended files (5 modified,
   3 new); STATUS.md and main.swift absent; VERSION/dist untouched.
10. Not run: live-audio dictation walkthrough (no microphone in this
    harness; every path it exercises is check-pinned — the interactive
    walkthrough is the human wave drill, per the mission convention).

## For the supervisor (parallel-merge protocol)

STATUS.md and Sources/surgeon-checks/main.swift were NOT touched;
`git diff HEAD` proves both byte-identical. Two artifacts to apply at
merge:

(a) STATUS.md one-line entry, ready to paste:

**The one document to open.** New top entry: 2026-10-16 (night,
MISSION 2.5 — LIVE ASR) — live on-device dictation with pause/resume
(paused engine, request open — resume continues the same dictation);
EN+ES voice commands ("new paragraph"/"period"/"comma"/"stop
dictation" and "nuevo párrafo"/"punto"/"coma"/"detener dictado") that
punctuate and control and NEVER transcribe as text, boundary-aware so
clinical words ("periodontal", "comatose") pass through; medical
vocabulary biasing — all 50 procedure names + synonyms + 40 surgical
terms wired into the on-device request's contextualStrings (a hint,
not a guarantee — constraint stated in MedicalVocabulary); the
dictated transcript feeds the SAME pipeline input as typed text (one
field, one `AgentPipeline.run`). New ASRChecks suite (11 checks) —
UNREGISTERED per parallel-merge protocol, registration line in the
mission journal; gate 240/0 twice on the committed tree + 251/0 with
the suite registered + 11/0 standalone; drilled ×3 (on-device flag
off → 1 red; URLSession in the ASR path → 1 red; commands-as-text
regression → 3 red) — restored green each time. Journal:
.agents/missions/2026-10-16-live-asr/.

(b) Suite registration line — append to the registry in
`Sources/surgeon-checks/main.swift`, directly after
`SurgeonChecks.__agentPipelineCheckSet,`:

    SurgeonChecks.__asrCheckSet,

(c) Post-registration expectation: 251 checks, 0 failures (verified in
this worktree, run 3 of the trail above).

## Honest boundary (medical vocabulary)

`SFSpeechAudioBufferRecognitionRequest.contextualStrings` is a
best-effort recognition HINT. Apple documents no measurable accuracy
claim for it; the on-device recognizer (the only one this product
uses — `requiresOnDeviceRecognition = true`, unconditional) weights
contextual strings more weakly than the server recognizer this
product refuses to touch. No audio-level improvement was measured
here: this harness has no microphone and no spoken fixture, so any
"measurable improvement" claim would be manufactured. What the
mission pins instead (ASRChecks.testMedicalVocabularyBiasesTheWholeProcedureLibrary):
the vocabulary construction is total (EVERY library procedure name
and synonym — recognition hears "breast aug" as often as the formal
name — plus the curated surgical terms), deterministic
(deduplicated, sorted, byte-stable), sane (≤400 entries), and WIRED —
the controller attaches it to every recognition request it opens.
This is the mission's "honest documented attempt with the framework's
constraints stated" path, accepted as such.

## Stated boundaries

- **Pause semantics**: a paused engine flows no audio into the open
  request. A very long pause may lead the recognizer to end the
  session itself (its own silence behavior); the controller handles
  that honestly — the session stops, the transcript heard so far
  stands. Pause is suspend, never a second recording.
- **Command vocabulary**: fixed EN+ES table, no user customization in
  this mission. The word "coma" is both the Spanish comma command and
  a clinical word; spoken as a standalone word the command wins
  (dictation convention), while "comatose" passes through — pinned by
  testCommandMatchingIsBoundaryAware.
- **Recognition locale**: the controller binds the system-default
  recognizer; ES dictation requires an ES speech voice on the Mac.
  Commands are honored regardless of locale (combined vocabulary).
- **Live transcript rewrite**: partial results rewrite only the
  current recording's segment (recordingBase), exactly as before;
  processing is pure per partial, so no committed text is ever
  reprocessed.

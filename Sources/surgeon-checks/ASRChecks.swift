// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation
@testable import SurgeonKit

// Mission 2.5 checks — the live-ASR gate. The mission's contract,
// pinned end to end:
//
// - voice commands ACT and never transcribe: punctuation commands
//   become punctuation, the stop command stops the session, and no
//   command phrase ever survives into text (EN and ES both);
// - matching is boundary-aware: clinical words that CONTAIN a command
//   ("periodontal", "comatose") pass through untouched;
// - the scribe flow applies the processor on EVERY transcript path
//   (live partial and final commit), and the transcript lands in the
//   same dictation field the typed path uses — one pipeline input;
// - on-device recognition is unconditional, never server-based, and
//   the ASR path carries no network symbol of any kind;
// - the recognition request is biased with the WHOLE procedure library
//   (all names, all synonyms) plus the surgical vocabulary — wired
//   into the request, not just defined;
// - pause suspends audio without ending the recognition request —
//   resume continues the same dictation;
// - recognition unavailable degrades honestly: every refusal names
//   typing as the path, and the deterministic floor stands.
//
// Source pins follow the AgentPipelineChecks precedent: a claim about
// wiring is checked against the wiring that ships, because the glue is
// what silently rots. All fixtures are synthetic (Dr. Synth
// convention); no check touches a microphone or the network.
//
// PARALLEL-MERGE PROTOCOL: this suite is deliberately NOT registered
// in main.swift (three factory lines would conflict there). The
// registration line lives in the mission journal for the supervisor
// to apply at merge; the journal records this suite green standalone
// and the 240/0 regression gate green twice without it.

extension SurgeonChecks {

    // MARK: - Fixtures & helpers

    private var asrRepoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func asrSource(_ relative: String) throws -> String {
        try String(contentsOf: asrRepoRoot.appendingPathComponent(relative), encoding: .utf8)
    }

    /// Whole-word, case-insensitive phrase presence — the same shape
    /// the processor matches with, so the never-transcribe assertions
    /// cannot pass on a technicality (e.g. the phrase surviving with
    /// different casing or embedded in another word).
    private func asrContainsPhrase(_ phrase: String, in text: String) -> Bool {
        guard let regex = try? NSRegularExpression(
            pattern: "\\b\(NSRegularExpression.escapedPattern(for: phrase))\\b",
            options: [.caseInsensitive])
        else { return false }
        let range = NSRange(text.startIndex..., in: text)
        return regex.firstMatch(in: text, range: range) != nil
    }

    /// The body of one function, from its declaration to the next
    /// declaration — for the wiring pins that reason about what a
    /// function does (and must never do).
    private func asrFunctionBody(of declaration: String, in source: String) -> String? {
        guard let start = source.range(of: declaration) else { return nil }
        let rest = source[start.lowerBound...]
        guard let next = rest.range(of: "\n    func ") else { return String(rest) }
        return String(rest[..<next.lowerBound])
    }

    // MARK: - Voice commands act, never transcribe

    /// English commands: "period"/"comma"/"new paragraph" become
    /// punctuation exactly where they were spoken, and none of the
    /// phrases survives as text.
    func testVoiceCommandsPunctuateAndNeverTranscribe() {
        let spoken = "Preoperative diagnosis left carpal tunnel syndrome period "
            + "We proceeded with carpal tunnel release comma left side "
            + "new paragraph Tourniquet time was 25 minutes period"
        let outcome = SpeechCommandProcessor.process(spoken)
        XCTAssertTrue(outcome.text.contains("syndrome. We"), "period must glue to the clause it ends: \(outcome.text)")
        XCTAssertTrue(outcome.text.contains("release, left"), "comma must glue to the word before it: \(outcome.text)")
        XCTAssertTrue(outcome.text.contains("side\n\nTourniquet"), "new paragraph must break the paragraph: \(outcome.text)")
        XCTAssertTrue(outcome.text.contains("minutes."), "a trailing period stays: \(outcome.text)")
        XCTAssertFalse(outcome.stopRequested, "no stop phrase was spoken")
        for phrase in ["period", "comma", "new paragraph"] {
            XCTAssertFalse(asrContainsPhrase(phrase, in: outcome.text),
                           "command phrase \(phrase) transcribed as text — commands act, never transcribe")
        }
    }

    /// Spanish commands: "punto"/"coma"/"nuevo párrafo" behave the
    /// same — the recognizer's locale varies, so the vocabulary is
    /// honored in either language.
    func testSpanishVoiceCommandsPunctuateAndNeverTranscribe() {
        let spoken = "Diagnóstico preoperatorio síndrome del túnel carpiano punto "
            + "Procedimos con la liberación del túnel carpiano coma lado izquierdo "
            + "nuevo párrafo El torniquete estuvo veinticinco minutos punto"
        let outcome = SpeechCommandProcessor.process(spoken)
        XCTAssertTrue(outcome.text.contains("carpiano. Procedimos"), "punto must end the clause: \(outcome.text)")
        XCTAssertTrue(outcome.text.contains("carpiano, lado"), "coma must glue to the word before it: \(outcome.text)")
        XCTAssertTrue(outcome.text.contains("izquierdo\n\nEl"), "nuevo párrafo must break the paragraph: \(outcome.text)")
        XCTAssertFalse(outcome.stopRequested, "no stop phrase was spoken")
        for phrase in ["punto", "coma", "nuevo párrafo"] {
            XCTAssertFalse(asrContainsPhrase(phrase, in: outcome.text),
                           "command phrase \(phrase) transcribed as text — commands act, never transcribe")
        }
    }

    /// The stop command: EN and ES phrases both request the stop and
    /// never remain in the text; plain speech without any command
    /// passes through verbatim with no stop requested.
    func testStopDictationRequestsStopAndNeverTranscribes() {
        let stopFixture = SpeechCommandProcessor.process("Augmentation mammoplasty stop dictation")
        XCTAssertTrue(stopFixture.stopRequested, "stop dictation must request the stop")
        XCTAssertEqual(stopFixture.text.trimmingCharacters(in: .whitespaces), "Augmentation mammoplasty",
                       "the stop phrase must not survive: \(stopFixture.text)")

        let stopIng = SpeechCommandProcessor.process("We closed in layers stop dictating")
        XCTAssertTrue(stopIng.stopRequested, "stop dictating must request the stop")
        XCTAssertFalse(asrContainsPhrase("stop dictating", in: stopIng.text))

        let stopES = SpeechCommandProcessor.process("Cierre por planos detener dictado")
        XCTAssertTrue(stopES.stopRequested, "detener dictado must request the stop")
        XCTAssertEqual(stopES.text.trimmingCharacters(in: .whitespaces), "Cierre por planos",
                       "the stop phrase must not survive: \(stopES.text)")

        let plain = SpeechCommandProcessor.process("The patient was discharged home")
        XCTAssertFalse(plain.stopRequested, "plain speech never requests a stop")
        XCTAssertEqual(plain.text, "The patient was discharged home",
                       "speech without commands passes through verbatim: \(plain.text)")
    }

    /// Boundary awareness: clinical words that CONTAIN a command word
    /// are never mangled — "periodontal" keeps its period, "comatose"
    /// keeps its coma.
    func testCommandMatchingIsBoundaryAware() {
        for clinical in ["Periodontal disease was noted",
                         "The imaging was periodical",
                         "The patient was comatose overnight"] {
            let outcome = SpeechCommandProcessor.process(clinical)
            XCTAssertEqual(outcome.text, clinical,
                           "a clinical word containing a command substring must pass through untouched: \(outcome.text)")
            XCTAssertFalse(outcome.stopRequested)
        }
    }

    // MARK: - The scribe flow boundary (source pins)

    /// Every transcript path routes through the one processor, and the
    /// dictated transcript lands in the SAME field the pipeline reads
    /// for typed text — no parallel voice path exists.
    func testScribeFlowAppliesCommandProcessingOnEveryPath() throws {
        let source = try asrSource("Sources/KestrelSurgicalApp/ScribeModel.swift")
        XCTAssertTrue(source.contains("SpeechCommandProcessor.process"),
                      "the scribe model must delegate to the check-pinned processor")
        let callSites = source.components(separatedBy: "applyVoiceCommands(to:").count - 1
        XCTAssertGreaterThanOrEqual(callSites, 2,
                                    "both transcript paths (live partial and final commit) must pass through the command boundary")
        // The same-input invariant: the pipeline consumes the dictation
        // field itself — what typing fills and what voice fills is one
        // pipeline input.
        XCTAssertTrue(source.contains("AgentPipeline.run"),
                      "the scribe flow must run the one pipeline entry point")
        XCTAssertTrue(source.contains("dictation: dictation"),
                      "the pipeline input must be the dictation field the transcript lands in")
    }

    /// The doctrine line itself: on-device recognition is set
    /// unconditionally — one occurrence, exactly this form, never
    /// conditional, never server-based.
    func testOnDeviceRecognitionIsUnconditionalAndNeverServerBased() throws {
        let source = try asrSource("Sources/KestrelSurgicalApp/DictationController.swift")
        XCTAssertFalse(source.contains("requiresOnDeviceRecognition = false"),
                       "on-device recognition must never be switched off")
        let doctrineLines = source.components(separatedBy: "\n")
            .filter { $0.contains("requiresOnDeviceRecognition") }
        XCTAssertEqual(doctrineLines.count, 1,
                       "the on-device flag must be set exactly once, in one place")
        XCTAssertEqual(doctrineLines.first?.trimmingCharacters(in: .whitespaces),
                       "request.requiresOnDeviceRecognition = true",
                       "the doctrine must be the unconditional literal statement, no condition around it")
    }

    /// No network of any kind in the ASR path: the controller, the
    /// availability core, the command processor, and the vocabulary
    /// carry no network symbols — audio never leaves the machine.
    func testASRPathCarriesNoNetworkSymbols() throws {
        let files = [
            "Sources/KestrelSurgicalApp/DictationController.swift",
            "Sources/SurgeonKit/DictationAvailability.swift",
            "Sources/SurgeonKit/VoiceCommands.swift",
            "Sources/SurgeonKit/MedicalVocabulary.swift",
        ]
        let symbols = ["URLSession", "NSURLConnection", "NWConnection", "CFSocket",
                       "import Network", "socket(", "dataTask"]
        for file in files {
            let source = try asrSource(file)
            for symbol in symbols {
                XCTAssertFalse(source.contains(symbol),
                               "\(file) must not contain the network symbol \(symbol) — audio never leaves this machine")
            }
        }
    }

    /// Medical biasing: the contextual vocabulary carries EVERY
    /// procedure name and EVERY synonym from the fifty-procedure
    /// library plus the curated surgical terms, deduplicated and
    /// deterministic, and the controller actually attaches it to the
    /// recognition request.
    func testMedicalVocabularyBiasesTheWholeProcedureLibrary() throws {
        let vocabulary = MedicalVocabulary.contextualStrings
        XCTAssertFalse(vocabulary.isEmpty)
        XCTAssertGreaterThanOrEqual(vocabulary.count, 90,
                                    "50 names + synonyms + ≥40 surgical terms — a shrinking vocabulary is a biasing regression")
        XCTAssertLessThanOrEqual(vocabulary.count, 400,
                                 "the contextual hint must stay a sane list")
        XCTAssertEqual(vocabulary.count, Set(vocabulary).count, "no duplicate terms")
        XCTAssertEqual(vocabulary, vocabulary.sorted(), "deterministic ordering")
        XCTAssertEqual(MedicalVocabulary.contextualStrings, vocabulary, "construction is deterministic")
        for procedure in ProcedureLibrary.all {
            XCTAssertTrue(vocabulary.contains(procedure.name),
                          "every library procedure name must bias recognition: missing \(procedure.name)")
            for synonym in procedure.synonyms {
                XCTAssertTrue(vocabulary.contains(synonym),
                              "every synonym must bias recognition: missing \(synonym)")
            }
        }
        for term in ["cholecystectomy", "appendectomy", "herniorrhaphy", "tourniquet"] {
            XCTAssertTrue(vocabulary.contains(term),
                          "the common surgical vocabulary must be present: missing \(term)")
        }
        // Wired, not just defined.
        let controller = try asrSource("Sources/KestrelSurgicalApp/DictationController.swift")
        XCTAssertTrue(controller.contains("contextualStrings = MedicalVocabulary.contextualStrings"),
                      "the recognition request must carry the medical vocabulary")
    }

    /// Pause semantics: pauseRecording suspends the audio engine
    /// WITHOUT ending audio or finishing the task — the request stays
    /// open so resume (a paused engine restarts through start())
    /// continues the same dictation; stop resets the paused flag.
    func testPauseSuspendsAudioWithoutEndingTheRequest() throws {
        let source = try asrSource("Sources/KestrelSurgicalApp/DictationController.swift")
        let pause = try XCTUnwrap(asrFunctionBody(of: "func pauseRecording()", in: source),
                                  "pauseRecording must exist")
        XCTAssertTrue(pause.contains("audioEngine.pause()"), "pause must suspend the audio engine")
        XCTAssertFalse(pause.contains("endAudio"), "pausing must never end the recognition audio")
        XCTAssertFalse(pause.contains(".finish("), "pausing must never finish the recognition task")
        let resume = try XCTUnwrap(asrFunctionBody(of: "func resumeRecording()", in: source),
                                   "resumeRecording must exist")
        XCTAssertTrue(resume.contains("try audioEngine.start()"),
                      "resume must restart the paused engine — the same request, the same dictation")
        XCTAssertFalse(resume.contains("endAudio"), "resuming must never end the recognition audio")
        let stop = try XCTUnwrap(asrFunctionBody(of: "func stop()", in: source),
                                 "stop must exist")
        XCTAssertTrue(stop.contains("isPaused = false"), "stopping must clear the paused flag")
    }

    /// Recognition unavailable degrades honestly: EVERY refusal names
    /// typing as the fix, and the availability truth table still
    /// refuses every non-ready cell with its specific refusal.
    func testDictationRefusalsDegradeHonestlyToTyping() {
        for refusal in DictationRefusal.allCases {
            XCTAssertTrue(refusal.message.lowercased().contains("type instead"),
                          "every refusal must end in typing — the deterministic floor: \(refusal.message)")
        }
        XCTAssertEqual(DictationAvailability.readiness(permission: .denied, onDeviceSupported: true, recognizerPresent: true),
                       .refused(.permissionDenied))
        XCTAssertEqual(DictationAvailability.readiness(permission: .granted, onDeviceSupported: false, recognizerPresent: true),
                       .refused(.onDeviceUnavailable))
        XCTAssertEqual(DictationAvailability.readiness(permission: .granted, onDeviceSupported: true, recognizerPresent: false),
                       .refused(.recognizerUnavailable))
        XCTAssertEqual(DictationAvailability.readiness(permission: .granted, onDeviceSupported: true, recognizerPresent: true),
                       .ready)
    }

    /// The new dictation chrome exists in both languages (EN ≠ ES,
    /// both non-empty) and the dictate surface actually reads it.
    func testChromeCarriesTheNewDictationStrings() throws {
        let keys: [AppChromeKey] = [.dictatePause, .dictateResume, .dictatePausedStatus, .dictateVoiceCommandHint]
        for key in keys {
            let en = AppChrome.string(key, language: .en)
            let es = AppChrome.string(key, language: .es)
            XCTAssertFalse(en.isEmpty, "\(key.rawValue): EN must be present")
            XCTAssertFalse(es.isEmpty, "\(key.rawValue): ES must be present")
            XCTAssertNotEqual(en, es, "\(key.rawValue): EN and ES must differ — one language missing its string")
        }
        let view = try asrSource("Sources/KestrelSurgicalApp/DictateView.swift")
        XCTAssertTrue(view.contains("chrome.s(.dictatePause)") && view.contains("chrome.s(.dictateResume)"),
                      "the pause control must read its chrome from the table")
        XCTAssertTrue(view.contains("chrome.s(.dictatePausedStatus)"),
                      "the paused status must read its chrome from the table")
        XCTAssertTrue(view.contains("chrome.s(.dictateVoiceCommandHint)"),
                      "the voice-command hint must read its chrome from the table")
    }

    // MARK: - Suite registration
    //
    // NOT registered in main.swift — the parallel-merge protocol holds
    // main.swift for the supervisor. The registration line (append to
    // the registry, after __agentPipelineCheckSet):
    //
    //     SurgeonChecks.__asrCheckSet,
    //
    // is recorded in .agents/missions/2026-10-16-live-asr/journal.md.

    static let __asrCheckSet = CheckSet(
        suite: "ASRChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testVoiceCommandsPunctuateAndNeverTranscribe") { $0.testVoiceCommandsPunctuateAndNeverTranscribe() },
            .init(name: "testSpanishVoiceCommandsPunctuateAndNeverTranscribe") { $0.testSpanishVoiceCommandsPunctuateAndNeverTranscribe() },
            .init(name: "testStopDictationRequestsStopAndNeverTranscribes") { $0.testStopDictationRequestsStopAndNeverTranscribes() },
            .init(name: "testCommandMatchingIsBoundaryAware") { $0.testCommandMatchingIsBoundaryAware() },
            .init(name: "testScribeFlowAppliesCommandProcessingOnEveryPath") { try $0.testScribeFlowAppliesCommandProcessingOnEveryPath() },
            .init(name: "testOnDeviceRecognitionIsUnconditionalAndNeverServerBased") { try $0.testOnDeviceRecognitionIsUnconditionalAndNeverServerBased() },
            .init(name: "testASRPathCarriesNoNetworkSymbols") { try $0.testASRPathCarriesNoNetworkSymbols() },
            .init(name: "testMedicalVocabularyBiasesTheWholeProcedureLibrary") { try $0.testMedicalVocabularyBiasesTheWholeProcedureLibrary() },
            .init(name: "testPauseSuspendsAudioWithoutEndingTheRequest") { try $0.testPauseSuspendsAudioWithoutEndingTheRequest() },
            .init(name: "testDictationRefusalsDegradeHonestlyToTyping") { $0.testDictationRefusalsDegradeHonestlyToTyping() },
            .init(name: "testChromeCarriesTheNewDictationStrings") { try $0.testChromeCarriesTheNewDictationStrings() },
            .init(name: "testDictationHangPublishesTheHonestSentenceAndSettingPath") { try $0.testDictationHangPublishesTheHonestSentenceAndSettingPath() },
        ])

    /// The model-absent hang gets a sentence, never silence (the
    /// refuse-don't-guess doctrine): a Mac whose on-device speech model
    /// was never installed makes Apple's recognizer hang with zero
    /// callbacks — proven live on the operator's machine (engine starts,
    /// 48 kHz input, no result and no error, ever). The controller
    /// publishes the hang after 8s, the view renders the honest
    /// sentence plus the one-click path to the exact setting.
    func testDictationHangPublishesTheHonestSentenceAndSettingPath() throws {
        let controller = try asrSource("Sources/KestrelSurgicalApp/DictationController.swift")
        XCTAssertTrue(controller.contains("hangNoticeSeconds"), "a bounded honesty window exists")
        XCTAssertTrue(controller.contains("noTranscriptYet"), "the hang publishes a flag the UI can render")
        let view = try asrSource("Sources/KestrelSurgicalApp/DictateView.swift")
        XCTAssertTrue(view.contains("hangNotice"), "the view renders the notice")
        XCTAssertTrue(view.contains("com.apple.Keyboard-Settings.dictation"), "the notice carries the one-click path to the exact setting")
        let chrome = try asrSource("Sources/SurgeonKit/AppChrome.swift")
        for pin in ["dictateNoTranscriptYet", "dictateOpenDictationSettings"] {
            XCTAssertTrue(chrome.contains(pin), "chrome key \(pin) exists (EN/ES parity audited below)")
        }
    }
}

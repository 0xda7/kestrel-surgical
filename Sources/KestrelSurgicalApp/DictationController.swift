// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import AVFoundation
import Speech
import SurgeonKit
import SwiftUI

/// On-device dictation engine: `AVAudioEngine` taps the microphone and an
/// `SFSpeechAudioBufferRecognitionRequest` transcribes the buffer. The
/// privacy doctrine is structural here — the request's on-device-only flag
/// is set once, unconditionally, and there is no server
/// fallback anywhere to reach for. When on-device recognition cannot run,
/// the controller publishes the refusal and the surgeon types.
///
/// This class decides nothing: every verdict comes from SurgeonKit's
/// `DictationAvailability`, whose truth table the check gate pins.
@MainActor
final class DictationController: ObservableObject {

    /// Partial transcription of the current utterance, cumulative (each
    /// result is the whole utterance so far, not a delta).
    @Published private(set) var transcript: String = ""

    /// The latest verdict from `DictationAvailability`; nil until the
    /// first `start()` probes the machine.
    @Published private(set) var readiness: DictationReadiness?

    @Published private(set) var isRecording = false

    /// True when the engine runs but recognition has produced NOTHING
    /// (no result, no error) for longer than the honesty window. On a
    /// Mac whose on-device speech model was never installed, Apple's
    /// framework hangs exactly like this — the doctrine answers with a
    /// sentence, never silence.
    @Published private(set) var noTranscriptYet = false

    private var hangNoticeTask: Task<Void, Never>?
    private static let hangNoticeSeconds: TimeInterval = 8

    /// True while a recording session is PAUSED: the audio engine pulls
    /// no microphone audio, the recognition request stays open, and
    /// Resume continues the SAME dictation — pausing never finalizes.
    @Published private(set) var isPaused = false

    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    deinit {
        // A controller going away mid-recording must not leave the engine
        // running or a task live. The tap closure holds only the request,
        // and the task's handler holds only [weak self] — no cycles.
        recognitionTask?.cancel()
        recognitionRequest?.endAudio()
        audioEngine.inputNode.removeTap(onBus: 0)
        audioEngine.stop()
    }

    // MARK: - Start / stop

    /// Ask authorization (microphone + speech), compute readiness through
    /// `DictationAvailability`, and REFUSE to record on any non-ready
    /// verdict. Only then open the mic.
    func start() async {
        guard !isRecording else { return }

        let recognizer = SFSpeechRecognizer()
        let permission = await Self.resolvePermission()
        let verdict = DictationAvailability.readiness(
            permission: permission,
            onDeviceSupported: recognizer?.supportsOnDeviceRecognition ?? false,
            recognizerPresent: recognizer != nil)
        readiness = verdict

        guard case .ready = verdict, let recognizer else { return }

        do {
            try beginRecording(with: recognizer)
            transcript = ""
            isRecording = true
            beginHangNotice()
        } catch {
            // The audio machinery refused to start. Report through the
            // refusal vocabulary rather than half-starting; never record
            // without every precondition standing.
            readiness = .refused(.recognizerUnavailable)
        }
    }

    /// Finalize the utterance. The last transcript stands; the model is
    /// responsible for committing it into the dictation field.
    func stop() {
        guard isRecording else { return }
        hangNoticeTask?.cancel()
        hangNoticeTask = nil
        noTranscriptYet = false
        isRecording = false
        isPaused = false
        recognitionRequest?.endAudio()
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionTask?.finish()
        recognitionTask = nil
        recognitionRequest = nil
    }

    /// Suspend the microphone while a session runs: the engine stops
    /// pulling audio but the recognition request stays OPEN — no
    /// endAudio, no finished task — so `resumeRecording` continues the
    /// same dictation, same transcript. Pausing while idle (or twice)
    /// is a no-op; the guards refuse every illegal transition.
    func pauseRecording() {
        guard isRecording, !isPaused else { return }
        audioEngine.pause()
        isPaused = true
    }

    /// Continue a paused session: audio flows into the SAME open
    /// recognition request. Resuming while live (or while idle) is a
    /// no-op. If the engine refuses to restart, the session ends
    /// honestly — the transcript heard so far stands; never a
    /// half-live state.
    func resumeRecording() {
        guard isRecording, isPaused else { return }
        do {
            // A paused engine restarts through start() — pause kept the
            // graph and the tap alive, so this is the same dictation.
            try audioEngine.start()
            isPaused = false
        } catch {
            stop()
        }
    }

    // MARK: - Recording plumbing

    private func beginRecording(with recognizer: SFSpeechRecognizer) throws {
        let request = SFSpeechAudioBufferRecognitionRequest()
        // The doctrine, one line, never conditional: recognition runs on
        // this Mac or not at all.
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        // Medical biasing: the whole procedure library plus common
        // surgical vocabulary as a recognition hint. A hint, not a
        // guarantee — MedicalVocabulary states the honest boundary.
        request.contextualStrings = MedicalVocabulary.contextualStrings

        let inputNode = audioEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else {
            // No input device (headless CI, no mic): refuse instead of
            // feeding the recognizer a zero-rate buffer.
            throw DictationStartError.noAudioInput
        }

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor in
                self?.handleRecognition(result: result, error: error)
            }
        }
        recognitionRequest = request

        audioEngine.prepare()
        try audioEngine.start()
    }

    private func handleRecognition(result: SFSpeechRecognitionResult?, error: Error?) {
        hangNoticeTask?.cancel()
        hangNoticeTask = nil
        noTranscriptYet = false
        if let result {
            transcript = result.bestTranscription.formattedString
        }
        if error != nil || result?.isFinal == true {
            stop()
        }
    }

    /// After `hangNoticeSeconds` of a live session with zero recognition
    /// callbacks, publish the honesty flag. The UI's sentence is
    /// conditional by design — a quiet room also yields no partials —
    /// but the model-absent hang never yields ANY callback, ever.
    private func beginHangNotice() {
        hangNoticeTask?.cancel()
        noTranscriptYet = false
        hangNoticeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.hangNoticeSeconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await MainActor.run { self?.noTranscriptYet = self?.isRecording == true && self?.transcript.isEmpty == true }
        }
    }

    // MARK: - Authorization

    private enum DictationStartError: Error {
        case noAudioInput
    }

    /// Probe both permissions, prompting only where the system still
    /// allows a prompt, then combine: dictation needs the microphone AND
    /// the speech recognizer, so any denial/refusal refuses both.
    /// The real permission truth for any readiness probe (first-run
    /// wizard, System Health): microphone AND speech, resolved live —
    /// never assumed. Probing with `.granted` hardcoded once reported
    /// "ready" on machines where the OS would refuse.
    static func currentPermission() async -> DictationPermission {
        await resolvePermission()
    }

    private static func resolvePermission() async -> DictationPermission {
        let microphone = await resolveMicrophonePermission()
        let speech = await resolveSpeechPermission()
        return combine(microphone: microphone, speech: speech)
    }

    private static func resolveMicrophonePermission() async -> DictationPermission {
        let current = microphonePermission(AVCaptureDevice.authorizationStatus(for: .audio))
        guard current == .notDetermined else { return current }
        let granted = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            AVCaptureDevice.requestAccess(for: .audio) { continuation.resume(returning: $0) }
        }
        return granted ? .granted : .denied
    }

    private static func resolveSpeechPermission() async -> DictationPermission {
        let current = speechPermission(SFSpeechRecognizer.authorizationStatus())
        guard current == .notDetermined else { return current }
        return await withCheckedContinuation { (continuation: CheckedContinuation<DictationPermission, Never>) in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: speechPermission(status))
            }
        }
    }

    private static func microphonePermission(_ status: AVAuthorizationStatus) -> DictationPermission {
        switch status {
        case .authorized: return .granted
        case .denied: return .denied
        case .restricted: return .restricted
        case .notDetermined: return .notDetermined
        @unknown default: return .denied
        }
    }

    private static func speechPermission(_ status: SFSpeechRecognizerAuthorizationStatus) -> DictationPermission {
        switch status {
        case .authorized: return .granted
        case .denied: return .denied
        case .restricted: return .restricted
        case .notDetermined: return .notDetermined
        @unknown default: return .denied
        }
    }

    /// Both must stand. Any denial or restriction refuses; an unresolved
    /// prompt stays notDetermined — which refuses — never a silent maybe.
    private static func combine(microphone: DictationPermission, speech: DictationPermission) -> DictationPermission {
        if microphone == .granted && speech == .granted { return .granted }
        if microphone == .denied || speech == .denied { return .denied }
        if microphone == .restricted || speech == .restricted { return .restricted }
        return .notDetermined
    }
}

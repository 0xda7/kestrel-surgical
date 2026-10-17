// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import SurgeonKit
import SwiftUI

/// Synthetic verbose attending-style fixture for the sample button — the
/// same fictional ranges the check fixtures use (Dr. Synth, the 555-01xx
/// phone block, a reserved-style lot), plus a contact line so the teaching
/// copy screen has identifiers to scrub. No real person or identifier
/// appears here or anywhere in this product.
enum SampleDictation {
    static let verbose = """
        This is Dr. Synth dictating. Preoperative diagnosis: bilateral mammary hypoplasia. \
        Postoperative diagnosis: same. We proceeded with bilateral breast augmentation. \
        Three hundred fifty cc — dictated as 350 cc — high profile silicone gel implants \
        from Mentor, lot number SY7N421, were placed in the subpectoral plane. \
        Estimated blood loss was approximately 75 mL. There were no complications. \
        Dressing: steri-strips and a surgical bra. The patient was discharged home. \
        Contact at SSN 555-01-2345 or phone (555) 010-2345 for follow-up.
        """
}

/// Step 1: the dictation. A live match indicator runs the same library
/// matcher the engine will use at parse time, so what the surgeon sees
/// under the editor is exactly what Review will receive — no optimistic
/// preview that parse then contradicts. Chrome follows the live language.
struct DictateView: View {
    @ObservedObject var model: ScribeModel
    @EnvironmentObject var chrome: ChromeLanguage

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(chrome.s(.dictateTitle))
                    .font(.title2.bold())
                Spacer()
                recordButton
                pauseResumeButton
                demoMenu
            }
            matchIndicator
            hangNotice
            TextEditor(text: $model.dictation)
                .font(.body)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(6)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.secondary.opacity(0.35)))
                .accessibilityLabel(chrome.s(.dictateTitle))
            dictationStatus
            Text(chrome.s(.dictateEditorHint))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(chrome.s(.dictateVoiceCommandHint))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(chrome.s(.dictateParseButton)) { model.advance() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.hasDictation)
            }
        }
        .padding(16)
    }

    /// The bundled synthetic cases (plus the classic sample): one menu,
    /// five complete stories, zero real patients. Loading is data
    /// placement only — parsing still waits for the surgeon.
    private var demoMenu: some View {
        Menu {
            ForEach(DemoCases.all, id: \.id) { demo in
                Button {
                    model.loadDemo(demo)
                } label: {
                    Label(demo.title, systemImage: "stethoscope")
                }
                .help(demo.summary)
            }
            Divider()
            Button(chrome.s(.classicSample)) { model.loadSample() }
        } label: {
            Label(chrome.s(.loadDemoMenu), systemImage: "folder.badge.plus")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel(chrome.s(.loadDemoMenu))
    }

    @ViewBuilder
    private var matchIndicator: some View {
        if !model.hasDictation {
            Label(chrome.s(.dictateMatchEmpty), systemImage: "circle.dashed")
                .foregroundStyle(.secondary)
        } else if let name = model.liveProcedureName {
            Label("\(chrome.s(.dictateMatchFound)): \(name)", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        } else {
            Label(chrome.s(.dictateMatchNone), systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
    }    /// The honesty notice: the engine runs but recognition has said
    /// nothing for 8s — the model-absent hang gets a sentence and a
    /// one-click path to the exact setting, never silence.
    private var hangNotice: some View {
        Group {
            if model.dictationController.noTranscriptYet {
                VStack(alignment: .leading, spacing: 6) {
                    Text(chrome.s(.dictateNoTranscriptYet))
                        .font(.callout)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    Button(chrome.s(.dictateOpenDictationSettings)) {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.dictation") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            }
        }
    }



    /// The microphone toggle, wearing its readiness state: recording (stop
    /// icon, prominent), idle, or refused. The label restates the state so
    /// VoiceOver hears what the red tint shows.
    private var recordButton: some View {
        let recording = model.dictationController.isRecording
        return Button {
            model.toggleDictation()
        } label: {
            Label(recording ? chrome.s(.dictateStop) : chrome.s(.dictateStart),
                  systemImage: recording ? "stop.circle.fill" : "mic.circle")
        }
        .buttonStyle(.borderedProminent)
        .tint(recording ? .red : nil)
        .help(recording ? chrome.s(.dictateStop) : chrome.s(.dictateStart))
        .accessibilityLabel(recording ? chrome.s(.dictateStop) : chrome.s(.dictateStart))
    }

    /// Pause/resume, visible only while a session runs: the microphone
    /// suspends without finalizing — resume continues the same
    /// dictation. The label restates the state for VoiceOver.
    @ViewBuilder
    private var pauseResumeButton: some View {
        if model.dictationController.isRecording {
            let paused = model.dictationController.isPaused
            Button {
                model.pauseOrResumeDictation()
            } label: {
                Label(paused ? chrome.s(.dictateResume) : chrome.s(.dictatePause),
                      systemImage: paused ? "play.circle" : "pause.circle")
            }
            .buttonStyle(.bordered)
            .help(paused ? chrome.s(.dictateResume) : chrome.s(.dictatePause))
            .accessibilityLabel(paused ? chrome.s(.dictateResume) : chrome.s(.dictatePause))
        }
    }

    /// Dictation state under the field: paused while paused, live while
    /// recording, otherwise the latest refusal in warning style
    /// (refusals — engine output — stay in the engine's pinned clinical
    /// vocabulary).
    @ViewBuilder
    private var dictationStatus: some View {
        if model.dictationController.isPaused {
            Label(chrome.s(.dictatePausedStatus), systemImage: "pause.circle")
                .foregroundStyle(.secondary)
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
        } else if model.dictationController.isRecording {
            Label(chrome.s(.dictateListening), systemImage: "waveform")
                .foregroundStyle(.red)
                .font(.caption)
        } else if case .refused(let refusal) = model.dictationController.readiness {
            Label(refusal.message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }
}

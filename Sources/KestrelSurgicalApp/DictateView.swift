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
/// preview that parse then contradicts.
struct DictateView: View {
    @ObservedObject var model: ScribeModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Dictation")
                    .font(.title2.bold())
                Spacer()
                recordButton
                demoMenu
            }
            matchIndicator
            TextEditor(text: $model.dictation)
                .font(.body)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(6)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.secondary.opacity(0.35)))
                .accessibilityLabel("Dictation text")
                .accessibilityHint("Type, paste, or dictate the case here")
            dictationStatus
            Text("Type, paste, or dictate on this Mac. Recognition and extraction are deterministic — the same text always parses the same way. Dictation runs entirely on-device; nothing is sent to any server.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Parse → Review") { model.advance() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!model.hasDictation)
                    .help("Parse the dictation and open the review screen (⌘⏎)")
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
            Button("Classic verbose sample (Dr. Synth)") { model.loadSample() }
                .help("The synthetic Dr. Synth verbose dictation")
        } label: {
            Label("Load Demo…", systemImage: "folder.badge.plus")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Load one of the bundled synthetic demo cases — fictional, no real patients")
        .accessibilityLabel("Load demo case")
        .accessibilityHint("Loads one of five synthetic cases into the dictation field")
    }

    @ViewBuilder
    private var matchIndicator: some View {
        if !model.hasDictation {
            Label("Start dictating, or load the synthetic sample.", systemImage: "circle.dashed")
                .foregroundStyle(.secondary)
        } else if let name = model.liveProcedureName {
            Label("Library match: \(name)", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        } else {
            Label(
                "No library match yet — name a procedure (for example \"breast aug\"), or pick one on the review screen.",
                systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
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
            Label(recording ? "Stop Dictation" : "Dictate…",
                  systemImage: recording ? "stop.circle.fill" : "mic.circle")
        }
        .buttonStyle(.borderedProminent)
        .tint(recording ? .red : nil)
        .help("On-device dictation — audio and recognition never leave this Mac")
        .accessibilityLabel(recording ? "Stop dictation" : "Start dictation")
        .accessibilityHint("Recognition runs entirely on this Mac")
    }

    /// Dictation state under the field: live while recording, otherwise the
    /// latest refusal in warning style (refusals name the fix; typing is
    /// always offered).
    @ViewBuilder
    private var dictationStatus: some View {
        if model.dictationController.isRecording {
            Label("Listening — recognition is running on this Mac.", systemImage: "waveform")
                .foregroundStyle(.red)
                .font(.caption)
        } else if case .refused(let refusal) = model.dictationController.readiness {
            Label(refusal.message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

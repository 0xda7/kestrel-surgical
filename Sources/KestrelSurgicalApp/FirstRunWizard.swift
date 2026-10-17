// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Speech
import SurgeonKit
import SwiftUI

/// The first-run wizard (Phase 1 — the Human Shell): four honest steps
/// between the EULA and the workspace, so no operator ever lands on a
/// silent product again. Language → surgeon identity → dictation
/// readiness (with the one-click OS fix) → engine reachability (with
/// the pinned default). Completion is RECORDED (per machine, like the
/// EULA) and the wizard never nags again; every step is skippable
/// except language, and every refusal carries its sentence.
///
/// The wizard decides nothing clinical: it configures chrome language,
/// records the signing name for the practice profile, and PROBES the
/// machine's dictation and engine readiness — reporting what it finds.
@MainActor
final class FirstRunController: ObservableObject {

    enum Step: Int, CaseIterable {
        case language = 0
        case identity = 1
        case dictation = 2
        case engine = 3
    }

    @Published var step: Step = .language
    @Published var showWizard: Bool
    @Published var surgeonName: String = ""
    @Published private(set) var dictationVerdict: String?
    @Published private(set) var dictationNotReady = false
    @Published private(set) var engineVerdict: String?
    @Published private(set) var engineTesting = false

    private static let iso = ISO8601DateFormatter()

    private let directory: URL

    init(directory: URL = EULAAcceptanceStore.defaultDirectory()) {
        self.directory = directory
        self.showWizard = !Self.isCompleted(at: directory)
    }

    // MARK: - Completion record (per machine, like the EULA)

    private static func recordURL(_ directory: URL) -> URL {
        directory.appendingPathComponent("first-run-complete.json", isDirectory: false)
    }

    static func isCompleted(at directory: URL) -> Bool {
        FileManager.default.fileExists(atPath: recordURL(directory).path)
    }

    /// The wizard's single write: the completion record. The surgeon
    /// name rides along so the practice profile can prefill from it.
    func complete(surgeon: String) {
        let record: [String: String] = [
            "completedAtUTC": Self.iso.string(from: Date()),
            "surgeon": surgeon,
        ]
        if let data = try? JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted]) {
            try? data.write(to: Self.recordURL(directory))
        }
        showWizard = false
    }

    // MARK: - Probes (report, never decide)

    /// Probe dictation readiness through the same availability truth
    /// table the Dictate surface uses.
    func probeDictation() {
        let recognizer = SFSpeechRecognizer()
        Task { @MainActor in
            let permission = await DictationController.currentPermission()
            let verdict = DictationAvailability.readiness(
                permission: permission,
                onDeviceSupported: recognizer?.supportsOnDeviceRecognition ?? false,
                recognizerPresent: recognizer != nil)
            if case .ready = verdict {
                self.dictationVerdict = "OK"
                self.dictationNotReady = false
            } else {
                self.dictationVerdict = nil
                self.dictationNotReady = true
            }
        }
    }

    /// Probe the pinned default engine endpoint — the same transport
    /// Test Connection uses. Reports the honest sentence either way.
    func probeEngine() {
        engineTesting = true
        let client = EndpointClient(
            endpoint: InferenceProvider.defaultEndpoint,
            defaults: .standard,
            audit: AuditLogStore(directory: AuditLogStore.defaultDirectory()))
        Task { @MainActor in
            defer { self.engineTesting = false }
            switch await client.probe() {
            case .success:
                self.engineVerdict = "OK"
            case .failure(let error):
                self.engineVerdict = error.sentence
            }
        }
    }
}

/// The wizard surface: an overlay with the same shape as the EULA
/// gate — no window machinery, a hit-blocking backdrop, skippable
/// steps with honest sentences, and a recorded finish.
struct FirstRunWizardView: View {
    @EnvironmentObject var chrome: ChromeLanguage
    @ObservedObject var controller: FirstRunController
    @FocusState private var identityFieldFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            stepBody
            Divider()
            footer
        }
        .frame(width: 560, height: 420)
        .background(.background)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "cross.case.fill")
                .foregroundStyle(.teal)
                .font(.title2)
            VStack(alignment: .leading, spacing: 2) {
                Text(chrome.s(.wizardTitle))
                    .font(.title3.bold())
                Text(chrome.s(.wizardSubtitle))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(16)
    }

    @ViewBuilder
    private var stepBody: some View {
        Group {
            switch controller.step {
            case .language: languageStep
            case .identity: identityStep
            case .dictation: dictationStep
            case .engine: engineStep
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(16)
    }

    private var languageStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(chrome.s(.wizardLanguagePrompt))
                .font(.body)
            HStack(spacing: 16) {
                ForEach([CommsLanguage.en, .es], id: \.rawValue) { choice in
                    Button {
                        chrome.choose(choice)
                    } label: {
                        VStack(spacing: 4) {
                            Text(choice == .en ? "English" : "Español")
                                .font(.title3)
                            Text(choice == .en ? "EN" : "ES")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(width: 120, height: 64)
                    }
                    .buttonStyle(.bordered)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(chrome.language == choice ? Color.teal : .clear, lineWidth: 2))
                }
            }
            Spacer()
        }
    }

    private var identityStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(chrome.s(.wizardIdentityPrompt))
                .font(.body)
            TextField(chrome.s(.wizardIdentityPlaceholder), text: $controller.surgeonName)
                .textFieldStyle(.roundedBorder)
                .focused($identityFieldFocused)
            Text(chrome.s(.wizardIdentityNote))
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
        }
    }

    private var dictationStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(chrome.s(.wizardDictationPrompt))
                .font(.body)
            HStack {
                Button(chrome.s(.wizardDictationProbe)) { controller.probeDictation() }
                    .buttonStyle(.borderedProminent)
                if let verdict = controller.dictationVerdict {
                    Text(verdict)
                        .font(.callout)
                        .foregroundStyle(.green)
                        .textSelection(.enabled)
                }
                if controller.dictationNotReady {
                    Text(chrome.s(.wizardDictationNotReady))
                        .font(.callout)
                        .foregroundStyle(.orange)
                        .textSelection(.enabled)
                }
            }
            Text(chrome.s(.wizardDictationNote))
                .font(.callout)
                .foregroundStyle(.secondary)
            Button(chrome.s(.dictateOpenDictationSettings)) {
                if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.dictation") {
                    NSWorkspace.shared.open(url)
                }
            }
            Spacer()
        }
    }

    private var engineStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(chrome.s(.wizardEnginePrompt))
                .font(.body)
            HStack {
                Button(chrome.s(.wizardEngineProbe)) { controller.probeEngine() }
                    .buttonStyle(.borderedProminent)
                    .disabled(controller.engineTesting)
                if controller.engineTesting {
                    ProgressView()
                }
                if let verdict = controller.engineVerdict {
                    Text(verdict == "OK" ? chrome.s(.wizardEngineReachable) : verdict)
                        .font(.callout)
                        .foregroundStyle(verdict == "OK" ? .green : .orange)
                        .textSelection(.enabled)
                }
            }
            Text(chrome.s(.wizardEngineNote))
                .font(.callout)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            Spacer()
        }
    }

    private var footer: some View {
        HStack {
            if controller.step.rawValue > 0 {
                Button(chrome.s(.wizardBack)) {
                    withAnimation { controller.step = FirstRunController.Step(rawValue: controller.step.rawValue - 1) ?? .language }
                }
            }
            Spacer()
            if controller.step != .language {
                Button(chrome.s(.wizardSkip)) {
                    withAnimation { controller.step = .engine }
                }
                .foregroundStyle(.secondary)
            }
            Button(controller.step == .engine ? chrome.s(.wizardDone) : chrome.s(.wizardNext)) {
                identityFieldFocused = false
                if let next = FirstRunController.Step(rawValue: controller.step.rawValue + 1) {
                    withAnimation { controller.step = next }
                } else {
                    controller.complete(surgeon: controller.surgeonName)
                }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(16)
    }
}

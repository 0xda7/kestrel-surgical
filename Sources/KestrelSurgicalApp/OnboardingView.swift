// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import SurgeonKit
import SwiftUI

/// First-launch state holder. Forwards to FirstLaunchStore for every
/// decision — which language, whether onboarding already ran — so this
/// class holds and publishes, never decides.
@MainActor
final class FirstLaunchController: ObservableObject {
    enum Step: Int, CaseIterable {
        case language = 0
        case privacy
        case tour
    }

    /// The chosen UI language, preselected from what is already stored
    /// (a re-run after removing only the onboarded key keeps the choice).
    @Published var language: CommsLanguage
    /// Drives MainWindow's sheet: true only until onboarding completes.
    @Published var showOnboarding: Bool
    @Published private(set) var step: Step = .language

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        let state = FirstLaunchStore.state(defaults: defaults)
        self.defaults = defaults
        self.language = state.language ?? .en
        self.showOnboarding = !state.onboarded
    }

    var isLastStep: Bool { step == .tour }

    var canGoBack: Bool { step != .language }

    func goBack() {
        guard let previous = Step(rawValue: step.rawValue - 1) else { return }
        step = previous
    }

    func advance() {
        guard let next = Step(rawValue: step.rawValue + 1) else { return }
        step = next
    }

    /// The language choice persists the moment it is made, and the whole
    /// flow re-renders in the chosen language immediately — the surgeon
    /// sees the choice take effect on the very screen that made it.
    func choose(_ language: CommsLanguage) {
        self.language = language
        FirstLaunchStore.setLanguage(language, defaults: defaults)
    }

    /// "See it work": the synthetic Dr. Synth dictation loads into the
    /// scribe (the existing sample loader), onboarding is marked
    /// complete, and the sheet closes onto a populated main window.
    func finish(model: ScribeModel) {
        model.loadSample()
        FirstLaunchStore.completeOnboarding(defaults: defaults)
        showOnboarding = false
    }
}

/// The three-screen first-launch sheet: 1) language, 2) the privacy
/// doctrine in plain words, 3) the sample tour. Everything renders in
/// the chosen language; every string is fixed data, never generated.
struct OnboardingView: View {
    @ObservedObject var model: ScribeModel
    @ObservedObject var controller: FirstLaunchController

    private var copy: OnboardingCopy { OnboardingCopy(for: controller.language) }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            stepContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            navigationBar
        }
        .frame(width: 560, height: 460)
    }

    // MARK: - Chrome

    private var header: some View {
        VStack(spacing: 6) {
            Text("Kestrel Surgical")
                .font(.title2.bold())
            Text(copy.stepTitle)
                .font(.callout)
                .foregroundStyle(.secondary)
            stepDots
        }
        .padding(.vertical, 18)
    }

    private var stepDots: some View {
        HStack(spacing: 8) {
            ForEach(FirstLaunchController.Step.allCases, id: \.rawValue) { step in
                Circle()
                    .fill(step == controller.step ? Color.accentColor : Color.secondary.opacity(0.3))
                    .frame(width: 7, height: 7)
            }
        }
    }

    private var navigationBar: some View {
        HStack(spacing: 12) {
            if controller.canGoBack {
                Button(copy.back) { controller.goBack() }
            }
            Spacer()
            if controller.isLastStep {
                Button(copy.seeItWork) { controller.finish(model: model) }
                    .buttonStyle(.borderedProminent)
            } else {
                Button(copy.next) { controller.advance() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.rightArrow, modifiers: .command)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: - Steps

    @ViewBuilder
    private var stepContent: some View {
        switch controller.step {
        case .language: languageStep
        case .privacy: privacyStep
        case .tour: tourStep
        }
    }

    private var languageStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(copy.languageHeading)
                .font(.title3.bold())
            languageOption(.en, label: "English")
            languageOption(.es, label: "Español")
            Spacer()
            Text(copy.languageNote)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(maxWidth: 480, alignment: .leading)
    }

    private func languageOption(_ language: CommsLanguage, label: String) -> some View {
        let selected = controller.language == language
        return Button {
            controller.choose(language)
        } label: {
            HStack {
                Text(label)
                    .font(.title3)
                    .foregroundStyle(.primary)
                Spacer()
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(selected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.03)))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(selected ? Color.accentColor : Color.secondary.opacity(0.3)))
        }
        .buttonStyle(.plain)
    }

    private var privacyStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(copy.privacyHeading)
                    .font(.title3.bold())
                doctrineRow("desktopcomputer.and.iphone", copy.doctrineLocalTitle, copy.doctrineLocalBody)
                doctrineRow("cloud.slash", copy.doctrineCloudTitle, copy.doctrineCloudBody)
                doctrineRow("checkmark.seal", copy.doctrineSignTitle, copy.doctrineSignBody)
            }
            .padding(24)
            .frame(maxWidth: 500, alignment: .leading)
        }
    }

    private func doctrineRow(_ symbol: String, _ title: String, _ body: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                Text(body)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var tourStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(copy.tourHeading)
                .font(.title3.bold())
            Text(copy.tourBody)
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
            Label(copy.tourSynthetic, systemImage: "questionmark.circle")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: 480, alignment: .leading)
    }
}

/// Fixed EN/ES strings for the three onboarding screens. Authored as
/// data against the comms bundle conventions (formal usted, plain words).
private struct OnboardingCopy {
    let stepTitle: String
    let back: String
    let next: String
    let seeItWork: String

    let languageHeading: String
    let languageNote: String

    let privacyHeading: String
    let doctrineLocalTitle: String
    let doctrineLocalBody: String
    let doctrineCloudTitle: String
    let doctrineCloudBody: String
    let doctrineSignTitle: String
    let doctrineSignBody: String

    let tourHeading: String
    let tourBody: String
    let tourSynthetic: String

    init(for language: CommsLanguage) {
        switch language {
        case .en:
            stepTitle = "First launch — 3 steps"
            back = "Back"
            next = "Next"
            seeItWork = "See It Work"
            languageHeading = "Choose your language"
            languageNote = "You can change this any time; patient sheets and consent explainers are available in both languages."
            privacyHeading = "Privacy, in plain words"
            doctrineLocalTitle = "Everything stays on this Mac."
            doctrineLocalBody = "Your dictation, notes, and patient information are processed and stored on this computer only."
            doctrineCloudTitle = "The cloud is never used."
            doctrineCloudBody = "No audio, no text, no identifiers are ever sent to any server."
            doctrineSignTitle = "The surgeon signs every note."
            doctrineSignBody = "Kestrel drafts; you review, correct, and sign. Nothing leaves this machine without you."
            tourHeading = "See it work"
            tourBody = "Load the synthetic Dr. Synth sample dictation into the scribe and walk the three steps yourself: Dictate, Review, Output."
            tourSynthetic = "Dr. Synth is fictional — the sample contains no real patient."
        case .es:
            stepTitle = "Primer inicio — 3 pasos"
            back = "Atrás"
            next = "Siguiente"
            seeItWork = "Verlo funcionar"
            languageHeading = "Elija su idioma"
            languageNote = "Puede cambiarlo en cualquier momento; las hojas para el paciente y las explicaciones de consentimiento existen en ambos idiomas."
            privacyHeading = "Privacidad, en palabras simples"
            doctrineLocalTitle = "Todo permanece en esta Mac."
            doctrineLocalBody = "El dictado, las notas y los datos del paciente se procesan y se guardan únicamente en esta computadora."
            doctrineCloudTitle = "La nube nunca se usa."
            doctrineCloudBody = "Ningún audio, texto ni identificador se envía a ningún servidor."
            doctrineSignTitle = "El cirujano firma cada nota."
            doctrineSignBody = "Kestrel redacta; usted revisa, corrige y firma. Nada sale de esta computadora sin usted."
            tourHeading = "Véalo funcionar"
            tourBody = "Cargue el dictado sintético de muestra del Dr. Synth y recorra usted mismo los tres pasos: Dictar, Revisar, Exportar."
            tourSynthetic = "El Dr. Synth es ficticio — la muestra no contiene ningún paciente real."
        }
    }
}

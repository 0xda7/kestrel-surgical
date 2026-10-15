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
/// doctrine in plain words, 3) the sample tour. Everything renders in the
/// chosen language; every string is fixed data from SurgeonKit's
/// OnboardingCopy table (check-gated for EN/ES parity), never generated
/// and never defined here.
struct OnboardingView: View {
    @ObservedObject var model: ScribeModel
    @ObservedObject var controller: FirstLaunchController

    private func copy(_ key: OnboardingTextKey) -> String {
        OnboardingCopy.string(key, language: controller.language)
    }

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
            Text(copy(.stepTitle))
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
        // Purely decorative: the header text already states the step.
        .accessibilityHidden(true)
    }

    private var navigationBar: some View {
        HStack(spacing: 12) {
            if controller.canGoBack {
                Button(copy(.back)) { controller.goBack() }
            }
            Spacer()
            if controller.isLastStep {
                Button(copy(.seeItWork)) { controller.finish(model: model) }
                    .buttonStyle(.borderedProminent)
            } else {
                Button(copy(.next)) { controller.advance() }
                    .buttonStyle(.borderedProminent)
                    // Return advances the sheet — the sheet-default pattern
                    // (cataloged scope .sheet). ⌘→ belongs to the scribe
                    // flow alone; two controls answering one key is the
                    // ambiguity the shortcut catalog exists to prevent.
                    .keyboardShortcut(.defaultAction)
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
            Text(copy(.languageHeading))
                .font(.title3.bold())
            languageOption(.en, label: "English")
            languageOption(.es, label: "Español")
            Spacer()
            Text(copy(.languageNote))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(maxWidth: 480, alignment: .leading)
    }

    @EnvironmentObject var chrome: ChromeLanguage

    private func languageOption(_ language: CommsLanguage, label: String) -> some View {
        let selected = controller.language == language
        return Button {
            controller.choose(language)
            // The first-launch choice drives the LIVE language too — the
            // surgeon finishes onboarding onto the UI they just chose,
            // not after a relaunch (the "language choice ignored"
            // finding, killed on its last surviving path).
            chrome.choose(language)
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
                Text(copy(.privacyHeading))
                    .font(.title3.bold())
                doctrineRow("desktopcomputer.and.iphone", copy(.doctrineLocalTitle), copy(.doctrineLocalBody))
                doctrineRow("cloud.slash", copy(.doctrineCloudTitle), copy(.doctrineCloudBody))
                doctrineRow("checkmark.seal", copy(.doctrineSignTitle), copy(.doctrineSignBody))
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
            Text(copy(.tourHeading))
                .font(.title3.bold())
            Text(copy(.tourBody))
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
            Label(copy(.tourSynthetic), systemImage: "questionmark.circle")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: 480, alignment: .leading)
    }
}

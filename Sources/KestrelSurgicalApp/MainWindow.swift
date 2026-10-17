// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import SurgeonKit
import SwiftUI

/// The scribe section's content: the step indicator, the active step's
/// view, and the navigation bar. The bar is where refusals bite — forward
/// is disabled with the blocking refusal shown beside it, so navigation
/// can never quietly outrun the core's willingness to build the note.
/// The flow-level dialogs (onboarding, ⌘N confirmation) present from the
/// workspace root, above every section. All chrome follows the live
/// language (ChromeLanguage).
struct MainWindow: View {
    @ObservedObject var model: ScribeModel
    @ObservedObject var exporter: NoteExporter
    @ObservedObject var practice: PracticeSettingsController
    @EnvironmentObject var chrome: ChromeLanguage
    @Environment(\.openWindow) private var openWindow

    private var forwardTitle: String {
        switch model.step {
        case .dictate: return chrome.s(.forwardParse)
        case .review: return chrome.s(.forwardGenerate)
        case .output: return chrome.s(.forwardDone)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            StepIndicator(step: model.step)
            Divider()
            currentStep
            Divider()
            navigationBar
        }
        .frame(minWidth: 780, minHeight: 520)
    }

    @ViewBuilder
    private var currentStep: some View {
        switch model.step {
        case .dictate: DictateView(model: model)
        case .review: ReviewView(model: model, practice: practice)
        case .output: OutputView(model: model, exporter: exporter)
        }
    }

    private var navigationBar: some View {
        HStack(spacing: 12) {
            Button(chrome.s(.navBack)) { model.goBack() }
                .disabled(!model.canGoBack)
            Button {
                openWindow(id: WorkspaceWindowID.knowledge)
            } label: {
                Label(chrome.s(.navKnowledge), systemImage: "books.vertical")
            }
            .help(chrome.s(.navKnowledge))
            Spacer()
            if model.step == .review, let blocker = model.outputBlocker {
                Label(blocker, systemImage: "exclamationmark.triangle.fill")
                    .labelStyle(.titleAndIcon)
                    .foregroundStyle(.orange)
                    .font(.callout)
                    .lineLimit(3)
                    .truncationMode(.tail)
                    .frame(maxWidth: 420)
                    .help(blocker)
                    .accessibilityLabel("\(chrome.s(.blockedPrefix)) \(blocker)")
            }
            Spacer()
            Button(forwardTitle) { model.advance() }
                .keyboardShortcut(.rightArrow, modifiers: .command)
                .buttonStyle(.borderedProminent)
                .disabled(!model.canAdvance)
                .accessibilityHint(hintForForward)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    /// What VoiceOver says about the forward control's effect, per step —
    /// the same sentence-sighted surgeons read on the button.
    private var hintForForward: String {
        switch model.step {
        case .dictate: return chrome.s(.forwardParse)
        case .review: return chrome.s(.forwardGenerate)
        case .output: return chrome.s(.forwardDone)
        }
    }
}

/// One stage of the indicator strip.
private struct IndicatorStage: Identifiable {
    let number: Int
    let label: String
    let value: ScribeStep
    var id: Int { number }
}

/// 1 Dictate · 2 Review · 3 Output — where the surgeon is, and what is
/// done. The strip reads as one progress sentence, not a dozen
/// decorative shapes.
private struct StepIndicator: View {
    let step: ScribeStep
    @EnvironmentObject var chrome: ChromeLanguage

    private var stages: [IndicatorStage] {
        [
            IndicatorStage(number: 1, label: chrome.s(.stepDictate), value: .dictate),
            IndicatorStage(number: 2, label: chrome.s(.stepReview), value: .review),
            IndicatorStage(number: 3, label: chrome.s(.stepOutput), value: .output),
        ]
    }

    var body: some View {
        HStack(spacing: 14) {
            ForEach(stages) { stage in
                if stage.number > 1 {
                    Rectangle()
                        .fill(Color.secondary.opacity(0.35))
                        .frame(width: 44, height: 1)
                        .accessibilityHidden(true)
                }
                stageBadge(stage)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
        .accessibilityValue("\(stageRank(step) + 1) / 3")
    }

    /// "Dictate, current. Review, not started." — the same information
    /// the colors carry, in words, in the app's language.
    private var accessibilitySummary: String {
        stages
            .map { stage in
                let name = stage.label
                if stage.value == step { return "\(name), \(chrome.s(.indicatorCurrent))" }
                return stageRank(stage.value) < stageRank(step)
                    ? "\(name), \(chrome.s(.indicatorDone))"
                    : "\(name), \(chrome.s(.indicatorNotStarted))"
            }
            .joined(separator: ". ")
    }

    private func stageBadge(_ stage: IndicatorStage) -> some View {
        let isCurrent = stage.value == step
        let isDone = stageRank(stage.value) < stageRank(step)
        return HStack(spacing: 7) {
            ZStack {
                Circle()
                    .fill(isCurrent ? Color.accentColor
                        : isDone ? Color.green.opacity(0.8)
                        : Color.secondary.opacity(0.25))
                    .frame(width: 21, height: 21)
                if isDone {
                    Image(systemName: "checkmark")
                        .font(.caption2.bold())
                        .foregroundStyle(.white)
                } else {
                    Text(verbatim: "\(stage.number)")
                        .font(.caption.bold())
                        .foregroundStyle(isCurrent ? .white : .secondary)
                }
            }
            Text(stage.label)
                .font(.callout.weight(isCurrent ? .semibold : .regular))
                .foregroundStyle(isCurrent ? .primary : .secondary)
        }
    }

    private func stageRank(_ value: ScribeStep) -> Int {
        switch value {
        case .dictate: 0
        case .review: 1
        case .output: 2
        }
    }
}

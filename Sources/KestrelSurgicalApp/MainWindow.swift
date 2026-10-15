// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import SurgeonKit
import SwiftUI

/// Window content: the step indicator, the active step's view, and the
/// navigation bar. The bar is where refusals bite — forward is disabled
/// with the blocking refusal shown beside it, so navigation can never
/// quietly outrun the core's willingness to build the note.
struct MainWindow: View {
    @StateObject private var model = ScribeModel()
    @StateObject private var firstLaunch = FirstLaunchController()
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 0) {
            StepIndicator(step: model.step)
            Divider()
            currentStep
            Divider()
            navigationBar
        }
        .frame(minWidth: 780, minHeight: 520)
        // First launch only: the sheet's controller reads the onboarded
        // key, so a completed onboarding never resurfaces on later runs.
        .sheet(isPresented: $firstLaunch.showOnboarding) {
            OnboardingView(model: model, controller: firstLaunch)
                .interactiveDismissDisabled()
        }
    }

    @ViewBuilder
    private var currentStep: some View {
        switch model.step {
        case .dictate: DictateView(model: model)
        case .review: ReviewView(model: model)
        case .output: OutputView(model: model)
        }
    }

    private var navigationBar: some View {
        HStack(spacing: 12) {
            Button("Back") { model.goBack() }
                .keyboardShortcut(.leftArrow, modifiers: .command)
                .disabled(!model.canGoBack)
            Button {
                openWindow(id: "knowledge")
            } label: {
                Label("Knowledge…", systemImage: "books.vertical")
            }
            .keyboardShortcut("k", modifiers: .command)
            .help("Ask the bundled patient-education knowledge base — answers with citations, or an honest abstention (⌘K)")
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
            }
            Spacer()
            Button(model.forwardTitle) { model.advance() }
                .keyboardShortcut(.rightArrow, modifiers: .command)
                .buttonStyle(.borderedProminent)
                .disabled(!model.canAdvance)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

/// One stage of the indicator strip.
private struct IndicatorStage: Identifiable {
    let number: Int
    let label: String
    let value: ScribeStep
    var id: Int { number }
}

/// 1 Dictate · 2 Review · 3 Output — where the surgeon is, and what is done.
private struct StepIndicator: View {
    let step: ScribeStep

    private var stages: [IndicatorStage] {
        [
            IndicatorStage(number: 1, label: "Dictate", value: .dictate),
            IndicatorStage(number: 2, label: "Review", value: .review),
            IndicatorStage(number: 3, label: "Output", value: .output),
        ]
    }

    var body: some View {
        HStack(spacing: 14) {
            ForEach(stages) { stage in
                if stage.number > 1 {
                    Rectangle()
                        .fill(Color.secondary.opacity(0.35))
                        .frame(width: 44, height: 1)
                }
                stageBadge(stage)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
        .padding(.bottom, 8)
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

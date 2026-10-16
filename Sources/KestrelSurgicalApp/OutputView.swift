// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import SurgeonKit
import SwiftUI

/// Step 3: the finished artifacts — the note, the approved codes, the
/// teaching copy with its risk badge. Output is read-only; nothing here
/// mutates the parse. Every out-of-app action goes through the shared
/// `NoteExporter` — the same controller the File and Edit menu items
/// drive — so the button on this screen and its menu twin can never run
/// drive — so the button on this screen and its menu twin can never run
/// two different sequences. The exporter's dialogs (write failure,
/// teaching-copy acknowledgment, patient sheet) present from the
/// workspace root, wherever the menu fired from.
struct OutputView: View {
    @ObservedObject var model: ScribeModel
    @ObservedObject var exporter: NoteExporter
    @EnvironmentObject var chrome: ChromeLanguage
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 0) {
            actionBar
            Divider()
            HSplitView {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        noteSection
                        approvedCodesSection
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minWidth: 420, maxWidth: .infinity)
                ScrollView {
                    teachingSection
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minWidth: 320, idealWidth: 380, maxWidth: 520)
            }
        }
    }

    // MARK: - Actions

    private var actionBar: some View {
        HStack(spacing: 12) {
            Button(chrome.s(.outputCopyNote)) { exporter.copyNote(model: model) }
                .disabled(model.notePlainText == nil)
            Button(chrome.s(.outputCopyTeaching)) { exporter.requestTeachingRelease(.copyTeaching, model: model) }
            Button(chrome.s(.outputPatientSheet)) { exporter.requestPatientSheet(model: model) }
                .disabled(model.parse?.procedure == nil)
            Spacer()
            Button(chrome.s(.outputExportText)) { exporter.requestTeachingRelease(.exportText, model: model) }
                .disabled(model.exportDocument.isEmpty)
            Button(chrome.s(.outputExportPDF)) { exporter.requestTeachingRelease(.exportPDF, model: model) }
                .buttonStyle(.borderedProminent)
                .disabled(model.exportDocument.isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: - Artifacts

    private var noteSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(chrome.s(.outputNoteHeading))
                .font(.headline)
            if let text = model.notePlainText {
                Text(text)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.03)))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.25)))
            } else {
                Label(chrome.s(.outputNoteRefused), systemImage: "exclamationmark.octagon.fill")
                    .foregroundStyle(.orange)
            }
        }
    }

    private var approvedCodesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(chrome.s(.outputCodesHeading))
                .font(.headline)
            if model.approvedCodes.isEmpty {
                Text(chrome.s(.outputNoCodes))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(model.approvedCodes, id: \.rendered) { code in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(code.rendered)
                            .font(.system(.body, design: .monospaced).bold())
                        Text(code.rationale)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private var teachingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(chrome.s(.outputTeachingHeading))
                    .font(.headline)
                Spacer()
                if let grade = model.teachingRiskGrade {
                    riskBadge(grade)
                }
                // The scrub surface as a destination (mission 5.1): the
                // teaching copy's own Guardian — same dictation, same
                // core, walked candidate-by-candidate.
                Button(chrome.s(.phiguardOpenWorkspace)) {
                    openWindow(id: WorkspaceWindowID.phiguard)
                }
                .buttonStyle(.bordered)
                .disabled(model.parse == nil)
                .help(chrome.s(.phiguardOpenHelp))
            }
            deIdSuggestionsSection
            Text(model.teachingCopy.scrubbed)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.03)))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.25)))
            Text(model.teachingCopy.report)
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - De-ID suggestions (mission 2.6: rules-vs-model agreement)

    /// The rules-vs-model candidate list, above the copy it protects.
    /// The NER pass runs on the dictation (identifiers live in the
    /// prose); model candidates are suggestions until the surgeon
    /// accepts them, and the artifact state is shown honestly — absent
    /// means rules-only, fully active, never a mystery gap.
    @ViewBuilder
    private var deIdSuggestionsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(chrome.s(.nerSuggestHeading))
                .font(.headline)
            nerModelStateLine
            if model.nerModel.provider != nil {
                modelCandidateList
            }
            rulesCandidateList
        }
        .task { await model.nerModel.ensureProbed() }
    }

    /// The artifact's honest state line — or nothing until the (off-main)
    /// probe lands. Absent is a plain sentence, not a missing section:
    /// the rules floor is fully active either way.
    @ViewBuilder
    private var nerModelStateLine: some View {
        switch model.nerModel.state {
        case .absent:
            Label(chrome.s(.nerModelAbsentLine), systemImage: "shield.fill")
                .foregroundStyle(.secondary)
                .font(.callout)
        case .presentHashMismatch:
            Label(chrome.s(.nerModelMismatchLine), systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        case .verified:
            if model.nerModel.loadFailure != nil {
                Label(chrome.s(.nerModelLoadFailedLine), systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Label(chrome.s(.nerModelVerifiedLine), systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green)
                    .font(.callout)
            }
        case nil:
            EmptyView()
        }
    }

    /// Model-flagged candidates: the spans the rules missed, offered as
    /// accept/reject suggestions (nothing applies unaccepted — G5). With
    /// the model loaded but nothing novel found, that honesty shows too.
    @ViewBuilder
    private var modelCandidateList: some View {
        let candidates = model.deIdSuggestions.filter { $0.source == .model }
        if candidates.isEmpty {
            caption(chrome.s(.nerModelNothingNew))
        } else {
            caption(chrome.s(.nerRulesFloorNote))
            ForEach(candidates, id: \.id) { candidate in
                suggestionCard(candidate)
            }
        }
    }

    /// Rules-flagged findings: the deterministic floor, display-only —
    /// the model can neither demote nor replace these, so they render
    /// without controls.
    @ViewBuilder
    private var rulesCandidateList: some View {
        let candidates = model.deIdSuggestions.filter { $0.source == .rules }
        if !candidates.isEmpty {
            ForEach(candidates, id: \.id) { candidate in
                rulesRow(candidate)
            }
        }
    }

    /// One model candidate: the span, its class, the model's confidence,
    /// and the provenance tag — plus the accept toggle that is the only
    /// path from suggestion to document.
    private func suggestionCard(_ candidate: DeIdSuggestion) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(candidate.original)
                    .font(.system(.body, design: .monospaced).bold())
                HStack(spacing: 8) {
                    provenanceTag(chrome.s(.nerFlaggedByModel), color: .blue)
                    Text(candidate.kind.rawValue)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let confidence = candidate.modelConfidence {
                        Text("\(Int((confidence * 100).rounded()))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer()
            Toggle(chrome.s(.nerAccept), isOn: acceptanceBinding(candidate))
                .toggleStyle(.switch)
                .labelsHidden()
                .help("\(chrome.s(.nerAcceptHelp)): \(candidate.original)")
                .accessibilityLabel("\(chrome.s(.nerAccept)) \(candidate.original)")
                .accessibilityHint(chrome.s(.nerAcceptHelp))
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.3)))
    }

    /// One rules finding row: compact, honest, control-free.
    private func rulesRow(_ candidate: DeIdSuggestion) -> some View {
        HStack(spacing: 8) {
            provenanceTag(chrome.s(.nerFlaggedByRules), color: .secondary)
            Text(candidate.original)
                .font(.system(.callout, design: .monospaced))
            Text(candidate.kind.rawValue)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.vertical, 1)
    }

    private func provenanceTag(_ label: String, color: Color) -> some View {
        Text(label)
            .font(.caption2.bold())
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Capsule().fill(color.opacity(0.12)))
    }

    private func acceptanceBinding(_ candidate: DeIdSuggestion) -> Binding<Bool> {
        Binding(
            get: { model.isAccepted(candidate) },
            set: { _ in model.toggleDeIdSuggestion(candidate) })
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Risk grade as a color-coded badge: green A, yellow B, orange C,
    /// red D — the release-risk vocabulary the De-ID report already uses,
    /// so the badge and the audit line can never disagree.
    private func riskBadge(_ grade: DeIdRiskGrade) -> some View {
        let name: String
        let color: Color
        switch grade {
        case .green: name = chrome.s(.outputRiskGreen); color = .green
        case .yellow: name = chrome.s(.outputRiskYellow); color = .yellow
        case .orange: name = chrome.s(.outputRiskOrange); color = .orange
        case .red: name = chrome.s(.outputRiskRed); color = .red
        }
        return Text(name)
            .font(.caption.bold())
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.15)))
            .overlay(Capsule().strokeBorder(color.opacity(0.6)))
    }
}

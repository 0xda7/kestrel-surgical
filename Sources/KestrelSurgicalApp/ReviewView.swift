// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import SurgeonKit
import SwiftUI

/// Step 2: everything the parse produced, editable, with the core's
/// refusals in the surgeon's face and the note preview live. Every edit
/// goes through the engine (`apply`); this view never mutates a fragment
/// directly, so check-gated validation is the only path to a note.
/// Engine refusal banners stay in the engine's pinned clinical
/// vocabulary; every chrome string follows the live language.
struct ReviewView: View {
    @ObservedObject var model: ScribeModel
    @EnvironmentObject var chrome: ChromeLanguage

    var body: some View {
        if let parse = model.parse {
            HSplitView {
                fieldsPane
                    .frame(minWidth: 340, idealWidth: 400, maxWidth: 520)
                auditPane(parse)
                    .frame(minWidth: 380, maxWidth: .infinity)
            }
        } else {
            // Unreachable through the navigation gate (review requires a
            // parse); rendered honestly rather than crashing if the flow is
            // ever extended.
            Text(chrome.s(.reviewNothingParsed))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Editable fields

    private var fieldsPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                procedureSection
                lateralitySection
                fieldRow(chrome.s(.fieldPreop), text: preopBinding)
                fieldRow(chrome.s(.fieldPostop), text: postopBinding)
                fieldRow(chrome.s(.fieldEBL), text: eblBinding)
                fieldRow(chrome.s(.fieldTourniquet), text: tourniquetBinding)
                fieldRow(chrome.s(.fieldComplications), text: complicationsBinding)
                fieldRow(chrome.s(.fieldDressing), text: dressingBinding)
                fieldRow(chrome.s(.fieldDisposition), text: dispositionBinding)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The matched procedure, or the library picker when nothing matched —
    /// the refusal doctrine made clickable: the core refuses to guess, the
    /// surgeon chooses.
    @ViewBuilder
    private var procedureSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            rowLabel(chrome.s(.fieldProcedure))
            if let procedure = model.parse?.procedure {
                Label(procedure.name, systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                Picker(chrome.s(.fieldProcedure), selection: procedureBinding) {
                    Text(chrome.s(.fieldChoose)).tag("")
                    // Built-ins first, the practice's active customs
                    // after (deprecated hidden — the manager's
                    // deprecate-hides-from-new-cases semantic).
                    ForEach(model.procedureCatalog.available) { procedure in
                        Text(procedure.name).tag(procedure.id)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel(chrome.s(.fieldProcedure))
                .accessibilityHint(chrome.s(.procedurePickerHint))
            }
        }
    }

    private var procedureBinding: Binding<String> {
        Binding(
            get: { model.parse?.procedure?.id ?? "" },
            set: { id in
                guard !id.isEmpty else { return }
                model.apply(.selectProcedure(id: id))
            })
    }

    private var lateralitySection: some View {
        VStack(alignment: .leading, spacing: 4) {
            rowLabel(chrome.s(.fieldLaterality))
            Picker(chrome.s(.fieldLaterality), selection: lateralityBinding) {
                Text(chrome.s(.sideLeft)).tag("left")
                Text(chrome.s(.sideRight)).tag("right")
                Text(chrome.s(.sideBilateral)).tag("bilateral")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel(chrome.s(.fieldLaterality))
            lateralityFootnote
        }
    }

    /// The footnote states the library's laterality rule for the chosen
    /// procedure, so the surgeon knows WHY a picker is offered or absent
    /// before the note ever refuses.
    @ViewBuilder
    private var lateralityFootnote: some View {
        switch model.parse?.procedure?.laterality {
        case .some(.required):
            caption(chrome.s(.lateralityRequiredNote))
        case .some(.optional):
            caption(chrome.s(.lateralityOptionalNote))
        case .some(.none):
            caption(chrome.s(.lateralityNoneNote))
        case nil:
            caption(chrome.s(.lateralityNoProcedureNote))
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    private var lateralityBinding: Binding<String> {
        Binding(
            get: { model.parse?.fragments.laterality ?? "" },
            set: { side in model.apply(.setLaterality(side)) })
    }

    private func fieldRow(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            rowLabel(title)
            TextField(title, text: text)
                .textFieldStyle(.roundedBorder)
        }
    }

    private func rowLabel(_ title: String) -> some View {
        Text(title)
            .font(.caption.smallCaps())
            .foregroundStyle(.secondary)
    }

    // MARK: - Field bindings (get renders the parse; set goes through the
    // engine, never around it)

    private var preopBinding: Binding<String> {
        Binding(
            get: { model.parse?.fragments.preopDiagnosis ?? "" },
            set: { model.apply(.setPreopDiagnosis($0)) })
    }

    private var postopBinding: Binding<String> {
        Binding(
            get: { model.parse?.fragments.postopDiagnosis ?? "" },
            set: { model.apply(.setPostopDiagnosis($0)) })
    }

    private var complicationsBinding: Binding<String> {
        Binding(
            get: { model.parse?.fragments.complications ?? "" },
            set: { model.apply(.setComplications($0)) })
    }

    private var dressingBinding: Binding<String> {
        Binding(
            get: { model.parse?.fragments.dressing ?? "" },
            set: { model.apply(.setDressing($0)) })
    }

    private var dispositionBinding: Binding<String> {
        Binding(
            get: { model.parse?.fragments.disposition ?? "" },
            set: { model.apply(.setDisposition($0)) })
    }

    private var eblBinding: Binding<String> {
        Binding(
            get: { model.parse?.fragments.ebmL.map(String.init) ?? "" },
            set: { text in
                guard let value = Int(text.trimmingCharacters(in: .whitespaces)) else { return }
                model.apply(.setEBL(value))
            })
    }

    private var tourniquetBinding: Binding<String> {
        Binding(
            get: { model.parse?.fragments.tourniquetMinutes.map(String.init) ?? "" },
            set: { text in
                guard let value = Int(text.trimmingCharacters(in: .whitespaces)) else { return }
                model.apply(.setTourniquetMinutes(value))
            })
    }

    // MARK: - Refusals, coding, live note

    private func auditPane(_ parse: ScribeParse) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    refusalBanners(parse)
                    codingSection
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            notePreview
                .frame(height: 230)
        }
    }

    @ViewBuilder
    private func refusalBanners(_ parse: ScribeParse) -> some View {
        if !parse.refusals.isEmpty {
            ForEach(parse.refusals, id: \.self) { refusal in
                warningBanner(refusal)
            }
        }
    }

    private func warningBanner(_ text: String) -> some View {
        Label {
            Text(text)
                .font(.callout)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.yellow.opacity(0.15)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.yellow.opacity(0.6)))
    }

    private var codingSection: some View {
        let coding = model.coding
        return VStack(alignment: .leading, spacing: 8) {
            Text(chrome.s(.reviewCPTHeading))
                .font(.headline)
            if coding.suggestions.isEmpty && coding.refusals.isEmpty {
                caption(chrome.s(.reviewNoSuggestions))
            }
            ForEach(coding.suggestions, id: \.rendered) { suggestion in
                suggestionCard(suggestion)
            }
            ForEach(coding.refusals, id: \.self) { refusal in
                warningBanner(refusal)
            }
        }
    }

    private func suggestionCard(_ suggestion: CPTSuggestion) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(suggestion.rendered)
                    .font(.system(.body, design: .monospaced).bold())
                Text(suggestion.rationale)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Toggle(chrome.s(.reviewApprove), isOn: approvalBinding(suggestion))
                .toggleStyle(.switch)
                .labelsHidden()
                .help("\(chrome.s(.reviewApproveHelp)) \(suggestion.rendered)")
                .accessibilityLabel("\(chrome.s(.reviewApprove)) \(suggestion.rendered)")
                .accessibilityHint(suggestion.rationale)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.3)))
    }

    private func approvalBinding(_ suggestion: CPTSuggestion) -> Binding<Bool> {
        Binding(
            get: { model.isApproved(suggestion) },
            set: { _ in model.toggleApproval(suggestion) })
    }

    /// Live preview of what the note WOULD be — or the refusal that says
    /// why it cannot be. The preview is read from the same engine call the
    /// output step uses, so the two can never disagree.
    private var notePreview: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(chrome.s(.reviewNotePreview))
                .font(.headline)
            if let text = model.notePlainText {
                ScrollView {
                    Text(text)
                        .font(.system(.body, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.03)))
            } else if let blocker = model.outputBlocker {
                warningBanner(blocker)
            }
        }
        .padding(16)
    }
}

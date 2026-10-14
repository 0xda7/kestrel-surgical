// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import AppKit
import SurgeonKit
import SwiftUI
import UniformTypeIdentifiers

/// Patient-comms surface (E5): the note's procedure rendered as a patient
/// instruction sheet plus a plain-language consent explainer, in English or
/// Spanish from the same fixed tables. Deterministic text in, deterministic
/// text out — this view renders and exports, never edits. An uncovered
/// procedure surfaces the core's refusal verbatim; a generic sheet is never
/// shown.
struct CommsView: View {
    let procedureID: String

    @State private var language: CommsLanguage = .en
    @State private var exportError: String?
    @Environment(\.dismiss) private var dismiss

    private var sheetResult: Result<InstructionSheet, String> {
        PatientComms.instructionSheet(procedureID: procedureID, language: language)
    }

    private var explainerResult: Result<ConsentExplainer, String> {
        PatientComms.consentExplainer(procedureID: procedureID, language: language)
    }

    /// The full export artifact — sheet plus consent explainer — exactly as
    /// Copy and Export .txt deliver it.
    private var documentText: String {
        switch (sheetResult, explainerResult) {
        case (.success(let sheet), .success(let explainer)):
            return sheet.plainText() + "\n\n" + explainer.plainText() + "\n"
        case (.failure(let refusal), _), (_, .failure(let refusal)):
            return refusal
        }
    }

    private var localized: CommsLocalizedText { CommsLocalizedText(language: language) }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                content
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            actionBar
        }
        .frame(minWidth: 480, idealWidth: 560, minHeight: 480, idealHeight: 640)
        .alert(
            "Export failed",
            isPresented: Binding(
                get: { exportError != nil },
                set: { if !$0 { exportError = nil } })
        ) {
            Button("OK") { exportError = nil }
        } message: {
            Text(exportError ?? "")
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Patient sheet")
                    .font(.headline)
                Text(headerSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Picker("Language", selection: $language) {
                Text("English").tag(CommsLanguage.en)
                Text("Español").tag(CommsLanguage.es)
            }
            .pickerStyle(.segmented)
            .frame(width: 160)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var headerSubtitle: String {
        switch sheetResult {
        case .success(let sheet): return sheet.procedureName
        case .failure: return procedureID
        }
    }

    // MARK: - Actions

    private var actionBar: some View {
        HStack(spacing: 12) {
            Button("Copy") { copyToPasteboard(documentText) }
                .disabled(sheetResult.isFailure)
            Spacer()
            Button("Export .txt") { exportDocument() }
                .buttonStyle(.borderedProminent)
                .disabled(sheetResult.isFailure)
                .help("Export the patient sheet and consent explainer as a text file")
            Button("Done") { dismiss() }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    /// Export through the system save panel, the same pattern OutputView
    /// uses. Cancel is a no-op; a write failure surfaces as an alert —
    /// never a silent loss.
    private func exportDocument() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "patient-sheet-\(procedureID)-\(language.rawValue).txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try documentText.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            exportError = error.localizedDescription
        }
    }

    private func copyToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        switch (sheetResult, explainerResult) {
        case (.failure(let refusal), _), (_, .failure(let refusal)):
            Label(refusal, systemImage: "exclamationmark.octagon.fill")
                .foregroundStyle(.orange)
        case (.success(let sheet), .success(let explainer)):
            VStack(alignment: .leading, spacing: 16) {
                Text(localized.instructionsTitle)
                    .font(.title3.bold())
                bulletedSection(localized.beforeSurgery, sheet.preOp)
                bulletedSection(localized.afterSurgery, sheet.postOp)
                bulletedSection(localized.warningSigns, sheet.warningSigns)
                Text(sheet.overrideNotice)
                    .font(.callout.italic())
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.08)))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.orange.opacity(0.4)))
                Divider()
                Text(localized.explainerTitle)
                    .font(.title3.bold())
                plainSection(localized.goalHeading, [explainer.goal])
                numberedSection(localized.stepsHeading, explainer.whatHappens)
                bulletedSection(localized.risksHeading, explainer.risks)
                bulletedSection(localized.alternativesHeading, explainer.alternatives)
            }
        }
    }

    private func plainSection(_ title: String, _ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            ForEach(lines, id: \.self) { line in
                Text(line)
                    .textSelection(.enabled)
            }
        }
    }

    private func bulletedSection(_ title: String, _ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            ForEach(lines, id: \.self) { line in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("•")
                    Text(line)
                        .textSelection(.enabled)
                }
            }
        }
    }

    private func numberedSection(_ title: String, _ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(index + 1).")
                    Text(line)
                        .textSelection(.enabled)
                }
            }
        }
    }
}

/// UI chrome strings for the patient surface, switched on the sheet
/// language — the patient-facing headings ship in the same language as the
/// content, not the app's.
private struct CommsLocalizedText {
    let instructionsTitle: String
    let beforeSurgery: String
    let afterSurgery: String
    let warningSigns: String
    let explainerTitle: String
    let goalHeading: String
    let stepsHeading: String
    let risksHeading: String
    let alternativesHeading: String

    init(language: CommsLanguage) {
        switch language {
        case .en:
            instructionsTitle = "Patient instructions"
            beforeSurgery = "Before surgery"
            afterSurgery = "After surgery"
            warningSigns = "Warning signs — call the office"
            explainerTitle = "Consent explainer"
            goalHeading = "The goal"
            stepsHeading = "What happens"
            risksHeading = "Common risks"
            alternativesHeading = "Alternatives"
        case .es:
            instructionsTitle = "Instrucciones para el paciente"
            beforeSurgery = "Antes de la cirugía"
            afterSurgery = "Después de la cirugía"
            warningSigns = "Señales de alarma — llame al consultorio"
            explainerTitle = "Explicación del consentimiento"
            goalHeading = "El objetivo"
            stepsHeading = "Qué sucede"
            risksHeading = "Riesgos comunes"
            alternativesHeading = "Alternativas"
        }
    }
}

private extension Result {
    var isFailure: Bool {
        if case .failure = self { return true }
        return false
    }
}

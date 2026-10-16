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
/// shown. Both exits — Export .txt and Copy — land in the audit trail
/// after they succeed, so the trail's coverage matches what the product
/// documents it records.
struct CommsView: View {
    @EnvironmentObject var chrome: ChromeLanguage
    @ObservedObject var model: ScribeModel
    let procedureID: String

    /// The sheet language lives on the scribe model: changing it
    /// re-runs the derivation's comms stage through the pipeline
    /// (mission 2.1) — this view renders and exports, never derives.
    private var language: CommsLanguage { model.commsLanguage }
    @State private var exportError: String?
    @Environment(\.dismiss) private var dismiss

    /// The comms stage runs through the pipeline entry point
    /// (`model.pipelineComms`) — the view never calls PatientComms
    /// itself, so every stage of the note's derivation has one path.
    private var commsOutcome: CommsOutcome {
        model.pipelineComms(procedureID: procedureID)
    }

    private var sheetResult: Result<InstructionSheet, String> {
        switch commsOutcome {
        case .generated(let pair): return .success(pair.sheet)
        case .refused(let refusal): return .failure(refusal)
        }
    }

    private var explainerResult: Result<ConsentExplainer, String> {
        switch commsOutcome {
        case .generated(let pair): return .success(pair.explainer)
        case .refused(let refusal): return .failure(refusal)
        }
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

    /// Patient-surface chrome in the sheet's language, from SurgeonKit's
    /// check-gated CommsChrome table — a Spanish sheet wears Spanish
    /// headings, whatever the app's own language is.
    private func chrome(_ key: CommsChromeKey) -> String {
        CommsChrome.string(key, language: language)
    }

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
            chrome.s(.commsExportFailed),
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
                Text(chrome.s(.outputPatientSheet))
                    .font(.headline)
                Text(headerSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Picker(chrome.s(.commsLanguage), selection: $model.commsLanguage) {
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
            Button(chrome.s(.commsCopy)) {
                copyToPasteboard(documentText)
                model.recordPatientSheetCopied(language: language)
            }
                .disabled(sheetResult.isFailure)
                .help("Copy the patient sheet and consent explainer (recorded in the audit trail)")
            Spacer()
            Button(chrome.s(.commsExport)) { exportDocument() }
                .buttonStyle(.borderedProminent)
                .disabled(sheetResult.isFailure)
                .help("Export the patient sheet and consent explainer as a text file")
            Button(chrome.s(.commsDone)) { dismiss() }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    /// Export through the system save panel, the same pattern OutputView
    /// uses. Cancel is a no-op; a write failure surfaces as an alert —
    /// never a silent loss. The audit entry lands only after the write
    /// succeeded, so a failed save is never recorded as an export.
    private func exportDocument() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "patient-sheet-\(procedureID)-\(language.rawValue).txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try documentText.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            exportError = error.localizedDescription
            return
        }
        model.recordPatientSheetExport(procedureID: procedureID, language: language)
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
                Text(chrome(.instructionsTitle))
                    .font(.title3.bold())
                bulletedSection(chrome(.beforeSurgery), sheet.preOp)
                bulletedSection(chrome(.afterSurgery), sheet.postOp)
                bulletedSection(chrome(.warningSigns), sheet.warningSigns)
                Text(sheet.overrideNotice)
                    .font(.callout.italic())
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.08)))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.orange.opacity(0.4)))
                Divider()
                Text(chrome(.explainerTitle))
                    .font(.title3.bold())
                plainSection(chrome(.goalHeading), [explainer.goal])
                numberedSection(chrome(.stepsHeading), explainer.whatHappens)
                bulletedSection(chrome(.risksHeading), explainer.risks)
                bulletedSection(chrome(.alternativesHeading), explainer.alternatives)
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

private extension Result {
    var isFailure: Bool {
        if case .failure = self { return true }
        return false
    }
}

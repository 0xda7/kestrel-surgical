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
/// two different sequences. The exporter's dialogs (write failure,
/// teaching-copy acknowledgment, patient sheet) present from the
/// workspace root, wherever the menu fired from.
struct OutputView: View {
    @ObservedObject var model: ScribeModel
    @ObservedObject var exporter: NoteExporter
    @EnvironmentObject var chrome: ChromeLanguage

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
            Button(chrome.s(.outputPatientSheet)) { exporter.showPatientSheet = true }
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
            }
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

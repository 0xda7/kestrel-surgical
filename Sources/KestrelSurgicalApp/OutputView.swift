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
            Button("Copy Note") { exporter.copyNote(model: model) }
                .disabled(model.notePlainText == nil)
                .help("Copy the operative note to the clipboard (⌘⇧C) — recorded in the audit trail")
            Button("Copy Teaching Copy") { exporter.requestTeachingRelease(.copyTeaching, model: model) }
                .help("Copy the de-identified teaching copy and its redaction report (grade C/D asks you to acknowledge the residual review candidates first)")
            Button("Patient Sheet") { exporter.showPatientSheet = true }
                .disabled(model.parse?.procedure == nil)
                .help("Show the patient instruction sheet and consent explainer for this procedure")
            Spacer()
            Button("Export .txt") { exporter.requestTeachingRelease(.exportText, model: model) }
                .help("Export the note, approved codes, and teaching copy with the De-ID report as the audit footer")
                .disabled(model.exportDocument.isEmpty)
            Button("Export PDF…") { exporter.requestTeachingRelease(.exportPDF, model: model) }
                .buttonStyle(.borderedProminent)
                .help("Export the same document as a paginated PDF with the audit line on every page (⌘E)")
                .disabled(model.exportDocument.isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: - Artifacts

    private var noteSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Operative note")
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
                Label(
                    "The note refused to build — go back to Review.",
                    systemImage: "exclamationmark.octagon.fill")
                    .foregroundStyle(.orange)
            }
        }
    }

    private var approvedCodesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Approved CPT codes")
                .font(.headline)
            if model.approvedCodes.isEmpty {
                Text("None approved — codes are advisory and attach only when approved.")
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
                Text("Teaching copy")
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
        case .green: name = "A · low risk"; color = .green
        case .yellow: name = "B · replaced"; color = .yellow
        case .orange: name = "C · review needed"; color = .orange
        case .red: name = "D · supervised export"; color = .red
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

// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import AppKit
import SurgeonKit
import SwiftUI
import UniformTypeIdentifiers

/// Step 3: the finished artifacts — the note, the approved codes, the
/// teaching copy with its risk badge — and the actions that carry them out
/// of the app: copy to the pasteboard, export .txt with the De-ID report
/// as the audit footer. Output is read-only; nothing here mutates the
/// parse. Releases of a grade C/D teaching copy demand an explicit
/// acknowledgment first (the de-ID release doctrine), and every action
/// that moves an artifact out — file or pasteboard — lands in the audit
/// trail AFTER it succeeded.
struct OutputView: View {
    @ObservedObject var model: ScribeModel
    @State private var exportError: String?
    @State private var showPatientSheet = false

    /// A teaching-copy release (copy or export) waiting on the grade-C/D
    /// acknowledgment dialog; the doctrine prompt is shown beside it.
    @State private var pendingRelease: TeachingReleaseIntent?
    @State private var pendingReleasePrompt = ""

    /// The release actions the acknowledgment dialog can gate.
    private enum TeachingReleaseIntent: Int {
        case copyTeaching
        case exportText
        case exportPDF
    }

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
        .sheet(isPresented: $showPatientSheet) {
            if let procedureID = model.parse?.procedure?.id {
                CommsView(model: model, procedureID: procedureID)
            }
        }
        .alert(
            "Audit log needs attention",
            isPresented: Binding(
                get: { model.auditNotice != nil },
                set: { if !$0 { model.clearAuditNotice() } })
        ) {
            if model.auditRepairAvailable {
                Button("Repair Interrupted Write") { model.repairAuditTrail() }
            }
            Button("OK") { model.clearAuditNotice() }
        } message: {
            Text(model.auditNotice ?? "")
        }
        .confirmationDialog(
            "Release teaching copy?",
            isPresented: Binding(
                get: { pendingRelease != nil },
                set: { if !$0 { pendingRelease = nil } }),
            titleVisibility: .visible
        ) {
            Button("Acknowledge & Continue", role: .destructive) {
                let release = pendingRelease
                pendingRelease = nil
                guard let release else { return }
                perform(release)
            }
            Button("Cancel", role: .cancel) { pendingRelease = nil }
        } message: {
            Text(pendingReleasePrompt)
        }
    }

    // MARK: - Actions

    private var actionBar: some View {
        HStack(spacing: 12) {
            Button("Copy Note") {
                copyToPasteboard(model.notePlainText ?? "")
                model.recordNoteCopied()
            }
            .disabled(model.notePlainText == nil)
            .help("Copy the operative note to the clipboard (recorded in the audit trail)")
            Button("Copy Teaching Copy") { requestTeachingRelease(.copyTeaching) }
                .help("Copy the de-identified teaching copy and its redaction report (grade C/D asks you to acknowledge the residual review candidates first)")
            Button("Patient Sheet") { showPatientSheet = true }
                .disabled(model.parse?.procedure == nil)
                .help("Show the patient instruction sheet and consent explainer for this procedure")
            Spacer()
            Button("Export .txt") { requestTeachingRelease(.exportText) }
                .help("Export the note, approved codes, and teaching copy with the De-ID report as the audit footer")
                .disabled(model.exportDocument.isEmpty)
            Button("Export PDF…") { requestTeachingRelease(.exportPDF) }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut("e", modifiers: .command)
                .help("Export the same document as a paginated PDF with the audit line on every page (⌘E)")
                .disabled(model.exportDocument.isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    /// The de-ID release doctrine as a gate: a grade A/B teaching copy
    /// releases directly; grade C/D demands the acknowledgment dialog
    /// first — the residual review-candidate count is acknowledged,
    /// never ignored.
    private func requestTeachingRelease(_ intent: TeachingReleaseIntent) {
        guard let parse = model.parse else { return }
        switch ScribeEngine.teachingReleaseGate(from: parse) {
        case .ready:
            switch intent {
            case .copyTeaching: copyTeachingCopy(acknowledged: false)
            case .exportText: exportText()
            case .exportPDF: exportPDF()
            }
        case .acknowledgementRequired(_, _, let prompt):
            pendingReleasePrompt = prompt
            pendingRelease = intent
        }
    }

    /// Run a release the surgeon just acknowledged (grade C/D path).
    private func perform(_ intent: TeachingReleaseIntent) {
        switch intent {
        case .copyTeaching:
            copyTeachingCopy(acknowledged: true)
        case .exportText:
            exportText()
        case .exportPDF:
            exportPDF()
        }
    }

    /// Export through the system save panel. Cancel is a no-op; a write
    /// failure surfaces as an alert — never a silent loss. The audit
    /// entry is PREPARED with the document and COMMITTED only after the
    /// write succeeded: a failed write is never recorded as a performed
    /// export.
    private func exportText() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "op-note.txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let prepared = model.prepareExport()
        do {
            try prepared.document.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            exportError = error.localizedDescription
            return
        }
        model.commitExport(prepared)
    }

    /// The same artifact as a pinned-layout PDF (NotePDFComposer, landed
    /// 2026-10-14 and check-gated since): paginated, audit line on every
    /// page. The bytes come from the composer; this action owns only the
    /// save panel — and the audit entry commits only after the PDF bytes
    /// landed on disk.
    private func exportPDF() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = "op-note.pdf"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let prepared = model.prepareExport()
        let data = NotePDFComposer.pdfData(
            for: prepared.document,
            title: model.parse?.procedure?.name ?? "Operative note")
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            exportError = error.localizedDescription
            return
        }
        model.commitExport(prepared)
    }

    private func copyTeachingCopy(acknowledged: Bool) {
        guard let parse = model.parse else { return }
        let teaching = model.teachingCopy
        copyToPasteboard(teaching.scrubbed + "\n\n" + teaching.report)
        let gate = ScribeEngine.teachingReleaseGate(from: parse)
        let count: Int
        if case .acknowledgementRequired(let reviewCandidates, _, _) = gate {
            count = reviewCandidates
        } else {
            count = 0
        }
        model.recordTeachingCopyCopied(
            grade: model.teachingRiskGrade ?? .green,
            reviewCandidates: count,
            acknowledged: acknowledged)
    }

    private func copyToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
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

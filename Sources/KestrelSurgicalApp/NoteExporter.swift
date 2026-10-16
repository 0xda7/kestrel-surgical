// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import AppKit
import SurgeonKit
import SwiftUI

/// The out-of-app actions for the finished note — export .txt, export
/// PDF, copy note, copy teaching copy — as one controller both surfaces
/// drive: the Output step's action bar AND the File/Edit menus. The logic
/// is the audited sequence that lived in OutputView (moved, not
/// rewritten): the de-ID release doctrine gates every teaching-copy
/// release, the save panel owns its own cancellation, the audit entry is
/// PREPARED with the document and COMMITTED only after the bytes landed,
/// and every copy lands in the audit trail after it happened. Chrome
/// only — what to write and what to record is SurgeonKit's, unchanged.
@MainActor
final class NoteExporter: ObservableObject {
    /// The release actions the grade-C/D acknowledgment dialog can gate.
    enum TeachingReleaseIntent: Int {
        case copyTeaching
        case exportText
        case exportPDF
    }

    /// A failed write, surfaced as an alert — never a silent loss.
    @Published private(set) var exportError: String?

    /// A teaching-copy release (copy or export) waiting on the grade-C/D
    /// acknowledgment dialog; the doctrine prompt is shown beside it.
    @Published private(set) var pendingRelease: TeachingReleaseIntent?
    @Published private(set) var pendingReleasePrompt = ""

    /// The patient instruction-sheet sheet, owned here so the File menu's
    /// Patient Sheet item and the Output button present one sheet.
    @Published var showPatientSheet = false

    /// The agent-output gate's refusal, surfaced as an alert when a
    /// release boundary (copy / export / patient sheet) refused (wave-2
    /// review, F1): the sentences render verbatim as data.
    @Published private(set) var gateNotice: String?

    /// Dismiss the boundary-refusal alert once read (wave-2 review, F1).
    func clearGateNotice() {
        gateNotice = nil
    }

    // MARK: - Entry points (Output action bar + File/Edit menus)

    func copyNote(model: ScribeModel) {
        if let blocker = model.agentOutputGateBlocker {
            gateNotice = blocker
            return
        }
        guard let text = model.notePlainText else { return }
        copyToPasteboard(text)
        model.recordNoteCopied()
    }

    /// The gate boundary for the patient sheet (wave-2 review, F1): a
    /// refused state never opens a new PHI exit.
    func requestPatientSheet(model: ScribeModel) {
        if let blocker = model.agentOutputGateBlocker {
            gateNotice = blocker
            return
        }
        showPatientSheet = true
    }

    /// The de-ID release doctrine as a gate: a grade A/B teaching copy
    /// releases directly; grade C/D demands the acknowledgment dialog
    /// first — the residual review-candidate count is acknowledged,
    /// never ignored. The gate reads the model's roster-aware wrapper
    /// (mission 4.1) so it can never disagree with the copy it gates.
    func requestTeachingRelease(_ intent: TeachingReleaseIntent, model: ScribeModel) {
        if let blocker = model.agentOutputGateBlocker {
            gateNotice = blocker
            return
        }
        guard let gate = model.teachingReleaseGate else { return }
        switch gate {
        case .ready:
            perform(intent, model: model, acknowledged: false)
        case .acknowledgementRequired(_, _, let prompt):
            pendingReleasePrompt = prompt
            pendingRelease = intent
        }
    }

    /// Run a release the surgeon just acknowledged (grade C/D path).
    func acknowledgePendingRelease(model: ScribeModel) {
        let release = pendingRelease
        pendingRelease = nil
        guard let release else { return }
        perform(release, model: model, acknowledged: true)
    }

    func cancelPendingRelease() {
        pendingRelease = nil
    }

    /// Dismiss a write-failure alert once read.
    func clearExportError() {
        exportError = nil
    }

    // MARK: - The audited sequence (moved from OutputView verbatim)

    private func perform(_ intent: TeachingReleaseIntent, model: ScribeModel, acknowledged: Bool) {
        switch intent {
        case .copyTeaching: copyTeachingCopy(model: model, acknowledged: acknowledged)
        case .exportText: exportText(model: model)
        case .exportPDF: exportPDF(model: model)
        }
    }

    /// Export through the system save panel. Cancel is a no-op; a write
    /// failure surfaces as an alert — never a silent loss. The audit
    /// entry is PREPARED with the document and COMMITTED only after the
    /// write succeeded: a failed write is never recorded as a performed
    /// export.
    private func exportText(model: ScribeModel) {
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

    /// The same artifact as a pinned-layout PDF (NotePDFComposer,
    /// check-gated): paginated, audit line on every page. The bytes come
    /// from the composer; this action owns only the save panel — and the
    /// audit entry commits only after the PDF bytes landed on disk.
    private func exportPDF(model: ScribeModel) {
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

    private func copyTeachingCopy(model: ScribeModel, acknowledged: Bool) {
        let teaching = model.teachingCopy
        copyToPasteboard(teaching.scrubbed + "\n\n" + teaching.report)
        // Same roster-aware wrapper the request gate read — the audited
        // count is the count of the copy that actually moved (mission 4.1).
        let gate = model.teachingReleaseGate ?? .ready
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
}

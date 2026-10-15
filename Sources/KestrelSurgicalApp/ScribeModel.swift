// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Combine
import Foundation
import SurgeonKit
import SwiftUI

/// The app's entire mutable state: the current step, the raw dictation, the
/// live parse, and the codes the surgeon approved. Every transition funnels
/// through ScribeEngine — this class holds and forwards, never decides, so
/// the check-gated core stays the single source of truth. ObservableObject
/// (not @Observable) because the product targets macOS 13.
@MainActor
final class ScribeModel: ObservableObject {
    @Published var step: ScribeStep = .dictate
    @Published var dictation = ""

    /// Set by `beginReview`; nil means the dictate step has not parsed yet.
    @Published private(set) var parse: ScribeParse?

    /// Codes approved on the review screen. Kept a subset of the codes the
    /// current parse still suggests, so an approval always names a code the
    /// core actually stands behind.
    @Published private(set) var approvedCodes: [CPTSuggestion] = []
    /// The on-device dictation engine. The model never decides readiness —
    /// every verdict arrives from SurgeonKit's DictationAvailability via
    /// the controller; this model only forwards text and state.
    let dictationController = DictationController()

    private var dictationCancellables: Set<AnyCancellable> = []

    /// The dictation text captured when recording began. Live partials
    /// rewrite only what came after it, so the transcript can update in
    /// place without ever duplicating committed text.
    private var recordingBase: String?

    init() {
        // Live partial results stream into the dictation field while
        // recording; controller changes re-render the views that show
        // dictation state (nested ObservableObject, forwarded).
        dictationController.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &dictationCancellables)
        dictationController.$transcript
            .sink { [weak self] partial in self?.liveTranscriptArrived(partial) }
            .store(in: &dictationCancellables)
    }

    // MARK: - Dictate step

    var hasDictation: Bool {
        !dictation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - Voice dictation

    /// The microphone toggle's single entry point.
    func toggleDictation() {
        if dictationController.isRecording {
            stopDictation()
        } else {
            Task { await startDictation() }
        }
    }

    private func startDictation() async {
        recordingBase = dictation
        await dictationController.start()
        if !dictationController.isRecording {
            // Refused before the mic ever opened; nothing live to commit.
            recordingBase = nil
        }
    }

    private func stopDictation() {
        guard dictationController.isRecording else { return }
        dictationController.stop()
        // Roll the live partial back to where recording began, then commit
        // the final transcript in one step: the editor shows the final
        // text exactly once, never partial-plus-final.
        if let base = recordingBase {
            dictation = base
        }
        appendDictation(dictationController.transcript)
        recordingBase = nil
    }

    /// Append finalized dictated text into the dictation field. Text in,
    /// text held — parsing still happens only when the surgeon advances
    /// (ScribeEngine.begin, on demand); no parsing logic lives here.
    func appendDictation(_ text: String) {
        let piece = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !piece.isEmpty else { return }
        if hasDictation, !dictation.hasSuffix(" "), !dictation.hasSuffix("\n") {
            dictation += " "
        }
        dictation += piece
    }

    /// Live partials rewrite only the segment recorded this session.
    private func liveTranscriptArrived(_ partial: String) {
        guard dictationController.isRecording, let base = recordingBase else { return }
        var joined = base
        if !partial.isEmpty {
            if !joined.isEmpty, !joined.hasSuffix(" "), !joined.hasSuffix("\n") {
                joined += " "
            }
            joined += partial
        }
        if joined != dictation {
            dictation = joined
        }
    }

    /// Live library match for the indicator under the editor. Pure and
    /// cheap: the same matcher `begin` uses, so the indicator can never
    /// disagree with the parse that follows.
    var liveProcedureName: String? {
        DictationParser.matchProcedure(dictation)?.name
    }

    func loadSample() {
        dictation = SampleDictation.verbose
    }

    /// Load one of the bundled synthetic demo cases into the dictation
    /// field. Pure data placement — parsing still happens only when the
    /// surgeon advances.
    func loadDemo(_ demo: DemoCase) {
        dictation = demo.dictation
    }

    /// Start a fresh note (⌘N): back to the dictate step with everything
    /// from the previous case cleared. State clearing only — no validation
    /// lives here, so there is nothing to get wrong.
    func startNewNote() {
        step = .dictate
        dictation = ""
        parse = nil
        approvedCodes = []
    }

    // MARK: - Step transitions

    var canGoBack: Bool { step != .dictate }

    var canAdvance: Bool {
        switch step {
        case .dictate: return hasDictation
        case .review: return outputBlocker == nil
        case .output: return false
        }
    }

    var forwardTitle: String {
        switch step {
        case .dictate: return "Parse → Review"
        case .review: return "Generate Note"
        case .output: return "Done"
        }
    }

    /// Advance one step. Forward motion respects refusals: review → output
    /// is refused while the note refuses, and the blocking refusal surfaces
    /// through `outputBlocker` so the UI can show WHY, not just disable.
    func advance() {
        switch step {
        case .dictate:
            guard hasDictation else { return }
            beginReview()
        case .review:
            guard outputBlocker == nil else { return }
            step = .output
        case .output:
            break
        }
    }

    func goBack() {
        switch step {
        case .dictate:
            break
        case .review:
            step = .dictate
        case .output:
            step = .review
        }
    }

    private func beginReview() {
        parse = ScribeEngine.begin(dictation: dictation)
        // A fresh parse means fresh coding suggestions; approvals belong to
        // the parse they were given on, so a re-parse starts clean.
        approvedCodes = []
        step = .review
    }

    // MARK: - Review step

    func apply(_ edit: ScribeEdit) {
        guard let current = parse else { return }
        let updated = ScribeEngine.apply(edit, to: current)
        parse = updated
        // An edit that changes coding (a different side or procedure) drops
        // approvals that no longer apply — an approved code must always be
        // one the edited parse still suggests.
        let live = ScribeEngine.coding(from: updated).suggestions
        approvedCodes = approvedCodes.filter { live.contains($0) }
    }

    func toggleApproval(_ suggestion: CPTSuggestion) {
        if approvedCodes.contains(suggestion) {
            approvedCodes.removeAll { $0 == suggestion }
        } else {
            approvedCodes.append(suggestion)
        }
    }

    func isApproved(_ suggestion: CPTSuggestion) -> Bool {
        approvedCodes.contains(suggestion)
    }

    // MARK: - Derived output

    var coding: (suggestions: [CPTSuggestion], refusals: [String]) {
        parse.map(ScribeEngine.coding(from:)) ?? ([], [])
    }

    var notePlainText: String? {
        guard let parse, case .success(let note) = ScribeEngine.note(from: parse) else {
            return nil
        }
        return note.renderedPlainText()
    }

    /// The refusal that blocks Output, or nil when the note builds. This is
    /// the navigation gate; the UI shows the string next to the disabled
    /// forward control so a blocked flow is explained, never mysterious.
    var outputBlocker: String? {
        guard let parse else { return "Dictate first — there is nothing to review yet." }
        switch ScribeEngine.note(from: parse) {
        case .success: return nil
        case .failure(let refusal): return refusal
        }
    }

    var teachingCopy: (scrubbed: String, report: String) {
        guard let parse else { return ("", "") }
        return ScribeEngine.teachingCopy(from: parse)
    }

    var teachingRiskGrade: DeIdRiskGrade? {
        parse.map(ScribeEngine.teachingRiskGrade(from:))
    }

    /// The complete export artifact — note, approved codes, teaching copy,
    /// De-ID report footer — exactly as the .txt export writes it.
    var exportDocument: String {
        guard let parse else { return "" }
        return ScribeEngine.exportDocument(from: parse, approvedCodes: approvedCodes)
    }

    // MARK: - Audit persistence

    /// Where the export audit trail lives on disk. All store logic is
    /// SurgeonKit's check-gated `AuditLogStore`; this model only seeds,
    /// forwards, and reports.
    private let auditStore = AuditLogStore(directory: AuditLogStore.defaultDirectory())

    /// The store's refusal, verbatim, when a load or append fails. Non-nil
    /// means the audit trail needs attention — the export itself is never
    /// blocked by it, and the trail is never silently reset.
    @Published private(set) var auditNotice: String?

    /// The export the file action writes: the same document bytes as
    /// `exportDocument`, produced through the audit overload so its
    /// `exportPerformed` entry lands in the on-disk chain. A store that
    /// refuses to prove its chain is reported through `auditNotice` and
    /// receives no writes — the note still exports; the trail is never
    /// reset, never extended while unproven.
    func performExport() -> String {
        guard let parse else { return "" }
        var audit = AuditLog()
        var storeIsProvable = false
        switch auditStore.load() {
        case .success(let loaded):
            audit = loaded.log
            storeIsProvable = true
        case .failure(let refusal):
            auditNotice = refusal.description
        }
        let seededCount = audit.entries.count
        let document = ScribeEngine.exportDocument(from: parse, approvedCodes: approvedCodes, audit: &audit)
        guard storeIsProvable else { return document }
        // Only the entries this export added (the engine appends exactly
        // one) chain onto the stored head; replaying the seeded prefix
        // would rightly be refused by the store.
        do {
            try auditStore.append(contentsOf: Array(audit.entries.dropFirst(seededCount)))
        } catch {
            auditNotice = (error as? AuditLogStoreError)?.description ?? "\(error)"
        }
        return document
    }

    /// Dismiss an audit notice once read.
    func clearAuditNotice() {
        auditNotice = nil
    }
}

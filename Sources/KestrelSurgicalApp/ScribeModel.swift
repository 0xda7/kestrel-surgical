// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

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

    // MARK: - Dictate step

    var hasDictation: Bool {
        !dictation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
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
}

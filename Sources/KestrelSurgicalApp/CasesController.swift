// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial
//
// The app-layer face of the case store. Every decision lives in the
// check-gated CaseStore; this controller holds state for SwiftUI
// (summaries, notices, sheets), routes scribe binding, and surfaces
// refusals verbatim — a store that refuses is a message on screen, never
// a silent no-op and never a guessed fallback.

import AppKit
import Combine
import Foundation
import SurgeonKit

@MainActor
final class CasesController: ObservableObject {
    /// The summaries on screen (already filtered by the search field).
    @Published private(set) var summaries: [CaseSummary] = []
    @Published var searchQuery = "" {
        didSet { refresh() }
    }
    /// A store refusal, verbatim — shown until dismissed.
    @Published private(set) var storeNotice: String?
    /// The latest load's recovery findings, shown in the cases surface
    /// until cleared (crash recovery is reported, never hidden).
    @Published private(set) var recoveryNotes: [String] = []
    @Published private(set) var recoveryQuarantined: [String] = []

    @Published var showNewCaseSheet = false
    /// The case waiting on the sign sheet.
    @Published var signTarget: CaseSummary?
    /// The decrypted record on view.
    @Published var viewTarget: CaseRecord?
    /// The case whose version timeline is on screen.
    @Published var historyTarget: CaseSummary?
    /// Templates for the new-case sheet.
    @Published private(set) var templates: [CaseTemplate] = []

    /// The case the scribe is bound to (nil = free scribe).
    @Published private(set) var currentCaseID: String?

    /// The session's case binding, restored on launch.
    private let model: ScribeModel
    private let store: CaseStore?
    private var cancellables: Set<AnyCancellable> = []

    /// Designated entry: give it a store built on the Keychain key. If
    /// the key cannot be had, pass nil — the cases surface then shows
    /// the honest refusal instead of a store that cannot protect PHI.
    init(model: ScribeModel, store: CaseStore?) {
        self.model = model
        self.store = store
        // Draft safety: every change the scribe shows is durable before
        // the next one begins — NO debounce, because the exit demo is
        // kill -9 mid-dictation loses nothing. The store's unchanged
        // check makes re-renders and bind-resets append nothing, so the
        // journal grows only with real edits.
        model.$dictation
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.autosaveNow() }
            .store(in: &cancellables)
        model.$approvedCodes
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.autosaveNow() }
            .store(in: &cancellables)
        // A graceful quit gets one final flush too (kill -9 is covered
        // by the per-change appends above; this closes the last gap on
        // the way out the polite way).
        NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
            .sink { [weak self] _ in self?.autosaveNow() }
            .store(in: &cancellables)
        refresh()
        restoreSession()
    }

    /// True when the case store could not be opened (key unavailable).
    var storeUnavailable: Bool { store == nil }

    // MARK: - Loading

    func refresh() {
        guard let store else { return }
        do {
            summaries = try store.search(searchQuery)
            recoveryNotes = store.lastRecoveryReport?.notes ?? []
            recoveryQuarantined = store.lastRecoveryReport?.quarantinedFiles ?? []
            currentCaseID = try store.currentCaseID()
            templates = try store.listTemplates()
        } catch {
            summaries = []
            report(error)
        }
    }

    /// Re-run the store's load (and its recovery) on demand.
    func reloadStore() {
        guard let store else { return }
        do {
            summaries = try store.load()
            recoveryNotes = store.lastRecoveryReport?.notes ?? []
            recoveryQuarantined = store.lastRecoveryReport?.quarantinedFiles ?? []
        } catch {
            report(error)
        }
    }

    // MARK: - Lifecycle

    /// Create a draft case, point the session at it, and hand its
    /// dictation skeleton to the scribe.
    func createCase(title: String, template: CaseTemplate?) {
        guard let store else { return }
        do {
            let record = try store.createCase(
                title: title,
                dictation: template?.skeleton ?? "")
            try store.setCurrentCase(record.id)
            bindScribe(to: record)
            refresh()
        } catch {
            report(error)
        }
    }

    /// Decrypt a case for the read-only detail sheet.
    func openDetail(_ summary: CaseSummary) {
        guard let store else { return }
        do {
            viewTarget = try store.view(id: summary.id)
        } catch {
            report(error)
        }
    }

    /// Bind the scribe to a case and load its dictation.
    func openInScribe(_ summary: CaseSummary) {
        guard let store else { return }
        do {
            let record = try store.view(id: summary.id)
            guard record.status == .draft else {
                // Signed and archived cases are frozen; open them as a
                // read-only view instead of an editable scribe.
                viewTarget = record
                return
            }
            try store.setCurrentCase(record.id)
            bindScribe(to: record)
            refresh()
        } catch {
            report(error)
        }
    }

    /// Save the scribe's current state into the bound draft case.
    func saveBoundDraft() {
        guard let store, let id = model.boundCaseID else { return }
        do {
            let existing = try store.view(id: id)
            try store.saveDraft(
                id: id,
                title: existing.title,
                dictation: model.dictation,
                approvedCodeRenderings: model.approvedCodes.map(\.rendered))
            refresh()
        } catch {
            report(error)
        }
    }

    /// Autosave: the scribe changed something — make it durable NOW.
    /// Refusals surface (a frozen case cannot autosave); no-ops (nothing
    /// changed) cost nothing.
    func autosaveNow() {
        guard let store, let id = model.boundCaseID else { return }
        do {
            _ = try store.autosaveDraft(
                id: id,
                dictation: model.dictation,
                approvedCodeRenderings: model.approvedCodes.map(\.rendered))
        } catch {
            report(error)
        }
    }

    // MARK: - Version history

    /// The version timeline for the history sheet (metadata only).
    func versions(of summary: CaseSummary) -> [CaseVersionSummary] {
        guard let store else { return [] }
        do {
            return try store.versions(id: summary.id)
        } catch {
            report(error)
            return []
        }
    }

    /// One version's content, decrypted for the preview pane.
    func readVersion(summary: CaseSummary, sequence: Int) -> CaseVersion? {
        guard let store else { return nil }
        do {
            return try store.readVersion(id: summary.id, sequence: sequence)
        } catch {
            report(error)
            return nil
        }
    }

    /// Restore an older version: appends a .restore version (never
    /// destructive), rebinds the scribe to the restored content, and
    /// seeds undo with the replaced state — ⌘Z walks back to it.
    func restoreVersion(summary: CaseSummary, sequence: Int) {
        guard let store else { return }
        let previous = model.currentUndoState
        do {
            let record = try store.restoreVersion(id: summary.id, sequence: sequence)
            if record.status == .draft {
                try store.setCurrentCase(record.id)
                model.applyRestoredCase(
                    id: record.id,
                    dictation: record.dictation,
                    previous: previous)
            }
            refresh()
        } catch {
            report(error)
        }
    }

    /// The sign sheet's commit. Refusals (note won't build, blank
    /// surgeon) arrive verbatim from the core.
    func sign(surgeon: String) {
        guard let store, let target = signTarget else { return }
        do {
            _ = try store.sign(id: target.id, surgeon: surgeon)
            signTarget = nil
            // A signed case is frozen; if the scribe was bound to it,
            // unbind — editing is over.
            if model.boundCaseID == target.id {
                model.unbindCase()
                try? store.setCurrentCase(nil)
            }
            refresh()
        } catch {
            report(error)
        }
    }

    func archive(_ summary: CaseSummary) {
        guard let store else { return }
        do {
            _ = try store.archive(id: summary.id)
            refresh()
        } catch {
            report(error)
        }
    }

    /// Unbind the scribe from its case without touching the case.
    func closeBoundCase() {
        guard let store else { return }
        model.unbindCase()
        try? store.setCurrentCase(nil)
        refresh()
    }

    var boundCaseIsDraft: Bool {
        guard let id = model.boundCaseID else { return false }
        return summaries.contains { $0.id == id && $0.status == .draft }
    }

    // MARK: - Session restore

    /// On launch, recover and rebind the session's case when it is
    /// still a draft — the "kill -9 mid-dictation, relaunch loses
    /// nothing" path. Recovery replays the journal tail over the record
    /// (sequence rule) and surfaces what it found; signed or archived
    /// bindings are dropped (frozen cases do not reopen into an
    /// editable scribe).
    private func restoreSession() {
        guard let store else { return }
        do {
            guard let id = try store.currentCaseID() else { return }
            let recovery = try store.recoverDraft(id: id)
            if recovery.replayedEntries > 0 || recovery.tornTailDropped {
                recoveryNotes = [
                    "Case \(id.prefix(8))… recovered \(recovery.replayedEntries) journal entr\(recovery.replayedEntries == 1 ? "y" : "ies") after the last crash."
                ]
                if recovery.tornTailDropped {
                    recoveryNotes.append("One interrupted save was dropped mid-write (the crash window); everything before it was recovered.")
                }
            }
            guard recovery.record.status == .draft else {
                try store.setCurrentCase(nil)
                return
            }
            bindScribe(to: recovery.record)
        } catch {
            report(error)
        }
    }

    private func bindScribe(to record: CaseRecord) {
        model.openCase(id: record.id, dictation: record.dictation)
    }

    private func report(_ error: Error) {
        storeNotice = error.localizedDescription
    }

    func clearNotice() {
        storeNotice = nil
    }

    func clearRecoveryNotes() {
        recoveryNotes = []
        recoveryQuarantined = []
    }
}

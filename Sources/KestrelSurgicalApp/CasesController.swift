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
import CryptoKit
import Combine
import Foundation
import SurgeonKit

@MainActor
final class CasesController: ObservableObject {
    /// The summaries on screen (already filtered by the search field).
    @Published private(set) var summaries: [CaseSummary] = []
    /// PS-5 — the case list's show-only follow-up headline per case
    /// id (nil entry: no schedule; absent key: not computed). Pure
    /// display state computed from attested facts; never an alarm.
    @Published private(set) var followUpHeadlines: [String: TouchpointState?] = [:]
    @Published var searchQuery = "" {
        didSet { refresh() }
    }
    /// A store refusal, verbatim — shown until dismissed.
    @Published private(set) var storeNotice: String?
    /// The latest recovery findings as structured facts, rendered in the
    /// app's live language (the banner composes localized lines from
    /// these — never raw English store strings).
    @Published private(set) var recoveryReplayed = 0
    @Published private(set) var recoveryTornDropped = false
    @Published private(set) var recoveryDamagedCount = 0
    @Published private(set) var recoveryQuarantined: [String] = []
    /// The manifest was rebuilt from the case files (load-time G6 fact).
    @Published private(set) var recoveryManifestRebuilt = false
    @Published private(set) var recoveryHealedCount = 0
    @Published private(set) var recoveryDroppedRowCount = 0
    /// True when any recovery finding exists (drives the banner).
    @Published private(set) var recoveryFindings = false

    @Published var showNewCaseSheet = false
    /// The case waiting on the sign sheet.
    @Published var signTarget: CaseSummary?

    /// The agent-output gate's refusal on the sign seam (wave-2 review,
    /// F1) — rendered on the sign sheet, verbatim sentences as data.
    @Published var gateBlockerNotice: String?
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
    /// The live language — recovery lines compose through it.
    private let chrome: ChromeLanguage
    private var cancellables: Set<AnyCancellable> = []

    /// Designated entry: give it a store built on the Keychain key. If
    /// the key cannot be had, pass nil — the cases surface then shows
    /// the honest refusal instead of a store that cannot protect PHI.
    init(model: ScribeModel, store: CaseStore?, chrome: ChromeLanguage) {
        self.photoMasterKey = try? CaseStoreKeychain.loadOrCreateKey()
        self.model = model
        self.store = store
        self.chrome = chrome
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
        model.$lateralityConfirmation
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
        reloadStore()  // G6 on launch: manifest rebuild, quarantine, healing — reported below
        restoreSession()
        refresh()
    }

    /// True when the case store could not be opened (key unavailable).
    var storeUnavailable: Bool { store == nil }

    // MARK: - PS-3: per-case photo custody

    /// True when the operator asked for the standardized photo capture
    /// sheet (Cases ▸ Photos…).
    @Published var showPhotoSheet = false

    /// The store-key custody the photo envelopes seal under — the same
    /// owner-only key file the case store itself rides.
    private let photoMasterKey: SymmetricKey?

    /// The case's photo custody: photos land as sealed, de-identified
    /// files under the case's own directory, beside its sealed record.
    /// Nil when the store (or its key) is unavailable — the surfaces
    /// then show the honest refusal instead of guessing.
    func photoCustody(for caseID: String) -> CasePhotoCustody? {
        guard let store, let photoMasterKey else { return nil }
        return CasePhotoCustody(
            caseDirectory: store.directory.appendingPathComponent(caseID, isDirectory: true),
            masterKey: photoMasterKey)
    }
    /// PS-2 — the app root wires the device registry here: the sign
    /// seam's commit-and-freeze hook. Nil keeps this controller
    /// registry-free (pre-wiring, or a registry that refused its key).
    var commitAndFreezeRegistryAtSign: ((_ caseID: String, _ rows: [DeviceRecord]) -> Void)?

    // MARK: - Loading

    func refresh() {
        guard let store else { return }
        do {
            // search() runs the same recovery pipeline as load(): damage
            // found mid-session is absorbed and reported here too.
            summaries = try store.search(searchQuery)
            absorbRecovery(store.lastRecoveryReport)
            currentCaseID = try store.currentCaseID()
            templates = try store.listTemplates()
            refreshBoundCaseStatus()
        } catch {
            summaries = []
            report(error)
        }
    }

    /// The store's full load — the G6 recovery path (manifest rebuild,
    /// quarantine, healing). Runs on launch and whenever the surface
    /// needs the ground truth.
    func reloadStore() {
        guard let store else { return }
        do {
            summaries = try store.load()
            absorbRecovery(store.lastRecoveryReport)
            refreshBoundCaseStatus()
        } catch {
            report(error)
        }
    }

    /// PS-5 — recompute the case list's follow-up headlines from
    /// attested facts only: the procedure re-derived from the stored
    /// dictation, the surgery date the case was signed at, the
    /// surgeon-confirmed touchpoints, and the injected now. Signed
    /// cases only (a draft has no surgery date); show-only.
    func refreshFollowUp(now: Date = Date(),
                         attestations: [String: [TouchpointKind: Date]]) {
        guard let store else { return }
        var computed: [String: TouchpointState?] = [:]
        for summary in summaries where summary.status != .draft {
            guard let record = try? store.view(id: summary.id),
                  let surgeryDate = record.signedAt,
                  let procedureID = ScribeEngine.begin(dictation: record.dictation).procedure?.id else {
                continue
            }
            switch FollowUpGuardian.caseStatus(procedureID: procedureID,
                                                surgeryDate: surgeryDate,
                                                attestations: attestations[summary.id] ?? [:],
                                                now: now) {
            case .success(let status):
                computed[summary.id] = status.headline
            case .failure:
                continue
            }
        }
        followUpHeadlines = computed
    }

    /// Absorb a load's recovery findings. MERGE, never replace: a clean
    /// follow-up load (the launch sequence runs load → recoverDraft →
    /// search, each reporting on an already-healed store) must not wipe
    /// what the first load found — findings accumulate until the surgeon
    /// dismisses the banner.
    private func absorbRecovery(_ report: CaseRecoveryReport?) {
        guard let report else { return }
        if report.manifestRebuilt { recoveryManifestRebuilt = true }
        recoveryHealedCount += report.healedCaseIDs.count
        recoveryDroppedRowCount += report.droppedIndexRowIDs.count
        if !report.quarantinedFiles.isEmpty {
            recoveryQuarantined = Array(Set(recoveryQuarantined + report.quarantinedFiles)).sorted()
        }
        recoveryFindings = recoveryReplayed > 0 || recoveryTornDropped
            || recoveryDamagedCount > 0 || !recoveryQuarantined.isEmpty
            || recoveryManifestRebuilt || recoveryHealedCount > 0 || recoveryDroppedRowCount > 0
    }

    /// ⌘S's enable state comes from the STORE, never from the filtered
    /// list — a search that hides the bound case must not silently
    /// disable Save Draft.
    private func refreshBoundCaseStatus() {
        guard let store, let id = model.boundCaseID else {
            boundCaseStatus = nil
            return
        }
        boundCaseStatus = (try? store.view(id: id))?.status
    }

    @Published private(set) var boundCaseStatus: CaseStatus?

    var boundCaseIsDraft: Bool { boundCaseStatus == .draft }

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
            let target = record
            model.requestOpen({ [weak self] in self?.bindScribe(to: target) },
                              targetCaseID: record.id)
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
            let target = record
            model.requestOpen({ [weak self] in self?.bindScribe(to: target) },
                              targetCaseID: record.id)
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
                approvedCodeRenderings: model.approvedCodes.map(\.rendered),
                lateralityConfirmation: model.lateralityConfirmation)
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
                approvedCodeRenderings: model.approvedCodes.map(\.rendered),
                lateralityConfirmation: model.lateralityConfirmation)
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
                model.requestOpen({ [model] in
                    model.applyRestoredCase(
                        id: record.id,
                        dictation: record.dictation,
                        previous: previous)
                }, targetCaseID: record.id)
            }
            refresh()
        } catch {
            report(error)
        }
    }

    /// The sign sheet's commit. Refusals (note won't build, blank
    /// surgeon, interlocks unmet) arrive verbatim from the core; the
    /// walkthrough is what the sheet collected — the reviewed
    /// never-events and the coding-step confirmation riding the record.
    func sign(surgeon: String, walkthrough: InterlockWalkthrough) {
        guard let store, let target = signTarget else { return }
        // Wave-2 review (F1): the agent-output gate refuses the sign
        // seam too — the sentences surface on the sheet, verbatim data.
        if let blocker = model.agentOutputGateBlocker {
            gateBlockerNotice = blocker
            return
        }
        gateBlockerNotice = nil
        do {
            // Wave-2 review (F4): the frozen signed note IS the
            // reviewed rendering — accepted augmentation included, the
            // same bytes the review surface showed and exports carry.
            // Mission 3.3: the interlock walkthrough rides the same
            // commit — both seams, one signature.
            _ = try store.sign(id: target.id, surgeon: surgeon,
                               renderedNote: model.notePlainText,
                               walkthrough: walkthrough)
            // PS-2 — the same signature commits the note's device rows
            // to the encrypted per-case registry and freezes it: the
            // note froze its bytes, the registry freezes its rows.
            commitAndFreezeRegistryAtSign?(target.id,
                                           model.parse?.fragments.devices ?? [])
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
    /// The interlock state the sign sheet walks, derived by the store
    /// exactly as signing will derive it. Nil surfaces when the store
    /// cannot answer (the sign attempt then forwards the store's
    /// refusal verbatim — nothing is guessed here).
    func signingInterlock(for target: CaseSummary) -> SigningPreview? {
        guard let store else { return nil }
        return try? store.signingPreview(id: target.id)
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
            recoveryReplayed = recovery.replayedEntries
            recoveryTornDropped = recovery.tornTailDropped
            recoveryDamagedCount = recovery.damagedEntryOrdinals.count
            recoveryFindings = recoveryReplayed > 0 || recoveryTornDropped
                || recoveryDamagedCount > 0 || !recoveryQuarantined.isEmpty
                || recoveryManifestRebuilt || recoveryHealedCount > 0 || recoveryDroppedRowCount > 0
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
        recoveryReplayed = 0
        recoveryTornDropped = false
        recoveryDamagedCount = 0
        recoveryQuarantined = []
        recoveryManifestRebuilt = false
        recoveryHealedCount = 0
        recoveryDroppedRowCount = 0
        recoveryFindings = false
    }

    /// The banner's localized lines, composed from the structured facts.
    var recoveryLines: [String] {
        var lines: [String] = []
        if recoveryReplayed > 0 {
            lines.append(chrome.s(.recoveryReplayedNote)
                .replacingOccurrences(of: "{n}", with: "\(recoveryReplayed)"))
        }
        if recoveryTornDropped {
            lines.append(chrome.s(.recoveryTornNote))
        }
        if recoveryDamagedCount > 0 {
            lines.append(chrome.s(.recoveryDamagedNote)
                .replacingOccurrences(of: "{n}", with: "\(recoveryDamagedCount)"))
        }
        if recoveryManifestRebuilt {
            lines.append(chrome.s(.recoveryManifestRebuiltNote))
        }
        if recoveryHealedCount > 0 {
            lines.append(chrome.s(.recoveryHealedNote)
                .replacingOccurrences(of: "{n}", with: "\(recoveryHealedCount)"))
        }
        if recoveryDroppedRowCount > 0 {
            lines.append(chrome.s(.recoveryDroppedNote)
                .replacingOccurrences(of: "{n}", with: "\(recoveryDroppedRowCount)"))
        }
        if !recoveryQuarantined.isEmpty {
            lines.append("\(chrome.s(.recoveryQuarantinedPrefix)): \(recoveryQuarantined.joined(separator: ", "))")
        }
        return lines
    }
}

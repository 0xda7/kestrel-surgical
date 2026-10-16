// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import SurgeonKit
import SwiftUI

// Mission 4.4 — the Data lifecycle surface (Settings ▸ Data + File ▸
// Back Up Case Store). This layer owns chrome only: every operation is
// the SurgeonKit lifecycle module's, every refusal sentence is shown
// verbatim (they are check-pinned logic output, not chrome), and every
// destructive command is the operator's explicit click behind a
// confirmation dialog — nothing here runs on a timer, on launch, or on
// any other initiative than the operator's.

/// The controller: one lifecycle instance over the app's case store
/// directory, the sealed-backup list read from disk, the retention
/// policy as the pane edits it, and the notices the surfaces show.
@MainActor
final class DataLifecycleController: ObservableObject {
    /// The store the retention path drives (nil when the keychain
    /// refused and no store exists — the pane then shows refusals
    /// rather than guessing).
    let store: CaseStore?
    let lifecycle: CaseDataLifecycle

    @Published private(set) var backups: [CaseBackupReceipt] = []
    @Published private(set) var notice: String?
    @Published private(set) var lastBackupName: String?

    /// The policy as the pane edits it (starts from disk; saved only
    /// by the operator's explicit Save click).
    @Published var policy = CaseRetentionPolicy.disabled
    @Published private(set) var policySaved = false

    /// Case summaries for the delete picker — titles are chrome data
    /// (already the app's displayed summaries), never bare literals.
    @Published private(set) var summaries: [CaseSummary] = []

    /// The case picked for deletion (by id — the picker's selection)
    /// and the backup picked for restore; the confirmation dialogs
    /// hang off dedicated targets so a dismissed dialog never fires.
    @Published var wipeTargetID: String?
    @Published var wipeCaseDialogTarget: CaseSummary?
    @Published var restoreTarget: CaseBackupReceipt?
    @Published var wipeStoreDialogWanted = false

    /// The File ▸ Data surface's dialog state: the backup directory
    /// the operator chose in the open panel (restore) and the store
    /// wipe's confirmation. Separate flags from the pane's so two
    /// surfaces can never double-fire one dialog.
    @Published var menuRestoreTarget: URL?
    @Published var menuWipeDialogWanted = false

    /// File ▸ Restore Backup…: the open panel starts in the backups
    /// root (only sealed, verified backups live there by construction);
    /// the operator's pick only ARMS the restore — the confirmation
    /// dialog on the main window is the go, and a corrupt or torn
    /// pick refuses with its exact finding through the same core.
    func chooseBackupToRestore() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = lifecycle.backupsRoot
        guard panel.runModal() == .OK, let url = panel.url else { return }
        menuRestoreTarget = url
    }

    /// Where sealed backups live — the Data tab displays it so the
    /// manual's §5 path and the UI never disagree.
    var backupsRootPath: String { lifecycle.backupsRoot.path }

    /// Arm the per-case wipe dialog from the picker's selection: the
    /// pick never destroys anything by itself — only the dialog's
    /// destructive button does.
    func armWipeCaseDialog() {
        wipeCaseDialogTarget = summaries.first { $0.id == wipeTargetID }
    }

    init(store: CaseStore?) {
        self.store = store
        self.lifecycle = CaseDataLifecycle(storeDirectory: CaseStore.defaultDirectory())
        refresh()
        if let stored = try? lifecycle.loadRetentionPolicy() {
            policy = stored
        }
        // The auto half of "auto-archive", honestly gated: an EXPLICITLY
        // enabled policy applies at launch; a disabled or absent policy
        // (the default) runs nothing — nothing ever deletes without the
        // operator's explicit enable (check-pinned in SurgeonKit).
        if policy.enabled, let store {
            applyRetention()
        }
    }

    /// Re-read the backup list and case summaries from disk. Zero
    /// network, zero mutation.
    func refresh() {
        backups = lifecycle.listSealedBackups()
        lastBackupName = backups.first?.directory.lastPathComponent
        if let store {
            summaries = (try? store.load()) ?? []
        } else {
            summaries = []
        }
    }

    /// File ▸ Back Up Case Store and the pane's button — one command,
    /// one path: seal a verified backup, then say what landed.
    func backupNow() {
        do {
            let receipt = try lifecycle.createBackup()
            notice = nil
            refresh()
            _ = receipt  // the list refresh above is the visible receipt
        } catch {
            notice = "\(error)"
        }
    }

    /// Restore, behind the pane's explicit confirmation. After it, the
    /// in-memory CaseStore is re-loaded through its ordinary path —
    /// the restored store is a first-class store, never special-cased.
    func restore(_ receipt: CaseBackupReceipt) {
        performRestore(from: receipt.directory)
    }

    /// The File ▸ Restore Backup… path: the operator chose a backup
    /// directory in the open panel; the same restore core, the same
    /// refusals verbatim.
    func performRestore(from directory: URL) {
        do {
            _ = try lifecycle.restore(from: directory)
            _ = try? store?.load()
            notice = nil
            refresh()
        } catch {
            notice = "\(error)"
            refresh()
        }
    }

    /// Save the retention policy — the ONLY writer, fired by the
    /// operator's Save click. Invalid windows refuse; the refusal is
    /// the notice. An enabled policy applies the moment it is saved
    /// (the click IS the operator's action); a disabled one just sits
    /// there — nothing runs.
    func savePolicy() {
        do {
            try lifecycle.saveRetentionPolicy(policy)
            policySaved = true
            notice = nil
            if policy.enabled, let store {
                applyRetention()
            }
        } catch {
            policySaved = false
            notice = "\(error)"
        }
    }

    /// What the last retention run did, for the pane's report line.
    @Published private(set) var retentionReport: (archived: Int, purged: Int)?

    /// Apply the stored policy once, report what it did. Archived and
    /// purged counts are surfaced (the audit trail carries the same
    /// run); refusals — an unprovable audit trail, a moved-on row —
    /// render verbatim and stop the run. Called at launch and on save,
    /// both gated on the operator's explicit enable.
    func applyRetention() {
        guard let store else { return }
        do {
            switch try lifecycle.applyRetentionPolicy(to: store) {
            case .disabled:
                break  // the policy is off: nothing ran, nothing to say
            case .applied(let archived, let purged):
                notice = nil
                retentionReport = (archived.count, purged.count)
                refresh()
            }
        } catch {
            notice = "\(error)"
        }
    }

    /// The operator's explicit per-case deletion (the pane's confirmed
    /// Delete Case command).
    func wipeCase(_ summary: CaseSummary) {
        do {
            try lifecycle.secureWipeCase(id: summary.id)
            notice = nil
            wipeTargetID = nil
            refresh()
        } catch {
            notice = "\(error)"
            refresh()
        }
    }

    /// The operator's explicit whole-store wipe (double-confirmed by
    /// the pane's dialog before this runs).
    func wipeStore() {
        do {
            try lifecycle.secureWipeStore()
            notice = nil
            refresh()
        } catch {
            notice = "\(error)"
            refresh()
        }
    }

    func clearNotice() {
        notice = nil
    }
}

/// Settings ▸ Data — the data lifecycle surface: Back up, Restore
/// (all-or-nothing, confirmed), Retention (off until explicitly
/// enabled), and Secure wipe (case deletion and whole-store wipe,
/// confirmed, with the honesty note). Every string is chrome; every
/// refusal sentence shown verbatim is check-pinned logic output.
struct DataLifecyclePaneView: View {
    @EnvironmentObject var chrome: ChromeLanguage
    @ObservedObject var controller: DataLifecycleController

    var body: some View {
        Form {
            Section {
                Text(chrome.s(.dataIntro))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            backupSection
            restoreSection
            retentionSection
            wipeSection
            if let notice = controller.notice {
                Section {
                    Text("\(chrome.s(.dataNoticePrefix)) \(notice)")
                        .font(.callout)
                        .foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var backupSection: some View {
        Section(chrome.s(.dataBackupSection)) {
            HStack {
                Button(chrome.s(.dataBackupButton)) { controller.backupNow() }
                    .disabled(controller.store == nil)
                Spacer()
                if let name = controller.lastBackupName {
                    Text(String(format: chrome.s(.dataBackupLastFormat), name))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    Text(chrome.s(.dataBackupNoneYet))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            Text(String(format: chrome.s(.dataBackupsLocationFormat),
                        controller.backupsRootPath))
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            Text(chrome.s(.dataRetentionFactsNote))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var restoreSection: some View {
        Section(chrome.s(.dataRestoreSection)) {
            if controller.backups.isEmpty {
                Text(chrome.s(.dataBackupNoneYet))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                Text(chrome.s(.dataRestorePickLabel))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ForEach(controller.backups, id: \.directory) { backup in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(backup.directory.lastPathComponent)
                            Text(String(format: chrome.s(.dataBackupCountFormat),
                                        backup.fileCount, backup.totalBytes))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(chrome.s(.dataRestoreButton)) {
                            controller.restoreTarget = backup
                        }
                    }
                }
            }
        }
        .confirmationDialog(
            chrome.s(.dataRestoreConfirmTitle),
            isPresented: Binding(
                get: { controller.restoreTarget != nil },
                set: { if !$0 { controller.restoreTarget = nil } }),
            titleVisibility: .visible
        ) {
            Button(chrome.s(.dataRestoreConfirmButton)) {
                if let target = controller.restoreTarget {
                    controller.restoreTarget = nil
                    controller.restore(target)
                }
            }
        } message: {
            Text(chrome.s(.dataRestoreConfirmMessage))
        }
    }

    private var retentionSection: some View {
        Section(chrome.s(.dataRetentionSection)) {
            Text(chrome.s(.dataRetentionOffNote))
                .font(.callout)
                .foregroundStyle(.secondary)
            Toggle(chrome.s(.dataRetentionEnableToggle), isOn: $controller.policy.enabled)
            Stepper(
                value: Binding(
                    get: { controller.policy.autoArchiveAfterDays ?? 0 },
                    set: { controller.policy.autoArchiveAfterDays = $0 > 0 ? $0 : nil }),
                in: 0...3650
            ) {
                Text(String(format: chrome.s(.dataRetentionAutoArchiveFormat),
                            controller.policy.autoArchiveAfterDays ?? 0))
            }
            Stepper(
                value: Binding(
                    get: { controller.policy.purgeArchivedAfterDays ?? 0 },
                    set: { controller.policy.purgeArchivedAfterDays = $0 > 0 ? $0 : nil }),
                in: 0...3650
            ) {
                Text(String(format: chrome.s(.dataRetentionPurgeFormat),
                            controller.policy.purgeArchivedAfterDays ?? 0))
            }
            HStack {
                Button(chrome.s(.dataRetentionSaveButton)) { controller.savePolicy() }
                if controller.policySaved {
                    Text(chrome.s(.dataRetentionSavedNote))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if let report = controller.retentionReport {
                // What the last enabled run actually did — the same
                // counts the audit trail holds, said to the operator.
                Text(String(format: chrome.s(.dataRetentionRanFormat),
                            report.archived, report.purged))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var wipeSection: some View {
        Section(chrome.s(.dataWipeSection)) {
            Picker(chrome.s(.dataWipeCasePickerLabel), selection: $controller.wipeTargetID) {
                Text(chrome.s(.dataBackupNoneYet)).tag(String?.none)
                ForEach(controller.summaries, id: \.id) { summary in
                    Text(summary.title).tag(String?.some(summary.id))
                }
            }
            Button(chrome.s(.dataWipeCaseButton)) {
                // The picker's choice only ARMS the command; the
                // confirmation dialog below is the operator's explicit
                // go — destruction never happens on the pick itself.
                controller.armWipeCaseDialog()
            }
            .disabled(controller.wipeTargetID == nil)
            Divider()
            Button(chrome.s(.dataWipeStoreButton)) { controller.wipeStoreDialogWanted = true }
                .disabled(controller.store == nil)
            Text(chrome.s(.dataWipeHonestyNote))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .confirmationDialog(
            chrome.s(.dataWipeCaseConfirmTitle),
            isPresented: Binding(
                get: { controller.wipeCaseDialogTarget != nil },
                set: { if !$0 { controller.wipeCaseDialogTarget = nil } }),
            titleVisibility: .visible
        ) {
            Button(chrome.s(.dataWipeCaseButton), role: .destructive) {
                if let target = controller.wipeCaseDialogTarget {
                    controller.wipeCaseDialogTarget = nil
                    controller.wipeCase(target)
                }
            }
        } message: {
            Text(chrome.s(.dataWipeCaseConfirmMessage))
        }
        .confirmationDialog(
            chrome.s(.dataWipeStoreConfirmTitle),
            isPresented: $controller.wipeStoreDialogWanted,
            titleVisibility: .visible
        ) {
            Button(chrome.s(.dataWipeStoreButton), role: .destructive) {
                controller.wipeStore()
            }
        } message: {
            Text(chrome.s(.dataWipeStoreConfirmMessage))
        }
    }
}

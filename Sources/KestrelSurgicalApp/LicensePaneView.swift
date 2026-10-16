// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import AppKit
import SurgeonKit
import SwiftUI

// Mission 4.3 — the licensing surface. Settings ▸ License (seventh
// tab): one open panel, one two-line license file, one verdict — the
// entitlement block is SurgeonKit data rendered verbatim (licensee
// exactly as signed, licensed-until, seats, which signing key
// vouched), and an absent/invalid/expired license shows the honest
// sentence beside trial-equivalent mode, never a block. The EULA sheet
// rides the workspace window on first use: acceptance is RECORDED per
// machine before clinical use and read back from disk — nothing is
// ever assumed. Both surfaces hold no logic of their own; everything
// decidable lives in SurgeonKit behind the check gate.

// MARK: - License (the pane's controller)

/// Holds and publishes, never decides: the entitlement inspection is
/// SurgeonKit's verdict, re-read from the persisted license file on
/// init and after every import.
@MainActor
final class LicenseController: ObservableObject {
    @Published private(set) var inspection: LicenseInspection

    private let directory: URL

    init(directory: URL = LicenseFileStore.defaultDirectory()) {
        self.directory = directory
        self.inspection = LicenseValidator.inspect(LicenseFileStore.persistedContents(at: directory),
                                                   now: Date())
    }

    /// Re-read the persisted license file and re-inspect it — truth
    /// from disk, every launch the same path.
    func reload() {
        inspection = LicenseValidator.inspect(LicenseFileStore.persistedContents(at: directory),
                                              now: Date())
    }

    /// The operator's one explicit action: choose the two-line license
    /// file. Whatever the verdict — granted or refused — the file's
    /// contents are kept on this Mac and the surface states the truth
    /// about them (a refused license displays AS refused, with its
    /// sentence; it is never guessed into granting or hidden).
    func importFromPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = chromeFreeImportMessage
        guard panel.runModal() == .OK, let url = panel.url,
              let contents = try? String(contentsOf: url, encoding: .utf8)
        else { return }
        LicenseFileStore.persist(contents, at: directory)
        reload()
    }

    /// The panel's message is product chrome the AppKit layer cannot
    /// reach through the SwiftUI environment — a fixed, table-backed
    /// sentence (the parity scan's vocabulary, not a bare literal).
    private var chromeFreeImportMessage: String {
        AppChrome.string(.licenseImportHint, language: .en)
    }
}

// MARK: - License (the pane)

/// Settings ▸ License: the entitlement block (verbatim data lines),
/// the import command, and the honesty notes — local-only, seats
/// displayed-not-enforced, trial-equivalent never blocking clinical
/// work.
struct LicensePaneView: View {
    @EnvironmentObject var chrome: ChromeLanguage
    @ObservedObject var controller: LicenseController

    var body: some View {
        Form {
            Section {
                Text(chrome.s(.licenseIntro))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section {
                ForEach(controller.inspection.displayLines(), id: \.self) { line in
                    Text(line)
                        .font(.callout)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } header: {
                Text(chrome.s(.licenseEntitlementHeading))
                    .font(.headline)
            }
            Section {
                Button(chrome.s(.licenseImportButton)) {
                    controller.importFromPanel()
                }
                .help(chrome.s(.licenseImportButton))
                Text(chrome.s(.licenseImportHint))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section {
                Text(chrome.s(.licenseLocalOnlyNote))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(chrome.s(.licenseSeatsHonestyNote))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .frame(width: 620, height: 520)
    }
}

// MARK: - EULA (the sheet's controller)

/// Holds and publishes, never decides: the sheet shows exactly while
/// SurgeonKit's record says this machine has not accepted the current
/// template's terms, and closes only on a proven, read-back record.
@MainActor
final class EULAController: ObservableObject {
    @Published var showEULA: Bool
    @Published private(set) var declined = false
    @Published private(set) var recordFailed = false

    private let directory: URL

    init(directory: URL = EULAAcceptanceStore.defaultDirectory()) {
        self.directory = directory
        self.showEULA = !EULAAcceptanceStore.isAccepted(at: directory)
    }

    /// Acceptance is RECORDED, never assumed: the record is written,
    /// then read back from disk — only a current-version record closes
    /// the sheet. Any failure keeps the sheet up and says so.
    func accept() {
        declined = false
        if EULAAcceptanceStore.record(acceptedBy: NSFullUserName(), at: directory, now: Date()) != nil,
           EULAAcceptanceStore.isAccepted(at: directory) {
            showEULA = false
        } else {
            recordFailed = true
        }
    }

    /// Declining changes no state on disk — the sheet stays, honestly
    /// saying that clinical use requires acceptance.
    func decline() {
        recordFailed = false
        declined = true
    }
}

// MARK: - EULA (the sheet)

/// First-use presentation of the EULA: the shipped template's terms
/// summarized faithfully as SurgeonKit data (headings + summaries
/// rendered verbatim — the app never paraphrases legal text), the
/// engineering-template disclaimer carried, the LICENSE-NOTICE
/// pointer, and the version line. Accept records; Decline keeps the
/// sheet up with the honest sentence. Dismissal is disabled — the
/// surgeon signs, or the app is not used clinically.
struct EULASheetView: View {
    @EnvironmentObject var chrome: ChromeLanguage
    @ObservedObject var controller: EULAController

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            terms
            Divider()
            footer
        }
        .frame(width: 660, height: 600)
        .interactiveDismissDisabled()
        .textSelection(.enabled)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(chrome.s(.eulaSheetTitle))
                .font(.title3.bold())
            Text(chrome.s(.eulaSheetPreamble))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(EULATerms.engineeringDisclaimer)
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
    }

    private var terms: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(EULATerms.sections.enumerated()), id: \.offset) { index, section in
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(index + 1). \(section.heading)")
                            .font(.headline)
                        Text(section.summary)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Text(EULATerms.closingLine)
                    .font(.body.bold())
                Text(EULATerms.noticePointer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(String(format: chrome.s(.eulaTemplateVersionFormat),
                            EULATerms.templateVersion, EULATerms.templateDocumentPath))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            .padding(16)
            .frame(maxWidth: 560, alignment: .leading)
        }
    }

    private var footer: some View {
        VStack(spacing: 8) {
            if controller.declined {
                Text(chrome.s(.eulaDeclinedSentence))
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if controller.recordFailed {
                Text(chrome.s(.eulaRecordFailedSentence))
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 12) {
                Button(chrome.s(.eulaDeclineButton)) { controller.decline() }
                    .help(chrome.s(.eulaDeclineButton))
                Spacer()
                Button(chrome.s(.eulaAcceptButton)) { controller.accept() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .help(chrome.s(.eulaAcceptButton))
            }
        }
        .padding(16)
    }
}

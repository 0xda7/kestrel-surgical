// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation
@testable import SurgeonKit

// Wave-1 review fixes — the wiring the reviewer found missing or broken.
// Each check pins the APP-LAYER glue by reading the real source (the
// ReleaseChecks precedent): the store-side behaviors are pinned in their
// own suites; these six prove the shipped app actually reaches them.
//
// - G6 recovery runs on launch (store.load(), not just search paths).
// - Opening/creating/restoring a case over unsaved scribe work asks
//   first (the ⌘N protection, extended).
// - Onboarding's language choice switches the LIVE UI.
// - ⌘S's enable state comes from the store, not the filtered list.
// - The recovery banner is composed from localized structured facts
//   (including damaged journal entries), never raw English strings.
// - The ⌘N menu slot is REPLACED, not appended — no ambiguous key with
//   the system New Window item (SwiftUI pins ⌘N to that item by default).

extension SurgeonChecks {

    private func appSources() throws -> String {
        let dir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("KestrelSurgicalApp")
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        return try files.map { try String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
    }

    /// G6 recovery is wired: the cases controller runs the store's full
    /// load() on launch — the only path that rebuilds a damaged
    /// manifest, quarantines tampered files, heals statuses, and feeds
    /// the recovery banner.
    func testAppRunsG6RecoveryOnLaunch() throws {
        let source = try appSources()
        XCTAssertTrue(source.contains("reloadStore()"),
                      "the cases controller must expose the full-load recovery path")
        XCTAssertTrue(source.contains("try store.load()"),
                      "the recovery path must call the store's load() — the rebuild/quarantine/heal pipeline")
        XCTAssertTrue(source.contains("reloadStore()  // G6 on launch"),
                      "the controller's init must run recovery before anything else reads the store")
    }

    /// Unsaved free-scribe dictation is never destroyed silently by a
    /// case open/create/restore: every path routes through the guarded
    /// requestOpen, and the confirmation dialog exists to present it.
    func testAppGuardsUnsavedDictationOnCaseOpen() throws {
        let source = try appSources()
        XCTAssertTrue(source.contains("func requestOpen("),
                      "ScribeModel must expose the guarded open")
        XCTAssertTrue(source.contains("pendingOpen = PendingScribeOpen(run: open)"),
                      "unsaved work must raise the confirmation instead of running the open")
        XCTAssertTrue(source.contains("model.requestOpen("),
                      "the case open/create/restore paths must route through the guard")
        XCTAssertTrue(source.contains("dialogDiscardForCaseTitle"),
                      "the workspace must present the discard-for-case confirmation dialog")
        XCTAssertTrue(source.contains("confirmPendingOpen()"),
                      "the dialog's destructive branch must run the deferred open")
    }

    /// Onboarding's language choice drives the live controller — the
    /// first-launch path of the "language choice ignored" finding.
    func testOnboardingChoiceSwitchesTheLiveLanguage() throws {
        let source = try appSources()
        XCTAssertTrue(source.contains("chrome.choose(language)"),
                      "the first-launch language option must drive ChromeLanguage, not just the stored key")
    }

    /// ⌘S's enable state comes from the store (single-record read), not
    /// from the search-filtered list — a filter that hides the bound
    /// case must not silently disable Save Draft.
    func testSaveDraftEnableComesFromTheStoreNotTheFilter() throws {
        let source = try appSources()
        XCTAssertTrue(source.contains("boundCaseStatus = (try? store.view(id: id))?.status"),
                      "the bound case's status must be read from the store record")
        XCTAssertTrue(source.contains("var boundCaseIsDraft: Bool { boundCaseStatus == .draft }"),
                      "the enable state must not be computed from the filtered summaries list")
    }

    /// The recovery banner is composed from LOCALIZED structured facts —
    /// replayed entries, torn tails, damaged journal entries (previously
    /// produced by the store but never surfaced), and quarantined files.
    func testRecoveryBannerSurfacesAllFindingsLocalized() throws {
        let source = try appSources()
        XCTAssertTrue(source.contains("recoveryReplayedNote"),
                      "replayed-entry findings render through the EN/ES table")
        XCTAssertTrue(source.contains("recoveryTornNote"),
                      "torn-tail findings render through the EN/ES table")
        XCTAssertTrue(source.contains("recoveryDamagedNote"),
                      "damaged journal entries are surfaced (they were silently skipped before)")
        XCTAssertTrue(source.contains("recoveryDamagedCount = recovery.damagedEntryOrdinals.count"),
                      "the launch recovery reads the structured damaged-ordinal facts")
        XCTAssertTrue(source.contains("var recoveryLines: [String]"),
                      "the banner's lines compose from the structured facts in the live language")
        XCTAssertTrue(source.contains("recoveryManifestRebuiltNote"),
                      "a rebuilt manifest surfaces through the EN/ES table — never silent")
        XCTAssertTrue(source.contains("recoveryManifestRebuilt = true"),
                      "the structured manifest facts are absorbed into the banner's state")
        XCTAssertTrue(source.contains("|| recoveryManifestRebuilt || recoveryHealedCount > 0 || recoveryDroppedRowCount > 0"),
                      "the findings flag must include the manifest facts (the silent-rebuild residual)")
        XCTAssertTrue(source.contains("absorbRecovery"),
                      "load findings MERGE into the banner — a clean follow-up load must not wipe them")
    }

    /// The banner renders each fact exactly once: the quarantined-files
    /// line lives in `recoveryLines` and NOWHERE else — the localization
    /// fix had rendered it twice (list + the view's own block).
    func testRecoveryBannerRendersEachFactOnce() throws {
        let source = try appSources()
        let occurrences = source.components(separatedBy: "recoveryQuarantinedPrefix").count - 1
        XCTAssertEqual(occurrences, 1,
                       "the quarantined-files line must be composed exactly once (recoveryLines); found \(occurrences) renderings of the key")
    }

    /// The ⌘N menu slot is REPLACED: SwiftUI's system New Window item
    /// owns ⌘N in the .newItem placement, and a second ⌘N appended to
    /// the same group is an ambiguous key. (Could not be GUI-verified in
    /// this environment — System Events unauthorized — so the structural
    /// guarantee is pinned instead.)
    func testNewNoteOwnsTheNewItemSlot() throws {
        let source = try appSources()
        XCTAssertTrue(source.contains("CommandGroup(replacing: .newItem)"),
                      "New Note must REPLACE the system New Window item — appending collides on ⌘N")
        XCTAssertFalse(source.contains("CommandGroup(after: .newItem)"),
                       "no item may append to .newItem — that is where the system ⌘N lives")
    }

    static let __wave1ReviewCheckSet = CheckSet(
        suite: "Wave1ReviewChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testAppRunsG6RecoveryOnLaunch") { try $0.testAppRunsG6RecoveryOnLaunch() },
            .init(name: "testAppGuardsUnsavedDictationOnCaseOpen") { try $0.testAppGuardsUnsavedDictationOnCaseOpen() },
            .init(name: "testOnboardingChoiceSwitchesTheLiveLanguage") { try $0.testOnboardingChoiceSwitchesTheLiveLanguage() },
            .init(name: "testSaveDraftEnableComesFromTheStoreNotTheFilter") { try $0.testSaveDraftEnableComesFromTheStoreNotTheFilter() },
            .init(name: "testRecoveryBannerSurfacesAllFindingsLocalized") { try $0.testRecoveryBannerSurfacesAllFindingsLocalized() },
            .init(name: "testRecoveryBannerRendersEachFactOnce") { try $0.testRecoveryBannerRendersEachFactOnce() },
            .init(name: "testNewNoteOwnsTheNewItemSlot") { try $0.testNewNoteOwnsTheNewItemSlot() },
        ])
}

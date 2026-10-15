// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation
@testable import SurgeonKit

// Mission 1.1 (app scaffold) checks. The scaffold's claims are:
//
// - the sidebar, the View menu, and the ⌘-number keys all derive from one
//   section catalog (WorkspaceSection), in a stable order;
// - the shortcuts sheet lists every shortcut the app binds, and only
//   shortcuts the app binds — proven by reading the app layer's sources
//   and matching every `keyboardShortcut(…)` call against the catalog's
//   declared signatures (the ReleaseChecks precedent: the gate reads the
//   shipped source instead of trusting it);
// - the help topic "Keyboard shortcuts" names the same keys;
// - state restoration round-trips, refuses corrupt or future-schema
//   files instead of guessing, and persists a schema-pinned, PHI-free
//   snapshot (UI chrome only — the dictation is deliberately absent, and
//   a schema that ever grows a clinical field fails the key-set check).
//
// G5/G6 note: this mission adds no model calls and no case store — those
// gates land with the missions that introduce their surfaces (2.2, 1.2,
// 1.3). The no-PHI invariant below is this mission's share of the
// local-only doctrine.

extension SurgeonChecks {

    // MARK: - Fixtures

    /// The repo root, located from this file (…/Sources/surgeon-checks/).
    private var workspaceRepoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    /// Every Swift file in the app layer, concatenated — what the
    /// binding scan reads.
    private func appLayerSources() throws -> String {
        let dir = workspaceRepoRoot.appendingPathComponent("Sources/KestrelSurgicalApp")
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        XCTAssertFalse(files.isEmpty, "no app sources found at \(dir.path)")
        return try files.map { try String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
    }

    /// Every `keyboardShortcut(…)` call in the given source text, exactly
    /// as written — the strings the catalog's binding signatures must
    /// match verbatim.
    private func keyboardBindingOccurrences(in source: String) throws -> [String] {
        let regex = try NSRegularExpression(pattern: #"keyboardShortcut\([^)]*\)"#)
        let range = NSRange(source.startIndex..., in: source)
        return regex.matches(in: source, range: range)
            .compactMap { Range($0.range, in: source).map { String(source[$0]) } }
    }

    /// A throwaway store directory per call — the drill never touches the
    /// operator's real workspace state.
    private func freshStoreDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("kestrel-workspace-checks-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: - Section catalog

    /// The sidebar's destinations are stable, ordered, and keyboard-
    /// numbered: the ⌘-number each section answers to IS its catalog
    /// position. A reorder changes keys — this check makes that a
    /// deliberate, visible act.
    func testWorkspaceSectionCatalogIsStableOrderedAndNumbered() {
        XCTAssertEqual(WorkspaceSection.allCases.map(\.rawValue), ["cases", "scribe", "knowledge", "help"],
                       "the section catalog's order is the ⌘-number contract; changes must be deliberate")
        for (index, section) in WorkspaceSection.allCases.enumerated() {
            XCTAssertEqual(section.numberKey, index + 1,
                           "\(section.rawValue): numberKey must be its catalog position plus one")
            XCTAssertFalse(section.symbolName.isEmpty,
                           "\(section.rawValue): sidebar rows need a symbol")
            let en = WorkspaceChrome.sectionTitle(section, language: .en)
            let es = WorkspaceChrome.sectionTitle(section, language: .es)
            auditLocalizedPair(en, es, "workspace.section.\(section.rawValue)")
        }
        // The initial restored state names the catalog's first section —
        // derived, so a reorder can never strand the fallback.
        XCTAssertEqual(WorkspaceUIState.initial.section, WorkspaceSection.allCases[0].rawValue)
        XCTAssertEqual(WorkspaceUIState.initial.sidebarCollapsed, false)
    }

    // MARK: - Shortcut catalog

    /// The catalog is the whole keyboard surface: ids and symbols unique,
    /// every row localized in both languages, the pinned core shortcuts
    /// present, and the ⌘-number rows agreeing with the section catalog's
    /// number keys.
    func testShortcutCatalogIsCompleteUniqueAndLocalized() throws {
        let all = WorkspaceShortcutCatalog.all
        XCTAssertGreaterThanOrEqual(all.count, 22, "the keyboard surface is the full menu suite, not a stub")
        XCTAssertEqual(Set(all.map(\.id)).count, all.count, "shortcut ids must be unique")
        XCTAssertEqual(Set(all.map(\.symbol)).count, all.count,
                       "two catalog rows claim the same key — one of them is lying")
        // The pinned surface: every behavior missions 1.1–1.3 promise.
        let pinned = [
            "newNote", "newCase", "saveDraft", "exportPDF", "copyNote",
            "undo", "redo",
            "advanceReturn", "advanceArrow", "backNote",
            "toggleSidebar", "goToCases", "goToScribe", "goToKnowledge", "goToHelp",
            "knowledgeWindow", "helpWindow", "shortcutsSheet",
            "settings", "closeWindow", "quit",
        ]
        for id in pinned {
            XCTAssertTrue(all.contains { $0.id == id }, "the catalog must carry the '\(id)' shortcut")
        }
        for shortcut in all {
            let en = WorkspaceChrome.title(for: shortcut, language: .en)
            let es = WorkspaceChrome.title(for: shortcut, language: .es)
            auditLocalizedPair(en, es, "workspace.shortcut.\(shortcut.id)")
            XCTAssertFalse(WorkspaceChrome.menuHomeTitle(shortcut.menuHome, language: .en).isEmpty,
                           "\(shortcut.id): menu home '\(shortcut.menuHome)' has no localized name")
            if shortcut.scope == .system {
                XCTAssertNil(shortcut.bindingSignature,
                             "\(shortcut.id): system shortcuts are macOS-bound; a signature here would be a claim the gate cannot verify")
            } else {
                let signature = try XCTUnwrap(shortcut.bindingSignature,
                                              "\(shortcut.id): every app-bound shortcut must declare its binding signature")
                XCTAssertTrue(signature.hasPrefix("keyboardShortcut(") && signature.hasSuffix(")"),
                              "\(shortcut.id): signature must be the verbatim call, got '\(signature)'")
            }
        }
        // The ⌘-number rows and the section catalog agree, per section.
        for section in WorkspaceSection.allCases {
            let shortcut = try XCTUnwrap(WorkspaceShortcutCatalog.selectionShortcut(for: section),
                                          "no View-menu shortcut selects section '\(section.rawValue)'")
            XCTAssertEqual(shortcut.symbol, "⌘\(section.numberKey)",
                           "section '\(section.rawValue)' must answer to ⌘\(section.numberKey)")
        }
        // The sheet's grouping order covers every menu home in the catalog.
        let homes = Set(all.map(\.menuHome))
        for home in homes {
            XCTAssertTrue(WorkspaceShortcutSpec.menuHomeOrder.contains(home),
                          "menu home '\(home)' is not in the sheet's grouping order — its rows would be invisible")
        }
    }

    /// The sheet cannot drift from the bindings: every cataloged signature
    /// appears verbatim in the app layer's sources, and every
    /// `keyboardShortcut(…)` the app layer contains is a cataloged
    /// signature. A shortcut added to the app without a catalog row fails
    /// here (the sheet would lie by omission); a catalog row whose
    /// binding was removed fails here (the sheet would lie by invention);
    /// a real (non-sheet-local) shortcut bound twice fails here (an
    /// ambiguous key). Sheet-local default actions (Return on a sheet's
    /// prominent button) are the one repeatable pattern — each sheet is
    /// its own key-view world, so the catalog declares the pattern once.
    func testAppBindsExactlyTheCatalogedShortcuts() throws {
        let source = try appLayerSources()
        let occurrences = try keyboardBindingOccurrences(in: source)
        let rows = WorkspaceShortcutCatalog.appBound
        let signatures = rows.compactMap(\.bindingSignature)
        XCTAssertFalse(signatures.isEmpty, "the catalog must carry app-bound shortcuts")
        let sheetLocal = Set(rows.filter { $0.scope == .sheet }.compactMap(\.bindingSignature))
        for signature in signatures {
            XCTAssertTrue(occurrences.contains(signature),
                          "cataloged shortcut is not bound in the app layer: expected to find '\(signature)' verbatim in Sources/KestrelSurgicalApp")
            if !sheetLocal.contains(signature) {
                XCTAssertEqual(occurrences.filter { $0 == signature }.count, 1,
                               "shortcut '\(signature)' must be bound exactly once — two controls answering one key is an ambiguity")
            }
        }
        for occurrence in occurrences {
            XCTAssertTrue(signatures.contains(occurrence),
                          "the app layer binds an uncataloged shortcut '\(occurrence)' — the shortcuts sheet would not list it")
        }
    }

    /// The help window's shortcuts topic names the same keys the catalog
    /// declares — a surgeon reading Help learns the real keyboard.
    func testShortcutsHelpTopicMatchesTheCatalog() throws {
        for language in CommsLanguage.allCases {
            let topic = try XCTUnwrap(
                HelpContent.topics(for: language).first { $0.key == "shortcuts" },
                "the shortcuts help topic must exist in \(language.rawValue)")
            for shortcut in WorkspaceShortcutCatalog.all {
                XCTAssertTrue(topic.body.contains(shortcut.symbol),
                              "\(language.rawValue) shortcuts help does not mention \(shortcut.symbol) (\(shortcut.id))")
            }
        }
    }

    // MARK: - Restoration store

    /// The snapshot round-trips across store instances — a relaunch (a
    /// new store over the same directory) restores what was saved.
    func testWorkspaceStateRoundTripsAcrossStoreInstances() throws {
        let dir = try freshStoreDirectory()
        let first = WorkspaceStateStore(directory: dir)
        XCTAssertEqual(first.load(), .success(.initial), "a fresh directory restores the initial state")

        try first.save(WorkspaceUIState(section: WorkspaceSection.knowledge.rawValue,
                                        sidebarCollapsed: true))
        let reloaded = WorkspaceStateStore(directory: dir)
        XCTAssertEqual(
            reloaded.load(),
            .success(WorkspaceUIState(section: WorkspaceSection.knowledge.rawValue,
                                      sidebarCollapsed: true)),
            "a second store instance (a relaunch) must restore the saved snapshot")
        // Deterministic bytes: the same state encodes to the same file.
        try first.save(WorkspaceUIState(section: WorkspaceSection.knowledge.rawValue,
                                        sidebarCollapsed: true))
        XCTAssertEqual(reloaded.load(), first.load())
    }

    /// A file the store cannot prove, it will not act on: garbage and
    /// wrong-schema files refuse; a missing file is a fresh start; a
    /// stored section id the catalog no longer knows normalizes to the
    /// initial section deterministically — dropped, never coerced.
    func testWorkspaceStateStoreRefusesCorruptStateWithoutGuessing() throws {
        let dir = try freshStoreDirectory()
        let store = WorkspaceStateStore(directory: dir)

        // Corrupt bytes refuse.
        try Data("not json at all".utf8).write(to: store.fileURL)
        if case .failure = store.load() {} else {
            XCTFail("garbage state bytes must refuse to load")
        }

        // A future schema refuses — never half-migrates.
        let future = #"{"schema": 99, "section": "scribe", "sidebarCollapsed": false}"#
        try Data(future.utf8).write(to: store.fileURL)
        XCTAssertEqual(store.load(), .failure(.unsupportedSchema(found: 99)),
                       "an unknown schema must refuse with the found version")

        // An unknown section value loads normalized to the initial state.
        let stray = #"{"schema": 1, "section": "does-not-exist", "sidebarCollapsed": true}"#
        try Data(stray.utf8).write(to: store.fileURL)
        XCTAssertEqual(store.load(), .success(.initial),
                       "a stored section the catalog no longer knows restores the initial section — the flag it carried is dropped, not guessed")
    }

    /// The snapshot is chrome, never PHI: the encoded JSON carries exactly
    /// the three schema keys, and saving every section's state writes
    /// bytes that contain no clinical text — the invariant that keeps the
    /// plaintext UI-state file out of the PHI posture (dictation safety
    /// is mission 1.3's encrypted store, not this file).
    func testWorkspaceUIStatePersistsNoPHIAndAKnownSchema() throws {
        // Exactly the pinned key set — a new field is a schema decision,
        // and adding one (say, a dictation) must come here and fail.
        let state = WorkspaceUIState(section: WorkspaceSection.scribe.rawValue, sidebarCollapsed: false)
        let data = try JSONEncoder().encode(state)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any],
                                   "the state file must be a JSON object")
        XCTAssertEqual(Set(object.keys), ["schema", "section", "sidebarCollapsed"],
                       "the workspace snapshot's schema is exactly these keys; growing it is a PHI-posture decision")
        XCTAssertEqual(object["schema"] as? Int, WorkspaceUIState.schemaVersion)

        // Whatever the section, the persisted bytes carry no clinical text.
        let dir = try freshStoreDirectory()
        let store = WorkspaceStateStore(directory: dir)
        for section in WorkspaceSection.allCases {
            try store.save(WorkspaceUIState(section: section.rawValue, sidebarCollapsed: true))
            let bytes = try String(contentsOf: store.fileURL, encoding: .utf8)
            for marker in ["Dr. Synth", "555-01", "SY7N421", "dictation", "MRN", "diagnosis"] {
                XCTAssertFalse(bytes.contains(marker),
                               "workspace state for section '\(section.rawValue)' contains '\(marker)' — UI chrome must never carry clinical text")
            }
        }
    }

    // MARK: - The app renders the catalog

    /// The app layer's navigation surfaces are driven by the core's
    /// catalogs, not hand-copied: the sidebar iterates
    /// `WorkspaceSection.allCases`, and the window scenes use
    /// `WorkspaceWindowID` — no raw id strings that could drift.
    func testWorkspaceSurfacesAreDrivenByTheCoreCatalog() throws {
        let source = try appLayerSources()
        XCTAssertTrue(source.contains("ForEach(WorkspaceSection.allCases)"),
                      "the sidebar must render the section catalog (WorkspaceSection.allCases), not a hand-written list")
        for id in [WorkspaceWindowID.knowledge, WorkspaceWindowID.help] {
            XCTAssertFalse(id.isEmpty, "window ids must be non-empty")
            XCTAssertTrue(source.contains("WorkspaceWindowID.\(id)"),
                          "the app layer must reference window id '\(id)' through WorkspaceWindowID")
        }
        XCTAssertFalse(source.contains("id: \"knowledge\""),
                       "the knowledge window id must be referenced through WorkspaceWindowID, not as a raw string")
        XCTAssertFalse(source.contains("id: \"help\""),
                       "the help window id must be referenced through WorkspaceWindowID, not as a raw string")
        // Every menu-home title the sheet can show resolves for both
        // languages — no blank group headers.
        for home in WorkspaceShortcutSpec.menuHomeOrder {
            for language in CommsLanguage.allCases {
                XCTAssertFalse(WorkspaceChrome.menuHomeTitle(home, language: language).isEmpty,
                               "menu home '\(home)' has no \(language.rawValue) title")
            }
        }
    }

    static let __workspaceCheckSet = CheckSet(
        suite: "WorkspaceChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testWorkspaceSectionCatalogIsStableOrderedAndNumbered") { $0.testWorkspaceSectionCatalogIsStableOrderedAndNumbered() },
            .init(name: "testShortcutCatalogIsCompleteUniqueAndLocalized") { try $0.testShortcutCatalogIsCompleteUniqueAndLocalized() },
            .init(name: "testAppBindsExactlyTheCatalogedShortcuts") { try $0.testAppBindsExactlyTheCatalogedShortcuts() },
            .init(name: "testShortcutsHelpTopicMatchesTheCatalog") { try $0.testShortcutsHelpTopicMatchesTheCatalog() },
            .init(name: "testWorkspaceStateRoundTripsAcrossStoreInstances") { try $0.testWorkspaceStateRoundTripsAcrossStoreInstances() },
            .init(name: "testWorkspaceStateStoreRefusesCorruptStateWithoutGuessing") { try $0.testWorkspaceStateStoreRefusesCorruptStateWithoutGuessing() },
            .init(name: "testWorkspaceUIStatePersistsNoPHIAndAKnownSchema") { try $0.testWorkspaceUIStatePersistsNoPHIAndAKnownSchema() },
            .init(name: "testWorkspaceSurfacesAreDrivenByTheCoreCatalog") { try $0.testWorkspaceSurfacesAreDrivenByTheCoreCatalog() },
        ])
}

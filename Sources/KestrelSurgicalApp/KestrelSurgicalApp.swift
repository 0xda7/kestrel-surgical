// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import SurgeonKit
import SwiftUI

/// Product entry point. The workspace window (sidebar + sections, the
/// three-step scribe flow, restoration), the knowledge and help windows,
/// and the settings (provider) pane. Everything the windows show derives
/// from SurgeonKit; this layer owns chrome only — logic that lives here
/// would be logic the check gate cannot reach, so none lives here.
///
/// One scribe model, one workspace controller, one note exporter, one
/// cases controller, one language — every window, menu, and section in
/// agreement. The language is live: App menu ▸ Language switches the
/// entire UI the moment it is chosen.
@main
struct KestrelSurgicalApp: App {
    @StateObject private var model: ScribeModel
    @StateObject private var workspace = WorkspaceController()
    @StateObject private var exporter = NoteExporter()
    @StateObject private var cases: CasesController
    @StateObject private var chromeLanguage = ChromeLanguage()
    // Mission 3.1 — one practice procedure library: the sealed store's
    // controller, shared by the scribe model (the derivation's catalog)
    // and Settings ▸ Procedures (the manager surface).
    @StateObject private var proceduresLibrary: ProcedureLibraryController
    // Mission 4.4 — the data lifecycle controller: backup, restore,
    // retention, and secure wipe, driven by Settings ▸ Data and
    // File ▸ Back Up Case Store. One controller, one truth.
    @StateObject private var dataLifecycle: DataLifecycleController

    init() {
        // One scribe model, shared by every window, every menu, and the
        // cases controller — two models would mean two truths. The
        // practice procedure library feeds it: one catalog, one truth.
        let proceduresLibrary = ProcedureLibraryController()
        let model = ScribeModel(procedures: proceduresLibrary)
        // The case store exists only when its key can be had from the
        // Keychain — a store that cannot protect PHI refuses to run;
        // the cases surface then shows the refusal instead of guessing.
        let store: CaseStore?
        do {
            let key = try CaseStoreKeychain.loadOrCreateKey()
            store = CaseStore(directory: CaseStore.defaultDirectory(), key: key)
        } catch {
            store = nil
        }
        let chrome = ChromeLanguage()
        _model = StateObject(wrappedValue: model)
        _workspace = StateObject(wrappedValue: WorkspaceController())
        _exporter = StateObject(wrappedValue: NoteExporter())
        _cases = StateObject(wrappedValue: CasesController(model: model, store: store, chrome: chrome))
        _chromeLanguage = StateObject(wrappedValue: chrome)
        _proceduresLibrary = StateObject(wrappedValue: proceduresLibrary)
        _dataLifecycle = StateObject(wrappedValue: DataLifecycleController(store: store))
    }

    var body: some Scene {
        WindowGroup("Kestrel Surgical") {
            WorkspaceView(model: model, workspace: workspace, exporter: exporter, cases: cases)
                .environmentObject(chromeLanguage)
                // Wave-2 review (F1): one alert surface for the
                // agent-output gate's boundary refusals (copy /
                // export / patient sheet), wherever they fired from.
                .alert(
                    chromeLanguage.s(.augBoundaryBlockedTitle),
                    isPresented: Binding(
                        get: { exporter.gateNotice != nil },
                        set: { if !$0 { exporter.clearGateNotice() } })
                ) {
                    Button("OK") { exporter.clearGateNotice() }
                } message: {
                    Text(exporter.gateNotice ?? "")
                }
                // Mission 4.4 — the File ▸ Data surface's confirmations,
                // on the main window: restore (the operator picked a
                // backup directory in the open panel) and the whole-store
                // wipe. Same sentences, same controller, one truth with
                // the Settings ▸ Data tab.
                .confirmationDialog(
                    chromeLanguage.s(.dataRestoreConfirmTitle),
                    isPresented: Binding(
                        get: { dataLifecycle.menuRestoreTarget != nil },
                        set: { if !$0 { dataLifecycle.menuRestoreTarget = nil } }),
                    titleVisibility: .visible
                ) {
                    Button(chromeLanguage.s(.dataRestoreConfirmButton)) {
                        if let target = dataLifecycle.menuRestoreTarget {
                            dataLifecycle.menuRestoreTarget = nil
                            dataLifecycle.performRestore(from: target)
                        }
                    }
                } message: {
                    Text(chromeLanguage.s(.dataRestoreConfirmMessage))
                }
                .confirmationDialog(
                    chromeLanguage.s(.dataWipeStoreConfirmTitle),
                    isPresented: $dataLifecycle.menuWipeDialogWanted,
                    titleVisibility: .visible
                ) {
                    Button(chromeLanguage.s(.menuWipeStore), role: .destructive) {
                        dataLifecycle.wipeStore()
                    }
                } message: {
                    Text(chromeLanguage.s(.dataWipeStoreConfirmMessage))
                }
        }
        .defaultSize(width: 1120, height: 700)
        .commands { WorkspaceCommands(model: model, workspace: workspace, exporter: exporter,
                                      cases: cases, data: dataLifecycle, chrome: chromeLanguage) }
        // The clinician-facing knowledge query surface: answers rendered
        // with citations, abstention with its reason. A sidebar section
        // AND its own window — the id is pinned in SurgeonKit.
        WindowGroup("Knowledge Base", id: WorkspaceWindowID.knowledge) {
            KnowledgeView()
                .environmentObject(chromeLanguage)
        }
        .defaultSize(width: 680, height: 560)
        // In-app help: the same fixed EN/ES topics the check gate audits.
        WindowGroup("Help", id: WorkspaceWindowID.help) {
            HelpView()
                .environmentObject(chromeLanguage)
        }
        .defaultSize(width: 640, height: 620)
        // Settings (⌘,): the locally configured OpenAI-compatible
        // endpoint for verification passes only — configuration, never a
        // dependency — plus the Model Manager (mission 2.4): the
        // check-pinned artifact catalog with gate badges, honest
        // VRAM/RAM guidance, and operator-initiated verified downloads.
        // The NER model section shares the scribe model's artifact
        // controller: one probe, one provider, one truth. The Data
        // pane (mission 4.4) is the store's lifecycle surface.
        Settings {
            SettingsTabsView(ner: model.nerModel, procedures: proceduresLibrary,
                             data: dataLifecycle)
                .environmentObject(chromeLanguage)
        }
    }
}

/// The menu suite — the whole app drivable from the menu bar, every
/// title in the app's live language. The gate reads these bindings:
/// each key binding below must match a cataloged signature in
/// SurgeonKit, so the sheet, the help topic, and the menus cannot
/// disagree about a single key.
private struct WorkspaceCommands: Commands {
    @ObservedObject var model: ScribeModel
    @ObservedObject var workspace: WorkspaceController
    @ObservedObject var exporter: NoteExporter
    @ObservedObject var cases: CasesController
    @ObservedObject var data: DataLifecycleController
    @ObservedObject var chrome: ChromeLanguage
    @Environment(\.openWindow) private var openWindow

    private var forwardTitle: String {
        switch model.step {
        case .dictate: return chrome.s(.forwardParse)
        case .review: return chrome.s(.forwardGenerate)
        case .output: return chrome.s(.forwardDone)
        }
    }

    var body: some Commands {
        // File — the note's life cycle. REPLACING .newItem, not
        // appending: SwiftUI's system "New Window" item owns ⌘N in this
        // placement, and a second ⌘N in the same group is an ambiguous
        // key (wave-1 review finding). New Note takes the slot
        // deterministically; multi-window stays served by the knowledge
        // (⌘K), help (⌘?), and settings (⌘,) windows.
        CommandGroup(replacing: .newItem) {
            Button(chrome.s(.menuNewNote)) { model.requestNewNote() }
                .keyboardShortcut("n", modifiers: .command)
                .help(chrome.s(.menuNewNote))
            Button(chrome.s(.menuNewCase)) {
                workspace.select(.cases)
                cases.showNewCaseSheet = true
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            .disabled(cases.storeUnavailable)
            .help(chrome.s(.menuNewCase))
            Button(chrome.s(.menuSaveDraft)) { cases.saveBoundDraft() }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!cases.boundCaseIsDraft)
                .help(chrome.s(.menuSaveDraft))
            Section(chrome.s(.menuLoadDemo)) {
                ForEach(DemoCases.all, id: \.id) { demo in
                    Button(demo.title) { model.loadDemo(demo) }
                        .help(demo.summary)
                }
                Divider()
                Button(chrome.s(.classicSample)) { model.loadSample() }
            }
            Section(chrome.s(.menuExportSection)) {
                Button(chrome.s(.menuExportText)) {
                    exporter.requestTeachingRelease(.exportText, model: model)
                }
                .disabled(model.exportDocument.isEmpty)
                Button(chrome.s(.menuExportPDF)) {
                    exporter.requestTeachingRelease(.exportPDF, model: model)
                }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(model.exportDocument.isEmpty)
                Button(chrome.s(.menuPatientSheet)) { exporter.requestPatientSheet(model: model) }
                    .disabled(model.parse?.procedure == nil)
            }
            // Mission 4.4 — File ▸ Data, the store's life cycle: seal a
            // verified backup, restore one all-or-nothing behind its
            // confirmation, wipe the store behind its own. The same
            // controller and the same sentences Settings ▸ Data uses —
            // one truth, two surfaces.
            Section(chrome.s(.menuDataSection)) {
                Button(chrome.s(.menuBackUpCaseStore)) { data.backupNow() }
                    .disabled(data.store == nil)
                    .help(chrome.s(.menuBackUpCaseStore))
                Button(chrome.s(.menuRestoreBackup)) { data.chooseBackupToRestore() }
                    .disabled(data.store == nil)
                    .help(chrome.s(.menuRestoreBackup))
                Button(chrome.s(.menuWipeStore)) { data.menuWipeDialogWanted = true }
                    .disabled(data.store == nil)
                    .help(chrome.s(.menuWipeStore))
            }
        }
        // Edit — the finished note, one keystroke to the pasteboard,
        // audited like every clipboard exit.
        CommandGroup(after: .pasteboard) {
            Button(chrome.s(.menuCopyNote)) { exporter.copyNote(model: model) }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(model.notePlainText == nil)
        }
        // App menu — the language switch. One choice, the entire UI
        // follows, immediately and persistently.
        CommandGroup(after: .appSettings) {
            Menu(chrome.s(.menuLanguage)) {
                Button(chrome.s(.menuEnglish)) { chrome.choose(.en) }
                    .disabled(chrome.language == .en)
                Button(chrome.s(.menuSpanish)) { chrome.choose(.es) }
                    .disabled(chrome.language == .es)
            }
        }
        // Note — the flow's motion.
        CommandMenu(chrome.s(.menuNoteMenu)) {
            Button(forwardTitle) { model.advance() }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!model.canAdvance)
            Button(chrome.s(.menuBack)) { model.goBack() }
                .keyboardShortcut(.leftArrow, modifiers: .command)
                .disabled(!model.canGoBack)
        }
        // View — the sidebar and every section it navigates to, ⌘1…⌘N in
        // catalog order. Bindings stay literal: the gate reads them
        // verbatim against the shortcut catalog.
        CommandGroup(after: .toolbar) {
            Button(chrome.ws(.shortcutToggleSidebar)) { workspace.toggleSidebar() }
                .keyboardShortcut("\\", modifiers: .command)
            Divider()
            Button(chrome.ws(.sectionCases)) { workspace.select(.cases) }
                .keyboardShortcut("1", modifiers: .command)
            Button(chrome.ws(.sectionScribe)) { workspace.select(.scribe) }
                .keyboardShortcut("2", modifiers: .command)
            Button(chrome.ws(.sectionKnowledge)) { workspace.select(.knowledge) }
                .keyboardShortcut("3", modifiers: .command)
            Button(chrome.ws(.sectionHelp)) { workspace.select(.help) }
                .keyboardShortcut("4", modifiers: .command)
        }
        // Window — every window kind opens from the menu bar.
        CommandGroup(after: .windowList) {
            Button(chrome.ws(.sectionKnowledge)) { openWindow(id: WorkspaceWindowID.knowledge) }
                .keyboardShortcut("k", modifiers: .command)
        }
        // Help — the help window and the keyboard surface itself.
        CommandGroup(replacing: .help) {
            Button(chrome.s(.helpTitle)) { openWindow(id: WorkspaceWindowID.help) }
                .keyboardShortcut("?", modifiers: .command)
            Button(chrome.ws(.sheetTitle)) { workspace.showShortcutsSheet = true }
                .keyboardShortcut("/", modifiers: .command)
        }
    }
}

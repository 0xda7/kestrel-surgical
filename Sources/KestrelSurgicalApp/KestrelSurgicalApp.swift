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
    // Mission 4.1 — one practice settings controller: the sealed
    // profile + roster store's owner, shared by the scribe model (the
    // roster feeds de-identification's knownNames) and Settings ▸
    // Practice (the manager surface).
    @StateObject private var practiceSettings: PracticeSettingsController
    // Mission 4.4 — the data lifecycle controller: backup, restore,
    // retention, and secure wipe, driven by Settings ▸ Data and
    // File ▸ Back Up Case Store. One controller, one truth.
    @StateObject private var dataLifecycle: DataLifecycleController
    // Mission 4.3 — the licensing surface: one license controller
    // (Settings ▸ License; the persisted license file's verdict) and
    // one EULA controller (the first-use acceptance record, per
    // machine, before first clinical use).
    @StateObject private var licenseSurface: LicenseController
    @StateObject private var eula: EULAController

    /// Phase 1 — the first-run wizard: language, identity, dictation
    /// and engine readiness, recorded per machine. Runs only after the
    /// EULA gate stands; never nags again once completed.
    @StateObject private var firstRun: FirstRunController
    /// PS-2 — the device registry's one controller: the review Devices
    /// section, the menu's re-read command, and the admin recall query
    /// all drive the same store. The signature freeze rides the cases
    /// controller's sign seam.
    @StateObject private var devicesRegistry: DevicesController

    init() {
        // One scribe model, shared by every window, every menu, and the
        // cases controller — two models would mean two truths. The
        // practice procedure library feeds it: one catalog, one truth;
        // the practice roster feeds its teaching surfaces: one roster,
        // one de-ID truth (mission 4.1).
        let proceduresLibrary = ProcedureLibraryController()
        let practice = PracticeSettingsController()
        let model = ScribeModel(procedures: proceduresLibrary,
                                practiceRosterNames: { practice.knownNames })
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
        let devices = DevicesController()
        let cases = CasesController(model: model, store: store, chrome: chrome)
        // PS-2 — the sign seam freezes the registry with the note: the
        // cases controller commits a case's device rows into the
        // encrypted registry and freezes it in the same breath as the
        // signature. One controller instance, one store, one truth.
        cases.commitAndFreezeRegistryAtSign = { caseID, rows in
            devices.syncRegistry(rows: rows, forCase: caseID)
            devices.freeze(caseID: caseID)
        }
        _model = StateObject(wrappedValue: model)
        _workspace = StateObject(wrappedValue: WorkspaceController())
        _exporter = StateObject(wrappedValue: NoteExporter())
        _practiceSettings = StateObject(wrappedValue: practice)
        _cases = StateObject(wrappedValue: cases)
        _chromeLanguage = StateObject(wrappedValue: chrome)
        _proceduresLibrary = StateObject(wrappedValue: proceduresLibrary)
        _dataLifecycle = StateObject(wrappedValue: DataLifecycleController(store: store))
        _licenseSurface = StateObject(wrappedValue: LicenseController())
        _eula = StateObject(wrappedValue: EULAController())
        _devicesRegistry = StateObject(wrappedValue: devices)
        _firstRun = StateObject(wrappedValue: FirstRunController())
    }

    var body: some Scene {
        WindowGroup("Kestrel Surgical") {
            WorkspaceView(model: model, workspace: workspace, exporter: exporter, cases: cases, practice: practiceSettings)
                .environmentObject(chromeLanguage)
                .environmentObject(devicesRegistry)
                // Mission 4.3 — first-use EULA acceptance: gated as the
                // modal overlay attached below the alert (not a sheet —
                // the fixed-frame sheet left a zombie CGWindow on this
                // macOS build after dismissal, blocking the whole app;
                // an overlay has no window machinery to haunt). This
                // gate is consent, not licensing — it never touches the
                // fail-open-to-trial doctrine.
                // Wave-2 review (F1): one alert surface for the
                // agent-output gate's boundary refusals (copy /
                // export / patient sheet), wherever they fired from.
                .inlineNotice(
                    title: chromeLanguage.s(.augBoundaryBlockedTitle),
                    message: exporter.gateNotice ?? "",
                    onDismiss: { exporter.clearGateNotice() })
                .disabled(eula.showEULA)
                .overlay {
                    if eula.showEULA {
                        ZStack {
                            Rectangle().fill(.quaternary.opacity(0.96))
                            EULASheetView(controller: eula)
                                .environmentObject(chromeLanguage)
                                .shadow(radius: 24)
                        }
                    }
                }
                // Phase 1 — the first-run wizard, gated BEHIND the EULA
                // (consent first, orientation second). Same overlay
                // discipline: no window machinery, hit-blocking
                // backdrop, recorded completion.
                .overlay {
                    if !eula.showEULA && firstRun.showWizard {
                        ZStack {
                            Rectangle().fill(.quaternary.opacity(0.96))
                            FirstRunWizardView(controller: firstRun)
                                .environmentObject(chromeLanguage)
                                .shadow(radius: 24)
                        }
                    }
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
                // Every letter the app shows is the operator's to
                // select and copy — window-wide, no exceptions: the
                // doctrine applies at the root so every Text inherits
                // it, in this window and every one opened from it.
                .textSelection(.enabled)
        }
        .defaultSize(width: 1120, height: 700)
        .commands { WorkspaceCommands(model: model, workspace: workspace, exporter: exporter,
                                      cases: cases, data: dataLifecycle, devices: devicesRegistry,
                                      chrome: chromeLanguage) }
        // The clinician-facing knowledge query surface: answers rendered
        // with citations, abstention with its reason. A sidebar section
        // AND its own window — the id is pinned in SurgeonKit.
        WindowGroup("Knowledge Base", id: WorkspaceWindowID.knowledge) {
            KnowledgeView()
                .environmentObject(chromeLanguage)
                .textSelection(.enabled)
        }
        .defaultSize(width: 680, height: 560)
        // In-app help: the same fixed EN/ES topics the check gate audits.
        WindowGroup("Help", id: WorkspaceWindowID.help) {
            HelpView()
                .environmentObject(chromeLanguage)
                .textSelection(.enabled)
        }
        .defaultSize(width: 640, height: 620)
        // The PHI Guardian workspace (mission 5.1): the scrub surface as
        // its own destination — the current dictation walked
        // candidate-by-candidate beside the teaching copy it protects.
        // One scribe model, one roster, one acceptance gate: the walk is
        // the SAME core pipeline the teaching copy scrubs with.
        WindowGroup("PHI Guardian", id: WorkspaceWindowID.phiguard) {
            PHIGuardianWorkspaceView(model: model, cases: cases)
                .environmentObject(chromeLanguage)
                .textSelection(.enabled)
        }
        .defaultSize(width: 1080, height: 760)
        // Settings (⌘,): the locally configured OpenAI-compatible
        // endpoint for verification passes only — configuration, never a
        // dependency — plus the Model Manager (mission 2.4): the
        // check-pinned artifact catalog with gate badges, honest
        // VRAM/RAM guidance, and operator-initiated verified downloads.
        // The NER model section shares the scribe model's artifact
        // controller: one probe, one provider, one truth. Mission 4.1
        // adds the Practice tab — profile and roster, the roster
        // feeding de-identification.
        // The Data pane (mission 4.4) is the store's lifecycle
        // surface. The License tab (mission 4.3) imports the two-line
        // license file and shows the entitlement it grants — offline,
        // local-only, failing open to trial. Seven tabs: Inference,
        // Models, Procedures, Practice, Admin, Data, License — one
        // Settings window.
        Settings {
            SettingsTabsView(ner: model.nerModel, procedures: proceduresLibrary,
                             practice: practiceSettings,
                             data: dataLifecycle,
                             license: licenseSurface)
                .environmentObject(chromeLanguage)
                .environmentObject(devicesRegistry)
                .textSelection(.enabled)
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
    @ObservedObject var devices: DevicesController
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
                Button(chrome.s(.menuRestoreBackup)) { data.chooseBackupToRestore() }
                    .disabled(data.store == nil)
                    .help(chrome.s(.menuRestoreBackup))
                Button(chrome.s(.menuWipeStore)) { data.menuWipeDialogWanted = true }
                    .disabled(data.store == nil)
                    .help(chrome.s(.menuWipeStore))
                Button(chrome.s(.menuBackUpCaseStore)) { data.backupNow() }
                    .disabled(data.store == nil)
                    .help(chrome.s(.menuBackUpCaseStore))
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
            // PS-2 — the discrepancy re-reader on demand: the menu runs
            // the same deterministic comparison the review button runs;
            // the sentences render on the review surface.
            Section(chrome.s(.devicesRereadHeading)) {
                Button(chrome.s(.menuDeviceReread)) {
                    workspace.select(.scribe)
                    devices.runReread(model: model)
                }
                .disabled(model.parse == nil)
                .help(chrome.s(.devicesRereadHelp))
            }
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

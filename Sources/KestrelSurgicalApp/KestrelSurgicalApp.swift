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
/// The scribe model is created here (not inside a view) so the command
/// menu — New Note, above all windows — drives the same instance the
/// workspace renders; two models would mean two truths. The workspace
/// controller and the note exporter ride the same rule: one instance,
/// every window and menu in agreement.
@main
struct KestrelSurgicalApp: App {
    @StateObject private var model = ScribeModel()
    @StateObject private var workspace = WorkspaceController()
    @StateObject private var exporter = NoteExporter()
    @StateObject private var cases: CasesController

    init() {
        // One scribe model, shared by every window, every menu, and the
        // cases controller — two models would mean two truths.
        let model = ScribeModel()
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
        _model = StateObject(wrappedValue: model)
        _workspace = StateObject(wrappedValue: WorkspaceController())
        _exporter = StateObject(wrappedValue: NoteExporter())
        _cases = StateObject(wrappedValue: CasesController(model: model, store: store))
    }

    var body: some Scene {
        WindowGroup("Kestrel Surgical") {
            WorkspaceView(model: model, workspace: workspace, exporter: exporter, cases: cases)
        }
        .defaultSize(width: 1120, height: 700)
        .commands { WorkspaceCommands(model: model, workspace: workspace, exporter: exporter, cases: cases) }
        // The clinician-facing knowledge query surface: answers rendered
        // with citations, abstention with its reason. A sidebar section
        // AND its own window — the id is pinned in SurgeonKit.
        WindowGroup("Knowledge Base", id: WorkspaceWindowID.knowledge) {
            KnowledgeView()
        }
        .defaultSize(width: 680, height: 560)
        // In-app help: the same fixed EN/ES topics the check gate audits.
        WindowGroup("Help", id: WorkspaceWindowID.help) {
            HelpView()
        }
        .defaultSize(width: 640, height: 620)
        // Provider pane (⌘,): the locally configured OpenAI-compatible
        // endpoint for verification passes only — configuration, never a
        // dependency.
        Settings {
            ProviderPaneView()
        }
    }
}

/// The menu suite — the whole app drivable from the menu bar, every
/// shortcut the shortcuts sheet lists bound exactly once here or on the
/// one control that owns it. The gate reads these bindings: each key
/// binding below must match a cataloged signature in SurgeonKit, so the
/// sheet, the help topic, and the menus cannot disagree about a single
/// key.
private struct WorkspaceCommands: Commands {
    @ObservedObject var model: ScribeModel
    @ObservedObject var workspace: WorkspaceController
    @ObservedObject var exporter: NoteExporter
    @ObservedObject var cases: CasesController
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        // File — the note's life cycle: start one, load a synthetic demo,
        // carry the finished artifacts out. The export items drive the
        // SAME audited sequence the Output action bar drives (prepare →
        // write → commit; the teaching-copy release doctrine gates).
        CommandGroup(after: .newItem) {
            Button("New Note") { model.requestNewNote() }
                .keyboardShortcut("n", modifiers: .command)
                .help("Clear the scribe and start a fresh note (⌘N) — asks first when unsaved work would be discarded")
            Button("New Case…") {
                workspace.select(.cases)
                cases.showNewCaseSheet = true
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            .disabled(cases.storeUnavailable)
            .help("Create an encrypted draft case, optionally from a template (⌘⇧N)")
            Button("Save Draft") { cases.saveBoundDraft() }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!cases.boundCaseIsDraft)
                .help("Save the scribe's dictation and approved codes into the bound draft case (⌘S)")
            Section("Load Demo") {
                ForEach(DemoCases.all, id: \.id) { demo in
                    Button(demo.title) { model.loadDemo(demo) }
                        .help(demo.summary)
                }
                Divider()
                Button("Classic verbose sample (Dr. Synth)") { model.loadSample() }
                    .help("The synthetic Dr. Synth verbose dictation")
            }
            Section {
                Button("Export Note As Text…") {
                    exporter.requestTeachingRelease(.exportText, model: model)
                }
                .disabled(model.exportDocument.isEmpty)
                .help("Export the note, approved codes, and teaching copy with the De-ID report as the audit footer")
                Button("Export PDF…") {
                    exporter.requestTeachingRelease(.exportPDF, model: model)
                }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(model.exportDocument.isEmpty)
                .help("Export the same document as a paginated PDF with the audit line on every page (⌘E)")
                Button("Patient Sheet…") { exporter.showPatientSheet = true }
                    .disabled(model.parse?.procedure == nil)
                    .help("Show the patient instruction sheet and consent explainer for this procedure")
            }
        }
        // Edit — the finished note, one keystroke to the pasteboard,
        // audited like every clipboard exit.
        CommandGroup(after: .pasteboard) {
            Button("Copy Note") { exporter.copyNote(model: model) }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(model.notePlainText == nil)
                .help("Copy the operative note to the clipboard (⌘⇧C) — recorded in the audit trail")
        }
        // Note — the flow's motion. Continue is menu-owned so ⌘⏎ fires
        // from any section; the forward control keeps the arrow key
        // where the flow is on screen.
        CommandMenu("Note") {
            Button(model.forwardTitle) { model.advance() }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!model.canAdvance)
                .help("Continue to the next step (⌘⏎) — the same refusal gates as the on-screen button")
            Button("Back") { model.goBack() }
                .keyboardShortcut(.leftArrow, modifiers: .command)
                .disabled(!model.canGoBack)
                .help("Go back one step (⌘←)")
        }
        // View — the sidebar and every section it navigates to, ⌘1…⌘N in
        // catalog order.
        CommandGroup(after: .toolbar) {
            Button("Toggle Sidebar") { workspace.toggleSidebar() }
                .keyboardShortcut("\\", modifiers: .command)
                .help("Show or hide the workspace sidebar (⌘\\)")
            Divider()
            Button(WorkspaceChrome.sectionTitle(.cases, language: .en)) { workspace.select(.cases) }
                .keyboardShortcut("1", modifiers: .command)
                .help("Go to the encrypted case store (⌘1)")
            Button(WorkspaceChrome.sectionTitle(.scribe, language: .en)) { workspace.select(.scribe) }
                .keyboardShortcut("2", modifiers: .command)
                .help("Go to the scribe flow (⌘2)")
            Button(WorkspaceChrome.sectionTitle(.knowledge, language: .en)) { workspace.select(.knowledge) }
                .keyboardShortcut("3", modifiers: .command)
                .help("Go to the knowledge base section (⌘3)")
            Button(WorkspaceChrome.sectionTitle(.help, language: .en)) { workspace.select(.help) }
                .keyboardShortcut("4", modifiers: .command)
                .help("Go to the help topics section (⌘4)")
        }
        // Window — every window kind opens from the menu bar.
        CommandGroup(after: .windowList) {
            Button("Knowledge Base") { openWindow(id: WorkspaceWindowID.knowledge) }
                .keyboardShortcut("k", modifiers: .command)
                .help("Open the knowledge base in its own window (⌘K)")
        }
        // Help — the help window and the keyboard surface itself.
        CommandGroup(replacing: .help) {
            Button("Kestrel Surgical Help") { openWindow(id: WorkspaceWindowID.help) }
                .keyboardShortcut("?", modifiers: .command)
                .help("Open the in-app help topics (⌘?)")
            Button("Keyboard Shortcuts") { workspace.showShortcutsSheet = true }
                .keyboardShortcut("/", modifiers: .command)
                .help("Show every keyboard shortcut, generated from the menu catalog (⌘/)")
        }
    }
}

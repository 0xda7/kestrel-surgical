// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Combine
import SurgeonKit
import SwiftUI

/// The workspace's navigation state: which sidebar section is on screen
/// and whether the sidebar is shown. Holds and forwards, never decides —
/// the catalog, the normalization rules, and the persistence live in
/// SurgeonKit behind the gate. Section selection is app-wide by design:
/// the scribe model is one shared truth (two selections would mean two
/// flows pretending to be one), so every workspace window renders the
/// same section, exactly as every window already renders the same note.
@MainActor
final class WorkspaceController: ObservableObject {
    @Published var section: WorkspaceSection
    @Published var sidebarCollapsed: Bool
    /// The shortcuts sheet (⌘/) presents from the workspace windows.
    @Published var showShortcutsSheet = false

    private let store: WorkspaceStateStore
    private var cancellables: Set<AnyCancellable> = []

    /// A restore refusal (corrupt or future-schema file) is reported and
    /// the workspace starts from the initial state — SurgeonKit refuses
    /// to guess; this layer refuses to crash.
    @Published private(set) var restoreNotice: String?

    init(store: WorkspaceStateStore = WorkspaceStateStore(
            directory: WorkspaceStateStore.defaultDirectory())) {
        self.store = store
        switch store.load() {
        case .success(let state):
            section = WorkspaceSection(rawValue: state.section) ?? WorkspaceSection.initialSection
            sidebarCollapsed = state.sidebarCollapsed
        case .failure(let refusal):
            section = WorkspaceSection.initialSection
            sidebarCollapsed = WorkspaceUIState.initial.sidebarCollapsed
            restoreNotice = refusal.description
        }
        // Persist on change, not on a timer: the snapshot on disk is at
        // most one interaction old, and each save is an atomic write.
        Publishers.CombineLatest($section, $sidebarCollapsed)
            .dropFirst()
            .sink { [weak self] section, collapsed in
                guard let self else { return }
                try? self.store.save(WorkspaceUIState(
                    section: section.rawValue,
                    sidebarCollapsed: collapsed))
            }
            .store(in: &cancellables)
    }

    func select(_ section: WorkspaceSection) {
        self.section = section
    }

    func toggleSidebar() {
        sidebarCollapsed.toggle()
    }

    func dismissRestoreNotice() {
        restoreNotice = nil
    }
}

private extension WorkspaceSection {
    /// The section the persisted initial state names — resolved through
    /// the catalog so a reorder can never strand the fallback.
    static var initialSection: WorkspaceSection {
        WorkspaceSection(rawValue: WorkspaceUIState.initial.section) ?? .scribe
    }
}

/// The workspace window: the sidebar (every section the catalog declares,
/// ⌘1…⌘N selecting them) and the selected section's surface. The scribe
/// flow, the knowledge base, and help render here as sections AND remain
/// openable as their own windows (multi-window); all the flow-level
/// dialogs and sheets attach at this root so menu actions — which fire
/// above any section — always have somewhere to present.
struct WorkspaceView: View {
    @ObservedObject var model: ScribeModel
    @ObservedObject var workspace: WorkspaceController
    @ObservedObject var exporter: NoteExporter
    @ObservedObject var cases: CasesController
    @StateObject private var firstLaunch = FirstLaunchController()
    @Environment(\.openWindow) private var openWindow
    @Environment(\.undoManager) private var undoManager

    /// The UI language the help and shortcuts surfaces follow — the same
    /// stored choice onboarding and the help window use.
    private var language: CommsLanguage {
        FirstLaunchStore.state(defaults: .standard).language ?? .en
    }

    var body: some View {
        NavigationSplitView(columnVisibility: visibility) {
            sidebar
                .navigationSplitViewColumnWidth(min: 180, ideal: 210)
        } detail: {
            detail
        }
        .frame(minWidth: 900, minHeight: 560)
        // Structural undo (review edits, approvals, restores) rides the
        // window's own UndoManager — the same ⌘Z/⌘⇧Z and Edit menu the
        // text fields use, one timeline per window.
        .onAppear { model.setUndoManager(undoManager) }
        // First launch only: the sheet's controller reads the onboarded
        // key, so a completed onboarding never resurfaces on later runs.
        .sheet(isPresented: $firstLaunch.showOnboarding) {
            OnboardingView(model: model, controller: firstLaunch)
                .interactiveDismissDisabled()
        }
        // ⌘N is a single global keystroke; the only copy of the dictated
        // clinical text lives in memory. The scribe asks before destroying
        // it — ScribeModel.requestNewNote raises this dialog only when
        // ScribeEngine says there is work to lose.
        .confirmationDialog(
            "Discard this note and start a new one?",
            isPresented: Binding(
                get: { model.newNoteConfirmationNeeded },
                set: { if !$0 { model.cancelNewNote() } }),
            titleVisibility: .visible
        ) {
            Button("Discard Note & Start New", role: .destructive) { model.confirmNewNote() }
            Button("Cancel", role: .cancel) { model.cancelNewNote() }
        } message: {
            Text("The dictation, parse, and code approvals on screen exist only in this window — nothing has been saved. Clearing them cannot be undone.")
        }
        // A refused restore is told, not silently ignored — the workspace
        // still opens, from the deterministic initial state.
        .alert(
            "Workspace state not restored",
            isPresented: Binding(
                get: { workspace.restoreNotice != nil },
                set: { if !$0 { workspace.dismissRestoreNotice() } })
        ) {
            Button("OK") { workspace.dismissRestoreNotice() }
        } message: {
            Text(workspace.restoreNotice ?? "")
        }
        // The audit store's refusals surface wherever the surgeon is, not
        // only on the Output step (the menu-driven export paths land here
        // too). Repair is offered exactly when the store proved the damage
        // is the recoverable interrupted-append shape.
        .alert(
            "Audit log needs attention",
            isPresented: Binding(
                get: { model.auditNotice != nil },
                set: { if !$0 { model.clearAuditNotice() } })
        ) {
            if model.auditRepairAvailable {
                Button("Repair Interrupted Write") { model.repairAuditTrail() }
            }
            Button("OK") { model.clearAuditNotice() }
        } message: {
            Text(model.auditNotice ?? "")
        }
        .alert(
            "Export failed",
            isPresented: Binding(
                get: { exporter.exportError != nil },
                set: { if !$0 { exporter.clearExportError() } })
        ) {
            Button("OK") { exporter.clearExportError() }
        } message: {
            Text(exporter.exportError ?? "")
        }
        .sheet(isPresented: $exporter.showPatientSheet) {
            if let procedureID = model.parse?.procedure?.id {
                CommsView(model: model, procedureID: procedureID)
            }
        }
        .confirmationDialog(
            "Release teaching copy?",
            isPresented: Binding(
                get: { exporter.pendingRelease != nil },
                set: { if !$0 { exporter.cancelPendingRelease() } }),
            titleVisibility: .visible
        ) {
            Button("Acknowledge & Continue", role: .destructive) {
                exporter.acknowledgePendingRelease(model: model)
            }
            Button("Cancel", role: .cancel) { exporter.cancelPendingRelease() }
        } message: {
            Text(exporter.pendingReleasePrompt)
        }
        // The keyboard surface, generated from the same catalog the menus
        // bind — it cannot drift from what the keys actually do.
        .sheet(isPresented: $workspace.showShortcutsSheet) {
            ShortcutsSheet(language: language)
        }
    }

    /// Sidebar visibility as NavigationSplitView expects it. The stored
    /// flag is the restoration truth; this mapping is the only translation.
    private var visibility: Binding<NavigationSplitViewVisibility> {
        Binding(
            get: { workspace.sidebarCollapsed ? .detailOnly : .all },
            set: { workspace.sidebarCollapsed = ($0 == .detailOnly) })
    }

    /// The sidebar renders the catalog verbatim — sections appear here
    /// because they are in `WorkspaceSection.allCases`, nothing else.
    private var sidebar: some View {
        List(selection: Binding(
            get: { workspace.section },
            set: { workspace.select($0) })) {
            ForEach(WorkspaceSection.allCases) { section in
                NavigationLink(value: section) {
                    Label(
                        WorkspaceChrome.sectionTitle(section, language: .en),
                        systemImage: section.symbolName)
                }
            }
        }
        .listStyle(.sidebar)
        .accessibilityLabel(Text("Workspace"))
    }

    @ViewBuilder
    private var detail: some View {
        switch workspace.section {
        case .cases: CasesView(model: model, cases: cases, workspace: workspace)
        case .scribe: MainWindow(model: model, exporter: exporter)
        case .knowledge: KnowledgeView()
        case .help: HelpView()
        }
    }
}

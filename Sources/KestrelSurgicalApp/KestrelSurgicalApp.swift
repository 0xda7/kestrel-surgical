// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import SwiftUI

/// Product entry point. The three-step scribe flow, the knowledge query
/// window (⌘K from the main window, or Window → Knowledge Base), the
/// in-app help window, and the settings (provider) pane. Everything the
/// windows show derives from SurgeonKit; this layer owns chrome only —
/// logic that lives here would be logic the check gate cannot reach, so
/// none lives here.
///
/// The scribe model is created here (not inside MainWindow) so the command
/// menu — New Note, above all windows — drives the same instance the main
/// window renders; two models would mean two truths.
@main
struct KestrelSurgicalApp: App {
    @StateObject private var model = ScribeModel()

    var body: some Scene {
        WindowGroup("Kestrel Surgical") {
            MainWindow(model: model)
        }
        .defaultSize(width: 1000, height: 680)
        .commands { ScribeCommands(model: model) }
        // The clinician-facing knowledge query surface: answers rendered
        // with citations, abstention with its reason.
        WindowGroup("Knowledge Base", id: "knowledge") {
            KnowledgeView()
        }
        .defaultSize(width: 680, height: 560)
        // In-app help: the same fixed EN/ES topics the check gate audits.
        WindowGroup("Help", id: "help") {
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

/// App-level keyboard surface. New Note (⌘N) resets the scribe from
/// anywhere; the Help item replaces the platform's placeholder help menu
/// and opens the help window (⌘?). Everything else the flow needs (⌘⏎
/// advance, ⌘← back, ⌘E export, ⌘K knowledge) rides on the controls
/// themselves, where it stays adjacent to what it acts on.
private struct ScribeCommands: Commands {
    @ObservedObject var model: ScribeModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("New Note") { model.requestNewNote() }
                .keyboardShortcut("n", modifiers: .command)
                .help("Clear the scribe and start a fresh note (⌘N) — asks first when unsaved work would be discarded")
        }
        CommandGroup(replacing: .help) {
            Button("Kestrel Surgical Help") { openWindow(id: "help") }
                .keyboardShortcut("?", modifiers: .command)
                .help("Open the in-app help topics (⌘?)")
        }
    }
}

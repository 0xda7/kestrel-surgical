// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import SwiftUI

/// Product entry point. The three-step scribe flow, the knowledge query
/// window (⌘K from the main window, or Window → Knowledge Base), and the
/// settings (provider) pane. Everything the windows show derives from
/// SurgeonKit; this layer owns chrome only — logic that lives here would be
/// logic the check gate cannot reach, so none lives here.
@main
struct KestrelSurgicalApp: App {
    var body: some Scene {
        WindowGroup("Kestrel Surgical") {
            MainWindow()
        }
        .defaultSize(width: 1000, height: 680)
        // The clinician-facing knowledge query surface: answers rendered
        // with citations, abstention with its reason.
        WindowGroup("Knowledge Base", id: "knowledge") {
            KnowledgeView()
        }
        .defaultSize(width: 680, height: 560)
        // Provider pane (⌘,): the locally configured OpenAI-compatible
        // endpoint for verification passes only — configuration, never a
        // dependency.
        Settings {
            ProviderPaneView()
        }
    }
}

// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import SwiftUI

/// Product entry point. One window: the three-step scribe flow. Everything
/// the window shows derives from SurgeonKit's ScribeEngine; this layer owns
/// chrome only — logic that lives here would be logic the check gate
/// cannot reach, so none lives here.
@main
struct KestrelSurgicalApp: App {
    var body: some Scene {
        WindowGroup("Kestrel Surgical") {
            MainWindow()
        }
        .defaultSize(width: 1000, height: 680)
    }
}

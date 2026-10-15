// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Combine
import Foundation
import SurgeonKit

/// The app's UI language, live. Reads the same stored choice onboarding
/// set (FirstLaunchStore); the Language menu (App menu ▸ Language)
/// switches it once and EVERY chrome surface follows immediately —
/// sidebar, menus, scribe flow, cases, knowledge, help, settings,
/// dialogs — because every view reads its strings through this
/// controller the moment it renders. The choice persists the instant it
/// is made; a relaunch comes back in the same language.
@MainActor
final class ChromeLanguage: ObservableObject {
    @Published private(set) var language: CommsLanguage

    init(defaults: UserDefaults = .standard) {
        language = FirstLaunchStore.state(defaults: defaults).language ?? .en
    }

    func choose(_ choice: CommsLanguage, defaults: UserDefaults = .standard) {
        language = choice
        FirstLaunchStore.setLanguage(choice, defaults: defaults)
    }

    /// App chrome lookup (the whole app surface).
    func s(_ key: AppChromeKey) -> String {
        AppChrome.string(key, language: language)
    }

    /// Workspace chrome lookup (sections, shortcuts, sheet chrome).
    func ws(_ key: WorkspaceTextKey) -> String {
        WorkspaceChrome.string(key, language: language)
    }
}

// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

// Mission 1.1 (app scaffold) moved the workspace's navigation truth into
// SurgeonKit for the same reason every other table lives here: a sidebar
// section list, a window identifier, or a keyboard shortcut that lives in
// the app layer is chrome the check gate cannot reach, and unreachable
// chrome drifts. The app layer renders what these catalogs declare; the
// gate pins that the menus, the sidebar, and the shortcuts sheet all
// derive from this one source.

// MARK: - Sidebar sections

/// The workspace sidebar's destinations, in stable order. The order IS the
/// contract: `numberKey` (⌘1, ⌘2, ⌘3, ⌘4) derives from it, the sidebar renders
/// it verbatim, and Wave 1.2's case list is the catalog's front door —
/// sections added later take the next number key, never a reshuffle.
public enum WorkspaceSection: String, CaseIterable, Sendable, Hashable, Identifiable {
    /// The case manager: the encrypted local store, lifecycle, search.
    case cases
    /// The three-step note flow: Dictate → Review → Output.
    case scribe
    /// The patient-education knowledge base (also a standalone window).
    case knowledge
    /// The in-app help topics (also a standalone window).
    case help

    public var id: String { rawValue }

    /// The ⌘-number that selects this section from the keyboard — its
    /// position in the catalog, plus one. Stable by construction; pinned
    /// by check.
    public var numberKey: Int {
        guard let index = Self.allCases.firstIndex(of: self) else { return 0 }
        return index + 1
    }

    /// SF Symbol for the sidebar row. Chrome, but declared here so the
    /// sheet, the sidebar, and any future surface agree.
    public var symbolName: String {
        switch self {
        case .cases: return "folder.badge.person.crop"
        case .scribe: return "square.and.pencil"
        case .knowledge: return "books.vertical"
        case .help: return "questionmark.circle"
        }
    }
}

// MARK: - Window identifiers

/// The SwiftUI window-scene identifiers, pinned as the single source of
/// truth shared by the app's WindowGroup declarations, its openWindow
/// calls, and the check gate — the OnboardingKeys pattern applied to
/// scenes. A window id string that lives in three places is a string
/// that drifts.
public enum WorkspaceWindowID {
    /// The knowledge-base window (⌘K).
    public static let knowledge = "knowledge"
    /// The help-topics window (⌘?).
    public static let help = "help"
    /// The PHI Guardian workspace window (mission 5.1): the scrub
    /// surface as its own destination, opened beside the teaching copy.
    public static let phiguard = "phiguard"
}

// MARK: - Keyboard shortcut catalog

/// Where a shortcut fires from — the sheet explains scope honestly:
/// menu-owned shortcuts work from any section; the two arrow keys ride
/// on the scribe flow's own controls and need that section on screen.
public enum WorkspaceShortcutScope: String, Sendable, CaseIterable {
    case everywhere
    case scribeFlow
    case outputStep
    /// Bound inside one presented surface (the shortcuts sheet's own
    /// Return-to-close) — works while that surface is up.
    case sheet
    case system
}

/// One keyboard shortcut, declared once: the key and modifier as the
/// sheet renders them, the menu that owns the action, the localized
/// title — and, for app-bound shortcuts, the exact SwiftUI source
/// fragment that binds the key. That `bindingSignature` is what lets the
/// gate prove the catalog and the app layer can never disagree: every
/// signature must appear verbatim in the app sources, and every
/// `keyboardShortcut(…)` in the app sources must be a cataloged
/// signature. A shortcut the sheet doesn't list, or a listing with no
/// binding, both fail the gate.
public struct WorkspaceShortcutSpec: Sendable, Equatable, Identifiable {
    public let id: String
    /// The bare key as displayed: "N", "1", "⏎", "→", "\\", "?" …
    public let keyDisplay: String
    /// The modifier cluster as displayed: "⌘" or "⌘⇧".
    public let modifierDisplay: String
    /// The canonical (unlocalized) menu home — localized for display via
    /// `WorkspaceChrome`.
    public let menuHome: String
    public let scope: WorkspaceShortcutScope
    /// The exact `keyboardShortcut(…)` source fragment that binds this
    /// shortcut in the app layer. nil for system-provided shortcuts
    /// (Settings, Close, Quit) — macOS owns those bindings.
    public let bindingSignature: String?

    public init(id: String, keyDisplay: String, modifierDisplay: String,
                menuHome: String, scope: WorkspaceShortcutScope,
                bindingSignature: String?) {
        self.id = id
        self.keyDisplay = keyDisplay
        self.modifierDisplay = modifierDisplay
        self.menuHome = menuHome
        self.scope = scope
        self.bindingSignature = bindingSignature
    }

    /// The symbol exactly as the sheet, the help topic, and the button
    /// help texts render it: modifier cluster + key, e.g. "⌘N", "⌘⇧C".
    public var symbol: String { modifierDisplay + keyDisplay }

    /// The menu-home order the shortcuts sheet groups by — the menu bar's
    /// own left-to-right order so the sheet reads like the screen, with
    /// sheet-local bindings (Return confirms, Escape cancels) last.
    public static let menuHomeOrder: [String] = [
        "app", "file", "edit", "note", "view", "window", "help", "sheets",
    ]
}

/// The app's entire keyboard surface, one row per shortcut. The shortcuts
/// sheet renders this verbatim; the help topic and the gate hold it to
/// its word. System rows (scope .system) describe macOS-provided
/// bindings so the sheet can list them without owning them.
public enum WorkspaceShortcutCatalog {
    public static let all: [WorkspaceShortcutSpec] = [
        // File
        .init(id: "newNote", keyDisplay: "N", modifierDisplay: "⌘",
              menuHome: "file", scope: .everywhere,
              bindingSignature: "keyboardShortcut(\"n\", modifiers: .command)"),
        .init(id: "newCase", keyDisplay: "N", modifierDisplay: "⌘⇧",
              menuHome: "file", scope: .everywhere,
              bindingSignature: "keyboardShortcut(\"n\", modifiers: [.command, .shift])"),
        .init(id: "saveDraft", keyDisplay: "S", modifierDisplay: "⌘",
              menuHome: "file", scope: .everywhere,
              bindingSignature: "keyboardShortcut(\"s\", modifiers: .command)"),
        .init(id: "exportPDF", keyDisplay: "E", modifierDisplay: "⌘",
              menuHome: "file", scope: .outputStep,
              bindingSignature: "keyboardShortcut(\"e\", modifiers: .command)"),
        // Edit
        .init(id: "copyNote", keyDisplay: "C", modifierDisplay: "⌘⇧",
              menuHome: "edit", scope: .outputStep,
              bindingSignature: "keyboardShortcut(\"c\", modifiers: [.command, .shift])"),
        // Undo/Redo ride macOS's UndoManager (the same timeline the app's
        // structural stack registers onto) — system-provided bindings.
        .init(id: "undo", keyDisplay: "Z", modifierDisplay: "⌘",
              menuHome: "edit", scope: .system, bindingSignature: nil),
        .init(id: "redo", keyDisplay: "Z", modifierDisplay: "⌘⇧",
              menuHome: "edit", scope: .system, bindingSignature: nil),
        // Note — the flow's own motion, menu-owned so it fires from any section
        .init(id: "advanceReturn", keyDisplay: "⏎", modifierDisplay: "⌘",
              menuHome: "note", scope: .everywhere,
              bindingSignature: "keyboardShortcut(.return, modifiers: .command)"),
        .init(id: "advanceArrow", keyDisplay: "→", modifierDisplay: "⌘",
              menuHome: "note", scope: .scribeFlow,
              bindingSignature: "keyboardShortcut(.rightArrow, modifiers: .command)"),
        .init(id: "backNote", keyDisplay: "←", modifierDisplay: "⌘",
              menuHome: "note", scope: .everywhere,
              bindingSignature: "keyboardShortcut(.leftArrow, modifiers: .command)"),
        // View — the sidebar and its sections
        .init(id: "toggleSidebar", keyDisplay: "\\", modifierDisplay: "⌘",
              menuHome: "view", scope: .everywhere,
              bindingSignature: "keyboardShortcut(\"\\\\\", modifiers: .command)"),
        .init(id: "goToCases", keyDisplay: "1", modifierDisplay: "⌘",
              menuHome: "view", scope: .everywhere,
              bindingSignature: "keyboardShortcut(\"1\", modifiers: .command)"),
        .init(id: "goToScribe", keyDisplay: "2", modifierDisplay: "⌘",
              menuHome: "view", scope: .everywhere,
              bindingSignature: "keyboardShortcut(\"2\", modifiers: .command)"),
        .init(id: "goToKnowledge", keyDisplay: "3", modifierDisplay: "⌘",
              menuHome: "view", scope: .everywhere,
              bindingSignature: "keyboardShortcut(\"3\", modifiers: .command)"),
        .init(id: "goToHelp", keyDisplay: "4", modifierDisplay: "⌘",
              menuHome: "view", scope: .everywhere,
              bindingSignature: "keyboardShortcut(\"4\", modifiers: .command)"),
        // Window
        .init(id: "knowledgeWindow", keyDisplay: "K", modifierDisplay: "⌘",
              menuHome: "window", scope: .everywhere,
              bindingSignature: "keyboardShortcut(\"k\", modifiers: .command)"),
        // Help
        .init(id: "helpWindow", keyDisplay: "?", modifierDisplay: "⌘",
              menuHome: "help", scope: .everywhere,
              bindingSignature: "keyboardShortcut(\"?\", modifiers: .command)"),
        .init(id: "shortcutsSheet", keyDisplay: "/", modifierDisplay: "⌘",
              menuHome: "help", scope: .everywhere,
              bindingSignature: "keyboardShortcut(\"/\", modifiers: .command)"),
        // Sheet-local patterns — each sheet is its own key-view world; the
        // catalog declares the pattern once (the binding appears on every
        // sheet's default/cancel button).
        .init(id: "sheetDefaultAction", keyDisplay: "⏎", modifierDisplay: "",
              menuHome: "sheets", scope: .sheet,
              bindingSignature: "keyboardShortcut(.defaultAction)"),
        .init(id: "sheetCancelAction", keyDisplay: "esc", modifierDisplay: "",
              menuHome: "sheets", scope: .sheet,
              bindingSignature: "keyboardShortcut(.cancelAction)"),
        // System-provided — listed for completeness, bound by macOS
        .init(id: "settings", keyDisplay: ",", modifierDisplay: "⌘",
              menuHome: "app", scope: .system, bindingSignature: nil),
        .init(id: "closeWindow", keyDisplay: "W", modifierDisplay: "⌘",
              menuHome: "file", scope: .system, bindingSignature: nil),
        .init(id: "quit", keyDisplay: "Q", modifierDisplay: "⌘",
              menuHome: "app", scope: .system, bindingSignature: nil),
    ]

    /// The non-system rows — what the app itself binds and the sheet
    /// leads with.
    public static var appBound: [WorkspaceShortcutSpec] {
        all.filter { $0.scope != .system }
    }

    /// The shortcut that selects a sidebar section (⌘1/⌘2/⌘3), so the
    /// View menu and the catalog can never disagree about a section's
    /// number key.
    public static func selectionShortcut(for section: WorkspaceSection) -> WorkspaceShortcutSpec? {
        appBound.first { $0.keyDisplay == "\(section.numberKey)" && $0.menuHome == "view" }
    }
}

// MARK: - Workspace chrome (EN/ES)

/// Every string the workspace scaffold shows: section titles, shortcut
/// titles, menu-home names, and the shortcuts sheet's own chrome — the
/// same fixed-table doctrine as OnboardingCopy and CommsChrome, so the
/// parity check holds both languages to the same vocabulary.
public enum WorkspaceTextKey: String, CaseIterable, Sendable {
    // Sidebar sections (also the View-menu item titles)
    case sectionCases
    case sectionScribe
    case sectionKnowledge
    case sectionHelp
    // Shortcut titles, one per app-bound catalog id plus the system rows
    case shortcutNewNote
    case shortcutNewCase
    case shortcutSaveDraft
    case shortcutExportPDF
    case shortcutCopyNote
    case shortcutAdvanceReturn
    case shortcutAdvanceArrow
    case shortcutBackNote
    case shortcutToggleSidebar
    case shortcutGoToCases
    case shortcutGoToScribe
    case shortcutGoToKnowledge
    case shortcutGoToHelp
    case shortcutKnowledgeWindow
    case shortcutHelpWindow
    case shortcutShortcutsSheet
    case shortcutSettings
    case shortcutCloseWindow
    case shortcutQuit
    case shortcutUndo
    case shortcutRedo
    case shortcutSheetDefaultAction
    case shortcutSheetCancelAction
    // Menu homes, in menu-bar order
    case menuApp
    case menuFile
    case menuEdit
    case menuNote
    case menuView
    case menuWindow
    case menuHelp
    case menuSheets
    // Scope explanations (the sheet's "where" column)
    case scopeEverywhere
    case scopeScribeFlow
    case scopeOutputStep
    case scopeSheet
    case scopeSystem
    // The shortcuts sheet's own chrome
    case sheetTitle
    case sheetIntro
    case sheetColumnAction
    case sheetColumnShortcut
    case sheetColumnScope
    case sheetClose
    // The workspace window's sidebar label
    case sidebarLabel
}

public enum WorkspaceChrome {
    public static func string(_ key: WorkspaceTextKey, language: CommsLanguage) -> String {
        table(for: language)[key] ?? ""
    }

    /// The localized title of a catalog row.
    public static func title(for shortcut: WorkspaceShortcutSpec, language: CommsLanguage) -> String {
        guard let key = WorkspaceTextKey(rawValue: "shortcut" + shortcut.id.prefix(1).uppercased() + shortcut.id.dropFirst()) else {
            return ""
        }
        return string(key, language: language)
    }

    /// The localized menu-home name for a catalog row.
    public static func menuHomeTitle(_ home: String, language: CommsLanguage) -> String {
        guard let key = WorkspaceTextKey(rawValue: "menu" + home.prefix(1).uppercased() + home.dropFirst()) else {
            return ""
        }
        return string(key, language: language)
    }

    /// The localized scope label for a catalog row.
    public static func scopeTitle(_ scope: WorkspaceShortcutScope, language: CommsLanguage) -> String {
        let key: WorkspaceTextKey
        switch scope {
        case .everywhere: key = .scopeEverywhere
        case .scribeFlow: key = .scopeScribeFlow
        case .outputStep: key = .scopeOutputStep
        case .sheet: key = .scopeSheet
        case .system: key = .scopeSystem
        }
        return string(key, language: language)
    }

    /// The localized sidebar title for a section.
    public static func sectionTitle(_ section: WorkspaceSection, language: CommsLanguage) -> String {
        let key: WorkspaceTextKey
        switch section {
        case .cases: key = .sectionCases
        case .scribe: key = .sectionScribe
        case .knowledge: key = .sectionKnowledge
        case .help: key = .sectionHelp
        }
        return string(key, language: language)
    }

    static func table(for language: CommsLanguage) -> [WorkspaceTextKey: String] {
        switch language {
        case .en:
            return [
                .sectionCases: "Cases",
                .sectionScribe: "Scribe",
                .sectionKnowledge: "Knowledge Base",
                .sectionHelp: "Help",
                .shortcutNewNote: "New Note",
                .shortcutNewCase: "New Case",
                .shortcutSaveDraft: "Save Draft",
                .shortcutExportPDF: "Export PDF",
                .shortcutCopyNote: "Copy Note",
                .shortcutAdvanceReturn: "Continue",
                .shortcutAdvanceArrow: "Continue",
                .shortcutBackNote: "Back",
                .shortcutToggleSidebar: "Toggle Sidebar",
                .shortcutGoToCases: "Go to Cases",
                .shortcutGoToScribe: "Go to Scribe",
                .shortcutGoToKnowledge: "Go to Knowledge Base",
                .shortcutGoToHelp: "Go to Help",
                .shortcutKnowledgeWindow: "Knowledge Base window",
                .shortcutHelpWindow: "Help window",
                .shortcutShortcutsSheet: "Keyboard Shortcuts",
                .shortcutSettings: "Settings",
                .shortcutCloseWindow: "Close Window",
                .shortcutQuit: "Quit Kestrel Surgical",
                .shortcutUndo: "Undo",
                .shortcutRedo: "Redo",
                .shortcutSheetDefaultAction: "Confirm the open sheet",
                .shortcutSheetCancelAction: "Cancel the open sheet",
                .menuApp: "Application",
                .menuFile: "File",
                .menuEdit: "Edit",
                .menuNote: "Note",
                .menuView: "View",
                .menuWindow: "Window",
                .menuHelp: "Help",
                .menuSheets: "Sheets",
                .scopeEverywhere: "Every window",
                .scopeScribeFlow: "Scribe flow",
                .scopeOutputStep: "Output step",
                .scopeSheet: "While the sheet is open",
                .scopeSystem: "Provided by macOS",
                .sheetTitle: "Keyboard Shortcuts",
                .sheetIntro: "Every action in Kestrel Surgical can be driven from the keyboard. This list is generated from the same catalog the menus use — it cannot drift from what the keys actually do.",
                .sheetColumnAction: "Action",
                .sheetColumnShortcut: "Shortcut",
                .sheetColumnScope: "Works from",
                .sheetClose: "Close",
                .sidebarLabel: "Workspace",
            ]
        case .es:
            return [
                .sectionCases: "Casos",
                .sectionScribe: "Escriba",
                .sectionKnowledge: "Base de conocimientos",
                .sectionHelp: "Ayuda",
                .shortcutNewNote: "Nota nueva",
                .shortcutNewCase: "Caso nuevo",
                .shortcutSaveDraft: "Guardar borrador",
                .shortcutExportPDF: "Exportar PDF",
                .shortcutCopyNote: "Copiar la nota",
                .shortcutAdvanceReturn: "Continuar",
                .shortcutAdvanceArrow: "Continuar",
                .shortcutBackNote: "Atrás",
                .shortcutToggleSidebar: "Mostrar u ocultar la barra lateral",
                .shortcutGoToCases: "Ir a Casos",
                .shortcutGoToScribe: "Ir a Escriba",
                .shortcutGoToKnowledge: "Ir a la Base de conocimientos",
                .shortcutGoToHelp: "Ir a Ayuda",
                .shortcutKnowledgeWindow: "Ventana de la Base de conocimientos",
                .shortcutHelpWindow: "Ventana de ayuda",
                .shortcutShortcutsSheet: "Atajos de teclado",
                .shortcutSettings: "Ajustes",
                .shortcutCloseWindow: "Cerrar ventana",
                .shortcutQuit: "Salir de Kestrel Surgical",
                .shortcutUndo: "Deshacer",
                .shortcutRedo: "Rehacer",
                .shortcutSheetDefaultAction: "Confirmar la hoja abierta",
                .shortcutSheetCancelAction: "Cancelar la hoja abierta",
                .menuApp: "Aplicación",
                .menuFile: "Archivo",
                .menuEdit: "Edición",
                .menuNote: "Nota",
                .menuView: "Visualización",
                .menuWindow: "Ventana",
                .menuHelp: "Ayuda",
                .menuSheets: "Hojas",
                .scopeEverywhere: "Todas las ventanas",
                .scopeScribeFlow: "Flujo del escriba",
                .scopeOutputStep: "Paso Exportar",
                .scopeSheet: "Mientras la hoja está abierta",
                .scopeSystem: "Provisto por macOS",
                .sheetTitle: "Atajos de teclado",
                .sheetIntro: "Cada acción de Kestrel Surgical puede manejarse con el teclado. Esta lista se genera del mismo catálogo que usan los menús — no puede desacoplarse de lo que las teclas hacen.",
                .sheetColumnAction: "Acción",
                .sheetColumnShortcut: "Atajo",
                .sheetColumnScope: "Funciona desde",
                .sheetClose: "Cerrar",
                .sidebarLabel: "Espacio de trabajo",
            ]
        }
    }
}

// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import SurgeonKit
import SwiftUI

/// The keyboard surface as a sheet (⌘/, or Help → Keyboard Shortcuts).
/// Every row is `WorkspaceShortcutCatalog` verbatim — this view owns
/// layout only, so the sheet can never list a shortcut the menus stopped
/// binding (the gate proves the bindings) and the menus can never gain
/// one the sheet hides. Follows the stored language choice, like the
/// help window.
struct ShortcutsSheet: View {
    let language: CommsLanguage
    @Environment(\.dismiss) private var dismiss

    /// Rows grouped by menu home, in the menu bar's own order.
    private var groups: [(home: String, rows: [WorkspaceShortcutSpec])] {
        WorkspaceShortcutSpec.menuHomeOrder.compactMap { home in
            let rows = WorkspaceShortcutCatalog.all.filter { $0.menuHome == home }
            return rows.isEmpty ? nil : (home, rows)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            tableOfShortcuts
            Divider()
            footer
        }
        .frame(minWidth: 560, idealWidth: 620, minHeight: 460, idealHeight: 540)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(WorkspaceChrome.string(.sheetTitle, language: language))
                .font(.title2.bold())
            Text(WorkspaceChrome.string(.sheetIntro, language: language))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var tableOfShortcuts: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(groups, id: \.home) { group in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(WorkspaceChrome.menuHomeTitle(group.home, language: language))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ForEach(group.rows) { row in
                            shortcutRow(row)
                        }
                        if group.home != groups.last?.home {
                            Divider()
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.vertical, 12)
        }
    }

    /// One catalog row: action · symbol · scope, the three things the
    /// sheet promises to tell the truth about.
    private func shortcutRow(_ row: WorkspaceShortcutSpec) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(WorkspaceChrome.title(for: row, language: language))
                .frame(minWidth: 180, alignment: .leading)
            Text(verbatim: row.symbol)
                .font(.system(.body, design: .monospaced).weight(.semibold))
                .frame(minWidth: 72, alignment: .leading)
                .padding(2)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Color.primary.opacity(0.05)))
            Text(WorkspaceChrome.scopeTitle(row.scope, language: language))
                .font(.callout)
                .foregroundStyle(row.scope == .system ? .secondary : .primary)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(WorkspaceChrome.title(for: row, language: language)), \(row.symbol), \(WorkspaceChrome.scopeTitle(row.scope, language: language))")
    }

    private var footer: some View {
        HStack {
            Text("Kestrel Surgical")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button(WorkspaceChrome.string(.sheetClose, language: language)) {
                dismiss()
            }
            .keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import SwiftUI
import SurgeonKit
import UniformTypeIdentifiers

// Mission 3.1 — the Procedure Manager surface: Settings ▸ Procedures.
// The practice's own procedures: add, edit (versioned — every edit
// appends, nothing is destroyed), deprecate (hidden from new cases,
// existing cases intact), and import/export through the schema-validated
// JSON codec. The pane performs NO logic of its own — SurgeonKit's
// sealed store validates every write and answers every refusal; this
// view renders the store's truth and forwards the operator's say-so,
// exactly like the Model Manager pane. The fifty built-ins are visible
// nowhere here as editable rows: they are the product's check-pinned
// data, and the store refuses any write that claims a built-in id.

/// The Settings window's procedure-manager tab.
struct ProcedureManagerPaneView: View {
    @EnvironmentObject var chrome: ChromeLanguage
    @ObservedObject var controller: ProcedureLibraryController

    /// Which record the editor sheet edits (nil = the add form).
    @State private var editing: PracticeProcedureRecord?

    /// Presents the add form (distinct from editing a record).
    @State private var adding = false

    var body: some View {
        Form {
            Section {
                Text(chrome.s(.procMgrIntro))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(chrome.s(.procMgrBuiltInNote))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if controller.storeRefusal != nil {
                Section {
                    refusedStoreSection
                }
            } else {
                Section {
                    Button(chrome.s(.procMgrAddButton)) { adding = true }
                        .help(chrome.s(.procMgrAddButton))
                    Button(chrome.s(.procMgrImportButton)) { importFromFile() }
                        .help(chrome.s(.procMgrImportButton))
                }
                if controller.records.isEmpty {
                    Section {
                        Text(chrome.s(.procMgrEmpty))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    ForEach(controller.records) { record in
                        Section {
                            currentRow(record)
                            cptRow(record)
                            historyRow(record)
                            actionRow(record)
                        } header: {
                            headerRow(record)
                        }
                    }
                }
            }
            if let refusal = controller.lastActionRefusal {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(chrome.s(.procMgrRefusalPrefix))
                            .font(.caption.bold())
                            .foregroundStyle(.orange)
                        Text(refusal)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 620, height: 660)
        .sheet(isPresented: $adding) {
            ProcedureEditorSheet(controller: controller, editing: nil)
        }
        .sheet(item: $editing) { record in
            ProcedureEditorSheet(controller: controller, editing: record)
        }
    }

    // MARK: - Store refusal

    /// When the Keychain will not yield the store's key, the manager
    /// states it — no store, no guessing, built-ins alone.
    private var refusedStoreSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(chrome.s(.procMgrStoreRefusedHeading))
                .font(.headline)
            Text(controller.storeRefusal ?? "")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }

    // MARK: - Record rows

    private func headerRow(_ record: PracticeProcedureRecord) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(record.currentProcedure.name)
                .font(.headline)
            if record.isDeprecated {
                Label(chrome.s(.procMgrDeprecatedBadge), systemImage: "eye.slash")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// The current payload's facts — region, laterality kind, the
    /// documentation flags — rendered as data.
    private func currentRow(_ record: PracticeProcedureRecord) -> some View {
        let procedure = record.currentProcedure
        return VStack(alignment: .leading, spacing: 4) {
            Label(procedure.bodyRegion, systemImage: "person.crop.circle")
                .font(.callout)
                .foregroundStyle(.secondary)
            Label(lateralityText(procedure.laterality), systemImage: "arrow.left.and.right")
                .font(.callout)
                .foregroundStyle(.secondary)
            if procedure.requiresImplantFields {
                Label(chrome.s(.procMgrImplantToggle), systemImage: "wrench.and.screwdriver")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if procedure.requiresTourniquetField {
                Label(chrome.s(.procMgrTourniquetToggle), systemImage: "stopwatch")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// The code the coding pass will suggest — or its honest refusal.
    private func cptRow(_ record: PracticeProcedureRecord) -> some View {
        let procedure = record.currentProcedure
        return Group {
            if let code = procedure.cptCode {
                Label(String(format: chrome.s(.procMgrSpecCPTFormat), code),
                      systemImage: "number")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                Label(chrome.s(.procMgrSpecCPTRefused), systemImage: "exclamationmark.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// The whole append-only history, oldest first — visible forever.
    private func historyRow(_ record: PracticeProcedureRecord) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(chrome.s(.procMgrHistoryHeading))
                .font(.caption.bold())
                .foregroundStyle(.secondary)
            ForEach(record.versions, id: \.number) { version in
                Text(versionLine(version))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Edit (appends a version), deprecate, export.
    private func actionRow(_ record: PracticeProcedureRecord) -> some View {
        HStack {
            Button(chrome.s(.procMgrEditButton)) { editing = record }
                .help(chrome.s(.procMgrEditButton))
            Button(chrome.s(.procMgrDeprecateButton)) {
                controller.deprecate(id: record.id, author: Self.author)
            }
            .disabled(record.isDeprecated)
            .help(chrome.s(.procMgrDeprecateButton))
            Button(chrome.s(.procMgrExportButton)) { exportRecord(record) }
                .help(chrome.s(.procMgrExportButton))
        }
    }

    // MARK: - Import / export (the codec validates; refusals surface)

    private func importFromFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url,
              let data = try? Data(contentsOf: url) else { return }
        _ = controller.importProcedures(from: data, author: Self.author)
    }

    private func exportRecord(_ record: PracticeProcedureRecord) {
        guard let data = controller.exportData(id: record.id) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = record.id + ".json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            controller.lastActionRefusal = error.localizedDescription
        }
    }

    // MARK: - Composed strings (data, per the table's format keys)

    private func lateralityText(_ kind: LateralityKind) -> String {
        switch kind {
        case .none: return chrome.s(.procMgrLateralityNone)
        case .optional: return chrome.s(.procMgrLateralityOptional)
        case .required: return chrome.s(.procMgrLateralityRequired)
        }
    }

    private func versionLine(_ version: PracticeProcedureVersion) -> String {
        let date = DateFormatter.localizedString(from: version.createdAt, dateStyle: .medium, timeStyle: .short)
        var line = String(format: chrome.s(.procMgrVersionFormat), version.number, date, version.author)
        if version.deprecated {
            line += " " + chrome.s(.procMgrVersionDeprecatedSuffix)
        }
        return line
    }

    /// Who authored a change: the machine's user (practice data, not
    /// patient data) — recorded in every appended version.
    fileprivate static var author: String {
        let name = NSFullUserName().trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "practice" : name
    }
}

// MARK: - The add / edit form

/// One procedure's schema fields. Save appends through the store — an
/// add creates version 1, an edit appends the next version — and the
/// store's refusal sentence renders under the form when a draft will
/// not stand.
struct ProcedureEditorSheet: View {
    @EnvironmentObject var chrome: ChromeLanguage
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var controller: ProcedureLibraryController
    let editing: PracticeProcedureRecord?

    @State private var draft = ProcedureDraft()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            formFields
            if let refusal = controller.lastActionRefusal {
                VStack(alignment: .leading, spacing: 4) {
                    Text(chrome.s(.procMgrRefusalPrefix))
                        .font(.caption.bold())
                        .foregroundStyle(.orange)
                    Text(refusal)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
            HStack {
                Button(chrome.s(.procMgrSaveButton)) { save() }
                    .keyboardShortcut(.defaultAction)
                    .help(chrome.s(.procMgrSaveButton))
                Button(chrome.s(.procMgrCancelButton)) { dismiss() }
                    .help(chrome.s(.procMgrCancelButton))
            }
        }
        .padding()
        .frame(width: 480)
        .onAppear(perform: prepareDraft)
    }

    private var formFields: some View {
        Form {
            TextField(chrome.s(.procMgrNameField), text: $draft.name)
            VStack(alignment: .leading, spacing: 2) {
                TextField(chrome.s(.procMgrSynonymsField), text: $draft.synonymsText)
                Text(chrome.s(.procMgrSynonymsHint))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            TextField(chrome.s(.procMgrRegionField), text: $draft.bodyRegion)
            Picker(chrome.s(.procMgrLateralityField), selection: $draft.laterality) {
                ForEach(LateralityKind.allCases, id: \.self) { kind in
                    Text(lateralityText(kind)).tag(kind)
                }
            }
            Toggle(chrome.s(.procMgrImplantToggle), isOn: $draft.requiresImplantFields)
            Toggle(chrome.s(.procMgrTourniquetToggle), isOn: $draft.requiresTourniquetField)
            VStack(alignment: .leading, spacing: 2) {
                TextField(chrome.s(.procMgrCPTField), text: $draft.cptCodeText)
                Text(chrome.s(.procMgrCPTHint))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
    }

    private func prepareDraft() {
        guard let procedure = editing?.currentProcedure else { return }
        draft = ProcedureDraft(
            name: procedure.name,
            synonymsText: procedure.synonyms.joined(separator: ", "),
            bodyRegion: procedure.bodyRegion,
            laterality: procedure.laterality,
            requiresImplantFields: procedure.requiresImplantFields,
            requiresTourniquetField: procedure.requiresTourniquetField,
            cptCodeText: procedure.cptCode ?? "")
    }

    private func save() {
        let author = ProcedureManagerPaneView.author
        let saved: Bool
        if let editing {
            saved = controller.edit(id: editing.id, draft: draft, author: author)
        } else {
            saved = controller.add(draft: draft, author: author)
        }
        if saved {
            dismiss()
        }
        // A refusal keeps the sheet open with the sentence rendered.
    }

    private func lateralityText(_ kind: LateralityKind) -> String {
        switch kind {
        case .none: return chrome.s(.procMgrLateralityNone)
        case .optional: return chrome.s(.procMgrLateralityOptional)
        case .required: return chrome.s(.procMgrLateralityRequired)
        }
    }
}

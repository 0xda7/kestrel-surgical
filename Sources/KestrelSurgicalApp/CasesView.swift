// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import SurgeonKit
import SwiftUI

/// The Cases section: the sidebar's front door. Cases grouped by their
/// one-way lifecycle (draft → signed → archived), search across the
/// encrypted store (decrypted in memory, nothing indexed on disk),
/// creation from templates, signing behind the deterministic core's
/// willingness to build the note, archiving, and read-only views of
/// frozen cases. Every refusal the store raises shows here verbatim —
/// the case surface never guesses and never silently resets.
struct CasesView: View {
    @ObservedObject var model: ScribeModel
    @ObservedObject var cases: CasesController
    @ObservedObject var workspace: WorkspaceController

    var body: some View {
        VStack(spacing: 0) {
            header
            if !cases.recoveryNotes.isEmpty { recoveryBanner }
            Divider()
            caseList
        }
        .frame(minWidth: 560, minHeight: 480)
        .alert(
            "Case store refused",
            isPresented: Binding(
                get: { cases.storeNotice != nil },
                set: { if !$0 { cases.clearNotice() } })
        ) {
            Button("OK") { cases.clearNotice() }
        } message: {
            Text(cases.storeNotice ?? "")
        }
        .sheet(isPresented: $cases.showNewCaseSheet) {
            NewCaseSheet(cases: cases, workspace: workspace)
        }
        .sheet(item: $cases.signTarget) { target in
            SignCaseSheet(cases: cases, target: target)
        }
        .sheet(item: $cases.viewTarget) { record in
            CaseDetailView(record: record)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Cases")
                    .font(.title2.bold())
                Text("Encrypted on this Mac. Draft → Signed → Archived — the surgeon signs everything.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let id = model.boundCaseID {
                Label("Scribe bound to this case's draft", systemImage: "link")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help("The scribe is editing this case's draft — ⌘S saves into it")
                    .onTapGesture { workspace.select(.scribe) }
            }
            Button {
                cases.showNewCaseSheet = true
            } label: {
                Label("New Case…", systemImage: "plus")
            }
            .disabled(cases.storeUnavailable)
            .help("Create a draft case, optionally seeded from a template (⌘⇧N)")
            TextField("Search cases…", text: $cases.searchQuery)
                .textFieldStyle(.roundedBorder)
                .frame(width: 220)
                .help("Search titles, dictations, and signed notes — decrypted in memory, nothing written to disk")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    /// Crash-recovery findings, shown until cleared — the G6 story on
    /// screen: what was recovered, what was quarantined, never hidden.
    @ViewBuilder
    private var recoveryBanner: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label("Case store recovered", systemImage: "checkmark.shield")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.orange)
                Spacer()
                Button("Dismiss") { cases.clearRecoveryNotes() }
                    .font(.caption)
            }
            ForEach(cases.recoveryNotes, id: \.self) { note in
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
            if !cases.recoveryQuarantined.isEmpty {
                Text("Quarantined (kept, not deleted): \(cases.recoveryQuarantined.joined(separator: ", "))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.08))
    }

    private var caseList: some View {
        Group {
            if cases.storeUnavailable {
                VStack(spacing: 10) {
                    Label("The case store is unavailable", systemImage: "lock.shield")
                        .font(.headline)
                    Text("The case-store encryption key could not be read from this Mac's Keychain, so no case data can be protected. Nothing was written.\n\nQuit and relaunch, or contact your operator — the store will not run unprotected.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if cases.summaries.isEmpty {
                VStack(spacing: 8) {
                    Text(cases.searchQuery.isEmpty ? "No cases yet." : "No cases match this search.")
                        .foregroundStyle(.secondary)
                    if cases.searchQuery.isEmpty {
                        Button("Create the first case…") { cases.showNewCaseSheet = true }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(CaseStatus.allCases, id: \.self) { status in
                        let rows = cases.summaries.filter { $0.status == status }
                        if !rows.isEmpty {
                            Section(String(statusTitle(status))) {
                                ForEach(rows) { summary in
                                    CaseRow(
                                        summary: summary,
                                        isCurrent: model.boundCaseID == summary.id)
                                        .environmentObject(cases)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func statusTitle(_ status: CaseStatus) -> String {
        switch status {
        case .draft: return "Draft"
        case .signed: return "Signed"
        case .archived: return "Archived"
        }
    }
}

/// One case row: title, age, and the actions its status allows. Drafts
/// open into the scribe and can be signed; signed cases can be viewed
/// and archived; archived cases are read-only history.
private struct CaseRow: View {
    let summary: CaseSummary
    let isCurrent: Bool
    @EnvironmentObject var cases: CasesController

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: statusIcon)
                .foregroundStyle(statusColor)
                .help(summary.status.rawValue.capitalized)
            VStack(alignment: .leading, spacing: 2) {
                Text(summary.title)
                    .font(.body.weight(isCurrent ? .semibold : .regular))
                Text(summary.updatedAt, style: .date)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if isCurrent {
                Image(systemName: "pencil.and.list.clipboard")
                    .foregroundStyle(.tint)
                    .help("The scribe is bound to this draft (⌘S saves into it)")
            }
            Spacer()
            switch summary.status {
            case .draft:
                Button("Open in Scribe") { cases.openInScribe(summary) }
                    .help("Bind the scribe to this draft and load its dictation")
                Button("Sign…") { cases.signTarget = summary }
                    .help("Sign this case — requires the note to build and a named surgeon")
            case .signed:
                Button("View") { showDetail(summary) }
                    .help("Read the signed case — frozen behind its content hash")
                Button("Archive") { cases.archive(summary) }
                    .help("Archive the signed case (read-only history)")
            case .archived:
                Button("View") { showDetail(summary) }
                    .help("Read the archived case")
            }
        }
        .padding(.vertical, 2)
    }

    private func showDetail(_ summary: CaseSummary) {
        // Decrypt through the controller so refusals surface.
        cases.openDetail(summary)
    }

    private var statusIcon: String {
        switch summary.status {
        case .draft: return "doc.text"
        case .signed: return "checkmark.seal"
        case .archived: return "archivebox"
        }
    }

    private var statusColor: Color {
        switch summary.status {
        case .draft: return .secondary
        case .signed: return .green
        case .archived: return .orange
        }
    }
}

/// New case sheet: title, optional template seed, create → scribe.
private struct NewCaseSheet: View {
    @ObservedObject var cases: CasesController
    @ObservedObject var workspace: WorkspaceController
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var templateID = BuiltinCaseTemplates.all.first?.id ?? ""

    private var selectedTemplate: CaseTemplate? {
        cases.templates.first { $0.id == templateID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("New Case")
                .font(.title2.bold())
            TextField("Case title (e.g. \"Augmentation — room 2\")", text: $title)
                .textFieldStyle(.roundedBorder)
            Picker("Start from", selection: $templateID) {
                ForEach(cases.templates) { template in
                    Text(template.name).tag(template.id)
                }
            }
            if let skeleton = selectedTemplate?.skeleton, !skeleton.isEmpty {
                Text("Template preview:")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ScrollView {
                    Text(skeleton)
                        .font(.system(.caption, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.04)))
                }
                .frame(maxHeight: 120)
            }
            Text("The case is created as a draft, encrypted on this Mac, and the scribe opens bound to it.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Create & Open Scribe") {
                    cases.createCase(title: title, template: selectedTemplate)
                    dismiss()
                    workspace.select(.scribe)
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || cases.storeUnavailable)
            }
        }
        .padding(16)
        .frame(width: 480, height: 360)
    }
}

/// The sign sheet: the surgeon's name, over the case the deterministic
/// core is willing to freeze. Refusals return to the cases surface
/// verbatim.
private struct SignCaseSheet: View {
    @ObservedObject var cases: CasesController
    let target: CaseSummary
    @Environment(\.dismiss) private var dismiss
    @State private var surgeon = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Sign Case")
                .font(.title2.bold())
            Text("“\(target.title)” will be frozen: the note is built by the deterministic core, your name and the content hash are recorded, and the case can no longer be edited.")
                .font(.callout)
            TextField("Signing surgeon (required)", text: $surgeon)
                .textFieldStyle(.roundedBorder)
            Text("If the note refuses to build from this case's dictation, signing is refused with the reason — the store never signs what the core will not stand behind.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Sign & Freeze") {
                    cases.sign(surgeon: surgeon)
                    if cases.storeNotice == nil { dismiss() }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(surgeon.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(16)
        .frame(width: 440)
    }
}

/// Read-only view of a frozen or draft case: dictation, signed note when
/// present, and the signature line with its hash.
private struct CaseDetailView: View {
    let record: CaseRecord
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(record.title).font(.title2.bold())
                    Text(record.status.rawValue.capitalized)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(record.status == .signed ? .green : record.status == .archived ? .orange : .secondary)
                        .textCase(.uppercase)
                }
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(16)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    section("Dictation", record.dictation)
                    if let note = record.signedNote {
                        section("Signed note", note)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Signature").font(.headline)
                            Text("Signed by \(record.signedBy ?? "—") on \(record.signedAt ?? record.updatedAt, style: .date)")
                                .font(.callout)
                            if let hash = record.contentHash {
                                Text("Content SHA-256 \(hash.prefix(16))…")
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.green.opacity(0.06)))
                    }
                }
                .padding(16)
            }
        }
        .frame(minWidth: 520, idealWidth: 620, minHeight: 420, idealHeight: 520)
    }

    private func section(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Text(body)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
        }
    }
}

extension CaseRecord: Identifiable {}

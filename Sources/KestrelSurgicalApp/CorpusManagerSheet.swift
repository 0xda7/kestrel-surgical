// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import AppKit
import SurgeonKit
import SwiftUI
import UniformTypeIdentifiers

/// The Knowledge surface's corpus controller (mission 3.4): owns the
/// SurgeonKit `CorpusManager`, mirrors its state into published
/// properties, and performs every mutation through it — the sheet has
/// no logic of its own, and no networking of any kind (the NoteExporter
/// panel discipline: this layer picks files, the core parses them).
@MainActor
final class CorpusController: ObservableObject {
    @Published var importedDocuments: [ImportedDocument] = []
    @Published var citationLedger: [CitationLedgerEntry] = []
    /// A refusal sentence to surface — store load/persist failures and
    /// ingest refusals. Never empty when set; never hidden.
    @Published var refusalMessage: (title: AppChromeKey, message: String)?

    private let manager: CorpusManager?

    init() {
        do {
            let manager = try CorpusManager()
            self.manager = manager
            self.importedDocuments = manager.importedDocuments
            self.citationLedger = manager.citationLedger
        } catch let error as CorpusStoreRefusal {
            var reason = error.localizedDescription
            if case .refused(let sentence) = error { reason = sentence }
            self.manager = nil
            self.refusalMessage = (title: .corpusStoreRefusedTitle, message: reason)
        } catch {
            self.manager = nil
            self.refusalMessage = (title: .corpusStoreRefusedTitle, message: error.localizedDescription)
        }
    }

    /// The combined corpus: bundled first, then imported in add order.
    /// With a refused store the surface still serves the bundled corpus
    /// — reading stays possible, mutation does not.
    var combinedCorpus: [KnowledgeDocument] {
        manager?.combinedCorpus ?? KnowledgeBase.documents
    }

    func title(forDocumentID id: String) -> String? {
        combinedCorpus.first { $0.id == id }?.title
    }

    /// Retrieval + citation recording through the core (G4 intact):
    /// an answered result's citations land in the ledger.
    @discardableResult
    func askAndRecord(_ question: String) -> KnowledgeAnswer {
        guard let manager else { return KnowledgeBase.ask(question) }
        let answer = manager.askAndRecord(question)
        citationLedger = manager.citationLedger
        if let failure = manager.ledgerWriteFailure {
            refusalMessage = (title: .corpusStoreRefusedTitle, message: failure)
        }
        return answer
    }

    // MARK: Import (local files only — the open panel, nothing else)

    /// Operator-initiated import of one local PDF or Markdown file.
    /// Cancel is a no-op; every refusal surfaces its sentence.
    func importFromPanel() {
        guard let manager else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [
            .pdf,
            UTType(filenameExtension: "md") ?? .data,
            UTType(filenameExtension: "markdown") ?? .data,
        ]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            refusalMessage = (title: .corpusImportRefusedTitle,
                              message: error.localizedDescription)
            return
        }
        do {
            let outcome = try manager.ingest(data: data, filename: url.lastPathComponent,
                                             license: nil, addedAt: Date())
            switch outcome {
            case .ingested:
                refreshFromManager()
            case .refused(let reason):
                refusalMessage = (title: .corpusImportRefusedTitle, message: reason)
            }
        } catch let error as CorpusStoreRefusal {
            guard case .refused(let reason) = error else { return }
            refusalMessage = (title: .corpusStoreRefusedTitle, message: reason)
        } catch {
            refusalMessage = (title: .corpusStoreRefusedTitle, message: error.localizedDescription)
        }
    }

    // MARK: License + removal

    func declareLicense(_ declaration: String, for documentID: String) {
        guard let manager else { return }
        do {
            try manager.declareLicense(declaration, for: documentID)
            refreshFromManager()
        } catch {
            refusalMessage = (title: .corpusStoreRefusedTitle, message: error.localizedDescription)
        }
    }

    /// Removal edits retrieval only — the citation ledger is never
    /// touched (the core's check-pinned promise; the surface states it).
    func remove(documentID: String) {
        guard let manager else { return }
        do {
            try manager.remove(documentID: documentID)
            refreshFromManager()
        } catch {
            refusalMessage = (title: .corpusStoreRefusedTitle, message: error.localizedDescription)
        }
    }

    private func refreshFromManager() {
        guard let manager else { return }
        importedDocuments = manager.importedDocuments
        citationLedger = manager.citationLedger
    }
}

/// The Corpus Manager sheet: bundled corpus (present, not removable),
/// imported documents with metadata + license badge + removal, and the
/// past-citations ledger that proves removal never invalidates a past
/// citation. Every string reads the live language through AppChrome.
struct CorpusManagerSheet: View {
    @EnvironmentObject var chrome: ChromeLanguage
    @ObservedObject var corpus: CorpusController

    @State private var licenseDrafts: [String: String] = [:]
    @State private var pendingRemoval: ImportedDocument?

    /// The most recent citations, newest first.
    private var recentCitations: [CitationLedgerEntry] {
        corpus.citationLedger.suffix(8).reversed()
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    bundledSection
                    importedSection
                    pastCitationsSection
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            footer
        }
        .frame(minWidth: 560, minHeight: 520)
        .alert(
            chrome.s(corpus.refusalMessage?.title ?? .corpusStoreRefusedTitle),
            isPresented: Binding(
                get: { corpus.refusalMessage != nil },
                set: { if !$0 { corpus.refusalMessage = nil } })
        ) {
            Button(chrome.s(.recoveryDismiss)) { corpus.refusalMessage = nil }
        } message: {
            Text(corpus.refusalMessage?.message ?? "")
        }
    }

    // MARK: Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(chrome.s(.corpusManagerTitle))
                .font(.title2.bold())
            Text(chrome.s(.corpusManagerIntro))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var bundledSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(chrome.s(.corpusBundledHeading))
                .font(.headline)
            Text(String(
                format: chrome.s(.corpusBundledLine),
                String(KnowledgeBase.documents.count)))
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var importedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(chrome.s(.corpusImportedHeading))
                .font(.headline)
            if corpus.importedDocuments.isEmpty {
                Text(chrome.s(.corpusImportedEmpty))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(corpus.importedDocuments, id: \.document.id) { imported in
                    importedRow(imported)
                }
            }
        }
    }

    private func importedRow(_ imported: ImportedDocument) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(imported.document.title)
                .font(.body.bold())
                .textSelection(.enabled)
            Text(metadataLine(for: imported))
                .font(.caption)
                .foregroundStyle(.secondary)
            badge(for: imported)
            licenseEditor(for: imported)
            Button(chrome.s(.corpusRemoveButton), role: .destructive) {
                pendingRemoval = imported
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(chrome.s(.corpusRemoveConfirmTitle))
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.25)))
        .confirmationDialog(
            chrome.s(.corpusRemoveConfirmTitle),
            isPresented: Binding(
                get: { pendingRemoval?.document.id == imported.document.id },
                set: { if !$0 && pendingRemoval?.document.id == imported.document.id { pendingRemoval = nil } }),
            titleVisibility: .visible
        ) {
            Button(chrome.s(.corpusRemoveButton), role: .destructive) {
                corpus.remove(documentID: imported.document.id)
                pendingRemoval = nil
            }
            Button(chrome.s(.recoveryDismiss), role: .cancel) { pendingRemoval = nil }
        } message: {
            Text(String(format: chrome.s(.corpusRemoveConfirmMessage),
                        imported.document.title))
        }
    }

    private func metadataLine(for imported: ImportedDocument) -> String {
        let sections = String(format: chrome.s(.corpusSectionsFormat),
                              String(imported.document.sections.count))
        let source = String(format: chrome.s(.corpusSourceFormat), imported.source)
        let added = String(format: chrome.s(.corpusAddedFormat),
                           formattedDate(imported.addedDate))
        return "\(sections) · \(source) · \(added)"
    }

    /// The unverified badge is ALWAYS visible when undeclared and
    /// NEVER blocks anything; a declaration shows verbatim.
    @ViewBuilder
    private func badge(for imported: ImportedDocument) -> some View {
        switch imported.licenseBadge {
        case .unverified:
            Label(chrome.s(.corpusUnverifiedBadge),
                  systemImage: "exclamationmark.triangle.fill")
                .font(.caption.bold())
                .foregroundStyle(.orange)
        case .declared(let declaration):
            Text(String(format: chrome.s(.corpusLicenseBadgeFormat), declaration))
                .font(.caption.bold())
                .foregroundStyle(.secondary)
        }
    }

    private func licenseEditor(for imported: ImportedDocument) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            TextField(
                chrome.s(.corpusLicensePlaceholder),
                text: Binding(
                    get: { licenseDrafts[imported.document.id]
                            ?? imported.licenseDeclaration ?? "" },
                    set: { licenseDrafts[imported.document.id] = $0 }))
                .textFieldStyle(.roundedBorder)
                .onSubmit { corpus.declareLicense(
                    licenseDrafts[imported.document.id] ?? "",
                    for: imported.document.id) }
            Button(chrome.s(.corpusLicenseSaveButton)) {
                corpus.declareLicense(
                    licenseDrafts[imported.document.id] ?? "",
                    for: imported.document.id)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled((licenseDrafts[imported.document.id]
                        ?? imported.licenseDeclaration ?? "")
                == (imported.licenseDeclaration ?? ""))
            .help(chrome.s(.corpusLicenseHeading))
        }
    }

    private var pastCitationsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(chrome.s(.corpusPastCitationsHeading))
                .font(.headline)
            Text(chrome.s(.corpusPastCitationsNote))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if recentCitations.isEmpty {
                Text(chrome.s(.corpusPastCitationsEmpty))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(recentCitations.enumerated()), id: \.offset) { _, entry in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.documentTitle)
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                        Text("“\(entry.excerpt)”")
                            .font(.caption.italic())
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.03)))
                }
            }
        }
    }

    private var footer: some View {
        HStack {
            Button {
                corpus.importFromPanel()
            } label: {
                Label(chrome.s(.corpusImportButton), systemImage: "square.and.arrow.down")
            }
            .buttonStyle(.borderedProminent)
            Spacer()
        }
        .padding(12)
    }

    // MARK: Formatting

    private func formattedDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        formatter.locale = chrome.language == .es
            ? Locale(identifier: "es") : Locale(identifier: "en")
        return formatter.string(from: date)
    }
}

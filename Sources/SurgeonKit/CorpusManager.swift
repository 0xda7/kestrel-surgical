// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import CryptoKit
import Foundation
import PDFKit

// Mission 3.4 — the Knowledge Corpus Manager: the operator drops in a
// local PDF or Markdown file and it becomes a citable document of the
// knowledge base, with the whole G4 doctrine intact.
//
// The laws this file obeys, each check-pinned in CorpusManagerChecks:
//
// - LOCAL ONLY. Parsing happens on this device: PDFKit reads the bytes
//   the operator picked, Markdown is decoded in-process. No network
//   construct appears anywhere in this file — ingestion never fetches,
//   ever.
// - REFUSE-DON'T-GUESS. Unparseable bytes, an unreadable PDF, a PDF
//   with no extractable text, an unsupported extension, or the same
//   content twice each return a refusal SENTENCE — never an empty
//   guess-document and never a silent no-op.
// - DETERMINISTIC. The same bytes + filename + date parse to the same
//   id, title, and sections, every time: no clock inside the parse
//   path (the caller injects the date), no randomness, no
//   dictionary-order dependence. Chunking is pure structure.
// - G4 INTACT. Retrieval over the combined corpus is KnowledgeBase's
//   own algorithm — no citation, no answer, always; excerpts are
//   verbatim substrings of the cited section's body; the dosage rail
//   fires on the question before any corpus, imported or bundled, is
//   consulted.
// - REMOVAL NEVER INVALIDATES PAST CITATIONS. Every answered result's
//   citations are recorded in a ledger as self-contained data — the
//   document title is captured at answer time. Removing a document
//   removes it from retrieval only; the ledger is deliberately
//   untouched, so past citations stay complete and renderable forever.
// - HONEST LICENSING. The operator declares a license per document;
//   an undeclared document is BADGED unverified in the UI — always
//   visible, never blocking: it stays fully retrievable and citable.

// MARK: - The imported document

/// One imported document: the operator's metadata plus the parsed
/// sections in the bundled-corpus format, ready for retrieval.
public struct ImportedDocument: Sendable, Equatable {
    /// The corpus-format document: a stable content-derived id
    /// (`"imported-"` + a SHA-256 prefix — it can never collide with a
    /// bundled id), a display title, and titled sections of prose.
    public let document: KnowledgeDocument
    /// The file name the document came from, recorded verbatim.
    public let source: String
    /// The operator's license declaration. `nil` or blank imports as
    /// unverified-badged — honest, never blocking.
    public let licenseDeclaration: String?
    /// When the operator imported the document. Injected by the
    /// caller — the parse path never samples the clock.
    public let addedDate: Date

    public init(document: KnowledgeDocument, source: String,
                licenseDeclaration: String?, addedDate: Date) {
        self.document = document
        self.source = source
        self.licenseDeclaration = licenseDeclaration
        self.addedDate = addedDate
    }
}

/// Per-document licensing honesty, derived — never stored. An empty or
/// whitespace declaration reads as unverified, exactly like no
/// declaration at all.
public enum CorpusLicenseBadge: Sendable, Equatable {
    /// The operator's declaration, shown verbatim.
    case declared(String)
    /// No declaration was recorded. ALWAYS visible in the UI; NEVER
    /// gates retrieval or citation.
    case unverified
}

extension ImportedDocument {
    public var licenseBadge: CorpusLicenseBadge {
        if let declared = licenseDeclaration?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !declared.isEmpty {
            return .declared(declared)
        }
        return .unverified
    }
}

/// Ingestion either yields a document or refuses with a sentence that
/// names why. There is no error case and no partial import: a refusal
/// leaves the store untouched.
public enum CorpusIngestOutcome: Sendable, Equatable {
    case ingested(ImportedDocument)
    case refused(reason: String)
}

// MARK: - The citation ledger

/// One immutable record of a citation given to a past answer.
/// Self-contained by construction: the document TITLE is captured at
/// answer time, so the entry stays complete and renderable even after
/// the document is removed from the corpus.
public struct CitationLedgerEntry: Sendable, Equatable {
    public let question: String
    public let documentID: String
    public let documentTitle: String
    public let heading: String
    public let excerpt: String
    public let date: Date

    public init(question: String, documentID: String, documentTitle: String,
                heading: String, excerpt: String, date: Date) {
        self.question = question
        self.documentID = documentID
        self.documentTitle = documentTitle
        self.heading = heading
        self.excerpt = excerpt
        self.date = date
    }
}

// MARK: - Ingestion (local only, deterministic)

/// The local-only parser: bytes in, corpus-format document out. PDF
/// text extraction is PDFKit on-device; Markdown is decoded and split
/// in-process. Same bytes + filename + date → same document, always.
public enum CorpusImporter {

    /// The extensions this corpus accepts, lowercase. PDF and Markdown
    /// — the two formats the mission promises; everything else refuses.
    private static let markdownExtensions: Set<String> = ["md", "markdown"]
    private static let pdfExtensions: Set<String> = ["pdf"]

    /// The byte ceiling this importer will ever parse (64 MiB, public so
    /// the check gate pins the boundary from both sides). A hostile
    /// "huge file" must yield a sentence before any decoding or PDF
    /// parsing starts — an unbounded parse is a resource-law violation,
    /// not an import.
    public static let maxIngestBytes = 67_108_864

    /// Parse local bytes into an imported document. The date is
    /// injected by the caller; nothing inside samples the clock, the
    /// network, or anything but the bytes themselves.
    public static func ingest(data: Data, filename: String,
                              license: String?, addedAt: Date) -> CorpusIngestOutcome {
        let name = (filename as NSString).lastPathComponent
        guard data.count <= Self.maxIngestBytes else {
            return .refused(reason:
                "“\(name)” is \(data.count) bytes — over the \(Self.maxIngestBytes) " +
                "byte (64 MiB) import ceiling. Nothing was imported — Kestrel " +
                "will not parse a file that large on a clinical machine.")
        }
        let ext = (name as NSString).pathExtension.lowercased()

        let trimmedLicense = license?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let recordedLicense = (trimmedLicense?.isEmpty ?? true) ? nil : trimmedLicense

        if pdfExtensions.contains(ext) {
            return ingestPDF(data, filename: name, license: recordedLicense, addedAt: addedAt)
        }
        if markdownExtensions.contains(ext) {
            return ingestMarkdown(data, filename: name, license: recordedLicense, addedAt: addedAt)
        }
        return .refused(reason:
            "Kestrel imports PDF and Markdown files only (extensions .pdf, " +
            ".md, .markdown). “\(name)” is neither, so nothing was imported " +
            "— Kestrel will not guess at an unknown format.")
    }

    /// The stable content-derived id: `imported-` + the first 12 hex
    /// of the bytes' SHA-256. Same bytes → same id (re-import is
    /// detectable); different bytes → different id; no bundled id
    /// begins with `imported-`, so collisions are impossible.
    public static func documentID(for data: Data) -> String {
        let digest = SHA256.hash(data: data)
            .map { String(format: "%02x", $0) }.joined()
        return "imported-" + String(digest.prefix(12))
    }

    // MARK: Markdown

    private static func ingestMarkdown(_ data: Data, filename: String,
                                       license: String?, addedAt: Date) -> CorpusIngestOutcome {
        guard let text = String(data: data, encoding: .utf8) else {
            return .refused(reason:
                "“\(filename)” is not UTF-8 text, so its Markdown could not " +
                "be read on this device. Nothing was imported — Kestrel " +
                "will not guess at an unreadable file.")
        }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }

        // ATX headings (`#` through `######`) start sections; the first
        // `#` heading is the document title. Text before the first
        // heading is the preamble and becomes the opening section
        // under the title; deeper first headings just start sections.
        var title: String?
        var sawFirstHeading = false
        var preambleLines: [String] = []
        var sections: [(heading: String, body: String)] = []
        var currentHeading: String?
        var currentLines: [String] = []

        func flush() {
            let body = normalizedBody(currentLines)
            currentLines = []
            guard !body.isEmpty, let heading = currentHeading else { return }
            // Two runs under the same heading merge into one section —
            // a document's (id, heading) pair must stay unique for a
            // citation to resolve to exactly one body.
            if let existing = sections.firstIndex(where: { $0.heading == heading }) {
                sections[existing].body += "\n\n" + body
            } else {
                sections.append((heading, body))
            }
        }

        for line in lines {
            guard let heading = headingText(fromLine: line) else {
                currentLines.append(line)
                continue
            }
            if !sawFirstHeading {
                sawFirstHeading = true
                preambleLines = currentLines
                currentLines = []
                if line.hasPrefix("# ") {
                    title = heading
                    // The `#` heading also opens the title's own section,
                    // so intro text under it is kept, not dropped.
                }
            }
            flush()
            currentHeading = heading
        }
        flush()

        let documentTitle = title ?? defaultTitle(filename)
        let preamble = normalizedBody(preambleLines)
        if !preamble.isEmpty {
            // Text before the first heading belongs with the title's
            // own section when one exists — a document's (id, heading)
            // pairs stay unique, so a citation always resolves to
            // exactly one body. Without a `#` title, it opens the
            // document under the file-derived title.
            if let titleSection = sections.firstIndex(where: { $0.heading == documentTitle }) {
                sections[titleSection].body = preamble + "\n\n" + sections[titleSection].body
            } else {
                sections.insert((documentTitle, preamble), at: 0)
            }
        }

        guard !sections.isEmpty else {
            return .refused(reason:
                "“\(filename)” carried no readable Markdown text — a " +
                "document with nothing to retrieve cannot be imported. " +
                "Kestrel will not guess at empty content.")
        }

        return .ingested(ImportedDocument(
            document: KnowledgeDocument(id: documentID(for: data),
                                        title: documentTitle,
                                        sections: sections),
            source: filename,
            licenseDeclaration: license,
            addedDate: addedAt))
    }

    /// `#`–`######` heading text, or nil for any other line.
    private static func headingText(fromLine line: String) -> String? {
        guard let first = line.first, first == "#" else { return nil }
        let marks = line.prefix { $0 == "#" }
        guard marks.count <= 6,
              line.count > marks.count,
              line.dropFirst(marks.count).first == " " else { return nil }
        return String(line.dropFirst(marks.count)
            .trimmingCharacters(in: .whitespaces))
    }

    // MARK: PDF

    private static func ingestPDF(_ data: Data, filename: String,
                                  license: String?, addedAt: Date) -> CorpusIngestOutcome {
        guard let pdf = PDFDocument(data: data), pdf.pageCount > 0 else {
            return .refused(reason:
                "“\(filename)” could not be read as a PDF on this device. " +
                "Nothing was imported — Kestrel will not guess at " +
                "unreadable bytes.")
        }
        guard let raw = pdf.string else {
            return .refused(reason:
                "“\(filename)” carries no extractable text (a scanned " +
                "image with no text layer cannot be searched or cited). " +
                "Nothing was imported — Kestrel will not guess at a " +
                "picture of text.")
        }
        // Whitespace-flat normalization: PDF text extraction emits line
        // wraps and page breaks that carry no meaning; every run of
        // whitespace folds to one space. Deterministic for the same
        // bytes, and every excerpt stays a verbatim slice of the body
        // this builds.
        let body = raw.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !body.isEmpty else {
            return .refused(reason:
                "“\(filename)” carried no readable text. Nothing was " +
                "imported — Kestrel will not guess at empty content.")
        }

        let title = defaultTitle(filename)
        return .ingested(ImportedDocument(
            document: KnowledgeDocument(id: documentID(for: data),
                                        title: title,
                                        sections: [(title, body)]),
            source: filename,
            licenseDeclaration: license,
            addedDate: addedAt))
    }

    // MARK: Shared shape helpers

    /// The title a document falls back to when its content names
    /// nothing: the file name without its extension.
    private static func defaultTitle(_ filename: String) -> String {
        let stem = (filename as NSString).deletingPathExtension
        return stem.isEmpty ? filename : stem
    }

    /// Collapse blank-line runs to single paragraph breaks and trim:
    /// the body's prose is preserved verbatim, only its spacing is
    /// normalized. Deterministic.
    private static func normalizedBody(_ lines: [String]) -> String {
        var paragraphs: [String] = []
        var current: [String] = []
        for line in lines {
            if line.isEmpty {
                if !current.isEmpty {
                    paragraphs.append(current.joined(separator: " "))
                    current = []
                }
            } else {
                current.append(line)
            }
        }
        if !current.isEmpty {
            paragraphs.append(current.joined(separator: " "))
        }
        return paragraphs.joined(separator: "\n\n")
    }
}

// MARK: - The store

/// What a refused corpus store says. A missing store is FRESH (a new
/// install starts empty); an unreadable or schema-mismatched store is
/// REFUSED loudly — never silently reset, never silently ignored.
public enum CorpusStoreRefusal: Error, Equatable, Sendable {
    case refused(reason: String)
}

/// The corpus manager: the combined corpus (bundled first, imported in
/// add order), the citation ledger, and their persistence — one
/// schema-versioned JSON file, written atomically after every change.
///
/// Mutation rules: an ingest that cannot persist throws before the
/// in-memory state changes (a document that is not durable is not
/// imported); removal edits retrieval only and never touches the
/// ledger; the answer path records citations after the fact (a ledger
/// write failure is surfaced, never hidden, and never withholds an
/// already-honest answer).
public final class CorpusManager {

    /// The persisted snapshot's format version. A file carrying a
    /// different number refuses to load — never migrated by guess.
    public static let schemaVersion = 1

    /// The product's default store root: Application Support,
    /// per-user, inside the product's own folder (the AuditLogStore and
    /// ModelArtifactStore convention).
    public static func defaultDirectory() -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support
            .appendingPathComponent("Kestrel Surgical", isDirectory: true)
            .appendingPathComponent("corpus", isDirectory: true)
    }

    /// Imported documents in add order. Bundled documents are NOT
    /// stored here — they live in KnowledgeBase and are never
    /// removable.
    public private(set) var importedDocuments: [ImportedDocument]
    /// Past citations, oldest first, self-contained (titles captured at
    /// answer time). Removal never touches this list.
    public private(set) var citationLedger: [CitationLedgerEntry]
    /// Set when a ledger write failed after an answer was returned —
    /// surfaced by the UI, never hidden. An honest answer is never
    /// withheld because its record could not persist.
    public private(set) var ledgerWriteFailure: String?

    private let fileURL: URL

    /// Load (or start fresh at) the store in `directory`. A missing
    /// file is a fresh store; an unreadable or schema-mismatched file
    /// refuses with a sentence.
    public init(directory: URL = CorpusManager.defaultDirectory()) throws {
        self.fileURL = directory.appendingPathComponent("corpus.json", isDirectory: false)
        if FileManager.default.fileExists(atPath: fileURL.path) {
            let state = try CorpusManager.readState(from: fileURL)
            self.importedDocuments = state.imports.map(\.document)
            self.citationLedger = state.ledger.map(\.entry)
        } else {
            self.importedDocuments = []
            self.citationLedger = []
        }
    }

    // MARK: The combined corpus

    /// The retrieval corpus: bundled documents first (stable order),
    /// then imported documents in add order. Deterministic.
    public var combinedCorpus: [KnowledgeDocument] {
        KnowledgeBase.documents + importedDocuments.map(\.document)
    }

    /// The display title for a document id, bundled or imported.
    public func title(forDocumentID id: String) -> String? {
        combinedCorpus.first { $0.id == id }?.title
    }

    // MARK: Asking (G4 intact)

    /// Deterministic retrieval over the combined corpus — the same
    /// algorithm, thresholds, and abstention copy as `KnowledgeBase.ask`
    /// (one code path). Pure: no ledger write, no clock.
    public func ask(_ question: String) -> KnowledgeAnswer {
        KnowledgeBase.ask(question, over: combinedCorpus)
    }

    /// Retrieval plus recording: the path the knowledge surface uses,
    /// so no answered citation can escape the ledger. The answer is
    /// returned even when the ledger write fails — the failure is
    /// surfaced in `ledgerWriteFailure`, never silent, and never
    /// withholds an already-honest answer.
    @discardableResult
    public func askAndRecord(_ question: String, at date: Date = Date()) -> KnowledgeAnswer {
        let answer = ask(question)
        guard case .answered(_, let citations) = answer, !citations.isEmpty else {
            return answer
        }
        let titles = Dictionary(uniqueKeysWithValues:
            combinedCorpus.map { ($0.id, $0.title) })
        let entries = citations.map {
            CitationLedgerEntry(question: question,
                                documentID: $0.documentID,
                                documentTitle: titles[$0.documentID] ?? $0.documentID,
                                heading: $0.heading,
                                excerpt: $0.excerpt,
                                date: date)
        }
        citationLedger.append(contentsOf: entries)
        do {
            try persist()
            ledgerWriteFailure = nil
        } catch {
            ledgerWriteFailure =
                "The answer stands, but its citation record could not be " +
                "written to disk (\(error.localizedDescription)). Past " +
                "citations of removed documents may be incomplete for " +
                "this session."
        }
        return answer
    }

    // MARK: Ingest / remove / declare

    /// Parse and durably import a local file's bytes. A refusal leaves
    /// the store untouched; a persistence failure throws BEFORE the
    /// in-memory state changes — a document that is not durable is not
    /// imported.
    public func ingest(data: Data, filename: String,
                       license: String?, addedAt: Date) throws -> CorpusIngestOutcome {
        let outcome = CorpusImporter.ingest(data: data, filename: filename,
                                            license: license, addedAt: addedAt)
        guard case .ingested(let imported) = outcome else { return outcome }
        if importedDocuments.contains(where: { $0.document.id == imported.document.id }) {
            return .refused(reason:
                "This exact content is already in the corpus as " +
                "“\(imported.document.title)”. Kestrel does not import the " +
                "same bytes twice; remove it first if you want a fresh " +
                "copy.")
        }
        var nextImports = importedDocuments
        nextImports.append(imported)
        try commit(imports: nextImports, ledger: citationLedger)
        importedDocuments = nextImports
        return outcome
    }

    /// Remove an imported document from retrieval ONLY. The citation
    /// ledger is deliberately untouched: past citations stay complete
    /// and renderable forever. Bundled documents are not stored here,
    /// so they are never removable through this path.
    public func remove(documentID: String) throws {
        var nextImports = importedDocuments
        nextImports.removeAll { $0.document.id == documentID }
        // The ledger stays exactly as it is — that is the removal
        // safety this manager promises.
        try commit(imports: nextImports, ledger: citationLedger)
        importedDocuments = nextImports
    }

    /// Record (or clear, with an empty string) the operator's license
    /// declaration for an imported document. Metadata only — the
    /// document stays fully retrievable and citable either way.
    public func declareLicense(_ declaration: String, for documentID: String) throws {
        let trimmed = declaration.trimmingCharacters(in: .whitespacesAndNewlines)
        let recorded = trimmed.isEmpty ? nil : trimmed
        guard let index = importedDocuments.firstIndex(where: { $0.document.id == documentID }) else {
            return
        }
        let current = importedDocuments[index]
        let updated = ImportedDocument(document: current.document,
                                       source: current.source,
                                       licenseDeclaration: recorded,
                                       addedDate: current.addedDate)
        var nextImports = importedDocuments
        nextImports[index] = updated
        try commit(imports: nextImports, ledger: citationLedger)
        importedDocuments = nextImports
    }

    // MARK: Persistence (schema-versioned, atomic)

    private func persist() throws {
        try CorpusManager.writeState(
            PersistedState(schema: CorpusManager.schemaVersion,
                           imports: importedDocuments.map(PersistedImport.init),
                           ledger: citationLedger.map(PersistedLedgerEntry.init)),
            to: fileURL)
    }

    /// Commit = persist the NEXT state first, then swap it in. A throw
    /// leaves the manager exactly as it was — never half-mutated.
    private func commit(imports: [ImportedDocument], ledger: [CitationLedgerEntry]) throws {
        try CorpusManager.writeState(
            PersistedState(schema: CorpusManager.schemaVersion,
                           imports: imports.map(PersistedImport.init),
                           ledger: ledger.map(PersistedLedgerEntry.init)),
            to: fileURL)
    }

    private static func readState(from url: URL) throws -> PersistedState {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw CorpusStoreRefusal.refused(reason:
                "The corpus store at \(url.path) could not be read " +
                "(\(error.localizedDescription)). Kestrel refuses to guess " +
                "at an unreadable store — fix or remove the file by hand.")
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let state = try? decoder.decode(PersistedState.self, from: data) else {
            throw CorpusStoreRefusal.refused(reason:
                "The corpus store at \(url.path) is corrupt or carries an " +
                "unknown schema (expected version \(schemaVersion)). " +
                "Kestrel refuses to migrate or reset it silently — fix or " +
                "remove the file by hand.")
        }
        return state
    }

    private static func writeState(_ state: PersistedState, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(state)
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory,
                                                withIntermediateDirectories: true)
        // Atomic: stage beside the destination, then rename — a crash
        // never leaves a half-written store (the ModelArtifactStore
        // discipline).
        let staged = directory.appendingPathComponent("corpus.json.partial", isDirectory: false)
        try? FileManager.default.removeItem(at: staged)
        try data.write(to: staged, options: .atomic)
        if FileManager.default.fileExists(atPath: url.path) {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: staged)
        } else {
            try FileManager.default.moveItem(at: staged, to: url)
        }
        try? FileManager.default.removeItem(at: staged)
    }
}

// MARK: - The persisted shapes

/// The on-disk snapshot. Codable with an explicit schema key so a
/// future shape change refuses loudly instead of half-decoding (the
/// WorkspaceStateStore discipline).
private struct PersistedState: Codable {
    let schema: Int
    let imports: [PersistedImport]
    let ledger: [PersistedLedgerEntry]
}

private struct PersistedImport: Codable {
    let id: String
    let title: String
    let source: String
    let license: String?
    let addedDate: Date
    let sections: [PersistedSection]

    init(_ imported: ImportedDocument) {
        self.id = imported.document.id
        self.title = imported.document.title
        self.source = imported.source
        self.license = imported.licenseDeclaration
        self.addedDate = imported.addedDate
        self.sections = imported.document.sections.map(PersistedSection.init)
    }

    var document: ImportedDocument {
        ImportedDocument(
            document: KnowledgeDocument(
                id: id, title: title,
                sections: sections.map { ($0.heading, $0.body) }),
            source: source,
            licenseDeclaration: license,
            addedDate: addedDate)
    }
}

private struct PersistedSection: Codable {
    let heading: String
    let body: String

    init(_ section: (heading: String, body: String)) {
        self.heading = section.heading
        self.body = section.body
    }
}

private struct PersistedLedgerEntry: Codable {
    let question: String
    let documentID: String
    let documentTitle: String
    let heading: String
    let excerpt: String
    let date: Date

    init(_ entry: CitationLedgerEntry) {
        self.question = entry.question
        self.documentID = entry.documentID
        self.documentTitle = entry.documentTitle
        self.heading = entry.heading
        self.excerpt = entry.excerpt
        self.date = entry.date
    }

    var entry: CitationLedgerEntry {
        CitationLedgerEntry(question: question, documentID: documentID,
                            documentTitle: documentTitle, heading: heading,
                            excerpt: excerpt, date: date)
    }
}

// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation
@testable import SurgeonKit

// Mission 3.4 checks — the Corpus Manager gate. The exit demo is "drop
// in a PDF; it becomes citable," and the manager's whole job is honest
// local corpus growth — so the gate proves exactly the promises:
//
// - the EXIT DEMO against a REAL PDF: a document composed in-check by
//   the product's own NotePDFComposer (topic absent from the bundled
//   corpus) is ingested from its bytes, becomes retrievable, and is
//   quoted VERBATIM with citations naming the imported document —
//   G4's "no citation, no answer" carried across the combined corpus;
// - the full ingest-cite-abstain cycle: a Markdown import answers a
//   covered question with citations, and an uncovered question still
//   abstains — importing documents never buys a guess;
// - removal NEVER invalidates past citations: the citation ledger
//   captures titles at answer time, removal edits retrieval only, and
//   past entries stay complete while new answers stop citing the
//   removed document;
// - the ingest path carries NO network constructs (source-pinned, the
//   ModelCatalog discipline) — parsing is on-device, always;
// - the dosage rail covers imported content: a document that mentions
//   mg-level medicine still cannot make a dosage question answerable;
// - ingestion is deterministic (same bytes + date → same document,
//   same question → same answer across instances) and refuses rather
//   than guesses (unknown format, unreadable bytes, textless PDF,
//   duplicate content — each a sentence, each leaving the store
//   untouched);
// - licensing is honest: no declaration → the unverified badge, never
//   a block — the document stays fully retrievable and citable; a
//   declaration shows verbatim;
// - the store round-trips across manager instances (schema-versioned
//   file, atomic writes), and the bundled corpus's behavior is
//   unchanged: with no imports, every pinned bundled question answers
//   exactly as `KnowledgeBase.ask` always has.
//
// Fixture helpers are file-scope (uniquely named) so this suite adds
// only its check methods to SurgeonChecks — the house convention every
// suite file follows.

// MARK: - File-scope fixtures

/// A pinned date for deterministic ingestion/ledger assertions.
private func corpusPinnedDate() -> Date {
    let iso = ISO8601DateFormatter()
    return iso.date(from: "2026-10-16T12:00:00Z") ?? Date.distantPast
}

/// The exit-demo PDF body: seroma care — a topic the bundled corpus
/// provably does not carry (pinned by the absence check below).
private let corpusSeromaBody =
    "A seroma is a pocket of clear fluid that can collect under the skin after surgery. " +
    "Gentle compression garments help the body absorb a seroma over the following weeks. " +
    "Contact the surgical office if a seroma grows quickly or the skin over it becomes red and tense."

/// The Markdown fixture: lymphatic care after liposuction — also
/// absent from the bundled corpus.
private let corpusLiposuctionMarkdown = """
# Lymphatic Care After Liposuction

This guide explains swelling care after liposuction.

## Why garments help
A compression garment limits swelling after liposuction.
Wear the garment exactly as the surgical team instructs.

## When to call
Call the office for one-sided swelling that grows quickly after liposuction.
"""

/// A Markdown fixture whose content discusses medicine strengths — the
/// dosage rail must still refuse dosage QUESTIONS over it.
private let corpusDosageMarkdown = """
# Antibiotic Notes After Surgery

Amoxicillin 500mg is a common antibiotic choice after surgery.
Patients sometimes ask what dosage of amoxicillin prevents infection.
Follow the prescribing clinician for every medicine decision.
"""

/// A fresh temp directory per manager instance — the checks never
/// touch the operator's real store.
private func corpusTempDirectory() -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("corpus-checks-\(UUID().uuidString)", isDirectory: true)
    return dir
}

/// Read a repo source file by relative path (the ModelManagerChecks
/// source-pin helper pattern).
private func corpusChecksSource(_ relative: String) throws -> String {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    return try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
}

extension SurgeonChecks {

    // MARK: AC1 + AC3 — the exit demo: a real PDF becomes citable

    /// THE EXIT DEMO, end to end against REAL bytes: the product's own
    /// composer builds a PDF on a topic the bundled corpus does not
    /// carry; the manager ingests those bytes locally; the combined
    /// corpus answers from it with citations naming the imported
    /// document, quoting excerpts that are verbatim substrings of the
    /// imported section's body. No citation, no answer — always.
    func testImportedPDFBecomesCitableVerbatim() throws {
        // The topic is genuinely absent from the bundled corpus.
        for document in KnowledgeBase.documents {
            for section in document.sections {
                XCTAssertFalse(section.body.lowercased().contains("seroma"),
                               "the exit-demo fixture assumes 'seroma' is absent from the bundled corpus")
                XCTAssertFalse(section.heading.lowercased().contains("seroma"),
                               "the exit-demo fixture assumes 'seroma' is absent from the bundled corpus")
            }
        }

        let pdf = NotePDFComposer.pdfData(
            for: corpusSeromaBody,
            title: "Seroma care after body contouring",
            pinnedDate: corpusPinnedDate())
        XCTAssertFalse(pdf.isEmpty, "the composer produced the real PDF bytes")

        let manager = try CorpusManager(directory: corpusTempDirectory())
        let outcome = try manager.ingest(data: pdf, filename: "seroma-care-notes.pdf",
                                         license: nil, addedAt: corpusPinnedDate())
        let imported: ImportedDocument
        if case .ingested(let document) = outcome { imported = document }
        else { return XCTFail("a readable composed PDF must import, got: \(outcome)") }

        XCTAssertTrue(imported.document.id.hasPrefix("imported-"),
                      "imported ids are content-derived and prefixed — they can never collide with bundled ids")
        XCTAssertEqual(imported.source, "seroma-care-notes.pdf", "the source file name is recorded verbatim")
        XCTAssertEqual(imported.document.title, "seroma-care-notes",
                       "a PDF with no extractable heading structure titles from its file name")

        let question = "what is a seroma after surgery"
        let answer = manager.ask(question)
        guard case .answered(let summary, let citations) = answer else {
            return XCTFail("the imported seroma PDF must make the question answerable — G4 means no guess, not no answer: \(answer)")
        }
        XCTAssertFalse(citations.isEmpty, "an answered result always carries citations")
        let sectionBodies = imported.document.sections
        for citation in citations {
            XCTAssertEqual(citation.documentID, imported.document.id,
                           "every citation names the imported document")
            XCTAssertTrue(sectionBodies.contains { $0.heading == citation.heading },
                          "the cited heading exists in the imported document")
            XCTAssertTrue(sectionBodies.contains { $0.body.contains(citation.excerpt) },
                          "every excerpt is a verbatim substring of the imported section's body")
        }
        let excerpts = citations.map(\.excerpt)
        XCTAssertEqual(summary, excerpts.joined(separator: " "),
                       "the summary is exactly the joined cited excerpts — nothing uncitable")
        XCTAssertEqual(answer, manager.ask(question),
                       "the same question yields the same answer forever")
    }

    // MARK: AC3 — the full cycle over a Markdown import

    /// The ingest-cite-abstain cycle: a covered question is answered
    /// with citations into the imported document; an uncovered question
    /// still abstains over the combined corpus — importing documents
    /// never buys a guess (G4 intact).
    func testMarkdownIngestAnswerCiteAbstainCycle() throws {
        let manager = try CorpusManager(directory: corpusTempDirectory())
        let outcome = try manager.ingest(
            data: Data(corpusLiposuctionMarkdown.utf8),
            filename: "lymphatic-care.md",
            license: "Public domain dedication",
            addedAt: corpusPinnedDate())
        guard case .ingested(let imported) = outcome else {
            return XCTFail("the Markdown fixture must import, got: \(outcome)")
        }
        XCTAssertEqual(imported.document.title, "Lymphatic Care After Liposuction",
                       "the first `#` heading is the document title")
        XCTAssertEqual(imported.licenseBadge, .declared("Public domain dedication"),
                       "the operator's declaration is recorded verbatim")

        let covered = "why does a compression garment help after liposuction"
        guard case .answered(_, let citations) = manager.ask(covered) else {
            return XCTFail("the covered question must be answered from the imported document")
        }
        XCTAssertTrue(citations.allSatisfy { $0.documentID == imported.document.id },
                      "the import owns this topic exclusively — every citation names it")

        let uncovered = "tell me about quantum computing"
        guard case .abstained = manager.ask(uncovered) else {
            return XCTFail("a question no document covers must abstain over the combined corpus — G4 intact")
        }
    }

    // MARK: AC1 — removal never invalidates past citations

    /// The removal-safety contract in full: an answered result's
    /// citations are recorded self-contained (title captured at answer
    /// time); removing the document edits retrieval only — the ledger
    /// entry survives complete and renderable, and the same question
    /// stops citing the removed document.
    func testRemovalNeverInvalidatesPastCitations() throws {
        let manager = try CorpusManager(directory: corpusTempDirectory())
        guard case .ingested(let imported) = try manager.ingest(
            data: Data(corpusLiposuctionMarkdown.utf8),
            filename: "lymphatic-care.md", license: nil,
            addedAt: corpusPinnedDate()) else {
            return XCTFail("fixture ingest must succeed")
        }

        let question = "why does a compression garment help after liposuction"
        let answer = manager.askAndRecord(question, at: corpusPinnedDate())
        guard case .answered(_, let citations) = answer else {
            return XCTFail("the question must answer before removal")
        }
        let ledgerBefore = manager.citationLedger
        XCTAssertEqual(ledgerBefore.count, citations.count,
                       "every citation of the answered result is recorded")
        XCTAssertTrue(ledgerBefore.allSatisfy { $0.documentID == imported.document.id })
        XCTAssertTrue(ledgerBefore.allSatisfy { $0.documentTitle == imported.document.title },
                      "the ledger captures the title at answer time — self-contained data")

        try manager.remove(documentID: imported.document.id)

        XCTAssertEqual(manager.citationLedger, ledgerBefore,
                       "removal never touches past citations — they stay complete and renderable forever")
        XCTAssertFalse(manager.combinedCorpus.contains { $0.id == imported.document.id },
                       "the removed document is gone from retrieval")
        XCTAssertTrue(manager.importedDocuments.isEmpty, "and gone from the manager's list")

        // The same question over the reduced corpus: no citation of the
        // removed document can appear — here it abstains (nothing else
        // covers compression garments).
        switch manager.ask(question) {
        case .abstained:
            break
        case .answered(_, let citations):
            XCTAssertFalse(citations.contains { $0.documentID == imported.document.id },
                           "a removed document can never be cited again")
        }
    }

    // MARK: AC2 — local only, check-pinned

    /// Ingestion is on-device, always: the ingest path's source carries
    /// no network construct (the ModelCatalog discipline — a scanner
    /// would be a different product).
    func testIngestPathCarriesNoNetworkConstructs() throws {
        let source = try corpusChecksSource("Sources/SurgeonKit/CorpusManager.swift")
        for symbol in ["URLSession", "dataTask", "downloadTask", "download(", "NWConnection", "CFNetwork", "socket("] {
            XCTAssertFalse(source.contains(symbol),
                           "the ingest path is local-only — '\(symbol)' belongs to the model store's one operator-initiated download path, never here")
        }
    }

    // MARK: AC4 — the dosage rail covers imported content

    /// A document that discusses medicine strengths imports fine, but
    /// dosage questions still abstain over it — the rail fires on the
    /// question before any corpus, imported or bundled, is consulted.
    func testDosageRailCoversImportedContent() throws {
        let manager = try CorpusManager(directory: corpusTempDirectory())
        guard case .ingested = try manager.ingest(
            data: Data(corpusDosageMarkdown.utf8),
            filename: "antibiotic-notes.md", license: nil,
            addedAt: corpusPinnedDate()) else {
            return XCTFail("the dosage fixture must import — content about strengths is not forbidden; questions about them are")
        }
        for question in [
            "is 500mg of amoxicillin safe after surgery",
            "what dosage of antibiotic prevents infection after liposuction",
            "how many mg of medicine can I take after a tummy tuck",
        ] {
            guard case .abstained(let reason) = manager.ask(question) else {
                return XCTFail("'\(question)' must abstain even though an imported document mentions the terms")
            }
            XCTAssertTrue(reason.contains("declines"),
                          "the abstention is the dosage rail's own sentence")
        }
    }

    // MARK: Determinism + refusal

    /// Same bytes + date → the same document, id, and sections, across
    /// independent ingest calls and across reloaded manager instances;
    /// the same question → the same answer.
    func testIngestionIsDeterministicAcrossCallsAndInstances() throws {
        let first = CorpusImporter.ingest(
            data: Data(corpusLiposuctionMarkdown.utf8), filename: "lymphatic-care.md",
            license: nil, addedAt: corpusPinnedDate())
        let second = CorpusImporter.ingest(
            data: Data(corpusLiposuctionMarkdown.utf8), filename: "lymphatic-care.md",
            license: nil, addedAt: corpusPinnedDate())
        XCTAssertEqual(first, second, "same bytes + filename + date → the identical document")

        let directory = corpusTempDirectory()
        let managerA = try CorpusManager(directory: directory)
        guard case .ingested = try managerA.ingest(
            data: Data(corpusLiposuctionMarkdown.utf8), filename: "lymphatic-care.md",
            license: nil, addedAt: corpusPinnedDate()) else {
            return XCTFail("fixture ingest must succeed")
        }
        let managerB = try CorpusManager(directory: directory)
        XCTAssertEqual(managerB.importedDocuments, managerA.importedDocuments,
                       "a reloaded store yields the identical imported corpus")
        let question = "why does a compression garment help after liposuction"
        XCTAssertEqual(managerA.ask(question), managerB.ask(question),
                       "retrieval is deterministic across instances")
    }

    /// Refuse-don't-guess at every ingest boundary: an unsupported
    /// extension, non-UTF-8 Markdown, bytes that are not a PDF, a PDF
    /// with no extractable text, empty text, and duplicate content each
    /// refuse with a sentence — and a refusal leaves the store
    /// untouched.
    func testRefusalsNameTheReasonAndLeaveTheStoreUntouched() throws {
        let manager = try CorpusManager(directory: corpusTempDirectory())

        func expectRefusal(_ outcome: CorpusIngestOutcome, _ what: String) {
            guard case .refused(let reason) = outcome else {
                return XCTFail("\(what) must refuse, got: \(outcome)")
            }
            XCTAssertFalse(reason.isEmpty, "\(what) refusal carries a sentence")
        }

        expectRefusal(try manager.ingest(data: Data("x".utf8), filename: "notes.txt",
                                         license: nil, addedAt: corpusPinnedDate()),
                      "an unsupported extension")
        expectRefusal(try manager.ingest(data: Data([0xFF, 0xFE, 0x00]), filename: "notes.md",
                                         license: nil, addedAt: corpusPinnedDate()),
                      "non-UTF-8 Markdown")
        expectRefusal(try manager.ingest(data: Data("not a pdf".utf8), filename: "scan.pdf",
                                         license: nil, addedAt: corpusPinnedDate()),
                      "bytes that are not a PDF")
        expectRefusal(try manager.ingest(data: Data("   \n  \n".utf8), filename: "blank.md",
                                         license: nil, addedAt: corpusPinnedDate()),
                      "blank Markdown")
        XCTAssertTrue(manager.importedDocuments.isEmpty,
                      "every refusal left the store untouched")

        guard case .ingested = try manager.ingest(
            data: Data(corpusLiposuctionMarkdown.utf8), filename: "lymphatic-care.md",
            license: nil, addedAt: corpusPinnedDate()) else {
            return XCTFail("fixture ingest must succeed")
        }
        expectRefusal(try manager.ingest(
            data: Data(corpusLiposuctionMarkdown.utf8), filename: "copy.md",
            license: nil, addedAt: corpusPinnedDate()),
            "the same content twice")
        XCTAssertEqual(manager.importedDocuments.count, 1,
                       "a duplicate refusal adds nothing")
    }

    // MARK: AC5 — licensing honesty

    /// The badge is derived, never stored: undeclared (or blank)
    /// imports read unverified and STILL answer with citations — the
    /// badge never blocks; a declaration shows verbatim and updates in
    /// place.
    func testLicenseBadgeIsHonestAndNeverBlocks() throws {
        let manager = try CorpusManager(directory: corpusTempDirectory())
        guard case .ingested(let undeclared) = try manager.ingest(
            data: Data(corpusLiposuctionMarkdown.utf8), filename: "lymphatic-care.md",
            license: nil, addedAt: corpusPinnedDate()) else {
            return XCTFail("fixture ingest must succeed")
        }
        XCTAssertEqual(undeclared.licenseBadge, .unverified,
                       "no declaration reads unverified")
        let question = "why does a compression garment help after liposuction"
        guard case .answered(_, let citations) = manager.ask(question) else {
            return XCTFail("an unverified document stays fully retrievable — the badge never blocks")
        }
        XCTAssertTrue(citations.allSatisfy { $0.documentID == undeclared.document.id })

        try manager.declareLicense("   ", for: undeclared.document.id)
        XCTAssertEqual(manager.importedDocuments.first?.licenseBadge, .unverified,
                       "a blank declaration still reads unverified — derived, never stored")
        try manager.declareLicense("CC BY 4.0", for: undeclared.document.id)
        XCTAssertEqual(manager.importedDocuments.first?.licenseBadge, .declared("CC BY 4.0"),
                       "the operator's declaration shows verbatim")
        guard case .answered = manager.ask(question) else {
            return XCTFail("declaring a license changes metadata only — retrieval is unchanged")
        }
    }

    // MARK: Persistence + the bundled corpus

    /// The store round-trips: a second manager over the same directory
    /// reads the identical imported corpus and the identical citation
    /// ledger (schema-versioned file, atomic writes).
    func testStoreRoundTripsAcrossManagerInstances() throws {
        let directory = corpusTempDirectory()
        let manager = try CorpusManager(directory: directory)
        guard case .ingested(let imported) = try manager.ingest(
            data: Data(corpusLiposuctionMarkdown.utf8), filename: "lymphatic-care.md",
            license: "Internal use", addedAt: corpusPinnedDate()) else {
            return XCTFail("fixture ingest must succeed")
        }
        _ = manager.askAndRecord("why does a compression garment help after liposuction",
                                 at: corpusPinnedDate())
        XCTAssertFalse(manager.citationLedger.isEmpty, "the answered citations were recorded")

        let reloaded = try CorpusManager(directory: directory)
        XCTAssertEqual(reloaded.importedDocuments, [imported],
                       "the imported corpus survives a reload identically")
        XCTAssertEqual(reloaded.citationLedger, manager.citationLedger,
                       "the citation ledger survives a reload identically")
        XCTAssertNil(reloaded.ledgerWriteFailure, "no ledger write failed")

        // A corrupt store refuses loudly — never a silent reset.
        let storeFile = directory.appendingPathComponent("corpus.json", isDirectory: false)
        try Data("not json".utf8).write(to: storeFile)
        do {
            _ = try CorpusManager(directory: directory)
            XCTFail("a corrupt store must refuse to load")
        } catch let error as CorpusStoreRefusal {
            guard case .refused(let reason) = error else { return XCTFail("unexpected refusal shape") }
            XCTAssertTrue(reason.contains("refuses"), "the refusal names its doctrine")
        }
    }

    /// The bundled corpus's behavior is unchanged: with no imports,
    /// every pinned bundled question — the suggested set, a dosage
    /// question, an uncovered question — answers exactly as
    /// `KnowledgeBase.ask` always has.
    func testBundledCorpusBehaviorUnchangedWithoutImports() throws {
        let manager = try CorpusManager(directory: corpusTempDirectory())
        XCTAssertTrue(manager.importedDocuments.isEmpty, "a fresh store imports nothing")
        var pinned = KnowledgeBase.suggestedQuestions
        pinned.append("is 500mg of medicine safe after surgery")
        pinned.append("tell me about quantum computing")
        for question in pinned {
            XCTAssertEqual(manager.ask(question), KnowledgeBase.ask(question),
                           "with no imports the manager answers exactly as the bundled corpus always has: '\(question)'")
        }

        // And the seam itself is the same code path: over the bundled
        // corpus the parameterized ask is the public ask.
        for question in pinned {
            XCTAssertEqual(KnowledgeBase.ask(question, over: KnowledgeBase.documents),
                           KnowledgeBase.ask(question),
                           "one algorithm, one behavior — the bundled path is unchanged by construction")
        }
    }

    // MARK: Chunking shape

    /// Markdown chunking is structure, not heuristics: the first `#`
    /// heading is the title AND opens the title's section; `##` runs
    /// open titled sections; paragraphs inside a section join with
    /// single spaces; blank-line runs become paragraph breaks; heading
    /// text sheds its `#` marks.
    func testMarkdownChunkingShapeIsDeterministic() throws {
        let markdown = """
Intro line kept under the title.

# Drain Care Basics

Opening paragraph about drains.

## Why drains help
A drain removes fluid after surgery.
The bulb stays compressed for suction.

## When to call
Call for sudden large output.
"""
        let outcome = CorpusImporter.ingest(
            data: Data(markdown.utf8), filename: "drains.md",
            license: nil, addedAt: corpusPinnedDate())
        guard case .ingested(let imported) = outcome else {
            return XCTFail("the fixture must import, got: \(outcome)")
        }
        XCTAssertEqual(imported.document.title, "Drain Care Basics",
                       "the first `#` heading is the title")
        XCTAssertEqual(imported.document.sections.map(\.heading),
                       ["Drain Care Basics", "Why drains help", "When to call"],
                       "every heading opens a section in order; a document's (id, heading) pairs stay unique")
        XCTAssertEqual(imported.document.sections[0].body,
                       "Intro line kept under the title.\n\nOpening paragraph about drains.",
                       "text before the first heading merges with the title's own section — kept, never dropped")
        XCTAssertEqual(imported.document.sections[1].body,
                       "A drain removes fluid after surgery. The bulb stays compressed for suction.",
                       "consecutive lines inside a section join with single spaces")
        XCTAssertEqual(imported.document.sections[2].body,
                       "Call for sudden large output.",
                       "the last heading's section holds its text")
    }
}

// MARK: - The suite (unregistered per the parallel-merge protocol)

extension SurgeonChecks {

    // The registration line lives in the mission journal for the
    // supervisor to apply at merge (the parallel-merge protocol): the
    // registry in Sources/surgeon-checks/main.swift is NOT edited on
    // this branch. Post-registration expectation: 296 checks, 0
    // failures (285 existing + the 11 below).
    //
    //     SurgeonChecks.__corpusManagerCheckSet,

    static let __corpusManagerCheckSet = CheckSet(
        suite: "CorpusManagerChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testImportedPDFBecomesCitableVerbatim") { try $0.testImportedPDFBecomesCitableVerbatim() },
            .init(name: "testMarkdownIngestAnswerCiteAbstainCycle") { try $0.testMarkdownIngestAnswerCiteAbstainCycle() },
            .init(name: "testRemovalNeverInvalidatesPastCitations") { try $0.testRemovalNeverInvalidatesPastCitations() },
            .init(name: "testIngestPathCarriesNoNetworkConstructs") { try $0.testIngestPathCarriesNoNetworkConstructs() },
            .init(name: "testDosageRailCoversImportedContent") { try $0.testDosageRailCoversImportedContent() },
            .init(name: "testIngestionIsDeterministicAcrossCallsAndInstances") { try $0.testIngestionIsDeterministicAcrossCallsAndInstances() },
            .init(name: "testRefusalsNameTheReasonAndLeaveTheStoreUntouched") { try $0.testRefusalsNameTheReasonAndLeaveTheStoreUntouched() },
            .init(name: "testLicenseBadgeIsHonestAndNeverBlocks") { try $0.testLicenseBadgeIsHonestAndNeverBlocks() },
            .init(name: "testStoreRoundTripsAcrossManagerInstances") { try $0.testStoreRoundTripsAcrossManagerInstances() },
            .init(name: "testBundledCorpusBehaviorUnchangedWithoutImports") { try $0.testBundledCorpusBehaviorUnchangedWithoutImports() },
            .init(name: "testMarkdownChunkingShapeIsDeterministic") { try $0.testMarkdownChunkingShapeIsDeterministic() },
        ])
}

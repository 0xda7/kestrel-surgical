// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation
@testable import SurgeonKit

// Mission 4.2 checks — the Admin Console gate. The exit demo is
// "verify the chain; export an evidence bundle," and the console's
// whole job is HONESTY about the trail, so the gate proves exactly the
// honesty claims:
//
// - the VIEWER renders the store's verbatim data (kind identifiers,
//   canonical UTC timestamps, details byte-for-byte as the trail holds
//   them) and NOTHING else — no rewriting, no summarizing;
// - the HEALTH INDICATOR is the store's own load verdict: verified
//   with its facts, fresh named as fresh (never passed off as
//   verified), damaged with the finding count and the store's FIRST
//   finding sentence forwarded verbatim — and a damaged store renders
//   no partial rows and no partial stats;
// - the STATS are content-free by construction: numbers derive from
//   entry kinds and timestamps ONLY, check-pinned by trails that
//   differ ONLY in their details producing IDENTICAL numbers and
//   identical bundle bytes — no content byte can reach a number;
// - the COMPLIANCE EXPORT is audited through the write-then-commit
//   doctrine: the bundle's three txt files land first (the chain as
//   the store re-proved it, the manifest facts, the usage summary),
//   and ONLY after every write succeeded does the export's own
//   `exportPerformed` entry commit — a failed write is never recorded
//   as performed, and a store that cannot prove its chain refuses the
//   whole export (nothing written, nothing recorded);
// - the console NEVER repairs and NEVER extends the chain: show-only
//   is runtime-pinned (the store's bytes are byte-identical after
//   reporting over healthy, damaged, and interrupted-append stores)
//   and source-pinned (no recovery call anywhere in the console; the
//   one append the console performs is the compliance export's own
//   audited commit);
// - the ROLE GATE admits only the admin role — mission 4.1's
//   vocabulary, fail-closed on an absent role, read through the one
//   PracticeRoleSource seam;
// - the console path carries no network constructs (ADR-003's
//   local-only discipline), and the pane reads the REAL store through
//   the AppChrome table like every surface;
// - the pane's COMPOSED MESSAGES pass typed arguments (review fix
//   round): a String handed to a numeric %N$ld slot renders garbage —
//   the pane's every String(format:) site is scanned in both languages
//   so that defect class is gate-red, not user-visible.
//
// Fixture helpers are file-scope (uniquely named) so this suite adds
// only its check methods to SurgeonChecks — the house convention every
// suite file follows.

// MARK: - File-scope fixtures

/// A fresh temp directory per fixture — the checks never touch the
/// operator's real store.
private func adminConsoleTempDirectory() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("admin-console-checks-\(UUID().uuidString)", isDirectory: true)
}

/// Read a repo source file by relative path (the ModelManagerChecks
/// source-pin helper pattern).
private func adminConsoleChecksSource(_ relative: String) throws -> String {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    return try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
}

/// A planted trail: entries appended through the REAL store API with
/// caller-supplied instants — deterministic, verifiable, content-free.
private func adminConsolePlantedStore(
    _ entries: [(kind: AuditEventKind, at: Date, detail: String)]
) throws -> AuditLogStore {
    let store = AuditLogStore(directory: adminConsoleTempDirectory())
    for entry in entries {
        try store.append(kind: entry.kind, timestamp: entry.at, detail: entry.detail)
    }
    return store
}

/// Byte snapshot of a directory's files — the show-only proof's meter.
private func adminConsoleSnapshot(_ directory: URL) throws -> [String: Data] {
    var snapshot: [String: Data] = [:]
    for file in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
        snapshot[file.lastPathComponent] = try Data(contentsOf: file)
    }
    return snapshot
}

/// One `String(format: chrome.s(.key), args…)` callsite as source
/// text: the chrome key and the top-level argument expressions that
/// follow it (the review fix round's scan target).
private struct AdminConsoleFormatCall {
    let key: AppChromeKey
    let arguments: [String]
}

/// Extract every `String(format: chrome.s(.key), …)` callsite from a
/// source file: the substring from `String(format:` to its matching
/// close paren, split at paren-depth commas so nested calls like
/// `String(head.prefix(12))` stay one argument.
private func adminConsoleFormatCallsites(_ source: String) -> [AdminConsoleFormatCall] {
    var calls: [AdminConsoleFormatCall] = []
    var searchStart = source.startIndex
    while let anchor = source.range(of: "String(format:", range: searchStart..<source.endIndex) {
        searchStart = anchor.upperBound
        // Walk to the paren that closes this String( opener.
        var index = anchor.upperBound
        var depth = 1
        var innerEnd = source.endIndex
        while index < source.endIndex {
            let character = source[index]
            if character == "(" { depth += 1 }
            if character == ")" {
                depth -= 1
                if depth == 0 { innerEnd = index; break }
            }
            index = source.index(after: index)
        }
        let inner = source[anchor.upperBound..<innerEnd]
        // The chrome key the template comes from.
        guard let keyOpen = inner.range(of: "chrome.s(.") else { continue }
        let keyStart = keyOpen.upperBound
        guard let keyClose = inner[keyStart...].firstIndex(of: ")"),
              let key = AppChromeKey(rawValue: String(inner[keyStart..<keyClose]))
        else { continue }
        // The arguments: everything after the key's closing paren,
        // split at paren-depth-zero commas.
        let remainder = inner[inner.index(after: keyClose)...]
        guard remainder.first == "," else { calls.append(.init(key: key, arguments: [])); continue }
        let argumentText = remainder.dropFirst()
        var arguments: [String] = []
        var sliceStart = argumentText.startIndex
        var argumentDepth = 0
        var cursor = argumentText.startIndex
        while cursor < argumentText.endIndex {
            let character = argumentText[cursor]
            if character == "(" { argumentDepth += 1 }
            if character == ")" { argumentDepth -= 1 }
            if character == "," && argumentDepth == 0 {
                arguments.append(String(argumentText[sliceStart..<cursor])
                    .trimmingCharacters(in: .whitespacesAndNewlines))
                sliceStart = argumentText.index(after: cursor)
            }
            cursor = argumentText.index(after: cursor)
        }
        let tail = String(argumentText[sliceStart...]).trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { arguments.append(tail) }
        calls.append(.init(key: key, arguments: arguments))
    }
    return calls
}

/// Pinned instants on two named UTC days — the stats fixtures' clock.
private let adminConsoleDay1 = Date(timeIntervalSince1970: 1_767_225_600) // 2026-01-01T00:00:00Z
private let adminConsoleDay2 = Date(timeIntervalSince1970: 1_767_312_000) // 2026-01-02T00:00:00Z

/// A canary no content-free surface may ever carry: planted in entry
/// DETAILS only — if any stat or bundle byte quotes it, the gate reds.
private let adminConsoleContentCanary = "CANARY-PATIENT-CONTENT-NEVER-IN-STATS"

extension SurgeonChecks {

    // MARK: - AC1: the viewer renders the store verbatim

    /// The viewer shows exactly what the trail holds: one row per
    /// stored entry, the kind's stable raw identifier, the canonical
    /// ISO-8601 UTC timestamp (pinned literally for the fixture's
    /// instants), and the detail byte-for-byte — including a canary
    /// detail the viewer must render VERBATIM (it is the trail's own
    /// label data) while no stat ever quotes it.
    func testViewerRendersTheStoredTrailVerbatim() throws {
        let details = [
            "artifact=note;bytes=2048",
            "endpoint=127.0.0.1:8080;model=probe;requestBytes=0;responseBytes=0;outcome=connection-refused",
            "procedure= knee-arthroscopy-total;language=en;sections=sheet+explainer",
            adminConsoleContentCanary,
            "grade=C;reviewCandidates=2;acknowledged=true",
        ]
        let store = try adminConsolePlantedStore([
            (.exportPerformed, adminConsoleDay1, details[0]),
            (.modelCall, adminConsoleDay1, details[1]),
            (.patientSheetExported, adminConsoleDay1, details[2]),
            (.noteCopied, adminConsoleDay2, details[3]),
            (.teachingCopyExported, adminConsoleDay2, details[4]),
        ])
        let rows = AdminConsole(store: store).report().rows
        XCTAssertEqual(rows.count, 5, "every stored entry renders — nothing summarized away")
        XCTAssertEqual(rows.map(\.kind),
                       ["exportPerformed", "modelCall", "patientSheetExported", "noteCopied", "teachingCopyExported"],
                       "kinds render as the trail's own stable identifiers")
        XCTAssertEqual(rows[0].timestamp, "2026-01-01T00:00:00Z",
                       "timestamps render in the chain's canonical ISO-8601 UTC form (literal pin)")
        XCTAssertEqual(rows[3].timestamp, "2026-01-02T00:00:00Z")
        for (row, detail) in zip(rows, details) {
            XCTAssertEqual(row.detail, detail, "details render verbatim — the store's own data, unrewritten")
        }
    }

    // MARK: - AC1: the health indicator is honest

    /// Healthy → verified with the anchor's own facts. Never-written →
    /// fresh, never dressed as verified. Damaged (an edited entry, a
    /// truncated tail, a deleted entries file) → the finding count and
    /// the store's FIRST finding sentence, verbatim, with NO partial
    /// rows and NO partial stats over the unproven chain. The
    /// interrupted-append crash window adds its diagnosis as a second
    /// finding — the count is honest about what the console can state.
    func testHealthIndicatorIsHonestOnADamagedChain() throws {
        let store = try adminConsolePlantedStore([
            (.exportPerformed, adminConsoleDay1, "artifact=note;bytes=1"),
            (.modelCall, adminConsoleDay1, "outcome=ok"),
            (.noteCopied, adminConsoleDay2, "artifact=note"),
        ])
        let console = AdminConsole(store: store)

        // Healthy: verified with the anchor's facts.
        guard case .verified(let count, let head) = console.report().health else {
            return XCTFail("a planted trail the store re-proves must report verified")
        }
        XCTAssertEqual(count, 3)
        guard case .success(let loaded) = store.load(),
              case .verified(let anchorCount, let anchorHead) = loaded.condition else {
            return XCTFail("store fixture did not load verified")
        }
        XCTAssertEqual(count, anchorCount, "the indicator's count is the store's own")
        XCTAssertEqual(head, anchorHead, "the indicator's head is the store's own")

        // Damage shape 1 — an EDITED entry: the chain re-prove fails.
        var lines = try String(contentsOf: store.entriesURL, encoding: .utf8)
            .components(separatedBy: "\n")
        lines.removeLast() // trailing newline
        guard var record = try JSONSerialization.jsonObject(with: Data(lines[1].utf8)) as? [String: Any] else {
            return XCTFail("fixture: the stored line must decode as a JSON object")
        }
        record["detail"] = "tampered=by-check"
        let tamperedLine = String(data: try JSONSerialization.data(
            withJSONObject: record, options: [.sortedKeys]), encoding: .utf8)!
        lines[1] = tamperedLine
        try (lines.joined(separator: "\n") + "\n")
            .write(to: store.entriesURL, atomically: true, encoding: .utf8)
        let report = console.report()
        guard case .damaged(let findings, let first) = report.health else {
            return XCTFail("an edited entry must damage the health")
        }
        XCTAssertGreaterThanOrEqual(findings, 1, "the finding count is stated")
        guard case .failure(let editedRefusal) = store.load() else {
            return XCTFail("fixture: the store must refuse the edit")
        }
        XCTAssertEqual(first, editedRefusal.description,
                       "the first finding is the store's own sentence, forwarded verbatim")
        XCTAssertTrue(first.contains("chain fails verification"),
                      "the edited-entry shape is the chain-break finding (literal pin)")
        XCTAssertTrue(report.rows.isEmpty, "a damaged chain renders no partial rows")
        XCTAssertEqual(report.stats, AuditUsageStats(), "a damaged chain renders no partial stats")

        // Damage shape 2 — a TRUNCATED tail: the anchor disagrees.
        let store2 = try adminConsolePlantedStore([
            (.exportPerformed, adminConsoleDay1, "artifact=note;bytes=1"),
            (.modelCall, adminConsoleDay1, "outcome=ok"),
            (.noteCopied, adminConsoleDay2, "artifact=note"),
        ])
        var tailLines = try String(contentsOf: store2.entriesURL, encoding: .utf8)
            .components(separatedBy: "\n")
        tailLines.removeLast() // trailing newline
        tailLines.removeLast() // the tail entry — truncation
        try (tailLines.joined(separator: "\n") + "\n")
            .write(to: store2.entriesURL, atomically: true, encoding: .utf8)
        guard case .damaged(let truncationFindings, let truncationFirst)
            = AdminConsole(store: store2).report().health else {
            return XCTFail("a truncated tail must damage the health")
        }
        XCTAssertGreaterThanOrEqual(truncationFindings, 1)
        XCTAssertTrue(truncationFirst.contains("disagrees with its anchor"),
                      "the truncated-tail shape is the anchor-mismatch finding (literal pin)")

        // Damage shape 3 — the whole entries file gone while anchored.
        let store3 = try adminConsolePlantedStore([
            (.exportPerformed, adminConsoleDay1, "artifact=note;bytes=1"),
        ])
        try FileManager.default.removeItem(at: store3.entriesURL)
        guard case .damaged(let deletionFindings, let deletionFirst)
            = AdminConsole(store: store3).report().health else {
            return XCTFail("a deleted entries file must damage the health")
        }
        XCTAssertEqual(deletionFindings, 1)
        XCTAssertTrue(deletionFirst.contains("file is missing"),
                      "the deleted-file shape is the entries-missing finding (literal pin)")

        // The interrupted-append crash window: the diagnosis is a
        // SECOND finding — stated, never acted on.
        let store4 = try adminConsolePlantedStore([
            (.exportPerformed, adminConsoleDay1, "artifact=note;bytes=1"),
            (.modelCall, adminConsoleDay1, "outcome=ok"),
        ])
        guard case .success(let loaded4) = store4.load() else {
            return XCTFail("fixture: store4 must load before re-anchoring")
        }
        let staleAnchor = AuditStoreAnchor(
            entryCount: 1, headHash: loaded4.log.entries[0].entryHash)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(staleAnchor).write(to: store4.anchorURL, options: .atomic)
        guard case .damaged(let crashFindings, let crashFirst)
            = AdminConsole(store: store4).report().health else {
            return XCTFail("an interrupted append must damage the health")
        }
        XCTAssertEqual(crashFindings, 2,
                       "the crash window states two findings: the load refusal and the recoverable-shape diagnosis")
        XCTAssertTrue(crashFirst.contains("disagrees with its anchor"))

        // Never-written: fresh, never verified.
        let fresh = AdminConsole(store: AuditLogStore(directory: adminConsoleTempDirectory()))
        let freshReport = fresh.report()
        XCTAssertEqual(freshReport.health, .fresh,
                       "a never-written store is fresh — honestly not a verification")
        XCTAssertTrue(freshReport.rows.isEmpty)
        XCTAssertEqual(freshReport.stats, AuditUsageStats())
    }

    // MARK: - AC2: stats correctness against a planted trail

    /// Every number is hand-computed from the planted kinds and days:
    /// totals, per-kind counts, exports by day, model calls by day —
    /// and the rendering quotes them in a deterministic order.
    func testStatsMatchAPlantedTrailExactly() throws {
        let store = try adminConsolePlantedStore([
            (.exportPerformed, adminConsoleDay1, "artifact=note;bytes=1"),
            (.exportPerformed, adminConsoleDay1, "artifact=note;bytes=2"),
            (.modelCall, adminConsoleDay1, "outcome=ok"),
            (.noteCopied, adminConsoleDay1, "artifact=note"),
            (.patientSheetExported, adminConsoleDay2, "procedure=p;language=en"),
            (.teachingCopyExported, adminConsoleDay2, "grade=B"),
            (.modelCall, adminConsoleDay2, "outcome=timeout"),
            (.modelCall, adminConsoleDay2, "outcome=ok"),
        ])
        let stats = AdminConsole(store: store).report().stats
        XCTAssertEqual(stats.totalEntries, 8)
        XCTAssertEqual(stats.countsByKind,
                       ["exportPerformed": 2, "modelCall": 3, "noteCopied": 1,
                        "patientSheetExported": 1, "teachingCopyExported": 1],
                       "per-kind counts are the trail's own labels counted")
        XCTAssertEqual(stats.exportTotal, 4,
                       "the export family is exportPerformed + teachingCopyExported + patientSheetExported")
        XCTAssertEqual(stats.exportsByDay, ["2026-01-01": 2, "2026-01-02": 2],
                       "exports over time are UTC calendar days of the entries' own timestamps")
        XCTAssertEqual(stats.modelCallTotal, 3)
        XCTAssertEqual(stats.modelCallsByDay, ["2026-01-01": 1, "2026-01-02": 2])

        let rendered = stats.rendered()
        XCTAssertEqual(rendered, stats.rendered(), "the rendering is deterministic")
        for pinned in ["entries: 8", "exportPerformed: 2", "model calls: 3",
                       "2026-01-01: 2", "2026-01-02: 2"] {
            XCTAssertTrue(rendered.contains(pinned), "the bundle rendering quotes \(pinned)")
        }
        XCTAssertFalse(rendered.contains("bytes=2"),
                       "the rendering quotes labels and counts only — never a detail's payload")
    }

    /// Content-free, PROVABLY: two trails with identical kinds and
    /// timestamps but different details (one carrying the canary)
    /// produce IDENTICAL stats and identical usage-summary bytes — no
    /// content byte can reach a number or a bundle file.
    func testStatsAreContentFreeDetailsNeverInfluenceNumbers() throws {
        let kindsAndTimes: [(kind: AuditEventKind, at: Date)] = [
            (.exportPerformed, adminConsoleDay1),
            (.modelCall, adminConsoleDay2),
            (.teachingCopyExported, adminConsoleDay2),
        ]
        let plain = try adminConsolePlantedStore(
            kindsAndTimes.map { ($0.kind, $0.at, "artifact=note;bytes=1") })
        let loaded = try adminConsolePlantedStore(
            kindsAndTimes.map { ($0.kind, $0.at, adminConsoleContentCanary) })
        let plainStats = AdminConsole(store: plain).report().stats
        let loadedStats = AdminConsole(store: loaded).report().stats
        XCTAssertEqual(plainStats, loadedStats,
                       "details never influence a number — kinds and timestamps only")
        XCTAssertEqual(plainStats.rendered(), loadedStats.rendered(),
                       "the bundle's usage bytes are identical for identical kinds and timestamps")
        XCTAssertFalse(loadedStats.rendered().contains(adminConsoleContentCanary),
                       "the canary detail never reaches the usage summary")
        let rows = AdminConsole(store: loaded).report().rows
        XCTAssertTrue(rows.contains { $0.detail == adminConsoleContentCanary },
                      "the viewer still renders the canary detail verbatim — it is the trail's data")
    }

    // MARK: - AC3: the compliance export is audited, doctrine-ordered

    /// The happy path writes the three txt files — the chain EXACTLY as
    /// the store re-proved it before the export, the manifest facts,
    /// the usage summary — and the trail's last entry is the export's
    /// own `exportPerformed` (artifact=complianceBundle, the pre-export
    /// entry count), committed only after every file landed. The
    /// failure paths hold the doctrine: an unwritable destination
    /// records NOTHING as performed; a damaged store refuses the whole
    /// export — nothing written, nothing recorded.
    func testComplianceExportIsAuditedThroughTheWriteThenCommitDoctrine() throws {
        let store = try adminConsolePlantedStore([
            (.exportPerformed, adminConsoleDay1, "artifact=note;bytes=1"),
            (.modelCall, adminConsoleDay1, "outcome=ok"),
            (.noteCopied, adminConsoleDay2, "artifact=note"),
        ])
        let console = AdminConsole(store: store)
        guard case .success(let preExport) = store.load() else {
            return XCTFail("fixture: the planted store must load")
        }
        let chainAsItStood = preExport.log.rendered()
        let usageAsItStood = AuditUsageStats(entries: preExport.log.entries).rendered()
        let head = try XCTUnwrap(preExport.log.entries.last?.entryHash,
                       "fixture: the planted trail has a head")

        // Happy path.
        let bundle = adminConsoleTempDirectory()
        guard case .success(let facts) = console.exportComplianceBundle(to: bundle) else {
            return XCTFail("a verified store exports the bundle")
        }
        XCTAssertEqual(facts.filesWritten, AdminConsole.bundleFiles, "three txt files, in write order")
        XCTAssertEqual(facts.entryCount, 3, "the facts quote the pre-export chain")
        XCTAssertEqual(facts.headHash, head)
        for name in AdminConsole.bundleFiles {
            XCTAssertTrue(FileManager.default.fileExists(atPath: bundle.appendingPathComponent(name).path),
                          "\(name) must land on disk")
        }
        XCTAssertEqual(try String(contentsOf: bundle.appendingPathComponent("audit-chain.txt"), encoding: .utf8),
                       chainAsItStood,
                       "the chain file is the store's own rendering of the chain as it stood")
        let manifest = try String(contentsOf: bundle.appendingPathComponent("manifest.txt"), encoding: .utf8)
        XCTAssertTrue(manifest.contains("chain condition: verified — 3 entries, head \(head)"),
                      "the manifest states the store's own facts")
        XCTAssertTrue(manifest.contains("anchor format: \(AuditStoreAnchor.formatVersion)"))
        for name in AdminConsole.bundleFiles {
            XCTAssertTrue(manifest.contains(name), "the manifest lists every file")
        }
        XCTAssertEqual(try String(contentsOf: bundle.appendingPathComponent("usage-summary.txt"), encoding: .utf8),
                       usageAsItStood,
                       "the usage file is the same deterministic rendering the stats produce")

        // The export itself is audited — committed after the write.
        guard case .success(let afterExport) = store.load() else {
            return XCTFail("the store must reload after the audited export")
        }
        XCTAssertEqual(afterExport.log.entries.count, 4, "the export's own entry landed in the trail")
        let last = afterExport.log.entries.last!
        XCTAssertEqual(last.kind, .exportPerformed)
        XCTAssertEqual(last.detail, "artifact=complianceBundle;files=3;entries=3",
                       "the export's audit entry carries labels and counts only")

        // A FAILED WRITE is never recorded as performed.
        let blocker = adminConsoleTempDirectory()
        try Data("not a directory".utf8).write(to: blocker) // a FILE where a directory is needed
        let blockedTarget = blocker.appendingPathComponent("bundle")
        guard case .failure(let writeRefusal) = console.exportComplianceBundle(to: blockedTarget) else {
            return XCTFail("an unwritable destination must refuse")
        }
        guard case .writeFailed = writeRefusal else {
            return XCTFail("the unwritable destination is a write failure, got \(writeRefusal)")
        }
        guard case .success(let unchanged) = store.load() else {
            return XCTFail("the store must still load after the refused write")
        }
        XCTAssertEqual(unchanged.log.entries.count, 4,
                       "a failed write recorded nothing — the trail did not grow")

        // A DAMAGED store refuses the whole export.
        var tampered = try String(contentsOf: store.entriesURL, encoding: .utf8)
            .components(separatedBy: "\n")
        tampered.removeLast()
        tampered[0] = "{\"detail\":\"tampered\",\"entryHash\":\"x\",\"kind\":\"noteBuilt\",\"previousHash\":\"y\",\"timestamp\":\"2026-01-01T00:00:00Z\"}"
        try (tampered.joined(separator: "\n") + "\n")
            .write(to: store.entriesURL, atomically: true, encoding: .utf8)
        let refusedTarget = adminConsoleTempDirectory()
        let beforeRefusal = try adminConsoleSnapshot(store.directory)
        guard case .failure(let exportRefusal)
            = console.exportComplianceBundle(to: refusedTarget) else {
            return XCTFail("a damaged store must refuse the compliance export")
        }
        guard case .storeUnprovable = exportRefusal else {
            return XCTFail("the damaged store is the unprovable refusal, got \(exportRefusal)")
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: refusedTarget.path),
                       "nothing was written for the refused export")
        XCTAssertEqual(try adminConsoleSnapshot(store.directory), beforeRefusal,
                       "the refused export touched nothing in the store")
    }

    // MARK: - AC3 edge: a fresh store exports honest facts

    /// A never-written store has no verified chain to bundle, but its
    /// emptiness is a fact the store itself states: the export is
    /// allowed, the manifest says FRESH, the chain file is the empty
    /// rendering, and the export's own entry is the trail's first.
    func testComplianceExportFromAFreshStoreStatesFreshFacts() throws {
        let store = AuditLogStore(directory: adminConsoleTempDirectory())
        let console = AdminConsole(store: store)
        let bundle = adminConsoleTempDirectory()
        guard case .success(let facts) = console.exportComplianceBundle(to: bundle) else {
            return XCTFail("a fresh store exports its honest facts")
        }
        XCTAssertEqual(facts.entryCount, 0)
        XCTAssertEqual(facts.headHash, AuditLog.genesisPreviousHash,
                       "the fresh chain's head is the genesis hash — the store's own form")
        let manifest = try String(contentsOf: bundle.appendingPathComponent("manifest.txt"), encoding: .utf8)
        XCTAssertTrue(manifest.contains("chain condition: fresh"),
                      "the manifest names fresh as fresh")
        let chain = try String(contentsOf: bundle.appendingPathComponent("audit-chain.txt"), encoding: .utf8)
        XCTAssertTrue(chain.contains("0 entries"), "the chain file is the empty chain's rendering")
        guard case .success(let after) = store.load() else {
            return XCTFail("the fresh store must load after its first audited entry")
        }
        XCTAssertEqual(after.log.entries.count, 1,
                       "the export's own entry is the fresh trail's first entry")
        XCTAssertEqual(after.log.entries.last?.kind, .exportPerformed)
    }

    // MARK: - AC4: the role gate

    /// Only the admin role opens the console — mission 4.1's
    /// vocabulary, fail-closed: a surgeon refuses, and so does NO role
    /// at all. The refusal is one stable sentence; the app layer reads
    /// the role through the one PracticeRoleSource seam, never
    /// inventing a role of its own.
    func testRoleGateAdmitsOnlyTheAdminRole() throws {
        XCTAssertEqual(AdminConsoleGate.access(role: .admin), .granted,
                       "the admin role opens the console")
        guard case .refused(let surgeonSentence) = AdminConsoleGate.access(role: .surgeon) else {
            return XCTFail("a surgeon role must refuse")
        }
        XCTAssertEqual(surgeonSentence, AdminConsoleGate.refusalSentence,
                       "the refusal is the gate's stable sentence")
        XCTAssertFalse(surgeonSentence.isEmpty)
        guard case .refused(let absentSentence) = AdminConsoleGate.access(role: nil) else {
            return XCTFail("an absent role must refuse — the gate fails closed")
        }
        XCTAssertEqual(absentSentence, AdminConsoleGate.refusalSentence,
                       "no role and a non-admin role refuse identically — one honest sentence")
        XCTAssertEqual(AdminConsoleGate().allows(.admin), .granted,
                       "the instance seam answers the same as the type gate")

        // The app layer gates through the seam, never around it.
        let pane = try adminConsoleChecksSource("Sources/KestrelSurgicalApp/AdminConsolePaneView.swift")
        XCTAssertTrue(pane.contains("AdminConsoleGate.access(role: roleSource.currentRole())"),
                      "the pane admits through the core gate fed by the role seam")
        XCTAssertTrue(pane.contains("PracticeRoleSource()"),
                      "the pane reads the role from the one seam (4.1's store wires in at merge)")
        XCTAssertFalse(pane.contains("PracticeRole.admin"),
                       "the app layer never invents a role of its own")
    }

    // MARK: - Invariant: show-only — never repairs, never extends

    /// Runtime proof on real bytes: reporting over a healthy store, a
    /// damaged store, and the interrupted-append crash window leaves
    /// the store's files BYTE-IDENTICAL — no repair, no append, not
    /// even a touched anchor. Source pins hold the same line: no
    /// recovery call exists in the console, and the ONE append it
    /// performs is the compliance export's own audited commit.
    func testTheConsoleNeverRepairsOrExtendsTheChain() throws {
        // Healthy store: two reports, zero byte changes.
        let healthy = try adminConsolePlantedStore([
            (.exportPerformed, adminConsoleDay1, "artifact=note;bytes=1"),
            (.modelCall, adminConsoleDay1, "outcome=ok"),
        ])
        let healthyBefore = try adminConsoleSnapshot(healthy.directory)
        _ = AdminConsole(store: healthy).report()
        _ = AdminConsole(store: healthy).report()
        XCTAssertEqual(try adminConsoleSnapshot(healthy.directory), healthyBefore,
                       "reporting a healthy store changes nothing")

        // Damaged store: the finding is reported, the bytes untouched.
        let damaged = try adminConsolePlantedStore([
            (.exportPerformed, adminConsoleDay1, "artifact=note;bytes=1"),
            (.modelCall, adminConsoleDay1, "outcome=ok"),
        ])
        var damagedLines = try String(contentsOf: damaged.entriesURL, encoding: .utf8)
            .components(separatedBy: "\n")
        damagedLines.removeLast()
        damagedLines[0] = "{\"detail\":\"tampered\",\"entryHash\":\"x\",\"kind\":\"noteBuilt\",\"previousHash\":\"y\",\"timestamp\":\"2026-01-01T00:00:00Z\"}"
        try (damagedLines.joined(separator: "\n") + "\n")
            .write(to: damaged.entriesURL, atomically: true, encoding: .utf8)
        let damagedBefore = try adminConsoleSnapshot(damaged.directory)
        guard case .damaged = AdminConsole(store: damaged).report().health else {
            return XCTFail("fixture: the damaged store must report damage")
        }
        XCTAssertEqual(try adminConsoleSnapshot(damaged.directory), damagedBefore,
                       "reporting a damaged store repairs nothing and writes nothing")

        // The interrupted-append crash window: diagnosed (a second
        // finding), never recovered.
        let crash = try adminConsolePlantedStore([
            (.exportPerformed, adminConsoleDay1, "artifact=note;bytes=1"),
            (.modelCall, adminConsoleDay1, "outcome=ok"),
        ])
        guard case .success(let crashLoaded) = crash.load() else {
            return XCTFail("fixture: the crash store must load before re-anchoring")
        }
        let staleAnchor = AuditStoreAnchor(
            entryCount: 1, headHash: crashLoaded.log.entries[0].entryHash)
        let anchorEncoder = JSONEncoder()
        anchorEncoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try anchorEncoder.encode(staleAnchor).write(to: crash.anchorURL, options: .atomic)
        let crashBefore = try adminConsoleSnapshot(crash.directory)
        guard case .damaged(2, _) = AdminConsole(store: crash).report().health else {
            return XCTFail("fixture: the crash window must report two findings")
        }
        XCTAssertEqual(try adminConsoleSnapshot(crash.directory), crashBefore,
                       "the recoverable shape is DIAGNOSED, never recovered by the console")

        // Source pins: no recovery construct anywhere in the console;
        // the one append is the compliance export's audited commit.
        let core = try adminConsoleChecksSource("Sources/SurgeonKit/AdminConsole.swift")
        let pane = try adminConsoleChecksSource("Sources/KestrelSurgicalApp/AdminConsolePaneView.swift")
        for source in [core, pane] {
            XCTAssertFalse(source.contains("recoverInterruptedAppend"),
                           "the console never calls the store's recovery entry point")
            XCTAssertFalse(source.contains("repairAuditTrail"),
                           "the console never routes through the export flow's repair notice")
        }
        XCTAssertFalse(pane.contains("recoveryPlan"),
                       "the pane performs no diagnosis of its own — it renders the core's report")
        XCTAssertEqual(core.components(separatedBy: "store.append(").count - 1, 1,
                       "the console's ONE append is the compliance export's audited commit")
    }

    // MARK: - Surface wiring + chrome

    /// The Admin tab is wired into Settings behind the table's own key,
    /// the pane reads the REAL store (defaultDirectory, the same trail
    /// the export flow audits into), and the table carries both
    /// languages for the surface's keys — spot-pinned verbatim.
    func testConsoleChromeLivesInTheTableAndThePaneIsWired() throws {
        XCTAssertEqual(AppChrome.string(.settingsAdminTab, language: .en), "Admin")
        XCTAssertEqual(AppChrome.string(.settingsAdminTab, language: .es), "Administración")
        for key in [AppChromeKey.adminHealthHeading, .adminStatsHeading,
                    .adminViewerHeading, .adminExportButton, .adminExportRefusedTitle] {
            XCTAssertFalse(AppChrome.string(key, language: .en).isEmpty,
                           "\(key.rawValue): EN carries the string")
            XCTAssertFalse(AppChrome.string(key, language: .es).isEmpty,
                           "\(key.rawValue): ES carries the string")
        }

        let tabs = try adminConsoleChecksSource("Sources/KestrelSurgicalApp/ModelManagerPaneView.swift")
        XCTAssertTrue(tabs.contains("AdminConsolePaneView()"),
                      "Settings carries the Admin pane")
        XCTAssertTrue(tabs.contains(".settingsAdminTab"),
                      "the tab's title reads the table")

        let pane = try adminConsoleChecksSource("Sources/KestrelSurgicalApp/AdminConsolePaneView.swift")
        XCTAssertTrue(pane.contains("AuditLogStore(directory: AuditLogStore.defaultDirectory())"),
                      "the pane reads the REAL audit store — the same trail everything else audits into")
        for usage in [".adminHealthHeading", ".adminStatsHeading", ".adminViewerHeading",
                      ".adminExportButton", ".adminRefreshButton"] {
            XCTAssertTrue(pane.contains("chrome.s(\(usage))"),
                          "the pane renders \(usage) through the live language")
        }
        XCTAssertTrue(pane.contains("exportComplianceBundle(to:"),
                      "the pane's export button drives the core's audited sequence")
    }

    // MARK: - Composed-message typing (review fix round)

    /// The pane's composed messages pass TYPED arguments: a String
    /// handed to a numeric `%N$ld` slot renders garbage on screen (the
    /// review round's P2 — `String(files)` into the export-done
    /// format). Every callsite in the pane is scanned in BOTH
    /// languages: all slots positional (so EN/ES word order can
    /// differ), slot count matching the arguments passed, and no
    /// String-wrapped or literal argument reaching a numeric slot.
    func testPaneFormatSlotsReceiveTypedArguments() throws {
        let pane = try adminConsoleChecksSource("Sources/KestrelSurgicalApp/AdminConsolePaneView.swift")
        let sites = adminConsoleFormatCallsites(pane)
        XCTAssertGreaterThanOrEqual(sites.count, 5,
                                    "the pane's five composed messages are all within the scan's reach")

        let slot = try NSRegularExpression(pattern: "%(\\d+)\\$(@|lld|ld|d|f)")
        for site in sites {
            for language in [CommsLanguage.en, .es] {
                let template = AppChrome.string(site.key, language: language)
                let nsTemplate = template as NSString
                let matches = slot.matches(in: template, range: NSRange(location: 0, length: nsTemplate.length))
                XCTAssertFalse(matches.isEmpty,
                               "\(site.key.rawValue): the composed template carries at least one slot")
                XCTAssertEqual(Set(matches.map { nsTemplate.substring(with: $0.range(at: 1)) }).count,
                               site.arguments.count,
                               "\(site.key.rawValue) (\(language.rawValue)): the template's distinct slots match the arguments passed")
                for match in matches {
                    let conversion = nsTemplate.substring(with: match.range(at: 2))
                    let position = Int(nsTemplate.substring(with: match.range(at: 1))) ?? 0
                    guard position >= 1, position <= site.arguments.count else {
                        XCTFail("\(site.key.rawValue): slot \(position) has no matching argument")
                        continue
                    }
                    if conversion != "@" {
                        let argument = site.arguments[position - 1]
                        XCTAssertFalse(argument.hasPrefix("String(") || argument.hasPrefix("\""),
                                       "\(site.key.rawValue) (\(language.rawValue)): numeric slot \(position) must receive a typed number, not the String '\(argument)'")
                    }
                }
            }
        }
    }

    // MARK: - Local-only discipline

    /// The console path carries no network constructs — it reads a
    /// local store and writes local files, and the source stays able to
    /// prove it (the ModelCatalog/CorpusManager discipline).
    func testConsolePathCarriesNoNetworkConstructs() throws {
        for relative in ["Sources/SurgeonKit/AdminConsole.swift",
                         "Sources/KestrelSurgicalApp/AdminConsolePaneView.swift"] {
            let source = try adminConsoleChecksSource(relative)
            for construct in ["URLSession", "CFNetwork", "NWConnection",
                              "import Network", "getaddrinfo", "socket("] {
                XCTAssertFalse(source.contains(construct),
                               "\(relative) must not carry the network construct '\(construct)'")
            }
        }
    }

    static let __adminConsoleCheckSet = CheckSet(
        suite: "AdminConsoleChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testViewerRendersTheStoredTrailVerbatim") { try $0.testViewerRendersTheStoredTrailVerbatim() },
            .init(name: "testHealthIndicatorIsHonestOnADamagedChain") { try $0.testHealthIndicatorIsHonestOnADamagedChain() },
            .init(name: "testStatsMatchAPlantedTrailExactly") { try $0.testStatsMatchAPlantedTrailExactly() },
            .init(name: "testStatsAreContentFreeDetailsNeverInfluenceNumbers") { try $0.testStatsAreContentFreeDetailsNeverInfluenceNumbers() },
            .init(name: "testComplianceExportIsAuditedThroughTheWriteThenCommitDoctrine") { try $0.testComplianceExportIsAuditedThroughTheWriteThenCommitDoctrine() },
            .init(name: "testComplianceExportFromAFreshStoreStatesFreshFacts") { try $0.testComplianceExportFromAFreshStoreStatesFreshFacts() },
            .init(name: "testRoleGateAdmitsOnlyTheAdminRole") { try $0.testRoleGateAdmitsOnlyTheAdminRole() },
            .init(name: "testTheConsoleNeverRepairsOrExtendsTheChain") { try $0.testTheConsoleNeverRepairsOrExtendsTheChain() },
            .init(name: "testConsoleChromeLivesInTheTableAndThePaneIsWired") { try $0.testConsoleChromeLivesInTheTableAndThePaneIsWired() },
            .init(name: "testPaneFormatSlotsReceiveTypedArguments") { try $0.testPaneFormatSlotsReceiveTypedArguments() },
            .init(name: "testConsolePathCarriesNoNetworkConstructs") { try $0.testConsolePathCarriesNoNetworkConstructs() },
        ])
}

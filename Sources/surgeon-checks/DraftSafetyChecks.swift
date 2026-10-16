// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import CryptoKit
import Foundation
@testable import SurgeonKit

// Mission 1.3 checks — the draft-safety gate. The exit demo is "kill -9
// mid-dictation; relaunch loses nothing," so these checks are built
// around crash cuts, not just happy paths:
//
// - every autosave is durable the moment it returns (a fresh store
//   instance — no in-memory state — must see it);
// - a torn trailing journal record (the kill -9-mid-append window) is
//   dropped and reported, and every complete record survives;
// - recovery is a sequence rule: the newest complete journal entry wins
//   over a stale record, deterministically;
// - the version timeline is honest metadata (no PHI in summaries) and
//   full snapshots on demand; restore APPENDS (never destroys) and
//   refuses frozen cases;
// - the journal is encrypted like everything else and bounded by
//   compaction on manual saves;
// - the undo/redo stack obeys the fork rule (a new change truncates the
//   redo tail) and evicts oldest-first at capacity;
// - the app layer actually bridges the stack onto macOS's UndoManager
//   (source-pinned — the bridge is glue, and glue is what drifts).
//
// All fixtures are synthetic (the fictional Dr. Synth convention).

extension SurgeonChecks {

    // MARK: - Fixtures

    private func freshCaseStore() -> (store: CaseStore, directory: URL, key: SymmetricKey) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("kestrel-draft-checks-\(UUID().uuidString)", isDirectory: true)
        let key = CaseStore.generateKey()
        let store = CaseStore(directory: directory, key: key)
        return (store, directory, key)
    }

    private var buildableDictation: String {
        """
        This is Dr. Synth dictating. Preoperative diagnosis: left carpal tunnel syndrome. \
        Postoperative diagnosis: same. We proceeded with left carpal tunnel release. \
        Tourniquet time was 25 minutes. Estimated blood loss was minimal. \
        There were no complications. The patient was discharged home.
        """
    }

    // MARK: - Autosave durability (the exit demo's core)

    /// Every autosave is durable when it returns: a brand-new store
    /// instance (a relaunch — nothing cached) recovers the exact last
    /// autosaved content and sees the whole timeline.
    func testAutosavePersistsEveryChangeImmediately() throws {
        let (store, directory, key) = freshCaseStore()
        let created = try store.createCase(title: "Kill-nine case", dictation: buildableDictation)
        var text = buildableDictation
        for step in 1...5 {
            text += " Line \(step) of the ongoing dictation."
            _ = try store.autosaveDraft(id: created.id, dictation: text)
        }
        // The relaunch: no shared state with the writing instance.
        let relaunched = CaseStore(directory: directory, key: key)
        let recovery = try relaunched.recoverDraft(id: created.id)
        XCTAssertEqual(recovery.record.dictation, text,
                       "the relaunch recovers the exact last autosaved content — nothing acknowledged was lost")
        XCTAssertEqual(recovery.replayedEntries, 0,
                       "a clean shutdown leaves nothing to replay (record already applied)")
        let versions = try relaunched.versions(id: created.id)
        XCTAssertEqual(versions.count, 6, "created + five autosaves = six versions")
        XCTAssertEqual(versions.map(\.why), [.created, .autosave, .autosave, .autosave, .autosave, .autosave])
        XCTAssertEqual(versions.map(\.sequence), Array(1...6), "sequences are contiguous")
    }

    /// The kill -9-mid-append window: a PARTIAL trailing frame (an append
    /// interrupted mid-write: a length header promising more bytes than
    /// followed) is dropped and REPORTED; every complete record survives;
    /// the recovered content is the last COMPLETE entry — never a
    /// half-read guess — and the store still works afterwards.
    func testJournalSurvivesKillNineMidAppend() throws {
        let (store, directory, key) = freshCaseStore()
        let created = try store.createCase(title: "Torn case", dictation: buildableDictation)
        let completeText = buildableDictation + " Complete line."
        _ = try store.autosaveDraft(id: created.id, dictation: completeText)

        // Kill -9 mid-append: the third append got as far as a length
        // header and a fragment of the body — then the process died.
        // (The record was never updated for it: that is what an
        // interrupted append leaves behind.)
        let journalURL = directory.appendingPathComponent("\(created.id).history")
        var interrupted = Data()
        withUnsafeBytes(of: UInt32(4096).bigEndian) { interrupted.append(contentsOf: $0) }
        interrupted.append(Data(repeating: 0xAA, count: 40))
        let handle = try FileHandle(forWritingTo: journalURL)
        _ = try handle.seekToEnd()
        try handle.write(contentsOf: interrupted)
        try handle.close()

        let relaunched = CaseStore(directory: directory, key: key)
        let recovery = try relaunched.recoverDraft(id: created.id)
        XCTAssertTrue(recovery.tornTailDropped,
                      "the torn tail is reported, never silently swallowed")
        XCTAssertEqual(recovery.record.dictation, completeText,
                       "recovery lands on the last COMPLETE entry — the interrupted write is lost, nothing before it")
        XCTAssertEqual(try relaunched.versions(id: created.id).count, 2,
                       "created + one complete autosave survive the cut")
        // And the store still works after the crash cut.
        _ = try relaunched.autosaveDraft(id: created.id, dictation: completeText + " After the crash.")
        XCTAssertEqual(try relaunched.versions(id: created.id).count, 3)
        XCTAssertEqual(try relaunched.versions(id: created.id).last?.sequence, 3,
                       "the post-crash append is readable — the stream continues at the complete boundary")
        // The direct path too: a SECOND torn tail followed by an
        // autosave with NO recoverDraft in between (the app can open a
        // case that was not the session's bound one). The append itself
        // must clear the junk or it buries every future entry.
        var interruptedAgain = Data()
        withUnsafeBytes(of: UInt32(4096).bigEndian) { interruptedAgain.append(contentsOf: $0) }
        interruptedAgain.append(Data(repeating: 0xBB, count: 24))
        let secondHandle = try FileHandle(forWritingTo: journalURL)
        _ = try secondHandle.seekToEnd()
        try secondHandle.write(contentsOf: interruptedAgain)
        try secondHandle.close()
        _ = try relaunched.autosaveDraft(id: created.id, dictation: completeText + " Second recovery.")
        let finalVersions = try relaunched.versions(id: created.id)
        XCTAssertEqual(finalVersions.last?.sequence, 4,
                       "an append onto a torn journal clears the junk first — its entry is readable")
        XCTAssertEqual(try relaunched.view(id: created.id).dictation, completeText + " Second recovery.")
    }

    /// The crash between journal append and record rewrite: recovery
    /// applies the sequence rule — the newest complete journal entry
    /// wins over the stale record, deterministically, and rewrites the
    /// record so recovery happens exactly once.
    func testRecoveryAppliesTheSequenceRuleOverAStaleRecord() throws {
        let (store, directory, key) = freshCaseStore()
        let created = try store.createCase(title: "Stale record", dictation: buildableDictation)
        _ = try store.autosaveDraft(id: created.id, dictation: buildableDictation + " Applied.")

        // Simulate the crash window: append a journal entry the record
        // never saw (exactly what a kill between append and record-
        // rewrite leaves on disk).
        let journal = CaseVersionJournal(directory: directory, caseID: created.id, key: key)
        let staleApplied = try XCTUnwrap(try store.versions(id: created.id).last?.sequence)
        let orphanSequence = staleApplied + 1
        try journal.append(CaseVersion(
            sequence: orphanSequence, savedAt: Date(), why: .autosave,
            dictation: buildableDictation + " Orphaned by the crash.",
            approvedCodeRenderings: []))

        let recordBefore = try store.view(id: created.id)
        XCTAssertEqual(recordBefore.appliedSequence, staleApplied,
                       "the record is stale — it never saw the orphaned append")

        let recovery = try store.recoverDraft(id: created.id)
        XCTAssertEqual(recovery.replayedEntries, 1)
        XCTAssertEqual(recovery.record.dictation, buildableDictation + " Orphaned by the crash.",
                       "the journal's newest complete entry wins")
        // Recovery is idempotent: it rewrote the record; running again
        // replays nothing.
        let second = try store.recoverDraft(id: created.id)
        XCTAssertEqual(second.replayedEntries, 0)
        XCTAssertEqual(second.record.dictation, recovery.record.dictation)
    }

    // MARK: - Version timeline

    /// Summaries are honest metadata (sequence, moment, why, size — no
    /// content) and every version's snapshot reads back byte-exact. The
    /// final sign entry needs a buildable note (the core decides), so
    /// the content here is the parseable synthetic dictation.
    func testVersionTimelineListsAndReadsSnapshots() throws {
        let (store, _, _) = freshCaseStore()
        let first = buildableDictation + " Draft one."
        let second = buildableDictation + " Draft two."
        let third = buildableDictation + " Draft three."
        let created = try store.createCase(title: "Timeline", dictation: first)
        _ = try store.autosaveDraft(id: created.id, dictation: second)
        try store.saveDraft(id: created.id, dictation: third)
        _ = try store.restoreVersion(id: created.id, sequence: 1)
        _ = try store.sign(id: created.id, surgeon: "Dr. A. Synth",
                           walkthrough: try completeWalkthrough(store: store, id: created.id))

        let versions = try store.versions(id: created.id)
        XCTAssertEqual(versions.map(\.why), [.created, .autosave, .manual, .restore, .sign],
                       "the timeline tells the whole story, labeled honestly")
        XCTAssertEqual(versions.map(\.characterCount),
                       [first.count, second.count, third.count, first.count, first.count],
                       "summaries carry sizes, not content")
        let contents = [first, second, third, first, first]
        for (index, summary) in versions.enumerated() {
            let version = try store.readVersion(id: created.id, sequence: summary.sequence)
            XCTAssertEqual(version.dictation, contents[index],
                           "version \(index) reads back byte-exact")
            XCTAssertEqual(version.dictation.count, summary.characterCount)
        }
    }

    /// Restore is never destructive: it appends a .restore version, the
    /// replaced content stays readable at its own sequence, and frozen
    /// cases refuse restore outright.
    func testRestoreAppendsAndKeepsTheReplacedContent() throws {
        let (store, _, _) = freshCaseStore()
        let versionOne = buildableDictation + " Version one."
        let versionTwo = buildableDictation + " Version two — the replaced one."
        let created = try store.createCase(title: "Restore case", dictation: versionOne)
        _ = try store.autosaveDraft(id: created.id, dictation: versionTwo)

        let restored = try store.restoreVersion(id: created.id, sequence: 1)
        XCTAssertEqual(restored.dictation, versionOne, "the record now carries the restored content")
        XCTAssertEqual(try store.readVersion(id: created.id, sequence: 2).dictation, versionTwo,
                       "the replaced content is still in the timeline")
        XCTAssertEqual(try store.versions(id: created.id).last?.why, .restore,
                       "the restore itself is a version")

        // Frozen cases refuse restore, like every mutation.
        _ = try store.sign(id: created.id, surgeon: "Dr. A. Synth",
                           walkthrough: try completeWalkthrough(store: store, id: created.id))
        XCTAssertThrowsError(try store.restoreVersion(id: created.id, sequence: 2)) { error in
            XCTAssertEqual(error as? CaseStoreError,
                           .refusesEditOfFrozenCase(id: created.id, status: .signed))
        }
    }

    /// The journal is bounded CONTINUOUSLY: compaction triggers
    /// whenever the journal exceeds capacity — autosave-heavy sessions
    /// never grow unbounded between manual saves (wave-1 review
    /// finding). Manual saves keep the same bound; sequences keep
    /// climbing across compactions; the latest content is always
    /// preserved.
    func testJournalIsBoundedContinuouslyNotJustOnManualSave() throws {
        let (store, _, _) = freshCaseStore()
        let created = try store.createCase(title: "Bounded", dictation: "Seed.")
        let total = CaseVersionJournal.capacity + 300
        for step in 1...total {
            _ = try store.autosaveDraft(id: created.id, dictation: "Seed. Step \(step).")
        }
        let afterAutosaves = try store.versions(id: created.id)
        XCTAssertLessThanOrEqual(afterAutosaves.count, CaseVersionJournal.capacity,
                                 "an autosave-only session stays bounded — no manual save required")
        XCTAssertEqual(try store.view(id: created.id).dictation, "Seed. Step \(total).",
                       "compaction preserves the latest content")
        // A manual save afterwards keeps the same bound and labels the
        // newest entry.
        try store.saveDraft(id: created.id, dictation: "Seed. Final manual save.")
        let after = try store.versions(id: created.id)
        XCTAssertLessThanOrEqual(after.count, CaseVersionJournal.capacity)
        XCTAssertEqual(after.last?.why, .manual)
        XCTAssertTrue((after.last?.sequence ?? 0) > CaseVersionJournal.capacity,
                      "sequence numbers keep climbing across compactions")
    }

    /// A damaged journal entry (on-disk bytes that fail authentication
    /// mid-file) is skipped and REPORTED — never silently swallowed, and
    /// never allowed to bury the entries after it (wave-1 review: the
    /// ordinals existed but nothing surfaced them).
    func testDamagedJournalEntryIsSkippedAndReported() throws {
        let (store, directory, key) = freshCaseStore()
        let created = try store.createCase(title: "Damaged entry", dictation: buildableDictation)
        _ = try store.autosaveDraft(id: created.id, dictation: buildableDictation + " Two.")
        _ = try store.autosaveDraft(id: created.id, dictation: buildableDictation + " Three.")

        // Corrupt ONE byte inside the SECOND frame's body (after the
        // first frame: 4-byte length + its sealed body).
        let journalURL = directory.appendingPathComponent("\(created.id).history")
        var bytes = try Data(contentsOf: journalURL)
        let firstLength = bytes.prefix(4).withUnsafeBytes { $0.load(as: UInt32.self).bigEndian }
        let secondFrameStart = 4 + Int(firstLength)
        bytes[secondFrameStart + 20] ^= 0xFF
        try bytes.write(to: journalURL)

        let relaunched = CaseStore(directory: directory, key: key)
        let versions = try relaunched.versions(id: created.id)
        XCTAssertEqual(versions.map(\.sequence), [1, 3],
                       "the damaged middle entry is skipped; the entries around it survive")
        // recoverDraft reports the damage as structured facts the app
        // surfaces in the recovery banner.
        let recovery = try relaunched.recoverDraft(id: created.id)
        XCTAssertEqual(recovery.damagedEntryOrdinals, [2],
                       "the damaged ordinal is reported, not silently dropped")
        XCTAssertEqual(recovery.record.dictation, buildableDictation + " Three.",
                       "recovery still lands on the newest complete entry")
    }

    /// The typing-latency budget: a long dictation session (1500
    /// autosaves, each growing the text) must stay fast per keystroke
    /// and bounded on disk. The wave-1 review found every autosave
    /// re-decrypting the whole journal; the fix caches the tail and
    /// compacts continuously. Budgets are ~5x generous like PerfChecks
    /// — a real regression (a full decrypt per keystroke again) blows
    /// through them; noise does not.
    func testAutosaveThroughputAndBoundedGrowthFitTypingBudgets() throws {
        let (store, _, _) = freshCaseStore()
        let created = try store.createCase(title: "Throughput", dictation: "Seed.\n")
        var text = "Seed.\n"
        let samples = 1500
        var timings: [Double] = []
        for step in 1...samples {
            text += "Kestrel line \(step) of the ongoing dictation.\n"
            let start = Date()
            _ = try store.autosaveDraft(id: created.id, dictation: text)
            timings.append(Date().timeIntervalSince(start) * 1000)
        }
        let totalMs = timings.reduce(0, +)
        let tailAverage = timings.suffix(500).reduce(0, +) / 500
        XCTAssertLessThan(totalMs, 20_000,
                          "1500 autosaves must complete under 20 s (got \(Int(totalMs)) ms) — a per-keystroke full-journal read regressed")
        XCTAssertLessThan(tailAverage, 10.0,
                          "steady-state autosave must average under 10 ms (got \(tailAverage) ms) — typing latency budget. Calibrated on this hardware: honest I/O (two fsync'd writes of the growing record) measures ~8 ms under operator-engine load; the regression classes this exists to catch measured 18 ms (per-keystroke framing walk of the whole journal) and 630 ms (per-keystroke full decrypt) — both far over")
        XCTAssertLessThanOrEqual(try store.versions(id: created.id).count,
                                 CaseVersionJournal.capacity,
                                 "the journal stays bounded through a long autosave-only session")
    }

    /// Autosave never fights the freeze: a signed case refuses, and an
    /// unchanged draft appends nothing.
    func testAutosaveRefusesFrozenCasesAndNoOpsUnchanged() throws {
        let (store, _, _) = freshCaseStore()
        let created = try store.createCase(title: "No-op", dictation: buildableDictation)
        let before = try store.versions(id: created.id).count
        // Unchanged: no append, no rewrite.
        _ = try store.autosaveDraft(id: created.id, dictation: buildableDictation)
        XCTAssertEqual(try store.versions(id: created.id).count, before,
                       "an autosave that changes nothing appends nothing")
        _ = try store.sign(id: created.id, surgeon: "Dr. A. Synth",
                           walkthrough: try completeWalkthrough(store: store, id: created.id))
        XCTAssertThrowsError(try store.autosaveDraft(id: created.id, dictation: buildableDictation + " Tamper.")) { error in
            XCTAssertEqual(error as? CaseStoreError,
                           .refusesEditOfFrozenCase(id: created.id, status: .signed),
                           "autosave respects the freeze — the signature is not editable")
        }
    }

    /// The journal bytes are encrypted like everything else in the
    /// store: planted fictional identifiers appear nowhere in the clear.
    func testJournalBytesAreEncryptedNoPHI() throws {
        let (store, directory, _) = freshCaseStore()
        let created = try store.createCase(
            title: "Encryption probe",
            dictation: buildableDictation + " Contact 555-01-2345.")
        _ = try store.autosaveDraft(
            id: created.id,
            dictation: buildableDictation + " Contact 555-01-2345. Dr. Synth again.")
        let journalURL = directory.appendingPathComponent("\(created.id).history")
        let bytes = try Data(contentsOf: journalURL)
        let text = String(decoding: bytes, as: UTF8.self)
        for probe in ["Dr. Synth", "555-01-2345", "carpal tunnel release"] {
            XCTAssertFalse(text.contains(probe),
                           "the version journal must never hold '\(probe)' in the clear")
        }
        XCTAssertFalse(text.contains("\"dictation\""),
                       "journal frames are sealed, not plaintext JSON")
    }

    // MARK: - Undo/redo semantics (ScribeHistory)

    /// The fork rule and the walk: push a, b, c; undo twice; redo once;
    /// a NEW push truncates the redo tail — the timeline forks, and the
    /// abandoned future is unreachable by redo (bounded honestly by the
    /// version timeline, which keeps the content).
    func testScribeHistoryUndoRedoSemantics() {
        var history = ScribeHistory<String>()
        XCTAssertFalse(history.canUndo)
        XCTAssertNil(history.undo(), "undo on an empty timeline is a no-op, never a crash")
        history.push("a")
        history.push("b")
        history.push("c")
        XCTAssertEqual(history.current, "c")
        XCTAssertEqual(history.undo(), "b")
        XCTAssertEqual(history.undo(), "a")
        XCTAssertFalse(history.canUndo)
        XCTAssertNil(history.undo(), "undo past the first recorded change is a no-op")
        XCTAssertEqual(history.redo(), "b")
        XCTAssertTrue(history.canRedo)
        // The fork: a new push while a redo tail exists truncates it.
        XCTAssertTrue(history.push("d"))
        XCTAssertFalse(history.canRedo)
        XCTAssertNil(history.redo(), "the abandoned future is gone from redo")
        XCTAssertEqual(history.undo(), "b", "the past before the fork is intact")
        // Re-pushing the present changes nothing and keeps the timeline.
        let before = history.current
        XCTAssertFalse(history.push(history.current!),
                       "re-recording the present is a no-op")
        XCTAssertEqual(history.current, before)
        XCTAssertTrue(history.canRedo, "a no-op push does not truncate the redo tail")
    }

    /// Capacity evicts oldest-first: undo depth is bounded, memory is
    /// bounded, and determinism holds (same pushes → same answers).
    func testScribeHistoryCapsEvictionOldestFirst() {
        var history = ScribeHistory<Int>(capacity: 3)
        for value in 1...5 {
            history.push(value)
        }
        XCTAssertEqual(history.undo(), 4, "the oldest two states were evicted")
        XCTAssertEqual(history.undo(), 3)
        XCTAssertFalse(history.canUndo, "undo depth is capacity - 1")
        XCTAssertNil(history.undo())
        // Determinism: an identical session behaves identically.
        var replay = ScribeHistory<Int>(capacity: 3)
        for value in 1...5 {
            replay.push(value)
        }
        XCTAssertEqual(replay.undo(), 4)
        XCTAssertEqual(replay.undo(), 3)
        XCTAssertFalse(replay.canUndo)
        XCTAssertEqual(replay.current, history.current,
                       "identical sessions walk to identical states")
        // Reset clears everything (a new case's past belongs to its
        // version history, not this stack).
        history.reset()
        XCTAssertFalse(history.canUndo)
        XCTAssertNil(history.current)
    }

    /// The app layer actually bridges the stack onto macOS's UndoManager
    /// — the glue is source-pinned because glue is what silently rots.
    func testAppBridgesStructuralUndoOntoTheUndoManager() throws {
        let dir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("KestrelSurgicalApp")
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        let source = try files.map { try String(contentsOf: $0, encoding: .utf8) }.joined()
        XCTAssertTrue(source.contains("registerUndo(withTarget:"),
                      "structural changes must register with the window's UndoManager (⌘Z; on macOS, registering while undoing IS the redo registration)")
        XCTAssertTrue(source.contains("stepHistory("),
                      "undo steps must walk the SurgeonKit stack and register their inverse")
        XCTAssertTrue(source.contains("setUndoManager("),
                      "the workspace view must hand its UndoManager to the scribe model")
        XCTAssertTrue(source.contains("autosaveDraft("),
                      "the scribe's changes must autosave into the bound draft case")
    }

    static let __draftSafetyCheckSet = CheckSet(
        suite: "DraftSafetyChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testAutosavePersistsEveryChangeImmediately") { try $0.testAutosavePersistsEveryChangeImmediately() },
            .init(name: "testJournalSurvivesKillNineMidAppend") { try $0.testJournalSurvivesKillNineMidAppend() },
            .init(name: "testRecoveryAppliesTheSequenceRuleOverAStaleRecord") { try $0.testRecoveryAppliesTheSequenceRuleOverAStaleRecord() },
            .init(name: "testVersionTimelineListsAndReadsSnapshots") { try $0.testVersionTimelineListsAndReadsSnapshots() },
            .init(name: "testRestoreAppendsAndKeepsTheReplacedContent") { try $0.testRestoreAppendsAndKeepsTheReplacedContent() },
            .init(name: "testJournalIsBoundedContinuouslyNotJustOnManualSave") { try $0.testJournalIsBoundedContinuouslyNotJustOnManualSave() },
            .init(name: "testDamagedJournalEntryIsSkippedAndReported") { try $0.testDamagedJournalEntryIsSkippedAndReported() },
            .init(name: "testAutosaveThroughputAndBoundedGrowthFitTypingBudgets") { try $0.testAutosaveThroughputAndBoundedGrowthFitTypingBudgets() },
            .init(name: "testAutosaveRefusesFrozenCasesAndNoOpsUnchanged") { try $0.testAutosaveRefusesFrozenCasesAndNoOpsUnchanged() },
            .init(name: "testJournalBytesAreEncryptedNoPHI") { try $0.testJournalBytesAreEncryptedNoPHI() },
            .init(name: "testScribeHistoryUndoRedoSemantics") { $0.testScribeHistoryUndoRedoSemantics() },
            .init(name: "testScribeHistoryCapsEvictionOldestFirst") { $0.testScribeHistoryCapsEvictionOldestFirst() },
            .init(name: "testAppBridgesStructuralUndoOntoTheUndoManager") { try $0.testAppBridgesStructuralUndoOntoTheUndoManager() },
        ])
}

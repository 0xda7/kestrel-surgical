// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import CryptoKit
import Foundation
@testable import SurgeonKit

// Mission 4.4 checks — the data lifecycle. The exit demo is one
// sentence — back up, restore, and securely wipe a case store — so
// these checks are built around the REFUSALS and the round trip, not
// happy paths:
//
// - backup round-trips through restore on a REAL store (draft, signed,
//   archived, custom template), and the restored store loads through
//   the ordinary load() path with its sealing intact (wrong key still
//   refuses);
// - a backup is sealed copy-then-verify: no staging leftovers, every
//   file independently re-checksums, and a torn or corrupt directory
//   is never offered for restore;
// - restore is all-or-nothing: it refuses to merge (a case added after
//   the backup is GONE after restore), keeps a safety copy of the
//   pre-restore state, and a corrupt or torn backup refuses with the
//   exact checksum finding BEFORE the live store is touched;
// - secure wipe removes what it names (case files, journal, manifest
//   row) and leaves the store loadable; a whole-store wipe leaves
//   only the lock file; the multi-pass discipline and the lock
//   serialization with writers are source-pinned;
// - a wipe that cannot be audited REFUSES (files intact) — data is
//   never destroyed unaudited;
// - retention is OFF by default (no policy file → nothing runs, no
//   audit entry), expiry comes from MANIFEST FACTS ONLY (a row whose
//   index date is old purges even when the record is fresh), drafts
//   are never auto-touched, and every run is audited with counts;
// - the surfaces tell the truth: the Data tab, the File ▸ Back Up
//   command, the honest SSD/FileVault note, and OPERATOR-MANUAL §5/§8
//   carry the same claims the code proves.
//
// All fixtures are synthetic (the fictional Dr. Synth convention); no
// check touches the operator's real store, backups, or audit trail.

extension SurgeonChecks {

    // MARK: - Fixtures

    /// A real store in a throwaway directory, plus a lifecycle whose
    /// backups root, policy file, and audit store all point at the
    /// same throwaway world.
    private func freshLifecycleFixture() throws -> (store: CaseStore, directory: URL,
                                                    key: SymmetricKey,
                                                    lifecycle: CaseDataLifecycle,
                                                    backupsRoot: URL, auditDir: URL) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("kestrel-data-lifecycle-\(UUID().uuidString)", isDirectory: true)
        let storeDir = root.appendingPathComponent("cases", isDirectory: true)
        let backupsRoot = root.appendingPathComponent("Backups", isDirectory: true)
        let auditDir = root.appendingPathComponent("audit", isDirectory: true)
        try FileManager.default.createDirectory(at: storeDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: auditDir, withIntermediateDirectories: true)
        let key = CaseStore.generateKey()
        let store = CaseStore(directory: storeDir, key: key)
        let lifecycle = CaseDataLifecycle(
            storeDirectory: storeDir,
            backupsRoot: backupsRoot,
            policyURL: root.appendingPathComponent("retention-policy.json"),
            audit: AuditLogStore(directory: auditDir))
        return (store, storeDir, key, lifecycle, backupsRoot, auditDir)
    }

    /// A signable unilateral dictation (the demo's carpal-tunnel shape:
    /// documented side, tourniquet documented, no implants — no
    /// bilateral confirmation demanded).
    private var lifecycleUnilateralDictation: String {
        """
        This is Dr. Synth dictating. Preoperative diagnosis: left carpal tunnel syndrome. \
        Postoperative diagnosis: same. We performed a left carpal tunnel release. \
        Tourniquet time was 45 minutes. Estimated blood loss was 5 mL. \
        There were no complications. The patient was discharged home.
        """
    }

    /// A fixture store carrying one case per lifecycle stage plus a
    /// custom template — the shape the round trip must preserve.
    private func populatedStore(_ fixture: (store: CaseStore, directory: URL,
                                            key: SymmetricKey, lifecycle: CaseDataLifecycle,
                                            backupsRoot: URL, auditDir: URL)) throws -> [CaseSummary] {
        let store = fixture.store
        let draft = try store.createCase(title: "Draft case", dictation: lifecycleUnilateralDictation)
        _ = try store.saveTemplate(name: "Practice skeleton", skeleton: "Preoperative diagnosis: ")
        let toSign = try store.createCase(title: "Signed case", dictation: lifecycleUnilateralDictation)
        let signed = try store.sign(id: toSign.id, surgeon: "Dr. A. Synth",
                                     walkthrough: completeWalkthrough(store: store, id: toSign.id))
        _ = try store.archive(id: signed.id)
        return try XCTUnwrap(try store.load()).sorted { $0.id < $1.id }
    }

    private func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func readJSON(_ url: URL) throws -> Data {
        try Data(contentsOf: url)
    }

    // MARK: - Backup round trip (criteria 1, 2 + the load-path invariant)

    /// THE exit demo: back up a real populated store, diverge it, and
    /// restore — the restored store is byte-for-byte the backed-up
    /// store, loads through the ordinary load() path with a clean
    /// recovery report, carries the custom template, and is still
    /// sealed (a wrong key on a copy of it refuses authentication —
    /// restore never wrote anything readable).
    func testBackupRoundTripsThroughRestoreOnARealStore() throws {
        let fixture = try freshLifecycleFixture()
        let before = try populatedStore(fixture)
        XCTAssertEqual(before.count, 2, "one draft + one archived case")

        let receipt = try fixture.lifecycle.createBackup()
        let backupDir = receipt.directory
        XCTAssertTrue(backupDir.lastPathComponent.hasPrefix("case-store-"),
                      "the backup is timestamped: \(backupDir.lastPathComponent)")
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: backupDir.appendingPathComponent(CaseBackupManifest.filename).path))

        // Diverge the live store: a new case must NOT survive restore.
        _ = try fixture.store.createCase(title: "After backup", dictation: lifecycleUnilateralDictation)

        let restoreReceipt = try fixture.lifecycle.restore(from: backupDir)
        XCTAssertEqual(restoreReceipt.restoredFileCount, receipt.fileCount,
                       "restore put back exactly the backed-up files")

        // A fresh store instance over the same directory — the ordinary
        // load() path, no special restore mode.
        let reloaded = CaseStore(directory: fixture.directory, key: fixture.key)
        let summaries = try reloaded.load()
        XCTAssertEqual(summaries.map(\.id).sorted(), before.map(\.id).sorted(),
                       "the restored store holds exactly the backed-up cases — restore does not merge")
        XCTAssertEqual(try reloaded.lastRecoveryReport?.isClean, true,
                       "a restored store loads clean through the same load() path")
        for summary in summaries {
            let record = try reloaded.view(id: summary.id)
            XCTAssertEqual(record.dictation, lifecycleUnilateralDictation,
                           "content survived the round trip byte-exact")
        }
        XCTAssertEqual(try reloaded.listTemplates().filter { !$0.isBuiltIn }.count, 1,
                       "the practice's sealed template rode the backup")
        XCTAssertFalse(try reloaded.load().contains { $0.id != before[0].id && $0.id != before[1].id },
                       "the post-backup case is gone — all-or-nothing, never a merge")

        // Sealing survived: a wrong key over a COPY of the restored
        // store refuses authentication — restore wrote only sealed
        // bytes. (The wrong-key load quarantines, so it runs on a copy.)
        let copy = fixture.directory.deletingLastPathComponent()
            .appendingPathComponent("sealed-probe-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.copyItem(at: fixture.directory, to: copy)
        let wrongKey = CaseStore(directory: copy, key: CaseStore.generateKey())
        XCTAssertThrowsError(try wrongKey.load()) { error in
            guard case .wrongKey = error as? CaseStoreError else {
                return XCTFail("expected a wrong-key refusal from the restored sealed store, got \(error)")
            }
        }
    }

    // MARK: - Sealed backups, never torn (criterion 1)

    /// A sealed backup is copy-then-verify: no staging directory
    /// survives, every file in the sealed tree independently
    /// re-checksums against the manifest, the manifest covers exactly
    /// the store's data files (manifest + case + journal + template —
    /// never the lock), and a torn or foreign directory is never
    /// OFFERED as a backup.
    func testBackupIsSealedCopyThenVerifyAndNeverTorn() throws {
        let fixture = try freshLifecycleFixture()
        _ = try populatedStore(fixture)
        let receipt = try fixture.lifecycle.createBackup()

        // No staging leftovers; exactly the one sealed directory.
        let rootChildren = try FileManager.default.contentsOfDirectory(atPath: fixture.backupsRoot.path)
        XCTAssertEqual(rootChildren, [receipt.directory.lastPathComponent],
                       "a running app never sees a torn backup: staging never survives a seal")

        // Every sealed byte independently re-checksums (the check's own
        // SHA-256, not the module's).
        let manifestURL = receipt.directory.appendingPathComponent(CaseBackupManifest.filename)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let manifest = try decoder.decode(CaseBackupManifest.self, from: readJSON(manifestURL))
        XCTAssertEqual(manifest.format, CaseBackupManifest.formatVersion)
        XCTAssertFalse(manifest.entries.isEmpty)
        for entry in manifest.entries {
            let bytes = try readJSON(receipt.directory.appendingPathComponent(entry.path))
            XCTAssertEqual(bytes.count, entry.bytes, "\(entry.path): byte count agrees")
            XCTAssertEqual(sha256Hex(bytes), entry.sha256, "\(entry.path): digest agrees")
            XCTAssertFalse(entry.path.contains(CaseStore.lockFilename),
                           "the lock file is coordination, not data — it never rides the backup")
        }
        XCTAssertTrue(manifest.entries.contains { $0.path.hasSuffix(".case") })
        XCTAssertTrue(manifest.entries.contains { $0.path.hasSuffix(".history") },
                      "the version journals ride the backup")
        XCTAssertTrue(manifest.entries.contains { $0.path == "manifest.json" })

        // The offered list holds only verified backups: an injected
        // staging artifact and a bit-flipped clone are refused listing.
        let files = FileManager.default
        let junk = fixture.backupsRoot.appendingPathComponent(".staging-junk", isDirectory: true)
        try files.createDirectory(at: junk, withIntermediateDirectories: true)
        let flipped = fixture.backupsRoot.appendingPathComponent("case-store-torn", isDirectory: true)
        try files.copyItem(at: receipt.directory, to: flipped)
        let caseFile = try files.contentsOfDirectory(atPath: flipped.path).first { $0.hasSuffix(".case") }
        let flippedCase = flipped.appendingPathComponent(try XCTUnwrap(caseFile))
        var bytes = try readJSON(flippedCase)
        bytes[10] ^= 0xFF
        try bytes.write(to: flippedCase)

        let offered = fixture.lifecycle.listSealedBackups().map(\.directory.lastPathComponent)
        XCTAssertEqual(offered, [receipt.directory.lastPathComponent],
                       "a torn or corrupt directory is never offered for restore")

        // And restoring the torn clone refuses with the checksum finding.
        XCTAssertThrowsError(try fixture.lifecycle.restore(from: flipped)) { error in
            guard case .refusesCorruptBackup(let path, _, _) = error as? CaseDataLifecycleError else {
                return XCTFail("expected a corrupt-backup refusal, got \(error)")
            }
            XCTAssertTrue(path.hasSuffix(".case"), "the refusal names the corrupt file")
        }
    }

    // MARK: - Restore is all-or-nothing (criterion 2)

    /// Restore refuses to MERGE: a case created after the backup is
    /// gone after restore, its files included; the pre-restore state
    /// survives in the safety copy (that is where the post-backup case
    /// still lives); the store loads clean afterward.
    func testRestoreRefusesToMergeAndIsAllOrNothing() throws {
        let fixture = try freshLifecycleFixture()
        _ = try populatedStore(fixture)
        let receipt = try fixture.lifecycle.createBackup()
        let added = try fixture.store.createCase(title: "Added after backup",
                                                 dictation: lifecycleUnilateralDictation)

        let restoreReceipt = try fixture.lifecycle.restore(from: receipt.directory)

        // The added case's files are GONE from the live store.
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: fixture.directory.appendingPathComponent("\(added.id).case").path),
            "restore swaps directories — it never merges files in place")
        let reloaded = CaseStore(directory: fixture.directory, key: fixture.key)
        XCTAssertFalse(try reloaded.load().contains { $0.id == added.id },
                       "the merged-in case is not there — all-or-nothing")

        // The safety copy preserved the pre-restore state — the added
        // case's file still exists THERE.
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: restoreReceipt.safetyCopy.appendingPathComponent("\(added.id).case").path),
            "the safety copy holds the pre-restore state, nothing was silently lost")

        // A mid-restore failure rolls back: a backup whose staging copy
        // cannot verify (simulated by a torn backup) leaves the live
        // store exactly as it was.
        let tornBackup = fixture.backupsRoot.appendingPathComponent("case-store-torn", isDirectory: true)
        try FileManager.default.copyItem(at: receipt.directory, to: tornBackup)
        let listed = try FileManager.default.contentsOfDirectory(atPath: tornBackup.path)
            .first { $0.hasSuffix(".case") }
        try FileManager.default.removeItem(at: tornBackup.appendingPathComponent(XCTUnwrap(listed)))
        XCTAssertThrowsError(try fixture.lifecycle.restore(from: tornBackup)) { error in
            guard case .refusesBackupMissingFile = error as? CaseDataLifecycleError else {
                return XCTFail("expected a torn-backup refusal, got \(error)")
            }
        }
        let after = CaseStore(directory: fixture.directory, key: fixture.key)
        XCTAssertEqual(try after.load().count, 2,
                       "a refused restore left the live store untouched")
    }

    // MARK: - Corrupt backup refusal (criterion 2)

    /// A corrupt backup refuses with the checksum finding — the file,
    /// the expected digest, the found digest — and the live store is
    /// not touched in any way (byte compare, not just load).
    func testCorruptBackupRefusesWithTheChecksumFinding() throws {
        let fixture = try freshLifecycleFixture()
        _ = try populatedStore(fixture)
        let receipt = try fixture.lifecycle.createBackup()

        // Flip one byte of one sealed case file inside the backup.
        let caseName = try FileManager.default.contentsOfDirectory(atPath: receipt.directory.path)
            .first { $0.hasSuffix(".case") }
        let corruptURL = receipt.directory.appendingPathComponent(try XCTUnwrap(caseName))
        var bytes = try readJSON(corruptURL)
        bytes[bytes.count / 2] ^= 0xFF
        try bytes.write(to: corruptURL)

        let storeFilesBefore = try CaseDataLifecycle.fileTree(of: fixture.directory,
                                                              excluding: CaseStore.lockFilename)
        var beforeDigests: [String: String] = [:]
        for name in storeFilesBefore {
            beforeDigests[name] = sha256Hex(try readJSON(fixture.directory.appendingPathComponent(name)))
        }

        XCTAssertThrowsError(try fixture.lifecycle.restore(from: receipt.directory)) { error in
            guard case .refusesCorruptBackup(let path, let expected, let found)
                = error as? CaseDataLifecycleError else {
                return XCTFail("expected a corrupt-checksum refusal, got \(error)")
            }
            XCTAssertTrue(path.hasSuffix(".case"), "the refusal names the corrupt file, got \(path)")
            XCTAssertNotEqual(expected, found, "both digests are named and differ")
            let sentence = "\(error)"
            XCTAssertTrue(sentence.contains("Nothing was restored"),
                          "the sentence says the store was not touched")
        }

        for name in storeFilesBefore {
            let now = sha256Hex(try readJSON(fixture.directory.appendingPathComponent(name)))
            XCTAssertEqual(now, beforeDigests[name],
                           "\(name): the live store is byte-identical after the refusal")
        }
    }

    // MARK: - Secure wipe (criterion 3)

    /// Case deletion removes exactly what the store names for that
    /// case — the sealed record AND its version journal — plus the
    /// manifest row; the store stays loadable; an unknown id refuses;
    /// and the retention purge gate REFUSES anything not archived at
    /// wipe time (no re-deciding on stale facts).
    func testWipeCaseRemovesFilesJournalAndManifestRow() throws {
        let fixture = try freshLifecycleFixture()
        let store = fixture.store
        let keeper = try store.createCase(title: "Keeper", dictation: lifecycleUnilateralDictation)
        let toWipe = try store.createCase(title: "To wipe", dictation: lifecycleUnilateralDictation)
        let signed = try store.sign(id: toWipe.id, surgeon: "Dr. A. Synth",
                                     walkthrough: completeWalkthrough(store: store, id: toWipe.id))
        _ = try store.archive(id: signed.id)

        try fixture.lifecycle.secureWipeCase(id: signed.id)
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: fixture.directory.appendingPathComponent("\(signed.id).case").path),
            "the sealed record is gone")
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: fixture.directory.appendingPathComponent("\(signed.id).history").path),
            "the version journal is gone — the wipe set is the store's own naming")
        XCTAssertFalse(try store.manifestFacts().contains { $0.id == signed.id },
                       "the manifest row went with the files")
        let summaries = try store.load()
        XCTAssertEqual(summaries.map(\.id), [keeper.id], "the store stays loadable, one case left")

        XCTAssertThrowsError(try fixture.lifecycle.secureWipeCase(id: "no-such-case")) { error in
            guard case .refusesWipeOfUnknownCase = error as? CaseDataLifecycleError else {
                return XCTFail("expected an unknown-case refusal, got \(error)")
            }
        }

        // The retention gate: a SIGNED case is not purgable — only
        // archived rows are, re-read at wipe time.
        let signedKeeper = try store.sign(id: keeper.id, surgeon: "Dr. A. Synth",
                                          walkthrough: completeWalkthrough(store: store, id: keeper.id))
        XCTAssertThrowsError(try fixture.lifecycle.secureWipeCase(id: keeper.id, onlyIfArchived: true)) { error in
            guard case .refusesPurgeOfNonArchivedCase(_, let status)
                = error as? CaseDataLifecycleError else {
                return XCTFail("expected a non-archived purge refusal, got \(error)")
            }
            XCTAssertEqual(status, CaseStatus.signed.rawValue)
        }
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: fixture.directory.appendingPathComponent("\(signedKeeper.id).case").path),
            "the refused purge destroyed nothing")
    }

    /// The whole-store wipe leaves ONLY the lock file, empties the
    /// quarantine corner too, and writes its audit entry.
    func testWholeStoreSecureWipeRemovesEverythingButTheLock() throws {
        let fixture = try freshLifecycleFixture()
        _ = try populatedStore(fixture)
        // A quarantined file — damaged data the wipe must also destroy.
        let quarantine = fixture.directory.appendingPathComponent("quarantine", isDirectory: true)
        try FileManager.default.createDirectory(at: quarantine, withIntermediateDirectories: true)
        try Data("damaged".utf8).write(to: quarantine.appendingPathComponent("junk.case"))

        try fixture.lifecycle.secureWipeStore()

        let remaining = try FileManager.default.contentsOfDirectory(atPath: fixture.directory.path)
        XCTAssertEqual(remaining, [CaseStore.lockFilename],
                       "only the coordination lock survives; every data file is gone")

        switch fixture.lifecycle.audit.load() {
        case .success(let loaded):
            let kinds = loaded.log.entries.map(\.kind)
            XCTAssertTrue(kinds.contains(.storeSecureWiped), "the wipe is audited")
        case .failure(let error):
            XCTFail("the audit trail must verify after a wipe: \(error)")
        }
    }

    /// Data is never destroyed unaudited: with an audit trail that
    /// cannot prove itself, case wipe AND store wipe both refuse with
    /// the unaudited-wipe sentence and destroy nothing.
    func testUnauditedWipeRefusesAndDestroysNothing() throws {
        let fixture = try freshLifecycleFixture()
        let created = try fixture.store.createCase(title: "Case", dictation: lifecycleUnilateralDictation)
        let casePath = fixture.directory.appendingPathComponent("\(created.id).case")

        // Break the audit trail: an entries file that cannot parse.
        try Data("not an audit entry".utf8).write(to: fixture.auditDir.appendingPathComponent("entries.jsonl"))

        XCTAssertThrowsError(try fixture.lifecycle.secureWipeCase(id: created.id)) { error in
            guard case .refusesUnauditedWipe = error as? CaseDataLifecycleError else {
                return XCTFail("expected an unaudited-wipe refusal, got \(error)")
            }
            XCTAssertTrue("\(error)".contains("never destroyed unaudited"),
                          "the sentence says exactly what refused and why")
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: casePath.path),
                      "the refused wipe left the file untouched")

        XCTAssertThrowsError(try fixture.lifecycle.secureWipeStore()) { error in
            guard case .refusesUnauditedWipe = error as? CaseDataLifecycleError else {
                return XCTFail("expected an unaudited-wipe refusal for the store wipe, got \(error)")
            }
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: casePath.path),
                      "the refused store wipe destroyed nothing")
    }

    // MARK: - Retention (criterion 4)

    /// Retention is OFF by default: no policy file loads disabled, a
    /// run is a certified no-op (no archive, no delete, no audit
    /// entry), and the store's bytes are identical after the run.
    func testRetentionIsOffByDefaultAndNothingAutoDeletes() throws {
        let fixture = try freshLifecycleFixture()
        let old = Date().addingTimeInterval(-400 * 86_400)
        let store = fixture.store
        // A signed case and an archived case, both FAR past any sane
        // window — if retention ever leaked past its off switch, these
        // would move.
        let toSign = try store.createCase(title: "Old signed", dictation: lifecycleUnilateralDictation)
        _ = try store.sign(id: toSign.id, surgeon: "Dr. A. Synth",
                           walkthrough: completeWalkthrough(store: store, id: toSign.id), now: old)
        let toArchive = try store.createCase(title: "Old archived", dictation: lifecycleUnilateralDictation)
        let archived = try store.sign(id: toArchive.id, surgeon: "Dr. A. Synth",
                                      walkthrough: completeWalkthrough(store: store, id: toArchive.id), now: old)
        _ = try store.archive(id: archived.id, now: old)

        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.lifecycle.policyURL.path),
                       "no policy file exists on a fresh install — that IS the off state")
        let policy = try fixture.lifecycle.loadRetentionPolicy()
        XCTAssertEqual(policy.enabled, false, "off by default, decoded from absence")

        let before = try Dictionary(uniqueKeysWithValues:
            CaseDataLifecycle.fileTree(of: fixture.directory, excluding: CaseStore.lockFilename)
                .map { ($0, sha256Hex(try readJSON(fixture.directory.appendingPathComponent($0)))) })
        let beforeSummaries = try store.load()

        let outcome = try fixture.lifecycle.applyRetentionPolicy(to: store)
        guard case .disabled = outcome else {
            return XCTFail("a disabled policy must report disabled, got \(outcome)")
        }

        let after = try Dictionary(uniqueKeysWithValues:
            CaseDataLifecycle.fileTree(of: fixture.directory, excluding: CaseStore.lockFilename)
                .map { ($0, sha256Hex(try readJSON(fixture.directory.appendingPathComponent($0)))) })
        XCTAssertEqual(before, after, "nothing auto-deleted: the store's bytes are identical")
        XCTAssertEqual(try store.load().map(\.id), beforeSummaries.map(\.id),
                       "no case moved, archived, or vanished")
        if case .success(let loaded) = fixture.lifecycle.audit.load() {
            XCTAssertFalse(loaded.log.entries.map(\.kind).contains(.retentionApplied),
                           "a disabled retention run writes no audit entry — it did nothing")
        }
    }

    /// Explicit-enable semantics, from manifest facts only: with the
    /// policy enabled, a signed case past the auto-archive window is
    /// archived through the ordinary path; an archived case past the
    /// purge window is securely wiped (files, journal, row); a DRAFT
    /// past every window is untouched; a fresh signed case is
    /// untouched; and the purge decision reads the manifest row's
    /// date, not the decrypted record — an archived case whose index
    /// row says old purges even though its record was just written.
    func testRetentionExplicitEnableUsesManifestFactsOnly() throws {
        let fixture = try freshLifecycleFixture()
        let store = fixture.store
        let old = Date().addingTimeInterval(-400 * 86_400)

        let draft = try store.createCase(title: "Old draft", dictation: lifecycleUnilateralDictation)
        let fresh = try store.createCase(title: "Fresh signed", dictation: lifecycleUnilateralDictation)
        _ = try store.sign(id: fresh.id, surgeon: "Dr. A. Synth",
                           walkthrough: completeWalkthrough(store: store, id: fresh.id))
        let toArchive = try store.createCase(title: "Auto-archive me", dictation: lifecycleUnilateralDictation)
        let archivable = try store.sign(id: toArchive.id, surgeon: "Dr. A. Synth",
                                        walkthrough: completeWalkthrough(store: store, id: toArchive.id), now: old)
        let toPurge = try store.createCase(title: "Purge me", dictation: lifecycleUnilateralDictation)
        let purgeable = try store.sign(id: toPurge.id, surgeon: "Dr. A. Synth",
                                       walkthrough: completeWalkthrough(store: store, id: toPurge.id))
        _ = try store.archive(id: purgeable.id)

        // The manifest-facts-only pin: rewrite the archived case's
        // INDEX row to look 400 days old while its record was signed
        // moments ago. A purge driven by decrypted records would spare
        // it; a manifest-facts-driven purge takes it.
        let manifestURL = fixture.directory.appendingPathComponent("manifest.json")
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var manifest = try decoder.decode(CaseManifest.self, from: readJSON(manifestURL))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        manifest.entries.removeAll { $0.id == purgeable.id }
        manifest.entries.append(.init(id: purgeable.id, status: .archived, updatedAt: old))
        try encoder.encode(manifest).write(to: manifestURL, options: .atomic)

        try fixture.lifecycle.saveRetentionPolicy(
            CaseRetentionPolicy(enabled: true, autoArchiveAfterDays: 30, purgeArchivedAfterDays: 60))

        let outcome = try fixture.lifecycle.applyRetentionPolicy(to: store)
        guard case .applied(let archivedIDs, let purgedIDs) = outcome else {
            return XCTFail("an enabled policy with due cases must apply, got \(outcome)")
        }
        XCTAssertEqual(archivedIDs, [archivable.id], "the signed case past its window was auto-archived")
        XCTAssertEqual(purgedIDs, [purgeable.id],
                       "the archived case whose manifest row is old was purged — manifest facts only")

        XCTAssertFalse(FileManager.default.fileExists(
            atPath: fixture.directory.appendingPathComponent("\(purgeable.id).case").path),
            "the purged case's sealed record is securely gone")
        let statuses = try store.load()
        XCTAssertTrue(statuses.contains { $0.id == draft.id && $0.status == .draft },
                      "a draft is never auto-touched by retention")
        XCTAssertTrue(statuses.contains { $0.id == fresh.id && $0.status == .signed },
                      "a fresh signed case is untouched")
        XCTAssertTrue(statuses.contains { $0.id == archivable.id && $0.status == .archived },
                      "the auto-archived case landed archived through the ordinary path")

        // The run is audited with counts; details carry no case ids.
        if case .success(let loaded) = fixture.lifecycle.audit.load() {
            let entry = try XCTUnwrap(loaded.log.entries.first { $0.kind == .retentionApplied },
                                      "the retention run is audited")
            XCTAssertFalse(entry.detail.contains(purgeable.id),
                           "audit details carry counts, never case ids")
        } else {
            XCTFail("the audit trail must verify after a retention run")
        }

        // Invalid windows refuse on save; a damaged policy refuses on
        // load and never resets itself.
        XCTAssertThrowsError(try fixture.lifecycle.saveRetentionPolicy(
            CaseRetentionPolicy(enabled: true, purgeArchivedAfterDays: 0))) { error in
            guard case .refusesInvalidPolicy = error as? CaseDataLifecycleError else {
                return XCTFail("expected an invalid-policy refusal, got \(error)")
            }
        }
        try Data("garbage".utf8).write(to: fixture.lifecycle.policyURL)
        XCTAssertThrowsError(try fixture.lifecycle.loadRetentionPolicy()) { error in
            guard case .refusesUnknownPolicyShape = error as? CaseDataLifecycleError else {
                return XCTFail("expected an unknown-policy-shape refusal, got \(error)")
            }
        }
    }

    // MARK: - Backup serializes with writers (the live-store invariant)

    /// Backup takes the store's OWN lock: while another writer holds
    /// the lock file, the backup blocks; released, it seals. The audit
    /// store's flock pattern, applied to the case store.
    func testBackupSerializesWithStoreWriters() throws {
        let fixture = try freshLifecycleFixture()
        _ = try populatedStore(fixture)

        let lockURL = fixture.directory.appendingPathComponent(CaseStore.lockFilename)
        let holderFD = open(lockURL.path, O_RDWR | O_CREAT, 0o644)
        XCTAssertGreaterThanOrEqual(holderFD, 0, "the check opens the same lock file the store does")
        XCTAssertEqual(flock(holderFD, LOCK_EX), 0)
        defer { close(holderFD) }

        var receipt: CaseBackupReceipt?
        var thrown: Error?
        let queue = DispatchQueue(label: "lifecycle-backup-probe")
        let group = DispatchGroup()
        group.enter()
        queue.async {
            do { receipt = try fixture.lifecycle.createBackup() }
            catch { thrown = error }
            group.leave()
        }

        // While the lock is held the backup cannot finish.
        let blocked = group.wait(timeout: .now() + 0.5)
        XCTAssertEqual(blocked, .timedOut,
                       "the backup serialized behind the lock-holding writer")
        XCTAssertEqual(flock(holderFD, LOCK_UN), 0)  // release the writer
        XCTAssertEqual(group.wait(timeout: .now() + 30), .success,
                       "once the writer releases, the backup seals")
        XCTAssertNil(thrown)
        _ = try XCTUnwrap(receipt, "the backup completed after the lock was released")
    }

    // MARK: - The surfaces tell the truth (criteria 1, 3, 4 + the manual)

    /// Source-pinned discipline (the repo's precedent for glue that
    /// cannot be behavior-checked): the wipe is a real multi-pass
    /// overwrite fsynced before removal with a random final pass; the
    /// lifecycle runs on the store's own lock file; the module is
    /// local-only (ADR-003); the Data tab, the File ▸ Back Up command,
    /// the confirmations, the honesty note, and OPERATOR-MANUAL §5/§8
    /// all carry the same claims; and every new chrome key is a
    /// parity-audited EN/ES pair.
    func testWipeBackupDisciplineAndSurfacesTellTheTruth() throws {
        let lifecycleSource = try dataLifecycleSource("Sources/SurgeonKit/CaseDataLifecycle.swift")
        XCTAssertTrue(lifecycleSource.contains("for pass in 0..<wipePasses"),
                      "the wipe writes every pass in a loop — the discipline is real code, not a comment")
        XCTAssertTrue(lifecycleSource.contains("fsync(descriptor)"),
                      "each overwrite pass is fsynced before the file is removed")
        XCTAssertTrue(lifecycleSource.contains("SecRandomCopyBytes"),
                      "the final pass is random bytes")
        XCTAssertTrue(lifecycleSource.contains("CaseStore.lockFilename"),
                      "backup/restore/wipe take the store's own lock — serialized with writers")
        for symbol in ["URLSession", "dataTask", "downloadTask", "NWConnection",
                       "CFNetwork", "socket(", "connect("] {
            XCTAssertFalse(lifecycleSource.contains(symbol),
                           "the data lifecycle is local-only: '\(symbol)' must not appear")
        }

        // The manual's claims are the code's claims.
        let manual = try dataLifecycleSource("docs/OPERATOR-MANUAL.md")
        for claim in ["never merges", "wear-leveling", "FileVault",
                      "OFF by default", "safety copy", "checksum"] {
            XCTAssertTrue(manual.contains(claim),
                          "OPERATOR-MANUAL §5 must carry the honest claim '\(claim)'")
        }

        // The UI surfaces: the Data tab, the honesty note, the
        // confirmations, the backup location display, and the full
        // File ▸ Data section (back up, restore, wipe).
        let tabs = try dataLifecycleSource("Sources/KestrelSurgicalApp/ModelManagerPaneView.swift")
        XCTAssertTrue(tabs.contains("settingsDataTab"), "Settings carries the Data tab")
        let pane = try dataLifecycleSource("Sources/KestrelSurgicalApp/DataLifecyclePaneView.swift")
        XCTAssertTrue(pane.contains("dataWipeHonestyNote"),
                      "the SSD reality is stated in the UI, not only the manual")
        XCTAssertTrue(pane.contains("dataBackupsLocationFormat"),
                      "the Data tab shows WHERE backups live, matching the manual's §5 path")
        XCTAssertGreaterThanOrEqual(pane.components(separatedBy: "confirmationDialog").count - 1, 3,
                       "restore, case wipe, and store wipe each run behind a confirmation")
        // Retention applies only through the operator's explicit
        // enable: both application sites (launch and save) are gated
        // on policy.enabled, and the apply call goes through the
        // check-pinned SurgeonKit core.
        XCTAssertTrue(pane.components(separatedBy: "if policy.enabled").count - 1 >= 2,
                      "retention runs at launch and on save, each gated on the explicit enable")
        XCTAssertTrue(pane.contains("applyRetentionPolicy(to:"),
                      "the app drives the check-pinned retention core, not a copy of it")
        let app = try dataLifecycleSource("Sources/KestrelSurgicalApp/KestrelSurgicalApp.swift")
        for menuPin in ["menuDataSection", "menuBackUpCaseStore", "menuRestoreBackup",
                        "menuWipeStore", "NSOpenPanel"] {
            XCTAssertTrue(app.contains(menuPin) || pane.contains(menuPin),
                          "File ▸ Data carries '\(menuPin)' — back up, restore, and wipe")
        }

        // Every new key is a parity-audited pair.
        for key: AppChromeKey in [.settingsDataTab, .dataIntro, .dataBackupSection,
                                  .dataBackupButton, .dataBackupLastFormat, .dataBackupNoneYet,
                                  .dataBackupCountFormat, .dataRestoreSection, .dataRestorePickLabel,
                                  .dataRestoreButton, .dataRestoreConfirmTitle, .dataRestoreConfirmMessage,
                                  .dataRestoreConfirmButton, .dataRetentionSection, .dataRetentionOffNote,
                                  .dataRetentionEnableToggle, .dataRetentionAutoArchiveFormat,
                                  .dataRetentionPurgeFormat, .dataRetentionDaysUnit, .dataRetentionFactsNote,
                                  .dataRetentionSaveButton, .dataRetentionSavedNote, .dataWipeSection,
                                  .dataWipeCasePickerLabel, .dataWipeCaseButton, .dataWipeCaseConfirmTitle,
                                  .dataWipeCaseConfirmMessage, .dataWipeStoreButton, .dataWipeStoreConfirmTitle,
                                  .dataWipeStoreConfirmMessage, .dataWipeHonestyNote, .dataNoticePrefix,
                                  .dataBackupsLocationFormat, .dataRetentionRanFormat,
                                  .menuDataSection, .menuBackUpCaseStore, .menuRestoreBackup,
                                  .menuWipeStore] {
            auditLocalizedPair(AppChrome.string(key, language: .en),
                               AppChrome.string(key, language: .es),
                               "appChrome.\(key.rawValue)")
        }
    }

    // MARK: - Suite registration
    //
    // NOT registered in main.swift — the parallel-merge protocol holds
    // main.swift for the supervisor. The registration line (append to
    // the registry, after __procedureManagerCheckSet):
    //
    //     SurgeonChecks.__dataLifecycleCheckSet,
    //
    // is recorded in .agents/missions/2026-10-16-data-lifecycle/journal.md.

    static let __dataLifecycleCheckSet = CheckSet(
        suite: "DataLifecycleChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testBackupRoundTripsThroughRestoreOnARealStore") { try $0.testBackupRoundTripsThroughRestoreOnARealStore() },
            .init(name: "testBackupIsSealedCopyThenVerifyAndNeverTorn") { try $0.testBackupIsSealedCopyThenVerifyAndNeverTorn() },
            .init(name: "testRestoreRefusesToMergeAndIsAllOrNothing") { try $0.testRestoreRefusesToMergeAndIsAllOrNothing() },
            .init(name: "testCorruptBackupRefusesWithTheChecksumFinding") { try $0.testCorruptBackupRefusesWithTheChecksumFinding() },
            .init(name: "testWipeCaseRemovesFilesJournalAndManifestRow") { try $0.testWipeCaseRemovesFilesJournalAndManifestRow() },
            .init(name: "testWholeStoreSecureWipeRemovesEverythingButTheLock") { try $0.testWholeStoreSecureWipeRemovesEverythingButTheLock() },
            .init(name: "testUnauditedWipeRefusesAndDestroysNothing") { try $0.testUnauditedWipeRefusesAndDestroysNothing() },
            .init(name: "testRetentionIsOffByDefaultAndNothingAutoDeletes") { try $0.testRetentionIsOffByDefaultAndNothingAutoDeletes() },
            .init(name: "testRetentionExplicitEnableUsesManifestFactsOnly") { try $0.testRetentionExplicitEnableUsesManifestFactsOnly() },
            .init(name: "testBackupSerializesWithStoreWriters") { try $0.testBackupSerializesWithStoreWriters() },
            .init(name: "testWipeBackupDisciplineAndSurfacesTellTheTruth") { try $0.testWipeBackupDisciplineAndSurfacesTellTheTruth() },
        ])
}

/// Repo-root-relative source reads for the discipline pins (the
/// procMgrSource pattern).
private func dataLifecycleSource(_ relative: String) throws -> String {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    return try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
}

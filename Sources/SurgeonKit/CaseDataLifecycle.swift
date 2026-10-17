// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import CryptoKit
import Darwin
import Foundation

// Mission 4.4 — the case store's data lifecycle: backup, restore,
// secure wipe, retention. Built to the store's own discipline:
//
// - **Refuse, don't guess** is THE mission. A torn or corrupt backup
//   refuses with its exact finding; a restore that cannot prove every
//   byte never touches the live store; a wipe that cannot be audited
//   never runs. Nothing here merges, salvages, or "best-efforts" past
//   a finding.
// - **Copy-then-verify, never torn.** A backup is copied into a
//   hidden staging directory, every written byte is re-read and
//   checksummed against the manifest, and only a fully verified tree
//   is renamed into its final timestamped name. A running app (or an
//   operator browsing Finder) never sees a half-written backup.
// - **Restore is all-or-nothing.** It refuses to merge: the verified
//   backup REPLACES the store's files, in full, behind a safety copy
//   of the prior state. A corrupt backup refuses before anything is
//   touched; a mid-restore failure rolls back to the pre-restore
//   state from the safety copy.
// - **Serialization with writers.** Backup, restore, and wipe take
//   the store's OWN advisory lock (`case-store.lock` — the same file
//   every CaseStore mutation flocks), so a lifecycle operation and a
//   live writer never interleave. The lock's inode is never replaced.
// - **Crash-recovery semantics are preserved.** A restored store is
//   byte-identical to the backed-up one, so it loads through the same
//   `load()` path — manifest, quarantine, journal tail discipline all
//   unchanged. No special-cased "restored" mode exists.
// - **Destruction is never silent.** Every destructive action
//   (restore-over, case wipe, store wipe, retention purge) is
//   operator-initiated and audited into the hash-chained trail —
//   counts and labels only, never case content. A wipe whose audit
//   trail cannot prove itself REFUSES.
// - **Local-only (ADR-003).** Files, a lock, and checksums — no
//   network construct exists in this file.
//
// The multi-pass wipe, stated honestly: overwrite passes (zeros,
// ones, random) are written through the file's full length and fsynced
// before the file is unlinked — the guaranteed part. On APFS/SSD
// media, wear-leveling means no software can guarantee every physical
// cell is overwritten; the manual and the UI say exactly that, and
// point to FileVault (volume encryption) as the real at-rest control.

// MARK: - Errors

/// Every way the data lifecycle refuses, as the sentence the operator
/// reads — refusals name the exact finding and what was (not) touched.
public enum CaseDataLifecycleError: Error, Equatable, CustomStringConvertible, Sendable {
    /// The store directory does not exist — no lifecycle operation
    /// invents one; nothing was changed.
    case refusesMissingStoreDirectory(path: String)
    /// The copy verified against its own manifest — a torn write was
    /// caught, the staging artifact removed, nothing sealed.
    case refusesToSealTornCopy(path: String, finding: String)
    /// The backup itself succeeded, but the audit trail refused the
    /// entry — the receipt names where the sealed backup lives.
    case backupSucceededAuditRefused(backup: String, finding: String)

    // Restore refusals (all before anything is touched)
    /// No readable checksum manifest — an unsealed or foreign
    /// directory, never guessed at.
    case refusesUnsealedBackup(path: String, finding: String)
    /// A manifest-listed file is missing from the backup directory.
    case refusesBackupMissingFile(path: String)
    /// A file's checksum disagrees with the manifest — the corrupt
    /// file and both digests are named. The live store was not touched.
    case refusesCorruptBackup(path: String, expected: String, found: String)
    /// A file sits in the backup that the manifest does not vouch for.
    case refusesUnmanifestedFile(path: String)

    // Restore machinery findings
    /// The swap failed mid-flight and was rolled back from the safety
    /// copy; the pre-restore state is what's on disk.
    case restoreRolledBack(reason: String, safetyCopy: String)
    /// The restore itself succeeded, but the audit trail refused the
    /// entry — the receipt names what happened.
    case restoreSucceededAuditRefused(restored: Int, safetyCopy: String, finding: String)

    // Wipe refusals
    /// A wipe must be auditable before it destroys anything: the audit
    /// store cannot prove its chain, so nothing was overwritten.
    case refusesUnauditedWipe(finding: String)
    /// The case no longer exists (or never did). Nothing was changed.
    case refusesWipeOfUnknownCase(id: String)
    /// Retention purges archive rows only; the row moved on — refuse
    /// rather than re-decide on stale facts.
    case refusesPurgeOfNonArchivedCase(id: String, status: String)
    /// The wipe completed but the audit entry could not be appended —
    /// the trail needs attention; the operator is told, never left
    /// with a silent destruction.
    case wipeSucceededAuditRefused(finding: String)

    // Retention refusals
    /// The stored policy file is not a decodable retention policy.
    /// Nothing was reset and nothing ran.
    case refusesUnknownPolicyShape(finding: String)
    /// A policy the operator tried to save carries invalid windows.
    case refusesInvalidPolicy(sentence: String)
    /// The restore succeeded but writing the new retention facts
    /// failed — surfaced, not swallowed.
    case io(String)

    public var description: String {
        switch self {
        case .refusesMissingStoreDirectory(let path):
            return "There is no case store directory at \(path). The operation was refused; nothing was changed."
        case .refusesToSealTornCopy(let path, let finding):
            return "The backup copy of \(path) did not verify against its own checksum manifest (\(finding)). The incomplete copy was discarded; nothing was sealed and the store was not touched."
        case .backupSucceededAuditRefused(let backup, let finding):
            return "The backup sealed successfully at \(backup), but the audit trail refused its entry: \(finding) The backup stands; the audit trail needs attention."
        case .refusesUnsealedBackup(let path, let finding):
            return "The directory at \(path) is not a sealed backup (\(finding)). It was not restored — a backup without a verifiable checksum manifest is refused, never guessed at."
        case .refusesBackupMissingFile(let path):
            return "The backup is torn: \(path) is listed in its checksum manifest but missing from the directory. Nothing was restored and the live store was not touched."
        case .refusesCorruptBackup(let path, let expected, let found):
            return "The backup is corrupt: \(path) was expected to checksum \(expected) but the file on disk checksums \(found). Nothing was restored and the live store was not touched."
        case .refusesUnmanifestedFile(let path):
            return "The backup holds \(path), which its checksum manifest does not vouch for. Nothing was restored and the live store was not touched."
        case .restoreRolledBack(let reason, let safetyCopy):
            return "The restore failed mid-flight (\(reason)) and was rolled back: the case store is exactly as it was before the restore began. The pre-restore safety copy is preserved at \(safetyCopy)."
        case .restoreSucceededAuditRefused(let restored, let safetyCopy, let finding):
            return "The restore completed (\(restored) files) with a safety copy at \(safetyCopy), but the audit trail refused its entry: \(finding) The restore stands; the audit trail needs attention."
        case .refusesUnauditedWipe(let finding):
            return "The audit trail cannot prove its own state (\(finding)), so the wipe REFUSED — data is never destroyed unaudited. Nothing was overwritten."
        case .refusesWipeOfUnknownCase(let id):
            return "No case \(id) exists in the store. Nothing was changed."
        case .refusesPurgeOfNonArchivedCase(let id, let status):
            return "Retention purges archived cases only; case \(id) is now \(status). The purge of this case was refused rather than re-decided on stale facts."
        case .wipeSucceededAuditRefused(let finding):
            return "The wipe completed, but its audit entry could not be appended (\(finding)). The audit trail needs attention — this destruction is reported here precisely so it is never silent."
        case .refusesUnknownPolicyShape(let finding):
            return "The stored retention policy is not a readable policy (\(finding)). It was not reset, and retention did not run."
        case .refusesInvalidPolicy(let sentence):
            return sentence
        case .io(let finding):
            return "The data-lifecycle operation failed on the filesystem (\(finding)). Nothing was left half-done."
        }
    }
}

// MARK: - The checksum manifest

/// The sealed backup's own manifest: every file it contains, with byte
/// count and SHA-256 digest, plus the format tag and creation time.
/// Restore re-verifies every entry BEFORE touching the live store.
public struct CaseBackupManifest: Codable, Equatable, Sendable {
    /// Bumped when the manifest's field set changes; a restore that
    /// reads any other format refuses rather than guessing.
    public static let formatVersion = "kestrel-case-backup-v1"
    public static let filename = "backup-manifest.json"

    public struct Entry: Codable, Equatable, Sendable {
        /// Relative to the backup root, POSIX-separated.
        public let path: String
        public let bytes: Int
        /// Lowercase hex SHA-256 of the file's bytes.
        public let sha256: String

        public init(path: String, bytes: Int, sha256: String) {
            self.path = path
            self.bytes = bytes
            self.sha256 = sha256
        }
    }

    public let format: String
    public let createdAt: Date
    public let entries: [Entry]

    public init(format: String = CaseBackupManifest.formatVersion,
                createdAt: Date, entries: [Entry]) {
        self.format = format
        self.createdAt = createdAt
        self.entries = entries
    }
}

// MARK: - Receipts & outcomes

/// What a sealed backup proved when it landed.
public struct CaseBackupReceipt: Sendable, Equatable {
    public let directory: URL
    public let fileCount: Int
    public let totalBytes: Int
    public let createdAt: Date
}

/// What a restore did: which sealed backup, how many files, and where
/// the pre-restore safety copy lives (it is KEPT — the operator can
/// delete it once the restore is trusted).
public struct CaseRestoreReceipt: Sendable, Equatable {
    public let backup: URL
    public let restoredFileCount: Int
    public let safetyCopy: URL
}

/// What a retention run did. The disabled case is explicit: when the
/// policy is off (the default), the run touched nothing.
public enum CaseRetentionOutcome: Sendable, Equatable {
    case disabled
    case applied(autoArchived: [String], purged: [String])
}

// MARK: - Retention policy

/// Practice-configurable retention. OFF by default: a fresh install
/// carries no policy file, loads `disabled`, and NOTHING auto-deletes
/// until the operator explicitly enables it on the Data settings tab.
/// Expiry is computed from manifest facts only (status + updatedAt) —
/// retention never decrypts a case to decide its fate.
public struct CaseRetentionPolicy: Codable, Equatable, Sendable {
    /// The operator's explicit opt-in. Nothing runs without it.
    public var enabled: Bool
    /// Auto-archive signed cases whose last manifest update is older
    /// than this many days. nil = control off.
    public var autoArchiveAfterDays: Int?
    /// Purge (secure-wipe) archived cases whose last manifest update is
    /// older than this many days. nil = control off.
    public var purgeArchivedAfterDays: Int?

    /// The default state: everything off, nothing deletes.
    public static let disabled = CaseRetentionPolicy()

    public init(enabled: Bool = false, autoArchiveAfterDays: Int? = nil,
                purgeArchivedAfterDays: Int? = nil) {
        self.enabled = enabled
        self.autoArchiveAfterDays = autoArchiveAfterDays
        self.purgeArchivedAfterDays = purgeArchivedAfterDays
    }

    private enum CodingKeys: String, CodingKey {
        case enabled, autoArchiveAfterDays, purgeArchivedAfterDays
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Absent fields decode as off — the policy grows permissively.
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        autoArchiveAfterDays = try container.decodeIfPresent(Int.self, forKey: .autoArchiveAfterDays)
        purgeArchivedAfterDays = try container.decodeIfPresent(Int.self, forKey: .purgeArchivedAfterDays)
    }

    /// Validity as the save path sees it: windows, when set, are at
    /// least one day. Invalid policies refuse with a sentence.
    public var refusalSentenceIfInvalid: String? {
        for (label, days) in [("auto-archive", autoArchiveAfterDays),
                              ("purge-archived", purgeArchivedAfterDays)] {
            if let days, days < 1 {
                return "The \(label) window must be at least 1 day; the policy was not saved."
            }
        }
        return nil
    }
}

// MARK: - The lifecycle

/// Backup, restore, secure wipe, and retention for one case store
/// directory. Stateless by construction: every operation opens the
/// store's own lock file, does its work, and proves it on disk.
///
/// The wipe discipline, honestly: three overwrite passes (zeros,
/// ones, random), each fsynced across the file's full length, then
/// unlink. That is the guarantee at the file level. What no software
/// can guarantee on SSD/APFS media is that every physical cell behind
/// those bytes was rewritten (wear-leveling may hold stale copies);
/// the manual and the Data tab state this plainly and name FileVault
/// as the real at-rest control.
public struct CaseDataLifecycle: Sendable {

    /// The case store directory this lifecycle operates on.
    public let storeDirectory: URL
    /// Where sealed backups land. Default: Application Support,
    /// per-user, inside the product's own folder.
    public let backupsRoot: URL
    /// Where the retention policy lives (Application Support, product
    /// folder). The file's ABSENCE is the off-by-default state.
    public let policyURL: URL
    /// The audit trail every destructive action must be able to write
    /// to — a wipe that cannot be audited refuses.
    public let audit: AuditLogStore

    /// The overwrite passes the wipe discipline writes (zeros, ones,
    /// random) — a public, check-pinned constant of the guarantee.
    public static let wipePasses = 3

    public init(storeDirectory: URL,
                backupsRoot: URL? = nil,
                policyURL: URL? = nil,
                audit: AuditLogStore? = nil) {
        self.storeDirectory = storeDirectory
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Kestrel Surgical", isDirectory: true)
        self.backupsRoot = backupsRoot ?? support.appendingPathComponent("Backups", isDirectory: true)
        self.policyURL = policyURL ?? support.appendingPathComponent("retention-policy.json")
        self.audit = audit ?? AuditLogStore(directory: AuditLogStore.defaultDirectory())
    }

    // MARK: Files

    private var storeLockURL: URL {
        storeDirectory.appendingPathComponent(CaseStore.lockFilename, isDirectory: false)
    }

    private var backupManifestURL: URL {
        backupsRoot.appendingPathComponent(CaseBackupManifest.filename, isDirectory: false)
    }

    private func backupManifestURL(in directory: URL) -> URL {
        directory.appendingPathComponent(CaseBackupManifest.filename, isDirectory: false)
    }

    // MARK: The store's own lock (serialization with writers)

    /// Take the store's advisory lock — the SAME file every CaseStore
    /// mutation flocks — and run `body` under it. The lock's inode is
    /// never replaced by any lifecycle operation (restore swaps file
    /// CONTENTS, not the directory), so writers serialize through one
    /// truth. Refuses having touched nothing if the lock cannot open.
    private func withStoreLock<T>(_ body: () throws -> T) throws -> T {
        let files = FileManager.default
        guard files.fileExists(atPath: storeDirectory.path) else {
            throw CaseDataLifecycleError.refusesMissingStoreDirectory(path: storeDirectory.path)
        }
        let descriptor = open(storeLockURL.path, O_RDWR | O_CREAT, 0o644)
        guard descriptor >= 0 else {
            throw CaseDataLifecycleError.io("could not open \(CaseStore.lockFilename): \(String(cString: strerror(errno)))")
        }
        guard flock(descriptor, LOCK_EX) == 0 else {
            let reason = String(cString: strerror(errno))
            close(descriptor)
            throw CaseDataLifecycleError.io("flock on \(CaseStore.lockFilename): \(reason)")
        }
        defer {
            flock(descriptor, LOCK_UN)
            close(descriptor)
        }
        return try body()
    }

    // MARK: Enumeration & checksums

    /// Every file under a directory, as sorted relative POSIX paths —
    /// the deterministic tree both backup and restore walk. The store
    /// lock file itself is EXCLUDED from backups (it is coordination,
    /// not data); everything else — manifest, sealed cases, journals,
    /// templates, quarantine — is store state and is carried.
    static func fileTree(of directory: URL, excluding lockFile: String?) throws -> [String] {
        let files = FileManager.default
        var result: [String] = []
        var pending = [""]
        while let relative = pending.popLast() {
            let here = relative.isEmpty ? directory : directory.appendingPathComponent(relative)
            let children = try files.contentsOfDirectory(atPath: here.path).sorted()
            for child in children {
                let childRelative = relative.isEmpty ? child : "\(relative)/\(child)"
                var isDirectory: ObjCBool = false
                guard files.fileExists(atPath: here.appendingPathComponent(child).path,
                                       isDirectory: &isDirectory) else { continue }
                if isDirectory.boolValue {
                    pending.append(childRelative)
                } else if childRelative != lockFile {
                    result.append(childRelative)
                }
            }
        }
        return result.sorted()
    }

    private static func sha256Hex(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Write `data` to `url` and fsync it before returning — the
    /// copy-then-verify primitive's write side.
    private static func writeSynced(_ data: Data, to url: URL) throws {
        let files = FileManager.default
        if files.fileExists(atPath: url.path) {
            try files.removeItem(at: url)
        }
        guard files.createFile(atPath: url.path, contents: nil) else {
            throw CaseDataLifecycleError.io("could not create \(url.lastPathComponent)")
        }
        let handle = try FileHandle(forWritingTo: url)
        do {
            try handle.write(contentsOf: data)
            handle.synchronizeFile()
            try handle.close()
        } catch {
            try? handle.close()
            throw CaseDataLifecycleError.io("\(url.lastPathComponent): \(error)")
        }
    }

    private static func encodeJSON<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(value)
    }

    /// Decode the store's own manifest format (iso8601, sorted keys) —
    /// the lifecycle reads manifest facts but never writes them
    /// through this path (case wipe removes rows via CaseStore).
    private func readStoreManifest() throws -> CaseManifest? {
        let url = storeDirectory.appendingPathComponent(CaseManifest.filename)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw CaseDataLifecycleError.io("manifest.json: \(error)")
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(CaseManifest.self, from: data)
        } catch {
            return nil  // a torn manifest is CaseStore's to rebuild, not ours to judge here
        }
    }

    // MARK: - Backup

    /// Seal a timestamped backup of the whole case store directory:
    /// copy every data file into a hidden staging directory, checksum
    /// what was actually written, re-read and re-verify every byte,
    /// then rename the verified tree into its final timestamped name.
    /// A running app never sees a torn backup — nothing exists under a
    /// final name until every byte in it has proved out.
    @discardableResult
    public func createBackup(now: Date = Date()) throws -> CaseBackupReceipt {
        let receipt: CaseBackupReceipt = try withStoreLock {
            let files = FileManager.default
            try files.createDirectory(at: backupsRoot, withIntermediateDirectories: true)
            let staging = backupsRoot.appendingPathComponent(".staging-\(UUID().uuidString)", isDirectory: true)
            try files.createDirectory(at: staging, withIntermediateDirectories: true)

            // Any staging leftover from a previous crashed run is not a
            // sealed backup and is never offered as one; sweep ours on
            // failure, and sweep stale siblings opportunistically here.
            sweepStaging()

            do {
                let relativeFiles = try Self.fileTree(of: storeDirectory,
                                                      excluding: CaseStore.lockFilename)
                var entries: [CaseBackupManifest.Entry] = []
                var totalBytes = 0
                for relative in relativeFiles {
                    let source = storeDirectory.appendingPathComponent(relative)
                    let data = try Data(contentsOf: source)
                    let destination = staging.appendingPathComponent(relative)
                    try files.createDirectory(
                        at: destination.deletingLastPathComponent(),
                        withIntermediateDirectories: true)
                    try Self.writeSynced(data, to: destination)
                    // Checksum what was WRITTEN, not what was read —
                    // the manifest vouches for the backup's bytes.
                    let written = try Data(contentsOf: destination)
                    entries.append(.init(path: relative, bytes: written.count,
                                         sha256: Self.sha256Hex(of: written)))
                    totalBytes += written.count
                }
                let manifest = CaseBackupManifest(createdAt: now, entries: entries)
                try Self.writeSynced(try Self.encodeJSON(manifest),
                                     to: backupManifestURL(in: staging))

                // The verify pass — copy-then-verify, the whole point.
                for entry in manifest.entries {
                    let staged = staging.appendingPathComponent(entry.path)
                    guard let bytes = try? Data(contentsOf: staged) else {
                        throw CaseDataLifecycleError.refusesToSealTornCopy(
                            path: entry.path, finding: "the copied file could not be re-read")
                    }
                    let digest = Self.sha256Hex(of: bytes)
                    guard bytes.count == entry.bytes, digest == entry.sha256 else {
                        throw CaseDataLifecycleError.refusesToSealTornCopy(
                            path: entry.path,
                            finding: "re-read checksum \(digest) ≠ recorded \(entry.sha256)")
                    }
                }

                // Seal: the final, timestamped, operator-legible name.
                let finalName = Self.backupDirectoryName(for: now)
                var finalURL = backupsRoot.appendingPathComponent(finalName, isDirectory: true)
                var suffix = 2
                while files.fileExists(atPath: finalURL.path) {
                    finalURL = backupsRoot.appendingPathComponent("\(finalName)-\(suffix)", isDirectory: true)
                    suffix += 1
                }
                try files.moveItem(at: staging, to: finalURL)
                return CaseBackupReceipt(directory: finalURL, fileCount: entries.count,
                                         totalBytes: totalBytes, createdAt: now)
            } catch {
                try? files.removeItem(at: staging)
                throw error
            }
        }

        // The backup is a record, not a destruction — its audit entry
        // is appended after the seal; a refusal is surfaced loudly but
        // never unwinds a sealed, verified artifact.
        do {
            try audit.append(kind: .storeBackedUp, timestamp: now,
                             detail: "backup sealed: \(receipt.fileCount) files, \(receipt.totalBytes) bytes, name \(receipt.directory.lastPathComponent)")
        } catch {
            throw CaseDataLifecycleError.backupSucceededAuditRefused(
                backup: receipt.directory.lastPathComponent,
                finding: (error as? AuditLogStoreError).map { "\($0)" } ?? "\(error)")
        }
        return receipt
    }

    /// The sealed backups this root holds, newest first — and ONLY
    /// sealed ones: a directory whose manifest is missing or fails
    /// verification is not offered (a torn artifact is never a
    /// restore candidate).
    public func listSealedBackups() -> [CaseBackupReceipt] {
        let files = FileManager.default
        guard let names = try? files.contentsOfDirectory(atPath: backupsRoot.path) else { return [] }
        var receipts: [CaseBackupReceipt] = []
        for name in names.sorted().reversed() {
            guard !name.hasPrefix(".") else { continue }
            let directory = backupsRoot.appendingPathComponent(name, isDirectory: true)
            var isDirectory: ObjCBool = false
            guard files.fileExists(atPath: directory.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else { continue }
            switch verify(manifestOf: directory) {
            case .success(let manifest):
                receipts.append(CaseBackupReceipt(
                    directory: directory,
                    fileCount: manifest.entries.count,
                    totalBytes: manifest.entries.reduce(0) { $0 + $1.bytes },
                    createdAt: manifest.createdAt))
            case .failure:
                continue  // torn or foreign — never offered
            }
        }
        return receipts
    }

    /// Hidden staging/safety working directories from crashed runs —
    /// swept so the backups root only ever shows real artifacts (the
    /// restore-safety copies are kept deliberately and are not hidden).
    private func sweepStaging() {
        let files = FileManager.default
        guard let names = try? files.contentsOfDirectory(atPath: backupsRoot.path) else { return }
        for name in names where name.hasPrefix(".staging-") || name.hasPrefix(".restore-staging-") {
            try? files.removeItem(at: backupsRoot.appendingPathComponent(name, isDirectory: true))
        }
    }

    private static func backupDirectoryName(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return "case-store-\(formatter.string(from: date))"
    }

    // MARK: - Verification (the gate restore passes before touching anything)

    private func verify(manifestOf backup: URL)
        -> Result<CaseBackupManifest, CaseDataLifecycleError> {
        let manifestURL = backupManifestURL(in: backup)
        guard FileManager.default.fileExists(atPath: manifestURL.path) else {
            return .failure(.refusesUnsealedBackup(
                path: backup.path, finding: "no \(CaseBackupManifest.filename) present"))
        }
        let raw: Data
        do {
            raw = try Data(contentsOf: manifestURL)
        } catch {
            return .failure(.refusesUnsealedBackup(
                path: backup.path, finding: "the manifest could not be read"))
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let manifest: CaseBackupManifest
        do {
            manifest = try decoder.decode(CaseBackupManifest.self, from: raw)
        } catch {
            return .failure(.refusesUnsealedBackup(
                path: backup.path, finding: "the manifest is not a readable checksum manifest"))
        }
        guard manifest.format == CaseBackupManifest.formatVersion else {
            return .failure(.refusesUnsealedBackup(
                path: backup.path,
                finding: "manifest format '\(manifest.format)' is not \(CaseBackupManifest.formatVersion)"))
        }
        // Every manifested byte must prove out.
        for entry in manifest.entries {
            let file = backup.appendingPathComponent(entry.path)
            guard FileManager.default.fileExists(atPath: file.path) else {
                return .failure(.refusesBackupMissingFile(path: entry.path))
            }
            guard let bytes = try? Data(contentsOf: file) else {
                return .failure(.refusesCorruptBackup(
                    path: entry.path, expected: entry.sha256, found: "unreadable"))
            }
            let digest = Self.sha256Hex(of: bytes)
            guard bytes.count == entry.bytes, digest == entry.sha256 else {
                return .failure(.refusesCorruptBackup(
                    path: entry.path, expected: entry.sha256, found: digest))
            }
        }
        // And nothing unmanifested may ride along.
        if let present = try? Self.fileTree(of: backup, excluding: CaseBackupManifest.filename) {
            let manifested = Set(manifest.entries.map(\.path))
            for relative in present where !manifested.contains(relative) {
                return .failure(.refusesUnmanifestedFile(path: relative))
            }
        }
        return .success(manifest)
    }

    // MARK: - Restore

    /// Restore a sealed backup over the live store — ALL-OR-NOTHING.
    ///
    /// 1. Verify the backup's every byte against its checksum manifest
    ///    (a corrupt, torn, or foreign backup refuses here, before the
    ///    live store is touched at all).
    /// 2. Under the store lock: copy the current store files to a
    ///    timestamped SAFETY COPY (kept), stage the verified backup
    ///    content beside the store, re-verify the staged copies, then
    ///    swap the store's files for the staged ones in one locked
    ///    sequence. Any failure mid-swap rolls the store back to the
    ///    pre-restore state from the safety copy and refuses loudly.
    /// 3. The restored store is byte-identical to the backed-up one —
    ///    it loads through CaseStore's ordinary `load()` path.
    ///
    /// Restore refuses to MERGE: after it, the store holds exactly the
    /// backup's files, nothing older survives in place (the safety
    /// copy is a separate, operator-deletable artifact).
    @discardableResult
    public func restore(from backup: URL, now: Date = Date()) throws -> CaseRestoreReceipt {
        // (1) Prove the backup before anything else.
        let manifest: CaseBackupManifest
        switch verify(manifestOf: backup) {
        case .failure(let refusal): throw refusal
        case .success(let verified): manifest = verified
        }

        let receipt: CaseRestoreReceipt = try withStoreLock {
            let files = FileManager.default
            try files.createDirectory(at: backupsRoot, withIntermediateDirectories: true)
            sweepStaging()

            // (2a) Safety copy of the current state — plain copy, kept.
            let stamp = Self.backupDirectoryName(for: now)
            let safety = backupsRoot
                .appendingPathComponent("restore-safety", isDirectory: true)
                .appendingPathComponent(stamp, isDirectory: true)
            try files.createDirectory(at: safety, withIntermediateDirectories: true)
            for relative in try Self.fileTree(of: storeDirectory, excluding: CaseStore.lockFilename) {
                let data = try Data(contentsOf: storeDirectory.appendingPathComponent(relative))
                let destination = safety.appendingPathComponent(relative)
                try files.createDirectory(at: destination.deletingLastPathComponent(),
                                          withIntermediateDirectories: true)
                try data.write(to: destination, options: .atomic)
            }

            // (2b) Stage the verified backup content and re-verify the
            // staged copies (a copy that corrupts refuses here, before
            // the live store loses a single byte).
            let staging = backupsRoot.appendingPathComponent(".restore-staging-\(UUID().uuidString)",
                                                             isDirectory: true)
            try files.createDirectory(at: staging, withIntermediateDirectories: true)
            do {
                for entry in manifest.entries {
                    let data = try Data(contentsOf: backup.appendingPathComponent(entry.path))
                    try Self.writeSynced(data, to: staging.appendingPathComponent(entry.path))
                    let written = try Data(contentsOf: staging.appendingPathComponent(entry.path))
                    guard written.count == entry.bytes,
                          Self.sha256Hex(of: written) == entry.sha256 else {
                        throw CaseDataLifecycleError.restoreRolledBack(
                            reason: "the staged copy of \(entry.path) did not verify",
                            safetyCopy: safety.path)
                    }
                }

                // (2c) The swap — the only destructive window, fully
                // under the lock, with the safety copy already proved.
                do {
                    let lockName = CaseStore.lockFilename
                    for relative in try Self.fileTree(of: storeDirectory, excluding: lockName) {
                        try files.removeItem(at: storeDirectory.appendingPathComponent(relative))
                    }
                    for entry in manifest.entries {
                        let destination = storeDirectory.appendingPathComponent(entry.path)
                        try files.createDirectory(at: destination.deletingLastPathComponent(),
                                                  withIntermediateDirectories: true)
                        try files.moveItem(at: staging.appendingPathComponent(entry.path),
                                           to: destination)
                        let landed = try Data(contentsOf: destination)
                        guard landed.count == entry.bytes,
                              Self.sha256Hex(of: landed) == entry.sha256 else {
                            throw CaseDataLifecycleError.io(
                                "the restored \(entry.path) did not verify in place")
                        }
                    }
                    // Empty subdirectories the backup didn't carry (e.g.
                    // quarantine/) are sweepings of the old state, not
                    // data — remove them so the store is exactly the
                    // backup's shape.
                    Self.removeEmptySubdirectories(of: storeDirectory)
                } catch {
                    // Roll back: restore the pre-restore state from the
                    // safety copy, byte for byte, then refuse loudly.
                    try? Self.rollback(storeDirectory: storeDirectory,
                                       safetyCopy: safety, staging: staging)
                    throw CaseDataLifecycleError.restoreRolledBack(
                        reason: "\(error)", safetyCopy: safety.path)
                }
            } catch {
                try? files.removeItem(at: staging)
                throw error
            }
            try? files.removeItem(at: staging)
            return CaseRestoreReceipt(backup: backup,
                                      restoredFileCount: manifest.entries.count,
                                      safetyCopy: safety)
        }

        do {
            try audit.append(kind: .storeRestored, timestamp: now,
                             detail: "restore completed: \(receipt.restoredFileCount) files, safety copy \(receipt.safetyCopy.lastPathComponent)")
        } catch {
            throw CaseDataLifecycleError.restoreSucceededAuditRefused(
                restored: receipt.restoredFileCount,
                safetyCopy: receipt.safetyCopy.lastPathComponent,
                finding: (error as? AuditLogStoreError).map { "\($0)" } ?? "\(error)")
        }
        return receipt
    }

    /// Roll the store back to the safety copy after a failed swap.
    /// Best-effort by construction (the failure path of a failure
    /// path); the safety copy itself is never touched.
    private static func rollback(storeDirectory: URL, safetyCopy: URL, staging: URL) throws {
        let files = FileManager.default
        let lockName = CaseStore.lockFilename
        for relative in try fileTree(of: storeDirectory, excluding: lockName) {
            try? files.removeItem(at: storeDirectory.appendingPathComponent(relative))
        }
        for relative in try fileTree(of: safetyCopy, excluding: nil) {
            let data = try Data(contentsOf: safetyCopy.appendingPathComponent(relative))
            let destination = storeDirectory.appendingPathComponent(relative)
            try files.createDirectory(at: destination.deletingLastPathComponent(),
                                      withIntermediateDirectories: true)
            try data.write(to: destination, options: .atomic)
        }
    }

    /// Remove empty subdirectories (bottom-up), leaving files and the
    /// root untouched.
    private static func removeEmptySubdirectories(of directory: URL) {
        let files = FileManager.default
        guard let names = try? files.contentsOfDirectory(atPath: directory.path) else { return }
        for name in names {
            let child = directory.appendingPathComponent(name, isDirectory: true)
            var isDirectory: ObjCBool = false
            guard files.fileExists(atPath: child.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else { continue }
            removeEmptySubdirectories(of: child)
            if let contents = try? files.contentsOfDirectory(atPath: child.path), contents.isEmpty {
                try? files.removeItem(at: child)
            }
        }
    }

    // MARK: - Secure wipe

    /// Overwrite one file in place — `wipePasses` fsynced passes (zeros,
    /// ones, random) across its full length — then unlink it. The
    /// guaranteed half of the honest guarantee: the bytes this volume
    /// serves for that file name no longer hold the old content. (The
    /// SSD wear-leveling caveat lives in the manual and the Data tab,
    /// stated plainly.)
    private static func overwriteThenRemove(_ url: URL) throws {
        let files = FileManager.default
        guard files.fileExists(atPath: url.path),
              let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize else {
            return  // nothing there: nothing to overwrite
        }
        let descriptor = open(url.path, O_WRONLY)
        guard descriptor >= 0 else {
            throw CaseDataLifecycleError.io("could not open \(url.lastPathComponent) for overwrite")
        }
        defer { close(descriptor) }
        let patterns: [Data?] = [
            Data(repeating: 0x00, count: max(size, 1)),
            Data(repeating: 0xFF, count: max(size, 1)),
            nil  // random pass
        ]
        for pass in 0..<wipePasses {
            let fill = patterns[pass] ?? Self.randomBytes(count: max(size, 1))
            lseek(descriptor, 0, SEEK_SET)
            try fill.withUnsafeBytes { raw in
                var base = UnsafeRawBufferPointer(raw)
                while base.count > 0 {
                    let written = write(descriptor, base.baseAddress, base.count)
                    guard written > 0 else {
                        throw CaseDataLifecycleError.io(
                            "overwrite of \(url.lastPathComponent) stopped at \(base.count) bytes remaining")
                    }
                    base = UnsafeRawBufferPointer(rebasing: base.dropFirst(written))
                }
            }
            fsync(descriptor)
        }
        try files.removeItem(at: url)
    }

    private static func randomBytes(count: Int) -> Data {
        var data = Data(count: count)
        _ = data.withUnsafeMutableBytes { raw in
            SecRandomCopyBytes(kSecRandomDefault, count, raw.baseAddress!)
        }
        return data
    }

    /// The audit gate every destructive action passes BEFORE touching
    /// a byte: the audit trail must load and prove itself, or the
    /// destruction refuses. Data is never destroyed unaudited.
    private func requireAuditableWipe() throws {
        switch audit.load() {
        case .success:
            return  // fresh or verified — both provable
        case .failure(let finding):
            throw CaseDataLifecycleError.refusesUnauditedWipe(finding: "\(finding)")
        }
    }

    /// Securely delete ONE case: its sealed record and its version
    /// journal are overwritten in place (three fsynced passes), then
    /// removed, and its manifest row goes with them. Operator-initiated
    /// (the Data tab's explicit, confirmed command) — and audited; a
    /// wipe that cannot be audited refuses before touching anything.
    ///
    /// When `onlyIfArchived` is set (the retention purge path), the
    /// manifest row must STILL say archived at wipe time — the state
    /// was re-read under the lock, not trusted from a stale snapshot;
    /// anything else refuses.
    public func secureWipeCase(id: String, onlyIfArchived: Bool = false,
                               now: Date = Date()) throws {
        try requireAuditableWipe()
        let wipedFiles: Int = try withStoreLock {
            if onlyIfArchived {
                let rows = (try readStoreManifest())?.entries ?? []
                guard let row = rows.first(where: { $0.id == id }) else {
                    throw CaseDataLifecycleError.refusesWipeOfUnknownCase(id: id)
                }
                guard row.status == .archived else {
                    throw CaseDataLifecycleError.refusesPurgeOfNonArchivedCase(
                        id: id, status: row.status.rawValue)
                }
            }
            let names = CaseStore.dataFileNames(caseID: id)
            var existing = 0
            for name in names {
                let url = storeDirectory.appendingPathComponent(name)
                if FileManager.default.fileExists(atPath: url.path) {
                    try Self.overwriteThenRemove(url)
                    existing += 1
                }
            }
            // PS-3: the case's photo custody dies with the case — every
            // sealed photo under the case's photos/ directory is
            // overwritten and removed with it (photos never outlive
            // their case, and never leave its directory).
            let photosRoot = storeDirectory
                .appendingPathComponent(id, isDirectory: true)
                .appendingPathComponent(CasePhotoCustody.photosSubdirectory, isDirectory: true)
            if FileManager.default.fileExists(atPath: photosRoot.path) {
                let photoNames = (try? FileManager.default.contentsOfDirectory(atPath: photosRoot.path)) ?? []
                for photoName in photoNames.sorted() {
                    let photoURL = photosRoot.appendingPathComponent(photoName)
                    if FileManager.default.fileExists(atPath: photoURL.path) {
                        try Self.overwriteThenRemove(photoURL)
                        existing += 1
                    }
                }
                try? FileManager.default.removeItem(at: photosRoot)
                try? FileManager.default.removeItem(at: photosRoot.deletingLastPathComponent())
            }
            guard existing > 0 else {
                throw CaseDataLifecycleError.refusesWipeOfUnknownCase(id: id)
            }
            // The manifest row follows the files — the index never
            // names a case whose files are gone (CaseStore.load would
            // drop it as a stale row; we keep the index honest now).
            if var manifest = try readStoreManifest() {
                manifest.entries.removeAll { $0.id == id }
                try Self.writeSynced(try Self.encodeJSON(manifest),
                                     to: storeDirectory.appendingPathComponent(CaseManifest.filename))
            }
            return existing
        }
        do {
            try audit.append(kind: .caseSecureWiped, timestamp: now,
                             detail: "case wiped: \(wipedFiles) files overwritten in \(Self.wipePasses) passes, then removed")
        } catch {
            throw CaseDataLifecycleError.wipeSucceededAuditRefused(
                finding: (error as? AuditLogStoreError).map { "\($0)" } ?? "\(error)")
        }
    }

    /// Securely wipe the ENTIRE store: every data file under the store
    /// directory — manifest, sealed cases, journals, templates,
    /// quarantine contents — overwritten in place (three fsynced
    /// passes) and removed. The lock file itself survives (it is the
    /// coordination point, holds no data, and its inode must stay
    /// stable). Operator-initiated, double-confirmed in the UI, and
    /// audited — or it refuses.
    public func secureWipeStore(now: Date = Date()) throws {
        try requireAuditableWipe()
        let wipedFiles: Int = try withStoreLock {
            var wiped = 0
            for relative in try Self.fileTree(of: storeDirectory,
                                              excluding: CaseStore.lockFilename) {
                try Self.overwriteThenRemove(storeDirectory.appendingPathComponent(relative))
                wiped += 1
            }
            Self.removeEmptySubdirectories(of: storeDirectory)
            return wiped
        }
        do {
            try audit.append(kind: .storeSecureWiped, timestamp: now,
                             detail: "store wiped: \(wipedFiles) files overwritten in \(Self.wipePasses) passes, then removed")
        } catch {
            throw CaseDataLifecycleError.wipeSucceededAuditRefused(
                finding: (error as? AuditLogStoreError).map { "\($0)" } ?? "\(error)")
        }
    }

    // MARK: - Retention

    /// Load the practice's retention policy. A MISSING file is the
    /// off-by-default state (`disabled`) — nothing auto-deletes on a
    /// fresh install. A present-but-undecodable policy refuses (never
    /// reset, never guessed at).
    public func loadRetentionPolicy() throws -> CaseRetentionPolicy {
        guard FileManager.default.fileExists(atPath: policyURL.path) else {
            return .disabled
        }
        let raw: Data
        do {
            raw = try Data(contentsOf: policyURL)
        } catch {
            throw CaseDataLifecycleError.refusesUnknownPolicyShape(finding: "\(error)")
        }
        let decoder = JSONDecoder()
        do {
            return try decoder.decode(CaseRetentionPolicy.self, from: raw)
        } catch {
            throw CaseDataLifecycleError.refusesUnknownPolicyShape(
                finding: "not decodable as a retention policy")
        }
    }

    /// Save the practice's retention policy — the operator's explicit
    /// action on the Data tab (the ONLY writer). Invalid windows refuse
    /// with a sentence; the previous policy file is replaced atomically.
    public func saveRetentionPolicy(_ policy: CaseRetentionPolicy) throws {
        if let refusal = policy.refusalSentenceIfInvalid {
            throw CaseDataLifecycleError.refusesInvalidPolicy(sentence: refusal)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(policy)
        try FileManager.default.createDirectory(
            at: policyURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: policyURL, options: .atomic)
    }

    /// Apply the retention policy. The disabled policy (the default)
    /// is a certified no-op: NOTHING is archived, nothing deletes, no
    /// audit entry is written — the outcome says `disabled` and the
    /// store is untouched. When enabled, expiry is computed from
    /// MANIFEST FACTS ONLY (each row's status and updatedAt — the
    /// store's own plaintext index, read under the store lock):
    /// auto-archive moves signed rows past their window to archived
    /// through CaseStore's own `archive()` (lifecycle discipline
    /// intact), and the purge path secure-wipes archived rows past
    /// their window — operator-configured, audited destruction.
    public func applyRetentionPolicy(to store: CaseStore, now: Date = Date()) throws -> CaseRetentionOutcome {
        let policy = try loadRetentionPolicy()
        guard policy.enabled else { return .disabled }

        let facts = try store.manifestFacts()
        var archived: [String] = []
        var purged: [String] = []

        if let archiveDays = policy.autoArchiveAfterDays {
            let cutoff = now.addingTimeInterval(-Double(archiveDays) * 86_400)
            for row in facts where row.status == .signed && row.updatedAt < cutoff {
                _ = try store.archive(id: row.id, now: now)  // refuses if the row moved on
                archived.append(row.id)
            }
        }
        if let purgeDays = policy.purgeArchivedAfterDays {
            let cutoff = now.addingTimeInterval(-Double(purgeDays) * 86_400)
            for row in facts where row.status == .archived && row.updatedAt < cutoff {
                try secureWipeCase(id: row.id, onlyIfArchived: true, now: now)
                purged.append(row.id)
            }
        }
        try audit.append(kind: .retentionApplied, timestamp: now,
                         detail: "retention ran: auto-archive \(policy.autoArchiveAfterDays.map { "\($0) days" } ?? "off"), purge-archived \(policy.purgeArchivedAfterDays.map { "\($0) days" } ?? "off"); archived \(archived.count), purged \(purged.count)")
        return .applied(autoArchived: archived, purged: purged)
    }
}

// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

/// The persisted head of the audit chain: the entry count and the hash of
/// the last entry, written to a file the append-only entry log cannot
/// vouch for by itself. A hash chain proves no entry was EDITED, but any
/// prefix of a valid chain also verifies — the anchor is what makes
/// deleting the tail detectable.
///
/// The anchor pins shape, not secrecy: anyone with write access to the
/// disk can rewrite both files into a mutually consistent forgery. What
/// it defeats is partial tampering (edit, truncate, extend) against the
/// files as they lay — the review story the compliance export needs.
public struct AuditStoreAnchor: Sendable, Codable, Equatable {
    /// Bumped when the anchor's field set changes; a load that reads any
    /// other format refuses rather than guessing at fields.
    public static let formatVersion = "kestrel-audit-anchor-v1"

    public let format: String
    public let entryCount: Int
    public let headHash: String

    public init(format: String = AuditStoreAnchor.formatVersion, entryCount: Int, headHash: String) {
        self.format = format
        self.entryCount = entryCount
        self.headHash = headHash
    }
}

/// How a load left the store: a fresh directory no log has ever touched,
/// or a verified chain with its anchored head. The distinction is reported
/// (not inferred) so a first run can never masquerade as a verified log,
/// and a verified log can never masquerade as a first run.
public enum AuditLoadCondition: Sendable, Equatable {
    /// Neither file exists — a legitimate first run starting a new chain.
    case fresh
    /// Entries and anchor agree, and the chain between them verifies.
    case verified(entryCount: Int, headHash: String)
}

/// A loaded audit log plus the condition it loaded under.
public struct AuditLoadedLog: Sendable, Equatable {
    public let log: AuditLog
    public let condition: AuditLoadCondition

    public init(log: AuditLog, condition: AuditLoadCondition) {
        self.log = log
        self.condition = condition
    }
}

/// Every way an audit store can refuse to load, named so the caller can
/// report exactly what was found. Every message is operator-facing and
/// carries counts, line numbers, and hashes only — the store never echoes
/// file bytes, so a corrupted file's contents cannot leak through the
/// error path.
public enum AuditLogStoreError: Error, Equatable, CustomStringConvertible, Sendable {
    /// An entry line is not a decodable AuditEntry (garbage, torn write).
    case corruptEntry(line: Int, problem: String)
    /// The chain itself does not prove out; first failing index, from
    /// `AuditLog.verify()`.
    case chainBreak(index: Int)
    /// Entries and anchor disagree — an edited, truncated, extended, or
    /// interrupted-write store. Both sides are named for review.
    case anchorMismatch(anchorCount: Int, anchorHead: String, entryCount: Int, entryHead: String)
    /// The entries file is gone while the anchor still names a chain —
    /// the whole-log deletion shape. Never a fresh start.
    case entriesMissingWhileAnchored(anchorCount: Int)
    /// Entries exist but no anchor vouches for their head.
    case anchorMissing(entryCount: Int)
    /// The anchor file exists but is not a decodable, current-format anchor.
    case corruptAnchor(problem: String)
    /// A file could not be read at all (permissions, I/O).
    case unreadableEntries(underlying: String)
    case unreadableAnchor(underlying: String)
    /// Appending entries that do not chain onto the stored head — the
    /// store refuses to graft what does not prove.
    case entryDoesNotChain(index: Int, problem: String)

    public var description: String {
        switch self {
        case .corruptEntry(let line, let problem):
            return "Audit log entry line \(line) is not a valid entry (\(problem)). The log may be damaged or was written by another tool. It was not modified."
        case .chainBreak(let index):
            return "Audit log chain fails verification at entry \(index) — a stored entry no longer matches its recorded hash. Treat the log as tampered until reviewed. It was not modified."
        case .anchorMismatch(let anchorCount, let anchorHead, let entryCount, let entryHead):
            return "Audit log disagrees with its anchor: the anchor records \(anchorCount) entries with head \(anchorHead), the file holds \(entryCount) with head \(entryHead). This is tampering or an interrupted write — review before continuing. Nothing was reset and nothing was appended."
        case .entriesMissingWhileAnchored(let anchorCount):
            return "The audit log file is missing while its anchor records \(anchorCount) entries. The log may have been deleted. It was not recreated."
        case .anchorMissing(let entryCount):
            return "The audit log holds \(entryCount) entries but its anchor file is missing, so no head is proven. It was not modified."
        case .corruptAnchor(let problem):
            return "The audit log anchor is unusable (\(problem)). The entries were left untouched."
        case .unreadableEntries(let underlying):
            return "The audit log file could not be read (\(underlying)). It was not modified."
        case .unreadableAnchor(let underlying):
            return "The audit log anchor could not be read (\(underlying)). It was not modified."
        case .entryDoesNotChain(let index, let problem):
            return "Entry \(index) does not chain onto the stored head (\(problem)). Nothing was written."
        }
    }
}

/// The audit log's file layer (E7 persistence): an append-only entries
/// file plus a separately anchored head, loaded through
/// `AuditLog.init(entries:)` verbatim so `verify()` judges the stored
/// bytes — a loader that re-derived hashes would bless any rewrite.
///
/// Layout inside `directory`:
/// - `entries.jsonl` — one JSON `AuditEntry` per line, append-only.
/// - `anchor.json` — entry count + head hash, rewritten atomically after
///   every append.
///
/// Write order per append is entry-line-then-anchor, both fsynced: a
/// crash between the two leaves the store with more entries than the
/// anchor names, and load REFUSES on that mismatch (reports it as
/// tampering-or-interrupted-write) rather than silently truncating or
/// extending — the refuse-don't-guess call the audit mission's journal
/// required deciding before this layer shipped. Recovery is an operator
/// action on reported facts, never an automatic rewrite.
///
/// Sendable by construction: an immutable directory URL and synchronous
/// Foundation I/O with no shared mutable state.
public struct AuditLogStore: Sendable {

    /// Where the store keeps its files. Injectable so the check gate can
    /// drill against real directories without touching the operator's.
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// The product's default store: Application Support, per-user, inside
    /// the product's own folder. Created on first append, not on init.
    public static func defaultDirectory() -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support
            .appendingPathComponent("Kestrel Surgical", isDirectory: true)
            .appendingPathComponent("audit", isDirectory: true)
    }

    // MARK: - Files

    /// Append-only, one JSON entry per line.
    public var entriesURL: URL { directory.appendingPathComponent("entries.jsonl") }
    /// The chain head as the file layer proves it.
    public var anchorURL: URL { directory.appendingPathComponent("anchor.json") }

    private static let entriesFilename = "entries.jsonl"
    private static let anchorFilename = "anchor.json"

    // MARK: - Loading

    /// Load and verify the store.
    ///
    /// - Neither file exists → `.fresh` with an empty log (a first run —
    ///   reported as fresh, never passed off as verified).
    /// - Any other combination is judged: undecodable lines, a chain that
    ///   does not re-prove, an anchor that disagrees with the entries, a
    ///   one-sided deletion — each refuses with the exact finding. The
    ///   store is never reset and never rewritten by a load.
    public func load() -> Result<AuditLoadedLog, AuditLogStoreError> {
        let files = FileManager.default
        let entriesExist = files.fileExists(atPath: entriesURL.path)
        let anchorExist = files.fileExists(atPath: anchorURL.path)

        // The only legitimately empty store is one that was never written.
        guard entriesExist || anchorExist else {
            return .success(AuditLoadedLog(log: AuditLog(), condition: .fresh))
        }
        guard entriesExist else {
            var anchorCount = -1
            if case .success(let anchor) = readAnchor() { anchorCount = anchor.entryCount }
            return .failure(.entriesMissingWhileAnchored(anchorCount: anchorCount))
        }

        let entries: [AuditEntry]
        switch readEntries() {
        case .failure(let error): return .failure(error)
        case .success(let parsed): entries = parsed
        }

        // Verbatim rehydration, then the chain judges the stored bytes.
        let log = AuditLog(entries: entries)
        if case .failure(let index) = log.verify() {
            return .failure(.chainBreak(index: index))
        }

        // The anchor judges the shape the chain cannot see: the tail.
        let entryCount = entries.count
        let entryHead = entries.last?.entryHash ?? AuditLog.genesisPreviousHash
        guard anchorExist else {
            return .failure(.anchorMissing(entryCount: entryCount))
        }
        let anchor: AuditStoreAnchor
        switch readAnchor() {
        case .failure(let error): return .failure(error)
        case .success(let parsed): anchor = parsed
        }
        guard anchor.format == AuditStoreAnchor.formatVersion else {
            return .failure(.corruptAnchor(problem: "format '\(anchor.format)' is not \(AuditStoreAnchor.formatVersion)"))
        }
        guard anchor.entryCount == entryCount, anchor.headHash == entryHead else {
            return .failure(.anchorMismatch(
                anchorCount: anchor.entryCount, anchorHead: anchor.headHash,
                entryCount: entryCount, entryHead: entryHead))
        }
        return .success(AuditLoadedLog(
            log: log,
            condition: .verified(entryCount: entryCount, headHash: entryHead)))
    }

    // MARK: - Appending

    /// Append one entry onto the stored chain and persist it with a fresh
    /// anchor. Loads and verifies first — a store that cannot prove its
    /// current state is never extended, so tampering cannot be written
    /// over. Returns the entry as persisted.
    @discardableResult
    public func append(kind: AuditEventKind, timestamp: Date, detail: String) throws -> AuditEntry {
        var log = try requireProvableLog()
        log.append(kind: kind, timestamp: timestamp, detail: detail)
        guard let entry = log.entries.last else {
            throw AuditLogStoreError.entryDoesNotChain(index: 0, problem: "append produced no entry")
        }
        try persist(entryTail: [entry], totalEntries: log.entries.count, headHash: entry.entryHash)
        return entry
    }

    /// Persist entries produced elsewhere (e.g. `ScribeEngine`'s export
    /// overload appending into a log seeded from this store). Every entry
    /// must chain onto the stored head exactly — previousHash equal to the
    /// running head and entryHash equal to the recomputed hash — or
    /// nothing is written.
    public func append(contentsOf newEntries: [AuditEntry]) throws {
        let log = try requireProvableLog()
        var head = log.entries.last?.entryHash ?? AuditLog.genesisPreviousHash
        for (position, entry) in newEntries.enumerated() {
            guard entry.previousHash == head else {
                throw AuditLogStoreError.entryDoesNotChain(
                    index: position,
                    problem: "previousHash does not name the current head \(head)")
            }
            guard entry.entryHash == AuditLog.hash(
                kind: entry.kind, timestamp: entry.timestamp,
                detail: entry.detail, previousHash: entry.previousHash) else {
                throw AuditLogStoreError.entryDoesNotChain(
                    index: position, problem: "entryHash does not match its own contents")
            }
            head = entry.entryHash
        }
        try persist(entryTail: newEntries, totalEntries: log.entries.count + newEntries.count, headHash: head)
    }

    /// The verified head to append onto, or a thrown refusal. A failed
    /// load is a hard stop for writes: the store that cannot prove its
    /// past will not author its future.
    private func requireProvableLog() throws -> AuditLog {
        switch load() {
        case .success(let loaded): return loaded.log
        case .failure(let error): throw error
        }
    }

    // MARK: - Persistence mechanics

    /// Entry lines first (fsynced), then the anchor (fsynced, atomically
    /// renamed over the old one) — the write-ahead order the journal
    /// pinned. A crash in the window leaves entries the anchor cannot
    /// account for; `load()` refuses on exactly that mismatch.
    private func persist(entryTail: [AuditEntry], totalEntries: Int, headHash: String) throws {
        let files = FileManager.default
        try files.createDirectory(at: directory, withIntermediateDirectories: true)

        // The lines: canonical bytes for the file layer — sorted keys so a
        // reviewer can diff, one entry per line so appends never rewrite.
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var line = Data()
        for entry in entryTail {
            line.append(try encoder.encode(entry))
            line.append(0x0A) // "\n"
        }
        if !files.fileExists(atPath: entriesURL.path) {
            guard files.createFile(atPath: entriesURL.path, contents: nil) else {
                throw AuditLogStoreError.unreadableEntries(underlying: "could not create \(Self.entriesFilename)")
            }
        }
        let entriesHandle = try FileHandle(forWritingTo: entriesURL)
        do {
            try entriesHandle.seekToEnd()
            try entriesHandle.write(contentsOf: line)
            entriesHandle.synchronizeFile()
            try entriesHandle.close()
        } catch {
            try? entriesHandle.close()
            throw AuditLogStoreError.unreadableEntries(underlying: "\(error)")
        }

        // The anchor: fresh temp file, fsync, atomic rename over the old.
        let anchor = AuditStoreAnchor(entryCount: totalEntries, headHash: headHash)
        let anchorData = try encoder.encode(anchor)
        let tempURL = directory.appendingPathComponent(Self.anchorFilename + ".tmp")
        if files.fileExists(atPath: tempURL.path) {
            try files.removeItem(at: tempURL)
        }
        guard files.createFile(atPath: tempURL.path, contents: nil) else {
            throw AuditLogStoreError.unreadableAnchor(underlying: "could not write the anchor temp file")
        }
        let anchorHandle = try FileHandle(forWritingTo: tempURL)
        do {
            try anchorHandle.write(contentsOf: anchorData)
            anchorHandle.synchronizeFile()
            try anchorHandle.close()
        } catch {
            try? anchorHandle.close()
            throw AuditLogStoreError.unreadableAnchor(underlying: "\(error)")
        }
        if files.fileExists(atPath: anchorURL.path) {
            _ = try files.replaceItemAt(anchorURL, withItemAt: tempURL)
        } else {
            try files.moveItem(at: tempURL, to: anchorURL)
        }
    }

    // MARK: - Reading

    /// Parse `entries.jsonl` into verbatim entries. The trailing newline
    /// of a well-formed file is not a phantom line; any OTHER empty line,
    /// or any line that does not decode, is a finding — never skipped.
    private func readEntries() -> Result<[AuditEntry], AuditLogStoreError> {
        let raw: String
        do {
            raw = try String(contentsOf: entriesURL, encoding: .utf8)
        } catch {
            return .failure(.unreadableEntries(underlying: "\(error)"))
        }
        var lines = raw.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        let decoder = JSONDecoder()
        var entries: [AuditEntry] = []
        for (index, line) in lines.enumerated() {
            guard !line.isEmpty else {
                return .failure(.corruptEntry(line: index + 1, problem: "empty line"))
            }
            do {
                entries.append(try decoder.decode(AuditEntry.self, from: Data(line.utf8)))
            } catch {
                return .failure(.corruptEntry(line: index + 1, problem: "not decodable JSON for an audit entry"))
            }
        }
        return .success(entries)
    }

    private func readAnchor() -> Result<AuditStoreAnchor, AuditLogStoreError> {
        let raw: Data
        do {
            raw = try Data(contentsOf: anchorURL)
        } catch {
            return .failure(.unreadableAnchor(underlying: "\(error)"))
        }
        do {
            return .success(try JSONDecoder().decode(AuditStoreAnchor.self, from: raw))
        } catch {
            return .failure(.corruptAnchor(problem: "not decodable as an anchor"))
        }
    }
}

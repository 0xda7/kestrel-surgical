// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import CryptoKit
import Foundation

// Mission 1.3 — the versioned draft timeline. Every save an app session
// makes (created, autosave, manual, restore, sign) appends one sealed
// snapshot to a per-case journal; the case record carries the sequence
// number it has applied. This is the kill -9 story:
//
// - each append is a single fsync'd write — a change the UI showed is a
//   change on disk before the next one begins;
// - snapshots are self-contained (full content, not deltas), so any
//   complete entry can stand alone;
// - a crash mid-append leaves a torn TAIL (a length header promising
//   more bytes than follow) — the reader drops exactly that incomplete
//   entry, recovers every complete one, and reports the cut;
// - recovery is a sequence rule, not a guess: the record's
//   appliedSequence vs the journal's last complete entry decide, and
//   the newer number wins deterministically;
// - the journal is bounded: manual saves compact it to the newest
//   `capacity` entries — bounded is stated honestly, not sold as
//   infinite.
//
// Everything in the journal is AES-GCM sealed like the case files; the
// filename is the case's UUID (the no-PHI-keys invariant holds).

/// Why a version was appended — the timeline's honest labels.
public enum CaseVersionWhy: String, Codable, Sendable, CaseIterable {
    /// The case was created (sequence 1).
    case created
    /// An automatic save — the surgeon did not ask; the app made the
    /// change durable the moment the UI showed it.
    case autosave
    /// ⌘S / Save Draft — the surgeon asked.
    case manual
    /// An older version was restored; the restore itself is a version
    /// (restoring is never destructive — what was replaced stays in the
    /// timeline at its own sequence).
    case restore
    /// The case was signed — the timeline's freeze point.
    case sign
}

/// One version: a self-contained content snapshot with its sequence,
/// moment, and reason.
public struct CaseVersion: Codable, Sendable, Equatable {
    public let sequence: Int
    public let savedAt: Date
    public let why: CaseVersionWhy
    public let dictation: String
    public let approvedCodeRenderings: [String]

    public init(sequence: Int, savedAt: Date, why: CaseVersionWhy,
                dictation: String, approvedCodeRenderings: [String]) {
        self.sequence = sequence
        self.savedAt = savedAt
        self.why = why
        self.dictation = dictation
        self.approvedCodeRenderings = approvedCodeRenderings
    }

    /// What the history list shows: metadata only — sequence, moment,
    /// reason, size. No content in summaries.
    public var summary: CaseVersionSummary {
        CaseVersionSummary(sequence: sequence, savedAt: savedAt,
                           why: why, characterCount: dictation.count)
    }
}

/// A version's public face (no PHI — safe to sort, display, and log).
public struct CaseVersionSummary: Sendable, Equatable, Identifiable {
    public let sequence: Int
    public let savedAt: Date
    public let why: CaseVersionWhy
    public let characterCount: Int

    public var id: Int { sequence }

    public init(sequence: Int, savedAt: Date, why: CaseVersionWhy, characterCount: Int) {
        self.sequence = sequence
        self.savedAt = savedAt
        self.why = why
        self.characterCount = characterCount
    }
}

/// What a journal read learned — the crash-cut story, reported.
public struct JournalReadReport: Sendable, Equatable {
    public init(entries: [CaseVersion], tornTail: Bool, damagedEntries: [Int], completeThroughBytes: Int) {
        self.entries = entries
        self.tornTail = tornTail
        self.damagedEntries = damagedEntries
        self.completeThroughBytes = completeThroughBytes
    }

    /// Every complete, authenticated entry, in file order (sequence
    /// ascending in a healthy journal).
    public let entries: [CaseVersion]
    /// True when the file ends mid-record — the kill -9-mid-append
    /// window. The incomplete entry is dropped; everything before it
    /// was recovered.
    public let tornTail: Bool
    /// Ordinals (file positions, 1-based) of entries that exist but
    /// will not authenticate or decode — damaged on disk. Skipped and
    /// reported, never deleted.
    public let damagedEntries: [Int]
    /// The byte length of the complete-record prefix (where a torn tail
    /// begins). Truncation and append-resume live at this boundary.
    public let completeThroughBytes: Int
}

/// The append-only sealed version journal for one case.
struct CaseVersionJournal {
    /// Record framing magic (version-tagged, like the case files).
    private static let magic = Data("KSHIST01".utf8)
    /// The hard bound the journal never exceeds (the public claim).
    static let capacity = 500
    /// The floor compaction rewrites down to when the bound is hit.
    /// Compacting to the floor (not to the bound) amortizes the rewrite:
    /// one O(n) compaction per (capacity - floor) appends instead of
    /// one per append once the file sits at the bound.
    static let compactionFloor = 375

    private let fileURL: URL
    private let key: SymmetricKey

    /// The journal's file name for a case — internal (mission 4.4) so
    /// the data-lifecycle module's wipe set names exactly the file this
    /// journal owns. One naming truth, never duplicated.
    static func filename(caseID: String) -> String { "\(caseID).history" }

    init(directory: URL, caseID: String, key: SymmetricKey) {
        self.fileURL = directory.appendingPathComponent(Self.filename(caseID: caseID))
        self.key = key
    }

    // MARK: - Sealing (same doctrine as the case files)

    private func seal(_ data: Data) throws -> Data {
        let sealed = try AES.GCM.seal(data, using: key)
        guard let combined = sealed.combined else {
            throw CaseStoreError.io("AES.GCM produced no combined representation")
        }
        return Self.magic + combined
    }

    private func unseal(_ frame: Data) throws -> Data {
        guard frame.count > Self.magic.count, frame.prefix(Self.magic.count) == Self.magic else {
            throw CaseStoreError.io("bad history magic prefix")
        }
        return try AES.GCM.open(.init(combined: Data(frame.suffix(from: Self.magic.count))), using: key)
    }

    private func encode(_ version: CaseVersion) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(version)
    }

    private func decode(_ data: Data) throws -> CaseVersion {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(CaseVersion.self, from: data)
    }

    // MARK: - Append (the kill -9-safe write)

    /// Append one sealed, length-framed record and fsync before
    /// returning: when this call returns, the version is on disk. A
    /// crash during it leaves exactly one torn tail record, which the
    /// reader drops.
    func append(_ version: CaseVersion) throws {
        // FileHandle(forWritingTo:) refuses a missing file — the first
        // append creates the journal (the directory exists; the caller
        // holds the store lock).
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            FileManager.default.createFile(atPath: fileURL.path, contents: nil)
        }
        let sealed = try seal(try encode(version))
        let handle = try FileHandle(forWritingTo: fileURL)
        defer { try? handle.close() }
        _ = try handle.seekToEnd()
        var frame = Data()
        withUnsafeBytes(of: UInt32(sealed.count).bigEndian) { frame.append(contentsOf: $0) }
        frame.append(sealed)
        try handle.write(contentsOf: frame)
        try handle.synchronize()  // fsync: durable before the caller proceeds
    }

    // MARK: - Read

    /// Read every complete entry; drop and report a torn tail; skip and
    /// report damaged entries.
    func read() throws -> JournalReadReport {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return JournalReadReport(entries: [], tornTail: false, damagedEntries: [], completeThroughBytes: 0)
        }
        let data = try Data(contentsOf: fileURL)
        var entries: [CaseVersion] = []
        var damaged: [Int] = []
        var ordinal = 0
        var offset = data.startIndex
        var tornTail = false
        var completeThrough = 0
        while offset < data.endIndex {
            let remaining = data.distance(from: offset, to: data.endIndex)
            guard remaining >= 4 else { tornTail = true; break }
            let lengthData = data.subdata(in: offset..<data.index(offset, offsetBy: 4))
            let length = lengthData.withUnsafeBytes { $0.load(as: UInt32.self).bigEndian }
            let bodyStart = data.index(offset, offsetBy: 4)
            ordinal += 1
            // Validate BEFORE indexing: a torn or garbage length must not
            // be handed to index(offsetBy:) — the range check is ours to
            // do, not the runtime's to crash on.
            let bodyDistance = data.distance(from: bodyStart, to: data.endIndex)
            guard length >= Self.magic.count, Int(length) <= bodyDistance else {
                // Promised more bytes than the file holds: the crash
                // window. This record is dropped; everything before it
                // was complete.
                tornTail = true
                break
            }
            let bodyEnd = data.index(bodyStart, offsetBy: Int(length))
            let body = data.subdata(in: bodyStart..<bodyEnd)
            do {
                entries.append(try decode(try unseal(body)))
                completeThrough = data.distance(from: data.startIndex, to: bodyEnd)
            } catch {
                // The entry exists but will not prove: skipped and
                // reported by file ordinal, never deleted. (Its bytes
                // stay in place; the complete-through boundary does not
                // advance past a damaged frame — the stream after it is
                // still parsed, but compaction is the repair.)
                damaged.append(ordinal)
            }
            offset = bodyEnd
        }
        return JournalReadReport(entries: entries, tornTail: tornTail,
                                 damagedEntries: damaged,
                                 completeThroughBytes: completeThrough)
    }

    /// Discard a torn trailing frame so the append stream continues at
    /// the last complete boundary. An interrupted append was never
    /// acknowledged by its caller — its fragment is junk, and leaving
    /// it in place would bury every future append behind it. Returns
    /// true when a truncation happened; the caller reports it.
    @discardableResult
    func discardTornTail(from report: JournalReadReport) throws -> Bool {
        guard report.tornTail else { return false }
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return false }
        let handle = try FileHandle(forWritingTo: fileURL)
        defer { try? handle.close() }
        try handle.truncate(atOffset: UInt64(report.completeThroughBytes))
        try handle.synchronize()
        return true
    }

    /// Rewrite the journal to only its newest `keeping` entries. Atomic
    /// (tmp + rename); called from manual saves to bound growth.
    func compact(keeping: Int) throws {
        let report = try read()
        guard report.entries.count > keeping else { return }
        let keep = Array(report.entries.suffix(keeping))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        var out = Data()
        for version in keep {
            let sealed = try seal(try encoder.encode(version))
            var frame = Data()
            withUnsafeBytes(of: UInt32(sealed.count).bigEndian) { frame.append(contentsOf: $0) }
            frame.append(sealed)
            out.append(frame)
        }
        try out.write(to: fileURL, options: .atomic)
    }

    /// True when a journal file exists at all.
    var exists: Bool {
        FileManager.default.fileExists(atPath: fileURL.path)
    }

    // MARK: - The O(1) tail probe (the per-keystroke path)

    /// The journal's current byte size, nil when no file exists. The
    /// store caches this after every write: any change to the file — a
    /// foreign writer's append, a torn write from a crashed process —
    /// changes the size, invalidating the cache and forcing one full
    /// authenticated re-read. An unchanged size is proof enough that
    /// the cached tail is still the tail; a full framing walk (let
    /// alone a decrypt) never belongs on the per-keystroke path.
    var byteSize: Int? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path)
        return (attributes?[.size] as? NSNumber)?.intValue
    }
}

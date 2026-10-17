// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import CryptoKit
import Foundation

/// What happened, as a compliance label — never a sentence about a patient.
/// The raw values are stable identifiers for audit tooling; do not rename.
public enum AuditEventKind: String, Sendable, Codable, Equatable, CaseIterable {
    case noteBuilt
    case deidApplied
    case codesApproved
    case exportPerformed
    case teachingCopyExported
    /// A claim bundle left the app as a .txt file (the coding
    /// workbench's own export button, mission 3.2). The entry carries
    /// the approved-code count and the stable procedure id — labels
    /// and counts only, never note prose, never patient data.
    case claimBundleExported
    /// A patient instruction sheet + consent explainer left the app as a
    /// .txt file (the patient-comms surface's own export button).
    case patientSheetExported
    /// PHI-bearing text moved to the system pasteboard (Copy Note or Copy
    /// Teaching Copy) — recorded so the audit trail's coverage matches
    /// what the product tells clinicians it records.
    case noteCopied
    /// A model call left through the inference endpoint — probe or chat
    /// (EndpointClient, mission 2.2). The entry carries endpoint
    /// host:port, model id, request/response byte counts, and the
    /// outcome: labels and counts only, never message content.
    case modelCall
    /// A model ARTIFACT download attempt (ModelArtifactStore, mission
    /// 2.4) — success and refusal alike. The entry carries the catalog
    /// entry id, file name, host (never the URL), received byte count,
    /// received digest, and the outcome: labels and counts only, never
    /// artifact content.
    case modelDownload
    /// A sealed, checksum-verified backup of the case store was taken
    /// (mission 4.4). Counts and labels only: file count, total bytes,
    /// and the backup's timestamped directory name — never case content.
    case storeBackedUp
    /// A verified backup was restored over the case store, all-or-
    /// nothing, behind a safety copy of the prior state (mission 4.4).
    /// Counts only: restored file count and the safety copy's name.
    case storeRestored
    /// One case was deleted by the operator's explicit secure-wipe
    /// command (mission 4.4): every backing file overwritten in place,
    /// then removed. Counts only: files overwritten, overwrite passes.
    case caseSecureWiped
    /// The ENTIRE case store was securely wiped by the operator's
    /// explicit command (mission 4.4). Counts only: files overwritten,
    /// overwrite passes.
    case storeSecureWiped
    /// A retention policy the operator explicitly enabled ran to
    /// completion (mission 4.4). Counts only: cases auto-archived,
    /// cases purged, and the configured day windows.
    case retentionApplied
    /// Standardized photo capture filed photos under a case's encrypted
    /// custody (PS-3). The entry carries the photo protocol id and the
    /// photo COUNT — labels and counts only; photo bytes, file names,
    /// and patient data never cross into the trail.
    case photosCaptured
    /// PS-2 — a device row was recorded into a case's registry (or a
    /// recorded row superseded by a pre-sign edit). The detail carries
    /// the record's field count and content hash ONLY — never the
    /// manufacturer, catalog, lot, or serial values.
    case deviceRecorded
    /// PS-2 — the admin console's recall query ran over every case's
    /// registry (show-only, nothing mutated). One content-free entry
    /// with the result count.
    case recallQuery
    /// A local-anesthetic dose check was run and its verdict recorded
    /// (PS-1 polish). Labels and numbers only: agent name, verdict
    /// class, mg, and ceiling — the numbers are the drug math, never
    /// patient data; no patient identifier rides the entry.
    case doseChecked
    /// A pre-op packet was assembled from the practice library
    /// (mission PS-5). Labels and counts only: stable procedure id,
    /// document count, patient language — never packet content.
    case packetAssembled
    /// A surgeon signed a pre-op packet (mission PS-5). Labels only:
    /// stable procedure id and the signing roster entry's id —
    /// never a name, never packet content.
    case packetSigned
    /// A surgeon attested one completed post-op touchpoint for a
    /// case (mission PS-5). Labels only: stable procedure id and
    /// the touchpoint kind — never visit prose, never patient data.
    case touchpointAttested
 }

/// One link in the audit hash chain. `detail` carries counts and labels
/// ONLY — no PHI ever crosses into the audit trail (Safe Harbor applies
/// to the log itself, not just the exported documents). Both hashes are
/// lowercase hex SHA-256 digests of the entry's canonical bytes.
public struct AuditEntry: Sendable, Codable, Equatable {
    public let kind: AuditEventKind
    /// Caller-supplied (testable), UTC.
    public let timestamp: Date
    /// Counts and labels only. Never names, never identifiers, never prose
    /// from the dictation.
    public let detail: String
    /// SHA-256 of the previous entry (64 zeros for the genesis entry).
    public let previousHash: String
    /// SHA-256 of this entry's canonical serialization.
    public let entryHash: String
}

/// Append-only, tamper-evident log of exports and de-ID actions (E7/S7.2).
///
/// Each entry's `entryHash` is the SHA-256 of the entry's canonical bytes —
/// sorted-key JSON of (kind, ISO-8601 UTC timestamp, detail, previousHash) —
/// and each entry's `previousHash` names the prior entry's `entryHash`, so a
/// compliance reviewer recomputes the whole chain and any edit to any entry
/// breaks the chain at exactly the edited index.
///
/// The in-memory chain. `AuditLogStore` is the file layer that persists
/// it (append-only entries file, anchored head); `init(entries:)` is the
/// rehydration seam the store loads a stored chain through — which is
/// also why it does not re-derive hashes: loading must preserve the
/// stored bytes so `verify()` can judge them, not silently bless a
/// rewritten chain.
public struct AuditLog: Sendable, Equatable {
    public private(set) var entries: [AuditEntry] = []

    public init() {}

    /// Rehydrate a stored chain as-is. The stored hashes are kept verbatim
    /// so `verify()` remains meaningful; `append` keeps the chain growing
    /// from wherever the loaded head is.
    public init(entries: [AuditEntry]) {
        self.entries = entries
    }

    /// Append one entry, hashing it onto the current head. The genesis
    /// entry's `previousHash` is 64 zeros.
    public mutating func append(kind: AuditEventKind, timestamp: Date, detail: String) {
        let previousHash = entries.last?.entryHash ?? Self.genesisPreviousHash
        entries.append(AuditEntry(
            kind: kind,
            timestamp: timestamp,
            detail: detail,
            previousHash: previousHash,
            entryHash: Self.hash(kind: kind, timestamp: timestamp, detail: detail, previousHash: previousHash)))
    }

    /// Append an already-hashed entry built by this module's own
    /// construction path (`ScribeEngine.exportAuditEntry`): the export flow
    /// prepares its entry before the artifact write and commits the exact
    /// same bytes afterwards. Module-internal on purpose — the public
    /// surface keeps hashing the log's own job.
    mutating func append(preBuilt entry: AuditEntry) {
        entries.append(entry)
    }

    /// Recompute the entire chain. Empty log verifies. On any mismatch —
    /// an edited detail, a broken link, a wrong stored hash — the failure
    /// is the index of the FIRST entry that no longer proves itself.
    public func verify() -> Result<Void, Int> {
        var expectedPrevious = Self.genesisPreviousHash
        for (index, entry) in entries.enumerated() {
            if entry.previousHash != expectedPrevious {
                return .failure(index)
            }
            if Self.hash(kind: entry.kind, timestamp: entry.timestamp,
                          detail: entry.detail, previousHash: entry.previousHash) != entry.entryHash {
                return .failure(index)
            }
            expectedPrevious = entry.entryHash
        }
        return .success(())
    }

    /// One deterministic human-readable rendering for compliance export:
    /// the same log always renders to the same bytes. Kinds, timestamps,
    /// details (counts and labels by contract), and both hashes per entry,
    /// so the rendering is checkable against `verify()` by hand.
    public func rendered() -> String {
        var lines = ["Kestrel Surgical audit log — \(entries.count) \(entries.count == 1 ? "entry" : "entries")"]
        for (index, entry) in entries.enumerated() {
            lines.append("\(index + 1). \(Self.iso.string(from: entry.timestamp)) \(entry.kind.rawValue) — \(entry.detail)")
            lines.append("   prev \(entry.previousHash)")
            lines.append("   hash \(entry.entryHash)")
        }
        lines.append("chain head: \(entries.last?.entryHash ?? Self.genesisPreviousHash)")
        return lines.joined(separator: "\n")
    }

    // MARK: - Canonical hashing

    /// The hash a chain starts from: SHA-256's 64 hex zeros, so even the
    /// genesis entry commits to a named predecessor.
    public static let genesisPreviousHash = String(repeating: "0", count: 64)

    /// Lowercase hex SHA-256 of the entry's canonical bytes.
    public static func hash(kind: AuditEventKind, timestamp: Date, detail: String, previousHash: String) -> String {
        let canonical = CanonicalRecord(
            detail: detail,
            kind: kind.rawValue,
            previousHash: previousHash,
            timestamp: iso.string(from: timestamp))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let bytes = (try? encoder.encode(canonical)) ?? Data()
        return SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    /// ISO-8601 UTC, second precision — the canonical timestamp form.
    /// (ISO8601DateFormatter is documented thread-safe, unlike NSDateFormatter.)
    private static let iso = ISO8601DateFormatter()

    /// Exactly the four fields the plan's canonical serialization names, as
    /// sorted-key compact JSON via JSONEncoder — deterministic key order and
    /// standards-compliant string escaping without hand-rolled JSON.
    private struct CanonicalRecord: Codable {
        let detail: String
        let kind: String
        let previousHash: String
        let timestamp: String
    }
}

// The plan mandates `verify() -> Result<Void, Int>` (first failing index as
// the failure value), so Int must be usable as the failure type — the same
// doctrine ScribeEngine already applies to String for its refusal Result.
extension Int: @retroactive Error {}

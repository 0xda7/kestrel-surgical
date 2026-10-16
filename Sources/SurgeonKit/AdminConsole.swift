// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

/// Mission 4.2 — the Admin Console core: the audit-chain VIEWER with its
/// health indicator, the content-free usage stats, and the compliance
/// export bundle. Everything here READS the real store through
/// `AuditLogStore.load()` — the console's whole doctrine is show-only:
/// it never repairs the chain (recovery is the operator's verified
/// tool, surfaced where the export flow already surfaces it), and the
/// ONLY write any of this performs is the compliance export's own
/// audited `exportPerformed` entry, committed through the
/// write-then-commit doctrine after every bundle file has landed.
///
/// Every number the console derives comes from the trail's own labels
/// and counts — entry kinds and timestamps ONLY. Entry details are
/// rendered verbatim in the viewer (they are labels and counts by the
/// log's own contract), but NO stat ever reads a detail: two trails
/// with the same kinds and timestamps but different details produce
/// identical numbers, check-pinned.

// MARK: - The role gate (mission 4.1's vocabulary)

/// The practice role vocabulary the admin console gates on. Mission 4.1
/// (practice settings: profile, roster, roles) owns the role STORE; it
/// arrives on its own branch and the supervisor wires the union at
/// merge. This type is the console's side of that seam — the gate reads
/// exactly this vocabulary, so wiring the store in is feeding it, never
/// re-writing the gate.
// PracticeRole lives in PracticeSettingsStore (mission 4.1 — the
// roster owns the role vocabulary; the console consumes it).
/// What the role gate decided: the console opens, or it refuses with
/// the sentence the surface shows. Refusals are sentences, never
/// crashes — the house doctrine.
public enum AdminConsoleAccess: Equatable, Sendable {
    case granted
    case refused(sentence: String)
}

/// The one gate the admin console opens through: only the admin role.
/// A role that is absent (no role store wired yet, no signed-in
/// surgeon) is REFUSED — the gate fails closed; an unwired role source
/// can never silently become an admin.
public struct AdminConsoleGate: Sendable, Equatable {

    /// The refusal sentence for every non-admin shape (a surgeon role,
    /// or no role at all) — one sentence, operator-facing, stable.
    public static let refusalSentence =
        "The admin console is restricted to the admin role; this account does not carry it."

    public init() {}

    /// Decide access from the current practice role. `.admin` opens the
    /// console; every other role — and the absence of one — refuses.
    public static func access(role: PracticeRole?) -> AdminConsoleAccess {
        guard let role, role == .admin else {
            return .refused(sentence: refusalSentence)
        }
        return .granted
    }

    /// Instance form over the instance seam, so callers read one shape.
    public func allows(_ role: PracticeRole?) -> AdminConsoleAccess {
        Self.access(role: role)
    }
}

/// Where the console reads the signed-in practice role from. Mission
/// 4.1's role store lands on its own branch; until the supervisor wires
/// that union at merge, the shipped source reports the single-user
/// OPERATOR default (admin) — this Mac's one user is the practice's
/// administrator until a roster says otherwise. One seam, one place to
/// rewire: the gate itself stays check-pinned on the vocabulary.
public struct PracticeRoleSource: Sendable {
    public let currentRole: @Sendable () -> PracticeRole?

    public init(currentRole: @escaping @Sendable () -> PracticeRole? = { .admin }) {
        self.currentRole = currentRole
    }
}

// MARK: - The viewer (show-only)

/// One rendered audit entry: the store's own data, verbatim — the kind's
/// stable raw identifier, the canonical ISO-8601 UTC timestamp, and the
/// detail exactly as the trail holds it. The viewer adds nothing,
/// rewrites nothing, and drops nothing.
public struct AuditViewerRow: Equatable, Sendable {
    public let kind: String
    public let timestamp: String
    public let detail: String

    public init(kind: String, timestamp: String, detail: String) {
        self.kind = kind
        self.timestamp = timestamp
        self.detail = detail
    }
}

/// The chain's health, exactly as `AuditLogStore.load()` proved it.
/// `fresh` is reported as fresh — a never-written store is never passed
/// off as a verified chain. A damaged store names its finding count and
/// the FIRST finding sentence (the store's own operator-facing
/// description), because that is the sentence the operator must read;
/// the console never repairs what it found.
public enum AuditChainHealth: Equatable, Sendable {
    /// No store files exist — a first run, honestly not a verification.
    case fresh
    /// Entries and anchor agree, and the chain between them re-proved.
    case verified(entryCount: Int, headHash: String)
    /// The load refused. `findingCount` is how many distinct findings
    /// the console can state (the load's refusal, plus the recoverable
    /// crash-window diagnosis when that is the shape); `firstFinding`
    /// is the store's own sentence for the load refusal, verbatim.
    case damaged(findingCount: Int, firstFinding: String)
}

// MARK: - Usage stats (content-free by construction)

/// Usage derived from the audit trail — labels and counts ONLY. Every
/// number comes from entry KINDS and TIMESTAMPS; no stat reads a
/// detail, so no content byte can reach a number (check-pinned: trails
/// differing only in details produce identical stats). Days are UTC
/// calendar days ("yyyy-MM-dd") derived from the entries' own
/// timestamps — nothing samples the clock.
public struct AuditUsageStats: Equatable, Sendable {
    /// Total entries in the trail.
    public let totalEntries: Int
    /// Count per event kind present, keyed by the kind's stable raw
    /// identifier — the trail's own labels.
    public let countsByKind: [String: Int]
    /// Export-family events (exportPerformed, teachingCopyExported,
    /// patientSheetExported) per UTC day.
    public let exportsByDay: [String: Int]
    /// Total export-family events.
    public let exportTotal: Int
    /// Total `modelCall` entries.
    public let modelCallTotal: Int
    /// `modelCall` entries per UTC day.
    public let modelCallsByDay: [String: Int]

    public init(totalEntries: Int = 0,
                countsByKind: [String: Int] = [:],
                exportsByDay: [String: Int] = [:],
                exportTotal: Int = 0,
                modelCallTotal: Int = 0,
                modelCallsByDay: [String: Int] = [:]) {
        self.totalEntries = totalEntries
        self.countsByKind = countsByKind
        self.exportsByDay = exportsByDay
        self.exportTotal = exportTotal
        self.modelCallTotal = modelCallTotal
        self.modelCallsByDay = modelCallsByDay
    }

    /// The kinds this mission counts as exports — document exits the
    /// audit vocabulary itself already labels as exports.
    public static let exportFamilyKinds: Set<String> = [
        AuditEventKind.exportPerformed.rawValue,
        AuditEventKind.teachingCopyExported.rawValue,
        AuditEventKind.patientSheetExported.rawValue,
    ]

    /// Derive the stats from entries. Kinds and timestamps ONLY — the
    /// details are never read here.
    public init(entries: [AuditEntry]) {
        var counts: [String: Int] = [:]
        var exportsByDay: [String: Int] = [:]
        var modelByDay: [String: Int] = [:]
        var exportTotal = 0
        var modelTotal = 0
        for entry in entries {
            let kind = entry.kind.rawValue
            counts[kind, default: 0] += 1
            let day = Self.utcDay(entry.timestamp)
            if Self.exportFamilyKinds.contains(kind) {
                exportsByDay[day, default: 0] += 1
                exportTotal += 1
            }
            if entry.kind == .modelCall {
                modelByDay[day, default: 0] += 1
                modelTotal += 1
            }
        }
        self.init(totalEntries: entries.count,
                  countsByKind: counts,
                  exportsByDay: exportsByDay,
                  exportTotal: exportTotal,
                  modelCallTotal: modelTotal,
                  modelCallsByDay: modelByDay)
    }

    /// One deterministic rendering for the compliance bundle: the same
    /// trail always renders to the same bytes. Kinds sorted, days
    /// ascending — labels, counts, and dates only.
    public func rendered() -> String {
        var lines = [
            "Kestrel Surgical usage summary — derived from the audit trail (labels and counts only)",
            "entries: \(totalEntries)",
        ]
        lines.append("events by kind:")
        if countsByKind.isEmpty {
            lines.append("  none")
        } else {
            for kind in countsByKind.keys.sorted() {
                lines.append("  \(kind): \(countsByKind[kind]!)")
            }
        }
        lines.append("exports over time (UTC days):")
        if exportsByDay.isEmpty {
            lines.append("  none")
        } else {
            for day in exportsByDay.keys.sorted() {
                lines.append("  \(day): \(exportsByDay[day]!)")
            }
        }
        lines.append("model calls: \(modelCallTotal)")
        if !modelCallsByDay.isEmpty {
            for day in modelCallsByDay.keys.sorted() {
                lines.append("  \(day): \(modelCallsByDay[day]!)")
            }
        }
        return lines.joined(separator: "\n")
    }

    /// The UTC calendar day of an entry timestamp — "yyyy-MM-dd", the
    /// trail's own clock, never the machine's now.
    private static func utcDay(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        return formatter.string(from: date)
    }
}

// MARK: - The report (one load, everything the console shows)

/// Everything the console surface renders, from ONE load of the store.
/// A damaged store shows its damage and NOTHING else — no partial rows,
/// no partial stats; the finding is the honest content.
public struct AdminConsoleReport: Equatable, Sendable {
    public let rows: [AuditViewerRow]
    public let health: AuditChainHealth
    public let stats: AuditUsageStats

    public init(rows: [AuditViewerRow], health: AuditChainHealth, stats: AuditUsageStats) {
        self.rows = rows
        self.health = health
        self.stats = stats
    }
}

// MARK: - The compliance export

/// The facts of a written compliance bundle, for the surface to report.
public struct ComplianceBundleFacts: Equatable, Sendable {
    /// The file names written, in write order.
    public let filesWritten: [String]
    /// The chain's entry count as exported (before the export's own
    /// entry committed).
    public let entryCount: Int
    /// The chain head as exported.
    public let headHash: String

    public init(filesWritten: [String], entryCount: Int, headHash: String) {
        self.filesWritten = filesWritten
        self.entryCount = entryCount
        self.headHash = headHash
    }
}

/// Every way the compliance export can refuse, named so the surface
/// reports exactly what happened. Sentences are operator-facing; the
/// store's own findings are forwarded verbatim.
public enum ComplianceExportRefusal: Error, Equatable, CustomStringConvertible, Sendable {
    /// The store cannot prove its chain — there is no verified chain to
    /// export. Nothing was written and nothing was audited; the finding
    /// is the store's own load refusal, verbatim.
    case storeUnprovable(finding: String)
    /// A bundle file could not be written. Nothing is recorded as
    /// performed — a failed write is never a performed export.
    case writeFailed(file: String, underlying: String)
    /// The bundle files landed but the audit entry could not commit
    /// (the store refused — possibly the head moved). The files exist;
    /// the failure is reported, never silent.
    case auditCommitFailed(sentence: String)

    public var description: String {
        switch self {
        case .storeUnprovable(let finding):
            return "The compliance export refused: the audit store cannot prove its chain, so there is no verified chain to export. Nothing was written and nothing was recorded. \(finding)"
        case .writeFailed(let file, let underlying):
            return "The compliance export could not write \(file) (\(underlying)). The bundle is incomplete; nothing was recorded as performed."
        case .auditCommitFailed(let sentence):
            return "The bundle files were written, but the export's audit entry could not commit: \(sentence) The bundle exists; the trail does not record this export."
        }
    }
}

// MARK: - The console

/// The Admin Console: reads the real store, renders the trail verbatim,
/// derives content-free stats, and performs the ONE audited write this
/// surface owns — the compliance bundle's own `exportPerformed` entry,
/// prepared before the write and committed only after every file
/// landed. The console NEVER repairs the chain: the store's verified
/// recovery entry points are the operator's tools, and this surface
/// calls none of them — check-pinned by source scan.
public struct AdminConsole: Sendable {

    /// The real store this console reads. Injectable directory, the
    /// `AuditLogStore` seam the check gate already drills through.
    public let store: AuditLogStore

    /// The bundle's file names, in write order — also the manifest's
    /// file list, so the manifest states exactly what a bundle holds.
    public static let bundleFiles = ["audit-chain.txt", "manifest.txt", "usage-summary.txt"]

    public init(store: AuditLogStore) {
        self.store = store
    }

    /// Load the store once and derive everything the console shows.
    /// Reading writes nothing and repairs nothing: a damaged store
    /// reports its finding with empty rows and zeroed stats — never
    /// partial data over an unproven chain.
    public func report() -> AdminConsoleReport {
        switch store.load() {
        case .success(let loaded):
            let rows = loaded.log.entries.map { entry in
                AuditViewerRow(
                    kind: entry.kind.rawValue,
                    timestamp: Self.iso.string(from: entry.timestamp),
                    detail: entry.detail)
            }
            switch loaded.condition {
            case .fresh:
                return AdminConsoleReport(
                    rows: [], health: .fresh,
                    stats: AuditUsageStats(entries: loaded.log.entries))
            case .verified(let count, let head):
                return AdminConsoleReport(
                    rows: rows, health: .verified(entryCount: count, headHash: head),
                    stats: AuditUsageStats(entries: loaded.log.entries))
            }
        case .failure(let refusal):
            // The finding count: the load's own refusal, plus the
            // recoverable crash-window diagnosis when that is the
            // damage's shape — the operator sees both facts. The
            // console DIAGNOSES alongside the store's own tool; it
            // never acts on the diagnosis.
            var findings = [refusal.description]
            if case .success(.interruptedAppend) = store.recoveryPlan() {
                findings.append(
                    "The damage matches the interrupted-append crash window — the verified, history-preserving repair is an operator action. This console shows the finding; it never performs the repair.")
            }
            return AdminConsoleReport(
                rows: [],
                health: .damaged(findingCount: findings.count, firstFinding: findings[0]),
                stats: AuditUsageStats())
        }
    }

    /// Export the compliance bundle: three txt files — the chain as the
    /// store re-proved it (`AuditLog.rendered()`, the store's own
    /// deterministic rendering), the manifest facts (condition, entry
    /// count, head, anchor format, file list — facts from the store
    /// only, no clock, so the same trail exports the same bytes), and
    /// the usage summary. The audited-export doctrine orders it: the
    /// `exportPerformed` entry is PREPARED against the loaded head,
    /// every file is written, and ONLY after all writes succeeded is
    /// the entry committed — a failed write is never a performed
    /// export. A store that cannot prove its chain refuses the whole
    /// export: there is no verified chain to bundle.
    public func exportComplianceBundle(to directory: URL) -> Result<ComplianceBundleFacts, ComplianceExportRefusal> {
        // 1. Prove the chain first — the bundle's first file claims a
        //    verified chain, so an unprovable store refuses outright.
        let loaded: AuditLoadedLog
        switch store.load() {
        case .success(let value): loaded = value
        case .failure(let refusal):
            return .failure(.storeUnprovable(finding: refusal.description))
        }
        let log = loaded.log
        let entryCount = log.entries.count
        let headHash = log.entries.last?.entryHash ?? AuditLog.genesisPreviousHash

        // 2. The manifest — facts from the store only, no clock.
        let conditionLine: String
        switch loaded.condition {
        case .fresh:
            conditionLine = "chain condition: fresh — no entries yet; the store has never been written"
        case .verified(let count, let head):
            conditionLine = "chain condition: verified — \(count) entries, head \(head)"
        }
        let manifest = ([
            "Kestrel Surgical compliance bundle — manifest",
            conditionLine,
            "anchor format: \(AuditStoreAnchor.formatVersion)",
            "files:",
        ] + Self.bundleFiles.map { "  \($0)" } + [
            "The chain file is the store's own deterministic rendering; the usage summary carries labels and counts only.",
        ]).joined(separator: "\n") + "\n"

        // 3. Prepare the export's own audit entry against the loaded
        //    head (the ScribeEngine.exportAuditEntry discipline: build
        //    the exact bytes now, commit them only after the write).
        var audit = log
        audit.append(kind: .exportPerformed, timestamp: Date(),
                     detail: "artifact=complianceBundle;files=\(Self.bundleFiles.count);entries=\(entryCount)")
        guard let prepared = audit.entries.last else {
            return .failure(.auditCommitFailed(sentence: "the prepared entry could not be built"))
        }

        // 4. Write every file. Any failure refuses with the file named;
        //    nothing is recorded as performed.
        let files: [(String, String)] = [
            (Self.bundleFiles[0], log.rendered()),
            (Self.bundleFiles[1], manifest),
            (Self.bundleFiles[2], AuditUsageStats(entries: log.entries).rendered()),
        ]
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            return .failure(.writeFailed(file: files[0].0, underlying: "\(error)"))
        }
        for (name, text) in files {
            do {
                try text.write(to: directory.appendingPathComponent(name),
                               atomically: true, encoding: .utf8)
            } catch {
                return .failure(.writeFailed(file: name, underlying: "\(error)"))
            }
        }

        // 5. Commit the prepared entry — only now that every file
        //    landed. A refusal here (the head moved, the store re-proved
        //    differently) is reported honestly: the bundle exists, the
        //    trail does not record the export.
        do {
            try store.append(contentsOf: [prepared])
        } catch {
            return .failure(.auditCommitFailed(
                sentence: (error as? AuditLogStoreError)?.description ?? "\(error)"))
        }
        return .success(ComplianceBundleFacts(
            filesWritten: Self.bundleFiles, entryCount: entryCount, headHash: headHash))
    }

    /// The viewer's timestamp form — ISO-8601 UTC, the canonical form
    /// the chain's own rendering uses, so the viewer and the compliance
    /// bundle agree on every instant.
    private static let iso = ISO8601DateFormatter()
}

// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import CryptoKit
import Foundation

// Mission 1.2 — case & session management. The case store is where PHI
// first persists, so it is built to the Constitution's letter:
//
// - **Encrypted at rest.** Every case's content — title, dictation,
//   approved codes, signed note — lives only inside an AES-GCM sealed
//   box (the key never touches the store directory; the app layer keeps
//   it in the macOS Keychain, checks inject their own).
// - **No-PHI keys.** File names are random UUIDs; the one plaintext file
//   (manifest.json) carries only ids, statuses, and timestamps from a
//   pinned vocabulary. Search runs by decrypting in memory — no
//   plaintext index is ever written.
// - **Refuse, don't guess.** A wrong key, a tampered record, a
//   future-schema manifest: each refuses with the exact finding. Damage
//   is quarantined and reported, never deleted, never silently reset.
// - **Crash-mid-write recovery (G6).** Every write is atomic (tmp +
//   rename); the manifest is REBUILDABLE from the case files, which are
//   self-describing once decrypted. A crash that leaves torn tmp files,
//   a truncated manifest, or a half-written case file loses nothing it
//   can prove and reports everything it can't.
// - **The surgeon signs everything.** Signing requires a buildable note
//   (the deterministic core decides, not the store), a named surgeon,
//   and freezes the record behind a content hash. A signed case refuses
//   edits; the lifecycle runs one way: draft → signed → archived.

// MARK: - Lifecycle

/// A case's position in the one-way lifecycle. The sidebar's three
/// groups, in order.
public enum CaseStatus: String, Codable, Sendable, CaseIterable, Hashable {
    case draft
    case signed
    case archived

    /// The lifecycle is one-way; this is the only legal successor.
    public var next: CaseStatus? {
        switch self {
        case .draft: return .signed
        case .signed: return .archived
        case .archived: return nil
        }
    }
}

// MARK: - Records

/// A case, decrypted. Everything except the identifier is content the
/// store must never hold in the clear on disk.
public struct CaseRecord: Codable, Sendable, Equatable {
    public let id: String
    public var title: String
    public var dictation: String
    /// The code renderings the surgeon approved (snapshots, e.g.
    /// "19325-50" — re-derivation is display-only; the signed hash pins
    /// what was actually approved).
    public var approvedCodeRenderings: [String]
    public var status: CaseStatus
    public let createdAt: Date
    public var updatedAt: Date
    /// Set at signing: who signed, when, the frozen note text, and the
    /// hash binding all of it.
    public var signedBy: String?
    public var signedAt: Date?
    public var signedNote: String?
    public var contentHash: String?
    /// Mission 3.3 — the coding-step laterality confirmation riding the
    /// draft (nil until the surgeon records one; carried into the
    /// signing walkthrough by the sign sheet).
    public var lateralityConfirmation: LateralityConfirmation?
    /// Mission 3.3 — the never-events walkthrough frozen at signing: the
    /// reviewed events and the confirmation the signature stands
    /// behind. Set once, at sign time.
    public var signedWalkthrough: InterlockWalkthrough?
    /// The version-journal sequence this record has applied (mission
    /// 1.3). The journal's last complete entry wins when it is higher —
    /// the crash rule. Absent in records from before 1.3: decodes as 0,
    /// meaning "no journal linkage yet".
    public var appliedSequence: Int

    public init(id: String = UUID().uuidString,
                title: String,
                dictation: String,
                approvedCodeRenderings: [String] = [],
                status: CaseStatus = .draft,
                createdAt: Date = Date(),
                updatedAt: Date = Date(),
                signedBy: String? = nil,
                signedAt: Date? = nil,
                signedNote: String? = nil,
                contentHash: String? = nil,
                appliedSequence: Int = 0,
                lateralityConfirmation: LateralityConfirmation? = nil,
                signedWalkthrough: InterlockWalkthrough? = nil) {
        self.id = id
        self.title = title
        self.dictation = dictation
        self.approvedCodeRenderings = approvedCodeRenderings
        self.status = status
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.signedBy = signedBy
        self.signedAt = signedAt
        self.signedNote = signedNote
        self.contentHash = contentHash
        self.appliedSequence = appliedSequence
        self.lateralityConfirmation = lateralityConfirmation
        self.signedWalkthrough = signedWalkthrough
    }

    /// A display summary without carrying the full record around.
    public var summary: CaseSummary {
        CaseSummary(id: id, title: title, status: status, updatedAt: updatedAt)
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, dictation, approvedCodeRenderings, status
        case createdAt, updatedAt, signedBy, signedAt, signedNote, contentHash
        case appliedSequence
        case lateralityConfirmation, signedWalkthrough
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        dictation = try container.decode(String.self, forKey: .dictation)
        approvedCodeRenderings = try container.decode([String].self, forKey: .approvedCodeRenderings)
        status = try container.decode(CaseStatus.self, forKey: .status)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        signedBy = try container.decodeIfPresent(String.self, forKey: .signedBy)
        signedAt = try container.decodeIfPresent(Date.self, forKey: .signedAt)
        signedNote = try container.decodeIfPresent(String.self, forKey: .signedNote)
        contentHash = try container.decodeIfPresent(String.self, forKey: .contentHash)
        // Records from before 1.3 carry no sequence: 0, no linkage.
        appliedSequence = try container.decodeIfPresent(Int.self, forKey: .appliedSequence) ?? 0
        // Records from before 3.3 carry no interlock fields: no coding-
        // step confirmation, no frozen walkthrough.
        lateralityConfirmation = try container.decodeIfPresent(LateralityConfirmation.self, forKey: .lateralityConfirmation)
        signedWalkthrough = try container.decodeIfPresent(InterlockWalkthrough.self, forKey: .signedWalkthrough)
    }
}

/// What the case list and search return: identity and status, no
/// clinical content.
public struct CaseSummary: Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let status: CaseStatus
    public let updatedAt: Date

    public init(id: String, title: String, status: CaseStatus, updatedAt: Date) {
        self.id = id
        self.title = title
        self.status = status
        self.updatedAt = updatedAt
    }
}

// MARK: - Templates

/// A case template: a name and a dictation skeleton. Built-ins ship with
/// the product (synthetic, PHI-free by construction); custom templates
/// are practice-authored and live in the store, encrypted like cases —
/// a template can say anything, so it gets the same protection.
/// Mission 4.1 — template governance: `ownerID` names the roster entry
/// that owns the template and `visibility` says whether the practice
/// shares it. Both decode as nil on built-ins and on every template
/// saved before governance existed (the synthesized Codable optionals
/// use decodeIfPresent and omit nils), so legacy sealed files load
/// exactly as they did and legacy saves write the same JSON keys —
/// nil/nil counts as shared practice material.
public struct CaseTemplate: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let skeleton: String
    public let isBuiltIn: Bool
    public let ownerID: String?
    public let visibility: TemplateVisibility?

    public init(id: String, name: String, skeleton: String, isBuiltIn: Bool,
                ownerID: String? = nil, visibility: TemplateVisibility? = nil) {
        self.id = id
        self.name = name
        self.skeleton = skeleton
        self.isBuiltIn = isBuiltIn
        self.ownerID = ownerID
        self.visibility = visibility
    }
}

/// The templates every install carries. Skeletons use the fictional
/// narrator convention (Dr. Synth) so a template can never smuggle a
/// real patient; they are the same shapes the demo kit proves.
public enum BuiltinCaseTemplates {
    public static let all: [CaseTemplate] = [
        CaseTemplate(
            id: "builtin.blank",
            name: "Blank case",
            skeleton: "",
            isBuiltIn: true),
        CaseTemplate(
            id: "builtin.structured",
            name: "Structured operative note",
            skeleton: """
                This is Dr. Synth dictating.
                Preoperative diagnosis: .
                Postoperative diagnosis: .
                Procedure: .
                Laterality: .
                Implants: .
                Estimated blood loss: .
                Complications: none.
                Dressing: .
                Disposition: discharged home.
                """,
            isBuiltIn: true),
        CaseTemplate(
            id: "builtin.synthetic-demo",
            name: "Synthetic demo (Dr. Synth)",
            skeleton: SampleDictationForTemplates.verbose,
            isBuiltIn: true),
    ]

    /// The demo skeleton, duplicated here so SurgeonKit has no
    /// dependency on the app layer's fixture — synthetic, fictional
    /// ranges only, exactly the string the checks pin.
    public enum SampleDictationForTemplates {
        public static let verbose = """
            This is Dr. Synth dictating. Preoperative diagnosis: bilateral mammary hypoplasia. \
            Postoperative diagnosis: same. We proceeded with bilateral breast augmentation. \
            Three hundred fifty cc — dictated as 350 cc — high profile silicone gel implants \
            from Mentor, lot number SY7N421, were placed in the subpectoral plane. \
            Estimated blood loss was approximately 75 mL. There were no complications. \
            Dressing: steri-strips and a surgical bra. The patient was discharged home.
            """
    }
}

// MARK: - Manifest

/// The store's one plaintext index: ids, statuses, timestamps — never
/// titles, never dictation (the no-PHI-keys invariant, pinned by check).
/// Rebuildable from the case files themselves, so a crash mid-manifest-
/// write costs nothing but a rebuild.
struct CaseManifest: Codable, Equatable {
    static let schemaVersion = 1
    static let filename = "manifest.json"

    struct Entry: Codable, Equatable {
        let id: String
        let status: CaseStatus
        let updatedAt: Date
    }

    var schema: Int = CaseManifest.schemaVersion
    var entries: [Entry] = []
    /// The open session's case id (no PHI — an id), or nil.
    var currentCaseID: String?

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let schema = try container.decode(Int.self, forKey: .schema)
        guard schema == Self.schemaVersion else {
            throw CaseStoreError.unsupportedSchema(found: schema)
        }
        entries = try container.decode([Entry].self, forKey: .entries)
        currentCaseID = try container.decodeIfPresent(String.self, forKey: .currentCaseID)
    }
}

/// What a load learned about the store's health — the crash-recovery
/// story, reported, never hidden.
public struct CaseRecoveryReport: Sendable, Equatable {
    public init(recoveredEntryCount: Int, quarantinedFiles: [String], notes: [String],
                manifestRebuilt: Bool = false, healedCaseIDs: [String] = [],
                droppedIndexRowIDs: [String] = []) {
        self.recoveredEntryCount = recoveredEntryCount
        self.quarantinedFiles = quarantinedFiles
        self.notes = notes
        self.manifestRebuilt = manifestRebuilt
        self.healedCaseIDs = healedCaseIDs
        self.droppedIndexRowIDs = droppedIndexRowIDs
    }

    /// Cases proven intact and indexed after this load.
    public let recoveredEntryCount: Int
    /// Files moved to quarantine (tampered, torn, or junk tmp): relative
    /// names, reported verbatim. Quarantined means kept, never deleted.
    public let quarantinedFiles: [String]
    /// Human-readable findings, in deterministic order.
    public let notes: [String]
    /// The manifest was missing/empty/torn and was rebuilt from the
    /// self-describing case files — the surgeon is told, not left to
    /// wonder why the index changed shape.
    public let manifestRebuilt: Bool
    /// Cases whose stored status healed a stale manifest row.
    public let healedCaseIDs: [String]
    /// Manifest rows that named files that no longer exist (dropped,
    /// reported — never silently).
    public let droppedIndexRowIDs: [String]

    public var isClean: Bool {
        quarantinedFiles.isEmpty && notes.isEmpty && !manifestRebuilt
            && healedCaseIDs.isEmpty && droppedIndexRowIDs.isEmpty
    }
}

// MARK: - Errors

/// How the case store refuses. Every refusal names the exact finding;
/// none of them deletes anything.
public enum CaseStoreError: Error, Equatable, CustomStringConvertible {
    /// The case file failed authentication — wrong key or tampered
    /// bytes. The file is quarantined untouched; the store stays usable.
    case recordUnauthentic(id: String, underlying: String)
    /// A case file exists but will not decode into a record.
    case recordCorrupt(id: String, underlying: String)
    /// No case carries this id.
    case notFound(id: String)
    /// Signed or archived cases are frozen — the lifecycle is one-way
    /// and the surgeon's signature is not editable.
    case refusesEditOfFrozenCase(id: String, status: CaseStatus)
    /// Signing demands the deterministic core be willing to build the
    /// note; the refusal is forwarded verbatim.
    case refusesToSign(id: String, reason: String)
    /// Signing demands a named surgeon — the signature line cannot be
    /// blank.
    case refusesToSignWithoutSurgeon(id: String)
    /// The lifecycle runs one way; this transition is not legal.
    case illegalTransition(id: String, from: CaseStatus, to: CaseStatus)
    /// The manifest decodes but claims a schema this build does not
    /// know. Recovery is explicit, never a silent migration.
    case unsupportedSchema(found: Int)
    /// Every record failed authentication — the signature of the wrong
    /// (or lost) encryption key. The store REFUSES whole and touches
    /// nothing: no quarantine moves, no manifest rewrite. A wrong-key
    /// session must never reshape the store it cannot read.
    case wrongKey
    /// Built-in templates are the product's, not the practice's to
    /// delete or overwrite.
    case refusesBuiltInTemplateMutation(id: String)
    /// The store's advisory lock could not be taken — another instance
    /// holds it or the filesystem refused.
    case lockUnavailable(underlying: String)
    /// An unexpected filesystem failure, reported verbatim.
    case io(String)

    public var description: String {
        switch self {
        case .recordUnauthentic(let id, let why):
            return "Case \(id) failed authentication (\(why)) — it was moved to quarantine, untouched; every other case is unaffected."
        case .recordCorrupt(let id, let why):
            return "Case \(id) is damaged (\(why)) — it was moved to quarantine, untouched."
        case .notFound(let id):
            return "No case with id \(id)."
        case .refusesEditOfFrozenCase(let id, let status):
            return "Case \(id) is \(status.rawValue) — signed and archived cases are frozen. The surgeon's signature is not editable."
        case .refusesToSign(let id, let reason):
            return "Case \(id) cannot be signed: \(reason)"
        case .refusesToSignWithoutSurgeon(let id):
            return "Signing demands a named surgeon — the signature line on case \(id) cannot be blank."
        case .illegalTransition(let id, let from, let to):
            return "Case \(id) is \(from.rawValue); the lifecycle runs one way (draft → signed → archived) and '\(to.rawValue)' is not its next step."
        case .unsupportedSchema(let found):
            return "The case store was written by a different version (schema \(found), expected \(CaseManifest.schemaVersion)). Recovery must be explicit."
        case .wrongKey:
            return "The case store cannot decrypt its own records — the encryption key does not match this store. Nothing was moved, quarantined, or rewritten; the store refuses rather than reshape what it cannot read."
        case .refusesBuiltInTemplateMutation(let id):
            return "Template \(id) ships with the product; built-ins cannot be deleted or overwritten."
        case .lockUnavailable(let why):
            return "Another Kestrel window holds the case store (\(why))."
        case .io(let why):
            return "Case store filesystem error: \(why)"
        }
    }
}

// MARK: - Store

/// The encrypted local case store. One directory, one key, one plaintext
/// manifest (no PHI), one advisory lock. All mutations take the lock,
/// write atomically, and keep the manifest rebuildable — the G6 shape.
/// Not Sendable by design: the app drives it from the main actor, and
/// in-memory state (`lastRecoveryReport`) belongs to the caller that
/// produced it.
public final class CaseStore {
    /// Magic prefix of a sealed case file (version-tagged).
    private static let caseMagic = Data("KSCASE01".utf8)
    /// Magic prefix of a sealed template file.
    private static let templateMagic = Data("KSTPL01".utf8)
    /// Internal (mission 4.4): the data-lifecycle module opens THIS
    /// lock file — same path, same flock — so a backup, restore, or
    /// wipe serializes with every CaseStore mutation instead of racing
    /// it. One lock, one naming truth.
    static let lockFilename = "case-store.lock"
    private static let quarantineDirectoryName = "quarantine"
    private static let fileExtension = "case"
    private static let templateExtension = "tpl"

    public let directory: URL
    private let key: SymmetricKey

    /// The most recent load's recovery findings (nil until load runs).
    public private(set) var lastRecoveryReport: CaseRecoveryReport?

    /// Per-case journal tail (last sequence, authenticated entry count,
    /// and the journal's byte size), cached per store instance so an
    /// autosave neither re-decrypts nor even re-reads the timeline. The
    /// size is the proof: any foreign append or torn write changes it,
    /// invalidating the cache and forcing one full authenticated
    /// re-read — correctness first, then speed. Not Sendable state: the
    /// app drives the store from the main actor, and every mutation
    /// runs under the store lock.
    private var journalTailCache: [String: (lastSequence: Int, entryCount: Int, fileSize: Int)] = [:]

    public init(directory: URL, key: SymmetricKey) {
        self.directory = directory
        self.key = key
    }

    /// The product's default location, beside the audit and workspace
    /// stores.
    public static func defaultDirectory() -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support
            .appendingPathComponent("Kestrel Surgical", isDirectory: true)
            .appendingPathComponent("cases", isDirectory: true)
    }

    /// A fresh 256-bit key — the app layer generates one, keeps it in
    /// the Keychain, and never writes it to disk.
    public static func generateKey() -> SymmetricKey {
        SymmetricKey(size: .bits256)
    }

    // MARK: Files

    private var manifestURL: URL {
        directory.appendingPathComponent(CaseManifest.filename)
    }

    private var quarantineDirectory: URL {
        directory.appendingPathComponent(Self.quarantineDirectoryName, isDirectory: true)
    }

    private func caseURL(_ id: String) -> URL {
        directory.appendingPathComponent("\(id).\(Self.fileExtension)")
    }

    private func templateURL(_ id: String) -> URL {
        directory.appendingPathComponent("\(id).\(Self.templateExtension)")
    }

    // MARK: Sealing

    /// AES-GCM seal with a magic prefix. The combined representation
    /// (ciphertext + tag) is the file body; the key never leaves memory.
    private func seal(_ data: Data, magic: Data) throws -> Data {
        let sealed = try AES.GCM.seal(data, using: key)
        guard let combined = sealed.combined else {
            throw CaseStoreError.io("AES.GCM produced no combined representation")
        }
        return magic + combined
    }

    private func unseal(_ file: Data, magic: Data) throws -> Data {
        guard file.count > magic.count, file.prefix(magic.count) == magic else {
            throw CaseStoreError.io("bad magic prefix")
        }
        let box = file.suffix(from: magic.count)
        return try AES.GCM.open(.init(combined: Data(box)), using: key)
    }

    private func encodeJSON<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(value)
    }

    private func decodeJSON<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: data)
    }

    // MARK: Inter-process lock (the AuditLogStore lesson, same shape)

    private func withStoreLock<T>(_ body: () throws -> T) throws -> T {
        let files = FileManager.default
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        let lockURL = directory.appendingPathComponent(Self.lockFilename)
        let descriptor = open(lockURL.path, O_RDWR | O_CREAT, 0o644)
        guard descriptor >= 0 else {
            throw CaseStoreError.lockUnavailable(
                underlying: "could not open \(Self.lockFilename)")
        }
        guard flock(descriptor, LOCK_EX) == 0 else {
            let reason = String(cString: strerror(errno))
            close(descriptor)
            throw CaseStoreError.lockUnavailable(underlying: "flock: \(reason)")
        }
        defer {
            flock(descriptor, LOCK_UN)
            close(descriptor)
        }
        return try body()
    }

    // MARK: Loading & recovery

    /// Load the store: read (or rebuild) the manifest, decrypt every
    /// indexable case, quarantine damage, and report. A load never
    /// rewrites a readable manifest and never deletes anything.
    public func load() throws -> [CaseSummary] {
        try withStoreLock {
            try loadUnlocked()
        }
    }

    private func loadUnlocked() throws -> [CaseSummary] {
        journalTailCache.removeAll()  // the disk truth just changed under us
        let files = FileManager.default
        var notes: [String] = []
        var quarantined: [String] = []

        // Torn tmp files from interrupted atomic writes are junk by
        // construction — moved to quarantine (kept, not deleted).
        // Foundation's atomic writer names them "<name>.tmp.<random>",
        // so match the ".tmp" marker anywhere in the name; real store
        // files (UUID.case / UUID.tpl / manifest.json) can never carry it.
        let tmpFiles = (try? files.contentsOfDirectory(atPath: directory.path))?.filter {
            $0.contains(".tmp")
        } ?? []
        for tmp in tmpFiles.sorted() {
            try quarantine(name: tmp)
            quarantined.append(tmp)
            notes.append("Interrupted temporary write '\(tmp)' moved to quarantine.")
        }

        // Manifest: readable → use it (verifying each entry's file);
        // missing, torn, or future-schema → rebuild from the case files,
        // which self-describe once decrypted.
        var manifest: CaseManifest
        let manifestData = try? Data(contentsOf: manifestURL)
        var rebuilt = false
        if let data = manifestData, data.count > 0 {
            do {
                manifest = try decodeJSON(CaseManifest.self, from: data)
            } catch CaseStoreError.unsupportedSchema(let found) {
                throw CaseStoreError.unsupportedSchema(found: found)
            } catch {
                notes.append("The case manifest was damaged (\(error)) — rebuilt from the encrypted case files; no case data lives in the manifest.")
                manifest = try rebuildManifest(quarantiningInto: &quarantined, notes: &notes)
                rebuilt = true
            }
        } else if manifestData != nil {
            // Zero-byte manifest: the classic crash window mid-rename.
            notes.append("The case manifest was empty (a crash mid-write) — rebuilt from the encrypted case files.")
            manifest = try rebuildManifest(quarantiningInto: &quarantined, notes: &notes)
            rebuilt = true
        } else {
            manifest = try rebuildManifest(quarantiningInto: &quarantined, notes: &notes)
            if !manifest.entries.isEmpty {
                notes.append("No manifest was found — rebuilt from the encrypted case files.")
            }
            rebuilt = !manifest.entries.isEmpty
        }

        // Entries whose file vanished: drop the stale index row, report
        // the loss — never pretend the case exists.
        var kept: [CaseManifest.Entry] = []
        var droppedIndexRowIDs: [String] = []
        for entry in manifest.entries {
            if files.fileExists(atPath: caseURL(entry.id).path) {
                kept.append(entry)
            } else {
                droppedIndexRowIDs.append(entry.id)
                notes.append("The manifest named case \(entry.id) but its file is gone — the index row was dropped; nothing else was touched.")
            }
        }
        manifest.entries = kept
        if manifest.currentCaseID != nil,
           !kept.contains(where: { $0.id == manifest.currentCaseID }) {
            manifest.currentCaseID = nil
        }

        // Decrypt everything once so a load reports the whole truth.
        // Two-phase on purpose: if EVERY record fails authentication,
        // this is a wrong-key session — refuse whole (nothing moved,
        // nothing rewritten) before any quarantine reshapes the store.
        // Partial failure is tamper/damage: quarantine the failures and
        // carry the survivors (check-pinned).
        var records: [CaseRecord] = []
        var unauthentic: [String] = []
        var corrupt: [String] = []
        var healedCaseIDs: [String] = []
        for entry in manifest.entries {
            do {
                records.append(try readRecord(id: entry.id))
            } catch CaseStoreError.recordUnauthentic {
                unauthentic.append(entry.id)
            } catch CaseStoreError.recordCorrupt {
                corrupt.append(entry.id)
            }
        }
        if !manifest.entries.isEmpty && unauthentic.count == manifest.entries.count {
            throw CaseStoreError.wrongKey
        }
        var summaries: [CaseSummary] = []
        for record in records {
            summaries.append(record.summary)
            // The manifest's status is a cache; the record is the
            // truth. Disagreement (a torn manifest rewrite) heals to
            // the record and is reported.
            if let index = manifest.entries.firstIndex(where: { $0.id == record.id }),
               manifest.entries[index].status != record.status {
                healedCaseIDs.append(record.id)
                notes.append("Case \(record.id) healed: manifest said \(manifest.entries[index].status.rawValue), the record says \(record.status.rawValue).")
                manifest.entries[index] = .init(id: record.id, status: record.status, updatedAt: record.updatedAt)
            }
        }
        for id in unauthentic + corrupt {
            try quarantine(name: "\(id).\(Self.fileExtension)")
            quarantined.append("\(id).\(Self.fileExtension)")
            notes.append("Case \(id) failed authentication — moved to quarantine, untouched. Every other case is unaffected.")
            manifest.entries.removeAll { $0.id == id }
        }

        lastRecoveryReport = CaseRecoveryReport(
            recoveredEntryCount: summaries.count,
            quarantinedFiles: quarantined.sorted(),
            notes: notes.sorted(),
            manifestRebuilt: rebuilt,
            healedCaseIDs: healedCaseIDs.sorted(),
            droppedIndexRowIDs: droppedIndexRowIDs.sorted())

        if rebuilt || quarantined.isEmpty == false || notes.isEmpty == false {
            // The manifest only ever changes shape on recovery; write it
            // back atomically so the healing sticks.
            try writeManifest(manifest)
        }
        return summaries.sorted { $0.updatedAt > $1.updatedAt }
    }

    /// Rebuild the manifest from the encrypted case files on disk. Each
    /// decryptable file self-describes (id, status, updatedAt); files
    /// that fail to decrypt or decode are quarantined and reported. If
    /// EVERY case file fails, this is a wrong-key session — refuse whole
    /// (nothing moved) rather than reshape an unreadable store.
    private func rebuildManifest(quarantiningInto quarantined: inout [String],
                                 notes: inout [String]) throws -> CaseManifest {
        let files = FileManager.default
        var manifest = CaseManifest()
        // Parenthesized on purpose: `??` binds tighter than the method
        // chain, and an unparenthesized filter would apply only to the
        // fallback — reading every file (journals, the lock, the
        // manifest itself) as a case and quarantining the store's own
        // furniture (caught live by the crash-recovery check).
        let names = ((try? files.contentsOfDirectory(atPath: directory.path)) ?? [])
            .filter { $0.hasSuffix(".\(Self.fileExtension)") }
        var failures: [String] = []
        for name in names.sorted() {
            let id = String(name.dropLast(Self.fileExtension.count + 1))
            do {
                let record = try readRecord(id: id)
                manifest.entries.append(.init(id: record.id, status: record.status, updatedAt: record.updatedAt))
            } catch {
                failures.append(name)
            }
        }
        if !names.isEmpty && failures.count == names.count {
            throw CaseStoreError.wrongKey
        }
        for name in failures {
            try quarantine(name: name)
            quarantined.append(name)
            notes.append("Case file '\(name)' could not be read — moved to quarantine, untouched.")
        }
        manifest.entries.sort { $0.id < $1.id }
        return manifest
    }

    /// Move a damaged or junk file into the quarantine subfolder. Move,
    /// never delete — even garbage is the operator's until they say
    /// otherwise. Name collisions get a suffix.
    private func quarantine(name: String) throws {
        let files = FileManager.default
        try files.createDirectory(at: quarantineDirectory, withIntermediateDirectories: true)
        let source = directory.appendingPathComponent(name)
        var destination = quarantineDirectory.appendingPathComponent(name)
        var suffix = 1
        while files.fileExists(atPath: destination.path) {
            destination = quarantineDirectory.appendingPathComponent("\(name).\(suffix)")
            suffix += 1
        }
        try files.moveItem(at: source, to: destination)
    }

    // MARK: Reading records

    private func readRecord(id: String) throws -> CaseRecord {
        let url = caseURL(id)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw CaseStoreError.notFound(id: id)
        }
        let file: Data
        do {
            file = try Data(contentsOf: url)
        } catch {
            throw CaseStoreError.io("\(error)")
        }
        let plain: Data
        do {
            plain = try unseal(file, magic: Self.caseMagic)
        } catch {
            throw CaseStoreError.recordUnauthentic(id: id, underlying: "\(error)")
        }
        do {
            return try decodeJSON(CaseRecord.self, from: plain)
        } catch {
            throw CaseStoreError.recordCorrupt(id: id, underlying: "\(error)")
        }
    }

    private func writeRecord(_ record: CaseRecord) throws {
        let sealed = try seal(try encodeJSON(record), magic: Self.caseMagic)
        try sealed.write(to: caseURL(record.id), options: .atomic)
    }

    private func readManifestForMutation() throws -> CaseManifest {
        guard FileManager.default.fileExists(atPath: manifestURL.path) else {
            return CaseManifest()
        }
        let data = try Data(contentsOf: manifestURL)
        guard data.count > 0 else { return CaseManifest() }
        return try decodeJSON(CaseManifest.self, from: data)
    }

    private func writeManifest(_ manifest: CaseManifest) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try encodeJSON(manifest)
        try data.write(to: manifestURL, options: .atomic)
    }

    // MARK: Lifecycle

    private func journal(for id: String) -> CaseVersionJournal {
        CaseVersionJournal(directory: directory, caseID: id, key: key)
    }

    /// Create a draft case and its timeline's first version (sequence
    /// 1, why .created). Returns the stored record (id assigned).
    @discardableResult
    public func createCase(title: String, dictation: String) throws -> CaseRecord {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CaseStoreError.io("a case needs a title")
        }
        return try withStoreLock {
            var manifest = try readManifestForMutation()
            var record = CaseRecord(title: title, dictation: dictation)
            let journal = journal(for: record.id)
            try journal.append(CaseVersion(
                sequence: 1, savedAt: record.createdAt, why: .created,
                dictation: dictation, approvedCodeRenderings: []))
            record.appliedSequence = 1
            try writeRecord(record)
            manifest.entries.removeAll { $0.id == record.id }
            manifest.entries.append(.init(id: record.id, status: record.status, updatedAt: record.updatedAt))
            try writeManifest(manifest)
            return record
        }
    }

    /// The one draft-mutation path: freeze check, journal append, record
    /// rewrite, manifest touch. Ordering is the crash contract: the
    /// journal entry lands BEFORE the record points at it — a crash
    /// between the two leaves the journal ahead, which recovery resolves
    /// by the sequence rule (never ambiguity).
    ///
    /// Cost contract (wave-1 review): the per-change path runs a
    /// framing-only scan (no decryption), appends, rewrites the record,
    /// and bounds the journal by compacting when it exceeds capacity —
    /// autosaves included, not just manual saves. A full authenticated
    /// journal read happens once per case per store instance, and again
    /// only when the scan betrays a torn tail or a foreign writer.
    private func mutateDraft(id: String, title: String?, dictation: String,
                             approvedCodeRenderings: [String], why: CaseVersionWhy,
                             lateralityConfirmation: LateralityConfirmation? = nil,
                             now: Date = Date()) throws -> CaseRecord {
        var record = try readRecord(id: id)
        guard record.status == .draft else {
            throw CaseStoreError.refusesEditOfFrozenCase(id: id, status: record.status)
        }
        let nextTitle = title ?? record.title
        // The unchanged check: an autosave that changes nothing appends
        // nothing (open-bind loops and re-renders never spam the
        // timeline).
        if why == .autosave,
           nextTitle == record.title,
           dictation == record.dictation,
           approvedCodeRenderings == record.approvedCodeRenderings,
           lateralityConfirmation == record.lateralityConfirmation {
            return record
        }
        let journal = journal(for: id)
        let size = journal.byteSize ?? -1
        if journalTailCache[id]?.fileSize != size {
            // First touch this instance, a torn tail (a kill -9-mid-append
            // leftover, discarded below so future entries do not land
            // behind junk), or a foreign writer's append: one full
            // authenticated read re-proves the tail, then the O(1) size
            // check holds it until the file changes again.
            let report = try journal.read()
            if report.tornTail {
                try journal.discardTornTail(from: report)
            }
            journalTailCache[id] = (report.entries.last?.sequence ?? 0,
                                    report.entries.count,
                                    journal.byteSize ?? 0)
        }
        let tail = journalTailCache[id]!
        let sequence = max(record.appliedSequence, tail.lastSequence) + 1
        try journal.append(CaseVersion(
            sequence: sequence, savedAt: now, why: why,
            dictation: dictation, approvedCodeRenderings: approvedCodeRenderings))
        record.title = nextTitle
        record.dictation = dictation
        record.approvedCodeRenderings = approvedCodeRenderings
        record.lateralityConfirmation = lateralityConfirmation
        record.updatedAt = now
        record.appliedSequence = sequence
        try writeRecord(record)
        // Bounded continuously, amortized: when the journal passes the
        // hard bound, compact down to the FLOOR — the next compaction
        // is then (capacity - floor) appends away, so the steady-state
        // per-keystroke cost stays O(1) with an occasional bounded
        // rewrite, and an autosave-heavy session never grows unbounded.
        var entryCount = tail.entryCount + 1
        if entryCount > CaseVersionJournal.capacity {
            try journal.compact(keeping: CaseVersionJournal.compactionFloor)
            entryCount = CaseVersionJournal.compactionFloor
        }
        journalTailCache[id] = (sequence, entryCount, journal.byteSize ?? 0)
        var manifest = try readManifestForMutation()
        manifest.entries.removeAll { $0.id == id }
        manifest.entries.append(.init(id: record.id, status: record.status, updatedAt: record.updatedAt))
        try writeManifest(manifest)
        return record
    }

    /// Save a draft's content (⌘S — the surgeon asked). Refuses for
    /// signed or archived cases — the surgeon's signature froze them.
    public func saveDraft(id: String, title: String? = nil, dictation: String,
                          approvedCodeRenderings: [String] = [],
                          lateralityConfirmation: LateralityConfirmation? = nil) throws {
        try withStoreLock {
            _ = try mutateDraft(id: id, title: title, dictation: dictation,
                                approvedCodeRenderings: approvedCodeRenderings,
                                why: .manual,
                                lateralityConfirmation: lateralityConfirmation)
        }
    }

    /// Autosave a draft (the surgeon did not ask): append the change the
    /// moment the UI showed it — fsync'd before returning. This is the
    /// kill -9 guarantee: nothing acknowledged on screen is ever only
    /// in memory. No-ops (nothing changed) append nothing and do not
    /// compact.
    @discardableResult
    public func autosaveDraft(id: String, dictation: String,
                              approvedCodeRenderings: [String] = [],
                              lateralityConfirmation: LateralityConfirmation? = nil) throws -> CaseRecord {
        try withStoreLock {
            try mutateDraft(id: id, title: nil, dictation: dictation,
                            approvedCodeRenderings: approvedCodeRenderings,
                            why: .autosave,
                            lateralityConfirmation: lateralityConfirmation)
        }
    }

    /// Sign a case. The deterministic core must be willing to build the
    /// note from the dictation (refusals forward verbatim); the surgeon
    /// must be named; the mission-3.3 interlocks must pass — the
    /// never-events walkthrough complete, the bilateral confirmation
    /// present and matched when the case implies bilateral, the implant
    /// fields sane (each refusal forwards verbatim); the signed record
    /// freezes behind a SHA-256 content hash of dictation + note +
    /// approved codes.
    @discardableResult
    public func sign(id: String, surgeon: String, renderedNote: String? = nil,
                     walkthrough: InterlockWalkthrough = InterlockWalkthrough(),
                     now: Date = Date()) throws -> CaseRecord {
        let name = surgeon.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            throw CaseStoreError.refusesToSignWithoutSurgeon(id: id)
        }
        return try withStoreLock {
            var record = try readRecord(id: id)
            guard record.status == .draft else {
                throw CaseStoreError.illegalTransition(id: id, from: record.status, to: .signed)
            }
            let parse = ScribeEngine.begin(dictation: record.dictation)
            var fallback: String?
            switch ScribeEngine.note(from: parse) {
            case .success(let built):
                // The deterministic core is WILLING — the sign
                // precondition holds. The frozen rendering is the one
                // the surgeon reviewed (wave-2 review, F4): accepted
                // augmentation values included, exactly what the
                // review surface showed, the export seams carry, and
                // the clipboard copies. nil keeps today's bytes.
                fallback = built.renderedPlainText()
            case .failure(let refusal):
                throw CaseStoreError.refusesToSign(id: id, reason: refusal)
            }
            // Mission 3.3 — the safety interlocks. The gate composes the
            // same parse the willingness ruling just used; every refusal
            // is a named sentence, forwarded verbatim. Interlocks inform
            // the signature, never bypass it: passing them still demands
            // the named surgeon above and freezes the walkthrough below.
            let interlockRefusals = SafetyInterlocks.signingRefusals(
                parse: parse,
                approvedCodeRenderings: record.approvedCodeRenderings,
                walkthrough: walkthrough)
            guard interlockRefusals.isEmpty else {
                throw CaseStoreError.refusesToSign(id: id, reason: interlockRefusals.joined(separator: "\n"))
            }
            // Wave-2 review (F4): the frozen rendering is the reviewed
            // one; nil keeps the deterministic bytes.
            let rendered = renderedNote ?? fallback ?? ""
            let hash = Self.contentHash(dictation: record.dictation,
                                        note: rendered,
                                        approvedCodeRenderings: record.approvedCodeRenderings)
            // The timeline records the freeze point: one .sign version
            // carrying exactly what was signed.
            let journal = journal(for: id)
            let journalReport = try journal.read()
            let lastSequence = journalReport.entries.last?.sequence ?? 0
            let sequence = max(record.appliedSequence, lastSequence) + 1
            try journal.append(CaseVersion(
                sequence: sequence, savedAt: now, why: .sign,
                dictation: record.dictation,
                approvedCodeRenderings: record.approvedCodeRenderings))
            record.status = .signed
            record.signedBy = name
            record.signedAt = now
            record.signedNote = rendered
            record.contentHash = hash
            record.signedWalkthrough = walkthrough
            record.updatedAt = now
            record.appliedSequence = sequence
            try writeRecord(record)
            var manifest = try readManifestForMutation()
            manifest.entries.removeAll { $0.id == id }
            manifest.entries.append(.init(id: record.id, status: record.status, updatedAt: record.updatedAt))
            try writeManifest(manifest)
            return record
        }
    }

    /// Archive a signed case. Drafts must be signed first — the
    /// lifecycle is one way.
    @discardableResult
    public func archive(id: String, now: Date = Date()) throws -> CaseRecord {
        try withStoreLock {
            var record = try readRecord(id: id)
            guard record.status == .signed else {
                throw CaseStoreError.illegalTransition(id: id, from: record.status, to: .archived)
            }
            record.status = .archived
            record.updatedAt = now
            try writeRecord(record)
            var manifest = try readManifestForMutation()
            manifest.entries.removeAll { $0.id == id }
            manifest.entries.append(.init(id: record.id, status: record.status, updatedAt: record.updatedAt))
            try writeManifest(manifest)
            return record
        }
    }

    /// One case, decrypted, for the view surface.
    public func view(id: String) throws -> CaseRecord {
        try withStoreLock { try readRecord(id: id) }
    }
    /// Mission 3.3 — the interlock state of a case, derived exactly as
    /// signing will derive it (the record's dictation, approved
    /// renderings, and coding-step confirmation): the never-events
    /// checklist the sign sheet walks, whether bilateral is implied,
    /// the documented side, and the recorded confirmation with its
    /// current finding. Read-only; the gate at `sign` is the authority.
    public func signingPreview(id: String) throws -> SigningPreview {
        try withStoreLock {
            let record = try readRecord(id: id)
            let parse = ScribeEngine.begin(dictation: record.dictation)
            return SafetyInterlocks.signingPreview(
                parse: parse,
                codeRenderings: record.approvedCodeRenderings,
                confirmation: record.lateralityConfirmation)
        }
    }

    /// SHA-256 over the signed content, hex-formatted. Field order and
    /// separators are part of the contract (check-pinned).
    public static func contentHash(dictation: String, note: String,
                                    approvedCodeRenderings: [String]) -> String {
        let joined = approvedCodeRenderings.sorted().joined(separator: ",")
        let data = Data("dictation:\(dictation)\nnote:\(note)\ncodes:\(joined)".utf8)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Draft safety (mission 1.3)

    /// What a draft recovery learned.
    public struct DraftRecovery: Sendable, Equatable {
        /// The case, replayed to the newest complete journal entry.
        public let record: CaseRecord
        /// Journal entries newer than the record had applied (a crash
        /// between append and record-rewrite leaves them; they are the
        /// recovered work).
        public let replayedEntries: Int
        /// A torn trailing journal record was dropped (the crash window
        /// itself — reported, never hidden).
        public let tornTailDropped: Bool
        /// Journal entries that exist but will not authenticate (their
        /// file ordinals).
        public let damagedEntryOrdinals: [Int]
    }

    /// Recover a case's current state after any crash: read the record,
    /// read the journal, and apply the sequence rule — the newest
    /// COMPLETE journal entry wins when its sequence exceeds the
    /// record's appliedSequence. The recovery rewrites the record to
    /// the recovered point (so it happens exactly once) and reports
    /// everything it found. Never a guess: a torn tail is dropped, not
    /// half-read; damaged entries are skipped, not patched.
    public func recoverDraft(id: String) throws -> DraftRecovery {
        try withStoreLock {
            var record = try readRecord(id: id)
            let journal = journal(for: id)
            journalTailCache[id] = nil  // recovery re-proves this tail
            let report = try journal.read()
            // The crash window's fragment goes first — the recovered
            // stream must continue cleanly for the next writer.
            if report.tornTail {
                try journal.discardTornTail(from: report)
            }
            let last = report.entries.last
            let originalApplied = record.appliedSequence
            var replayed = 0
            if let last, last.sequence > originalApplied {
                // The journal is ahead: the append landed but the record
                // rewrite did not. For a DRAFT the snapshot's content is
                // the recovered work. For a .sign entry the record is
                // still the pre-sign draft — the sign never completed,
                // so the case honestly remains a draft carrying the
                // latest content; the surgeon signs again.
                if record.status == .draft {
                    record.dictation = last.dictation
                    record.approvedCodeRenderings = last.approvedCodeRenderings
                }
                record.updatedAt = last.savedAt
                record.appliedSequence = last.sequence
                replayed = report.entries.filter { $0.sequence > originalApplied }.count
                try writeRecord(record)
            }
            return DraftRecovery(
                record: record,
                replayedEntries: replayed,
                tornTailDropped: report.tornTail,
                damagedEntryOrdinals: report.damagedEntries)
        }
    }

    /// The version timeline's metadata (sequence, moment, why, size —
    /// no content), oldest first.
    public func versions(id: String) throws -> [CaseVersionSummary] {
        try withStoreLock {
            let report = try journal(for: id).read()
            return report.entries.map(\.summary)
        }
    }

    /// One version's full snapshot, decrypted.
    public func readVersion(id: String, sequence: Int) throws -> CaseVersion {
        try withStoreLock {
            let report = try journal(for: id).read()
            guard let version = report.entries.first(where: { $0.sequence == sequence }) else {
                throw CaseStoreError.notFound(id: "\(id)#\(sequence)")
            }
            return version
        }
    }

    /// Restore an older version's content. Drafts only (frozen cases
    /// refuse); the restore APPENDS a .restore version — the timeline
    /// never loses what was replaced, so restoring is undoable by
    /// restoring back.
    @discardableResult
    public func restoreVersion(id: String, sequence: Int, now: Date = Date()) throws -> CaseRecord {
        try withStoreLock {
            let version = try readVersionUnlocked(id: id, sequence: sequence)
            return try mutateDraft(id: id, title: nil,
                                   dictation: version.dictation,
                                   approvedCodeRenderings: version.approvedCodeRenderings,
                                   why: .restore, now: now)
        }
    }

    private func readVersionUnlocked(id: String, sequence: Int) throws -> CaseVersion {
        let report = try journal(for: id).read()
        guard let version = report.entries.first(where: { $0.sequence == sequence }) else {
            throw CaseStoreError.notFound(id: "\(id)#\(sequence)")
        }
        return version
    }

    // MARK: Session

    /// The case the working session has open (an id — no PHI), or nil.
    public func currentCaseID() throws -> String? {
        try withStoreLock { try readManifestForMutation().currentCaseID }
    }

    /// Point the session at a case; persisted atomically. A missing case
    /// refuses.
    public func setCurrentCase(_ id: String?) throws {
        try withStoreLock {
            var manifest = try readManifestForMutation()
            if let id {
                guard manifest.entries.contains(where: { $0.id == id }) || FileManager.default.fileExists(atPath: caseURL(id).path) else {
                    throw CaseStoreError.notFound(id: id)
                }
            }
            manifest.currentCaseID = id
            try writeManifest(manifest)
        }
    }

    // MARK: Search

    /// Search titles, dictations, and signed notes by decrypting in
    /// memory. Nothing plaintext is written — there is no index file,
    /// ever (the gate byte-compares the directory to prove it). Empty
    /// query lists everything. Search runs through the SAME recovery
    /// pipeline as load() (manifest rebuild, quarantine, healing,
    /// reporting), so one damaged case file can never blank or refuse
    /// the list — the damage is quarantined and reported, the survivors
    /// list.
    public func search(_ query: String) throws -> [CaseSummary] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return try withStoreLock {
            let summaries = try loadUnlocked()
            guard !needle.isEmpty else { return summaries }
            var hits: [CaseSummary] = []
            for summary in summaries {
                let record = try readRecord(id: summary.id)
                let haystack = [record.title, record.dictation, record.signedNote ?? ""]
                    .joined(separator: "\n").lowercased()
                if haystack.contains(needle) {
                    hits.append(summary)
                }
            }
            return hits.sorted { $0.updatedAt > $1.updatedAt }
        }
    }

    // MARK: Templates

    /// Built-in templates plus the practice's own (decrypted from the
    /// store). Built-ins list first, in catalog order.
    public func listTemplates() throws -> [CaseTemplate] {
        try withStoreLock {
            var custom: [CaseTemplate] = []
            let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
            for name in names.sorted() where name.hasSuffix(".\(Self.templateExtension)") {
                let id = String(name.dropLast(Self.templateExtension.count + 1))
                let file = try Data(contentsOf: templateURL(id))
                let plain: Data
                do {
                    plain = try unseal(file, magic: Self.templateMagic)
                } catch {
                    try quarantine(name: name)
                    continue
                }
                if let template = try? decodeJSON(CaseTemplate.self, from: plain) {
                    custom.append(template)
                }
            }
            return BuiltinCaseTemplates.all + custom.sorted { $0.name < $1.name }
        }
    }

    /// Save a practice template (encrypted like a case — a template can
    /// say anything). Built-in ids refuse.
    @discardableResult
    public func saveTemplate(name: String, skeleton: String, id: String = UUID().uuidString,
                             ownerID: String? = nil, visibility: TemplateVisibility? = nil) throws -> CaseTemplate {
        guard !BuiltinCaseTemplates.all.contains(where: { $0.id == id }) else {
            throw CaseStoreError.refusesBuiltInTemplateMutation(id: id)
        }
        // Mission 4.1: governance fields ride the seal (nil/nil is the
        // pre-governance shape — today's bytes for every existing caller).
        let template = CaseTemplate(id: id, name: name, skeleton: skeleton, isBuiltIn: false,
                                    ownerID: ownerID, visibility: visibility)
        return try withStoreLock {
            let sealed = try seal(try encodeJSON(template), magic: Self.templateMagic)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try sealed.write(to: templateURL(id), options: .atomic)
            return template
        }
    }

    /// Delete a practice template. Built-ins refuse.
    public func deleteTemplate(id: String) throws {
        guard !BuiltinCaseTemplates.all.contains(where: { $0.id == id }) else {
            throw CaseStoreError.refusesBuiltInTemplateMutation(id: id)
        }
        try withStoreLock {
            let url = templateURL(id)
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw CaseStoreError.notFound(id: id)
            }
            try FileManager.default.removeItem(at: url)
        }
    }

    // MARK: Data-lifecycle facts (mission 4.4)

    /// The manifest's rows, read under the store lock — the plaintext
    /// facts (id, status, updatedAt) the retention policy computes
    /// expiry from. Retention never decrypts a case to decide its
    /// fate: the manifest is the index of record, and this is it,
    /// verbatim. Internal — the data-lifecycle module is the only
    /// consumer, and it holds no key.
    func manifestFacts() throws -> [CaseManifest.Entry] {
        try withStoreLock { try readManifestForMutation().entries }
    }

    /// The files backing one case — the sealed record plus its version
    /// journal — as names relative to the store directory: the wipe set
    /// for data-lifecycle case deletion. Internal so the lifecycle
    /// wipes exactly the files the store itself names (one naming
    /// truth; the extensions never drift).
    static func dataFileNames(caseID: String) -> [String] {
        ["\(caseID).\(fileExtension)", CaseVersionJournal.filename(caseID: caseID)]
    }
}

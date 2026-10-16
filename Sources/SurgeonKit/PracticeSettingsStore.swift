// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import CryptoKit
import Foundation

// Mission 4.1 — practice settings. The practice's operational identity
// lives here: the profile (practice name and contact) and the surgeon
// roster, built to the case store's discipline:
//
// - **Encrypted at rest.** The profile and every roster entry live only
//   inside AES-GCM sealed boxes with this store's own magic prefix.
//   The roster is operational data, not patient data — but a surgeon's
//   name is still a person's name, so it is sealed anyway (defense in
//   depth). The key never touches the store directory; the app layer
//   keeps it in the macOS Keychain, checks inject their own.
// - **No-PHI keys.** Roster file names are random UUIDs — never the
//   surgeon's name, never free text; the profile sits at one fixed,
//   name-free path. There is no manifest: the files are the store.
// - **The roster feeds de-identification.** `knownNames()` is the
//   roster's one duty toward the deterministic core: the names it
//   returns are passed to `DeIdentifier.knownNames`, so a rostered
//   surgeon's name is scrubbed from teaching copy. The roster only
//   WIDENS de-ID coverage — never less scrubbing, only more.
// - **Refuse, don't guess.** A wrong key refuses whole and touches
//   nothing; a damaged file is quarantined (kept, never deleted) while
//   survivors load; a blank or duplicate roster name refuses with a
//   sentence — recognition must never have to guess between two
//   owners of one name.
//
// Local-only (ADR-003): no network construct exists in this file —
// the store is files, a key, and a lock.

// MARK: - Roles

/// The practice's role vocabulary: an admin manages the practice's
/// shared operational data; a surgeon practices. Mission 4.2's admin
/// console gate consumes exactly this vocabulary — one definition,
/// one truth.
public enum PracticeRole: String, Codable, Sendable, CaseIterable, Hashable {
    case admin
    case surgeon
}

// MARK: - Records

/// One rostered surgeon: a stable id, the name de-identification
/// scrubs by, and the practice role. Practice data, not patient
/// data — sealed anyway.
public struct SurgeonEntry: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public var name: String
    public var role: PracticeRole

    public init(id: String = UUID().uuidString, name: String, role: PracticeRole) {
        self.id = id
        self.name = name
        self.role = role
    }
}

/// The practice profile: practice name and a contact line. Plaintext
/// operational data with no PHI in it — sealed anyway, because the
/// store's discipline is one rule, not a per-field judgment.
public struct PracticeProfile: Codable, Sendable, Equatable {
    public var name: String
    public var contact: String

    public init(name: String, contact: String) {
        self.name = name
        self.contact = contact
    }
}

// MARK: - Errors

/// Every refusal the practice settings store answers with, as the
/// sentence the pane and the checks read verbatim — never an error
/// code.
public enum PracticeSettingsError: Error, CustomStringConvertible, Equatable {
    /// A surgeon name was blank or only whitespace.
    case blankSurgeonName
    /// Another roster entry already owns the name — recognition and
    /// de-identification must never have to guess between two owners.
    case duplicateSurgeonName(name: String)
    /// The id names no roster entry.
    case notFound(id: String)
    /// The store's key does not decrypt its own files.
    case keyMismatch(underlying: String)
    /// A sealed file could not be decoded once opened.
    case damaged(file: String, underlying: String)
    /// The advisory lock could not be taken.
    case lockUnavailable(underlying: String)
    /// Filesystem failure.
    case io(String)
    /// A template write refused by role governance.
    case refusesTemplateGovernance(sentence: String)

    public var description: String {
        switch self {
        case .blankSurgeonName:
            return "A roster entry needs a name — a blank line scrubs nothing. The write was refused; nothing was changed."
        case .duplicateSurgeonName(let name):
            return "'\(name)' is already on the roster. Two entries sharing a name would make the roster feed to de-identification guess between them; the write was refused and nothing was changed."
        case .notFound(let id):
            return "No roster entry with id '\(id)' exists. Nothing was changed."
        case .keyMismatch(let underlying):
            return "The practice settings store cannot decrypt its files — the encryption key does not match this store (\(underlying)). Nothing was moved, quarantined, or rewritten; the store refuses rather than reshape what it cannot read."
        case .damaged(let file, let underlying):
            return "'\(file)' could not be decoded as practice settings (\(underlying)). The file was moved to quarantine — nothing is deleted — and the surviving entries loaded."
        case .lockUnavailable(let underlying):
            return "The practice settings store could not take its lock (\(underlying)). Another Kestrel window may be mid-write; nothing was changed."
        case .io(let sentence):
            return sentence
        case .refusesTemplateGovernance(let sentence):
            return sentence
        }
    }
}

// MARK: - Template governance

/// Who may see a practice template beyond its owner. Built-ins are
/// the product's and carry no governance state; legacy practice
/// templates (saved before mission 4.1) decode with nil fields and
/// count as shared.
public enum TemplateVisibility: String, Codable, Sendable, CaseIterable, Hashable {
    case shared
    case `private`
}

/// Practice template edit permissions, derived from roles: an ADMIN
/// edits the practice's shared templates; a SURGEON uses them and
/// edits only their own. Pure derivation — the store's enforcing
/// overloads and mission 4.2's console gate both answer to this one
/// definition.
public enum PracticeTemplateGovernance {
    /// True when `actor` may edit or delete `template`. Built-ins are
    /// never editable by anyone (the case store refuses them with its
    /// own sentence before governance is ever consulted).
    public static func canEdit(template: CaseTemplate, actor: SurgeonEntry) -> Bool {
        guard !template.isBuiltIn else { return false }
        switch actor.role {
        case .admin:
            return true
        case .surgeon:
            return template.ownerID == actor.id
        }
    }

    /// The refusal sentence for an actor standing before a template
    /// that is not theirs to edit.
    public static func refusalSentence(template: CaseTemplate, actor: SurgeonEntry) -> String {
        "Template '\(template.name)' is shared practice material — surgeons use shared templates and edit only their own; an admin edits the practice's shared templates. The write was refused on behalf of '\(actor.name)'; nothing was changed."
    }
}

// MARK: - The store

/// The encrypted local practice-settings store: one directory, one
/// key, one advisory lock; the profile sealed at one fixed path, one
/// sealed file per roster entry named by a random UUID. All mutations
/// take the lock and write atomically. Not Sendable by design: the
/// app drives it from the main actor and checks drive it
/// single-threaded, exactly like the case and procedure stores.
public final class PracticeSettingsStore {
    /// Magic prefix of a sealed practice-settings file (version-tagged).
    private static let magic = Data("KSPRA01".utf8)
    private static let lockFilename = "practice-settings.lock"
    private static let quarantineDirectoryName = "quarantine"
    /// Roster entry files: `<uuid>.srg` — UUID keys, never names.
    private static let fileExtension = "srg"
    /// The profile's one fixed path — a constant, so it carries no PHI.
    private static let profileFilename = "profile.prac"

    public let directory: URL
    private let key: SymmetricKey

    /// The most recent load's quarantine findings (empty until a load
    /// runs and finds damage).
    public private(set) var lastRecoveryNotes: [String] = []

    public init(directory: URL, key: SymmetricKey) {
        self.directory = directory
        self.key = key
    }

    /// The product's default location, beside the case and procedure
    /// stores.
    public static func defaultDirectory() -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support
            .appendingPathComponent("Kestrel Surgical", isDirectory: true)
            .appendingPathComponent("practice-settings", isDirectory: true)
    }

    /// A fresh 256-bit key — the app layer generates one, keeps it in
    /// the Keychain, and never writes it to disk.
    public static func generateKey() -> SymmetricKey {
        SymmetricKey(size: .bits256)
    }

    // MARK: Files

    private var quarantineDirectory: URL {
        directory.appendingPathComponent(Self.quarantineDirectoryName, isDirectory: true)
    }

    private var profileURL: URL {
        directory.appendingPathComponent(Self.profileFilename)
    }

    private func entryURL(_ id: String) -> URL {
        directory.appendingPathComponent("\(id).\(Self.fileExtension)")
    }

    // MARK: Sealing (the case store's shape)

    private func seal(_ data: Data) throws -> Data {
        let sealed = try AES.GCM.seal(data, using: key)
        guard let combined = sealed.combined else {
            throw PracticeSettingsError.io("AES.GCM produced no combined representation")
        }
        return Self.magic + combined
    }

    private func unseal(_ file: Data) throws -> Data {
        guard file.count > Self.magic.count, file.prefix(Self.magic.count) == Self.magic else {
            throw PracticeSettingsError.io("bad magic prefix")
        }
        let box = file.suffix(from: Self.magic.count)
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
            throw PracticeSettingsError.lockUnavailable(
                underlying: "could not open \(Self.lockFilename)")
        }
        guard flock(descriptor, LOCK_EX) == 0 else {
            let reason = String(cString: strerror(errno))
            close(descriptor)
            throw PracticeSettingsError.lockUnavailable(underlying: "flock: \(reason)")
        }
        defer {
            flock(descriptor, LOCK_UN)
            close(descriptor)
        }
        return try body()
    }

    // MARK: Profile

    /// The practice profile, or nil when none was ever saved. A file
    /// that will not open or decode refuses with `damaged` —
    /// reported, never guessed around.
    public func loadProfile() throws -> PracticeProfile? {
        try withStoreLock {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
            guard names.contains(Self.profileFilename) else { return nil }
            let file = try Data(contentsOf: profileURL)
            let plain: Data
            do {
                plain = try unseal(file)
            } catch {
                throw PracticeSettingsError.damaged(
                    file: Self.profileFilename, underlying: "\(error)")
            }
            do {
                return try decodeJSON(PracticeProfile.self, from: plain)
            } catch {
                throw PracticeSettingsError.damaged(
                    file: Self.profileFilename, underlying: "\(error)")
            }
        }
    }

    /// Save the practice profile (sealed, atomic). The old file is
    /// simply replaced — the profile is one operational record, not a
    /// history.
    public func saveProfile(_ profile: PracticeProfile) throws {
        try withStoreLock {
            let sealed = try seal(try encodeJSON(profile))
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try sealed.write(to: profileURL, options: .atomic)
        }
    }

    // MARK: Roster

    /// Every rostered surgeon, name-sorted for a stable, checkable
    /// order. Two-phase on purpose, the case store's rule: if EVERY
    /// roster file fails authentication, this is a wrong-key session —
    /// refuse whole (nothing moved, nothing rewritten) before any
    /// quarantine reshapes the store. Partial failure is tamper or
    /// damage: the failures are quarantined (moved, never deleted)
    /// with notes in `lastRecoveryNotes`, and the survivors load —
    /// one bad file can never blank the roster.
    public func loadRoster() throws -> [SurgeonEntry] {
        try withStoreLock {
            var notes: [String] = []
            var entries: [SurgeonEntry] = []
            var unauthentic: [String] = []
            var damagedFiles: [String] = []
            let allNames = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
            let rosterNames = allNames.filter { $0.hasSuffix(".\(Self.fileExtension)") }.sorted()
            for name in rosterNames {
                do {
                    let file = try Data(contentsOf: directory.appendingPathComponent(name))
                    let plain = try unseal(file)
                    entries.append(try decodeJSON(SurgeonEntry.self, from: plain))
                } catch let cryptoError as CryptoKitError {
                    // Authentication failure: wrong key or tampered
                    // bytes — the two-phase count decides below.
                    _ = cryptoError
                    unauthentic.append(name)
                } catch {
                    damagedFiles.append(name)
                }
            }
            if !rosterNames.isEmpty && unauthentic.count == rosterNames.count {
                throw PracticeSettingsError.keyMismatch(
                    underlying: "every roster file failed authentication")
            }
            for name in unauthentic + damagedFiles {
                try quarantine(name: name)
                notes.append(PracticeSettingsError.damaged(
                    file: name, underlying: "failed authentication or would not decode").description)
            }
            lastRecoveryNotes = notes
            return entries.sorted { $0.name < $1.name }
        }
    }

    /// The roster's one duty toward the deterministic core: the names
    /// `DeIdentifier.knownNames` scrubs by. Adding a surgeon WIDENS
    /// de-ID coverage; removing one never widens anything the rules
    /// already own.
    public func knownNames() throws -> Set<String> {
        Set(try loadRoster().map(\.name))
    }

    /// Add a surgeon to the roster. Refuses blank names and duplicates
    /// (case-insensitive on the trimmed name); nothing is written on
    /// refusal.
    @discardableResult
    public func addSurgeon(name: String, role: PracticeRole) throws -> SurgeonEntry {
        try withStoreLock {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            try validateName(trimmed, excludingID: nil)
            let entry = SurgeonEntry(id: UUID().uuidString, name: trimmed, role: role)
            try write(entry)
            return entry
        }
    }

    /// Update one roster entry's name and role. Refuses unknown ids,
    /// blank names, and a name another entry already owns; nothing is
    /// written on refusal.
    @discardableResult
    public func updateSurgeon(id: String, name: String, role: PracticeRole) throws -> SurgeonEntry {
        try withStoreLock {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard FileManager.default.fileExists(atPath: entryURL(id).path) else {
                throw PracticeSettingsError.notFound(id: id)
            }
            try validateName(trimmed, excludingID: id)
            let entry = SurgeonEntry(id: id, name: trimmed, role: role)
            try write(entry)
            return entry
        }
    }

    /// Remove one roster entry. Refuses unknown ids; the sealed file
    /// is removed and nothing else is touched.
    public func removeSurgeon(id: String) throws {
        try withStoreLock {
            let url = entryURL(id)
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw PracticeSettingsError.notFound(id: id)
            }
            try FileManager.default.removeItem(at: url)
        }
    }

    // MARK: Internals

    /// One name, one owner: the trimmed name must be non-blank and
    /// must not belong to another entry (case-insensitive — the
    /// de-ID feed matches case-insensitively, so the roster cannot
    /// hold two spellings of one person).
    private func validateName(_ trimmed: String, excludingID: String?) throws {
        guard !trimmed.isEmpty else {
            throw PracticeSettingsError.blankSurgeonName
        }
        let others = (try? allEntriesUnlocked()) ?? []
        for other in others where other.id != excludingID {
            if other.name.lowercased() == trimmed.lowercased() {
                throw PracticeSettingsError.duplicateSurgeonName(name: trimmed)
            }
        }
    }

    /// Read every entry WITHOUT taking the lock (callers already hold
    /// it). Damaged files are skipped here — validation only needs
    /// the readable truth; loadRoster reports damage.
    private func allEntriesUnlocked() throws -> [SurgeonEntry] {
        var entries: [SurgeonEntry] = []
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in names.sorted() where name.hasSuffix(".\(Self.fileExtension)") {
            guard let file = try? Data(contentsOf: directory.appendingPathComponent(name)),
                  let plain = try? unseal(file),
                  let entry = try? decodeJSON(SurgeonEntry.self, from: plain) else { continue }
            entries.append(entry)
        }
        return entries
    }

    /// Move a damaged file into the quarantine directory — reported,
    /// never deleted, never rewritten.
    private func quarantine(name: String) throws {
        let files = FileManager.default
        try files.createDirectory(at: quarantineDirectory, withIntermediateDirectories: true)
        let from = directory.appendingPathComponent(name)
        let to = quarantineDirectory.appendingPathComponent(name)
        if files.fileExists(atPath: to.path) {
            try files.removeItem(at: to)
        }
        try files.moveItem(at: from, to: to)
    }

    /// Seal and write one roster entry atomically.
    private func write(_ entry: SurgeonEntry) throws {
        let sealed = try seal(try encodeJSON(entry))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try sealed.write(to: entryURL(entry.id), options: .atomic)
    }
}

// MARK: - Governance-enforcing template writes

extension CaseStore {

    /// Save a practice template as `actor`, governance enforced: an
    /// admin may write any practice template; a surgeon may write a
    /// NEW template (it becomes theirs, private by default) or edit
    /// one they already own. Editing a template the actor does not
    /// own refuses with the governance sentence — nothing is written.
    /// Built-ins refuse exactly as the ungoverned path does.
    @discardableResult
    public func saveTemplate(name: String, skeleton: String, id: String = UUID().uuidString,
                             ownerID: String? = nil, visibility: TemplateVisibility? = nil,
                             as actor: SurgeonEntry) throws -> CaseTemplate {
        if let existing = try listTemplates().first(where: { $0.id == id && !$0.isBuiltIn }) {
            guard PracticeTemplateGovernance.canEdit(template: existing, actor: actor) else {
                throw PracticeSettingsError.refusesTemplateGovernance(
                    sentence: PracticeTemplateGovernance.refusalSentence(
                        template: existing, actor: actor))
            }
            // Ownership and visibility persist through an edit unless
            // the caller says otherwise.
            return try saveTemplate(name: name, skeleton: skeleton, id: id,
                                    ownerID: ownerID ?? existing.ownerID,
                                    visibility: visibility ?? existing.visibility)
        }
        // A new template belongs to its author; admins' defaults are
        // the practice's shared material, surgeons' their own.
        return try saveTemplate(name: name, skeleton: skeleton, id: id,
                                ownerID: ownerID ?? actor.id,
                                visibility: visibility ?? (actor.role == .admin ? .shared : .private))
    }

    /// Delete a practice template as `actor`, governance enforced the
    /// same way. Built-ins refuse; an unknown id refuses; a template
    /// the actor does not own refuses with the governance sentence.
    public func deleteTemplate(id: String, as actor: SurgeonEntry) throws {
        guard let existing = try listTemplates().first(where: { $0.id == id }) else {
            throw CaseStoreError.notFound(id: id)
        }
        guard !existing.isBuiltIn else {
            // The product's templates refuse with their own sentence,
            // before governance is ever consulted.
            throw CaseStoreError.refusesBuiltInTemplateMutation(id: id)
        }
        guard PracticeTemplateGovernance.canEdit(template: existing, actor: actor) else {
            throw PracticeSettingsError.refusesTemplateGovernance(
                sentence: PracticeTemplateGovernance.refusalSentence(
                    template: existing, actor: actor))
        }
        try deleteTemplate(id: id)
    }
}

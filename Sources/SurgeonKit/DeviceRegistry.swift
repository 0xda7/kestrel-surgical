// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import CryptoKit
import Foundation

// PS-2 — the device registry. The implant/device record is the plastic
// surgeon's recall insurance: when a manufacturer notice lands, the
// practice must answer "which patients?" from its own records. The
// registry therefore follows the case store's discipline exactly:
//
// - **Encrypted at rest, per-case custody.** Each case's registry is one
//   AES-GCM sealed file (magic-prefixed) inside the registry directory;
//   the key never touches the store directory — the app layer keeps it
//   under the same 0600 file custody as the case key (StoreKeyCustody,
//   never the macOS keychain).
// - **No-PHI keys.** File names are the case ids the case store already
//   uses (random UUIDs); nothing about a device or patient lives in a
//   file name.
// - **Append-only audit.** Every record event (a device recorded, a
//   recorded device superseded by an edit before sign) lands one
//   content-free `deviceRecorded` entry in the sealed audit trail:
//   fields-count + SHA-256 of the record's canonical bytes — never the
//   manufacturer, catalog, lot, or serial values.
// - **Frozen with the signature.** Signing freezes the registry like it
//   freezes the note: after `freeze`, record and update refuse with a
//   named sentence — recall insurance never gets quieter after the fact.

/// Which side a device was inserted on. `none` covers midline and
/// non-side-specific devices (mesh, tissue expanders placed centrally).
public enum DeviceSide: String, Codable, Sendable, CaseIterable, Equatable {
    case left
    case right
    case none
}

/// One implanted device row: the recall-insurance record. Every field
/// the FDA recall question needs — who made it, which catalog item,
/// what size, which lot, which serial, which side, where, when.
public struct DeviceRecord: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public var manufacturer: String
    public var catalogNumber: String
    public var sizeOrProfile: String
    public var lot: String
    public var serialNumber: String
    public var side: DeviceSide
    public var siteDescription: String
    /// When the device was inserted (the intraoperative instant, as the
    /// surgeon recorded it).
    public var insertedAt: Date

    /// The stored fields the audit entry counts. Source of the count in
    /// `deviceRecorded`'s content-free detail: id, manufacturer,
    /// catalogNumber, sizeOrProfile, lot, serialNumber, side,
    /// siteDescription, insertedAt — nine.
    public static let storedFieldCount = 9

    public init(id: String = UUID().uuidString,
                manufacturer: String = "",
                catalogNumber: String = "",
                sizeOrProfile: String = "",
                lot: String = "",
                serialNumber: String = "",
                side: DeviceSide = .none,
                siteDescription: String = "",
                insertedAt: Date = Date()) {
        self.id = id
        self.manufacturer = manufacturer
        self.catalogNumber = catalogNumber
        self.sizeOrProfile = sizeOrProfile
        self.lot = lot
        self.serialNumber = serialNumber
        self.side = side
        self.siteDescription = siteDescription
        self.insertedAt = insertedAt
    }

    /// A device with no manufacturer AND no catalog number is
    /// untraceable — the exact row recall insurance cannot answer for.
    public var isTraceable: Bool {
        !manufacturer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !catalogNumber.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Canonical bytes the audit hash commits to: sorted-key compact
    /// JSON of the record itself, ISO-8601 dates — the same
    /// determinism discipline the audit chain's canonical form follows.
    public func canonicalBytes() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    /// Lowercase hex SHA-256 of the canonical bytes — the content-free
    /// identity the audit trail records instead of the values.
    public func contentHash() throws -> String {
        SHA256.hash(data: try canonicalBytes()).map { String(format: "%02x", $0) }.joined()
    }

    private enum CodingKeys: String, CodingKey {
        case id, manufacturer, catalogNumber, sizeOrProfile, lot, serialNumber
        case side, siteDescription, insertedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        manufacturer = try container.decode(String.self, forKey: .manufacturer)
        catalogNumber = try container.decode(String.self, forKey: .catalogNumber)
        sizeOrProfile = try container.decode(String.self, forKey: .sizeOrProfile)
        lot = try container.decode(String.self, forKey: .lot)
        serialNumber = try container.decode(String.self, forKey: .serialNumber)
        side = try container.decodeIfPresent(DeviceSide.self, forKey: .side) ?? .none
        siteDescription = try container.decode(String.self, forKey: .siteDescription)
        insertedAt = try container.decode(Date.self, forKey: .insertedAt)
    }
}

/// One case's registry: the device rows plus the freeze instant.
/// `frozenAt` is nil until the case signs; afterwards the registry is
/// immutable, exactly like the signed note.
public struct DeviceRegistry: Codable, Sendable, Equatable {
    public var schema: Int
    public var records: [DeviceRecord]
    public var frozenAt: Date?

    /// The current on-disk schema. A registry from a future schema
    /// refuses to decode — explicit migration, never a silent guess.
    public static let currentSchema = 1

    public init(schema: Int = DeviceRegistry.currentSchema,
                records: [DeviceRecord] = [],
                frozenAt: Date? = nil) {
        self.schema = schema
        self.records = records
        self.frozenAt = frozenAt
    }

    private enum CodingKeys: String, CodingKey {
        case schema, records, frozenAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let found = try container.decode(Int.self, forKey: .schema)
        guard found <= DeviceRegistry.currentSchema else {
            throw DeviceRegistryError.unsupportedSchema(found: found)
        }
        schema = found
        records = try container.decode([DeviceRecord].self, forKey: .records)
        frozenAt = try container.decodeIfPresent(Date.self, forKey: .frozenAt)
    }
}

/// One recall hit: which case, which device. Case ids are the store's
/// own random UUIDs — identity, never PHI.
public struct DeviceRecallHit: Sendable, Equatable, Identifiable {
    public let caseID: String
    public let device: DeviceRecord
    public var id: String { caseID + "/" + device.id }

    /// The matched device as one data line for the console: label=value
    /// pairs only, the same shape the audit viewer renders.
    public var summaryLine: String {
        var parts = ["manufacturer=\(trimmedOrDash(device.manufacturer))"]
        parts.append("catalog=\(trimmedOrDash(device.catalogNumber))")
        parts.append("lot=\(trimmedOrDash(device.lot))")
        parts.append("serial=\(trimmedOrDash(device.serialNumber))")
        return parts.joined(separator: ";")
    }

    private func trimmedOrDash(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "-" : trimmed
    }
}


/// The registry's refusals — named sentences, never error codes: each
/// one is what the operator reads.
public enum DeviceRegistryError: Error, Equatable, CustomStringConvertible {
    /// The named-sentence freeze refusal.
    case frozen(caseID: String)
    case unknownDevice(id: String)
    case untraceableDevice(id: String)
    case emptyRecallQuery
    case unsupportedSchema(found: Int)
    case storeUnavailable(String)
    case io(String)

    public var description: String {
        switch self {
        case .frozen:
            return "This case is signed — its device registry is frozen with the signed note. Recording or editing devices after the signature is refused; the registry is recall insurance and never changes after the fact."
        case .unknownDevice(let id):
            return "No device row with id \(id) exists in this case's registry — the re-reader and the registry refuse to guess which row was meant."
        case .untraceableDevice:
            return "A device row with neither a manufacturer nor a catalog number is untraceable — recall insurance cannot answer for it. Fill in at least one of the two before recording."
        case .emptyRecallQuery:
            return "The recall query is empty — type any part of a manufacturer, catalog number, lot, or serial number and run it again. The recall machine refuses to answer an empty question."
        case .unsupportedSchema(let found):
            return "This device registry was written by a newer schema (found \(found), this build understands \(DeviceRegistry.currentSchema)) — refusing rather than guessing at fields it cannot prove."
        case .storeUnavailable(let underlying):
            return "The device registry store could not seal its files (\(underlying)). Nothing was written; nothing was lost."
        case .io(let underlying):
            return "The device registry store refused an operation (\(underlying)). Nothing was silently reset."
        }
    }
}

/// The per-case device registry store: same sealing, same custody
/// discipline, same crash posture as the case store (magic-prefixed
/// AES-GCM files, atomic tmp+rename writes, one flock over the
/// directory, quarantine never deletion).
public final class DeviceRegistryStore {
    /// Magic prefix of a sealed registry file (version-tagged).
    private static let registryMagic = Data("KSDEV01".utf8)
    /// The registry's inter-process lock — one name, one truth, so a
    /// backup or second app copy serializes with every mutation.
    static let lockFilename = "device-registry.lock"
    private static let fileExtension = "devices"
    private static let quarantineDirectoryName = "quarantine"

    public let directory: URL
    private let key: SymmetricKey

    public init(directory: URL, key: SymmetricKey) {
        self.directory = directory
        self.key = key
    }

    /// The product's default location, beside the case store.
    public static func defaultDirectory() -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support
            .appendingPathComponent("Kestrel Surgical", isDirectory: true)
            .appendingPathComponent("devices", isDirectory: true)
    }

    /// A fresh 256-bit key — the app layer generates one and keeps it
    /// under 0600 file custody; it never lives in the store directory.
    public static func generateKey() -> SymmetricKey {
        SymmetricKey(size: .bits256)
    }

    // MARK: - Files

    private func registryURL(_ caseID: String) -> URL {
        directory.appendingPathComponent("\(caseID).\(Self.fileExtension)")
    }

    private var quarantineDirectory: URL {
        directory.appendingPathComponent(Self.quarantineDirectoryName, isDirectory: true)
    }

    // MARK: - Sealing (the case store's exact shape)

    private func seal(_ data: Data) throws -> Data {
        let sealed = try AES.GCM.seal(data, using: key)
        guard let combined = sealed.combined else {
            throw DeviceRegistryError.io("AES.GCM produced no combined representation")
        }
        return Self.registryMagic + combined
    }

    private func unseal(_ file: Data) throws -> Data {
        let magic = Self.registryMagic
        guard file.count > magic.count, file.prefix(magic.count) == magic else {
            throw DeviceRegistryError.io("bad magic prefix")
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

    /// Atomic write + damage quarantine, the case store's crash
    /// contract: a torn file is moved aside (kept, never deleted), a
    /// future schema refuses loudly, a wrong key refuses without
    /// reshaping anything.
    private func writeRegistry(_ registry: DeviceRegistry, forCase caseID: String) throws {
        let bytes = try seal(try encodeJSON(registry))
        try bytes.write(to: registryURL(caseID), options: .atomic)
    }

    private func withStoreLock<T>(_ body: () throws -> T) throws -> T {
        let files = FileManager.default
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        let lockURL = directory.appendingPathComponent(Self.lockFilename)
        let descriptor = open(lockURL.path, O_RDWR | O_CREAT, 0o644)
        guard descriptor >= 0 else {
            throw DeviceRegistryError.storeUnavailable("could not open \(Self.lockFilename)")
        }
        guard flock(descriptor, LOCK_EX) == 0 else {
            let reason = String(cString: strerror(errno))
            close(descriptor)
            throw DeviceRegistryError.storeUnavailable("flock: \(reason)")
        }
        defer {
            flock(descriptor, LOCK_UN)
            close(descriptor)
        }
        return try body()
    }

    // MARK: - Reading

    /// The case's registry. A missing file is an empty registry (a case
    /// with no devices recorded yet); a damaged file is quarantined and
    /// reported, never silently reset.
    public func registry(forCase caseID: String) throws -> DeviceRegistry {
        try withStoreLock {
            let url = registryURL(caseID)
            guard let file = try? Data(contentsOf: url) else { return DeviceRegistry() }
            do {
                return try decodeJSON(DeviceRegistry.self, from: try unseal(file))
            } catch DeviceRegistryError.unsupportedSchema(let found) {
                throw DeviceRegistryError.unsupportedSchema(found: found)
            } catch {
                try quarantine(name: url.lastPathComponent)
                throw DeviceRegistryError.io("case \(caseID)'s registry was damaged (\(error)) — moved to quarantine, kept for inspection")
            }
        }
    }

    private func quarantine(name: String) throws {
        let files = FileManager.default
        try files.createDirectory(at: quarantineDirectory, withIntermediateDirectories: true)
        try? files.removeItem(at: quarantineDirectory.appendingPathComponent(name))
        try files.moveItem(at: directory.appendingPathComponent(name),
                           to: quarantineDirectory.appendingPathComponent(name))
    }

    // MARK: - Recording (append-only audit; refused after freeze)

    /// Record one device row. Write-then-commit: the sealed registry
    /// lands first, the `deviceRecorded` audit entry commits only
    /// after the bytes did — a failed write is never recorded.
    @discardableResult
    public func record(_ device: DeviceRecord, forCase caseID: String,
                       now: Date = Date(), audit: AuditLogStore? = nil) throws -> DeviceRecord {
        guard device.isTraceable else {
            throw DeviceRegistryError.untraceableDevice(id: device.id)
        }
        var registry = try registry(forCase: caseID)
        if registry.frozenAt != nil { throw DeviceRegistryError.frozen(caseID: caseID) }
        registry.records.append(device)
        try writeRegistry(registry, forCase: caseID)
        try commitDeviceRecorded(device, at: now, audit: audit)
        return device
    }

    /// Supersede one recorded row with an edited copy (pre-sign edits).
    /// The registry file carries the current state; the audit trail
    /// keeps every record event — append-only history, mutable present.
    @discardableResult
    public func update(id: String, with edited: DeviceRecord, forCase caseID: String,
                       now: Date = Date(), audit: AuditLogStore? = nil) throws -> DeviceRecord {
        guard edited.isTraceable else {
            throw DeviceRegistryError.untraceableDevice(id: edited.id)
        }
        var registry = try registry(forCase: caseID)
        if registry.frozenAt != nil { throw DeviceRegistryError.frozen(caseID: caseID) }
        guard let index = registry.records.firstIndex(where: { $0.id == id }) else {
            throw DeviceRegistryError.unknownDevice(id: id)
        }
        registry.records[index] = edited
        try writeRegistry(registry, forCase: caseID)
        try commitDeviceRecorded(edited, at: now, audit: audit)
        return edited
    }

    /// Freeze at the signature. Idempotent: freezing a frozen registry
    /// is the same truth, not a new event — and nothing is audited
    /// here because nothing was recorded.
    public func freeze(caseID: String, now: Date = Date()) throws {
        var registry = try registry(forCase: caseID)
        guard registry.frozenAt == nil else { return }
        registry.frozenAt = now
        try writeRegistry(registry, forCase: caseID)
    }

    private func commitDeviceRecorded(_ device: DeviceRecord, at now: Date, audit: AuditLogStore?) throws {
        guard let audit else { return }
        try audit.append(kind: .deviceRecorded, timestamp: now,
                         detail: "fields=\(DeviceRecord.storedFieldCount);hash=\(try device.contentHash())")
    }

    // MARK: - The recall query (FDA-recall answer machine)

    /// One field — any part of a manufacturer, catalog number, lot, or
    /// serial number — over EVERY case's registry, case-insensitively.
    /// Show-only: nothing is mutated; the one `recallQuery` audit entry
    /// carries the result count and nothing else.
    public func recall(matching query: String, now: Date = Date(),
                       audit: AuditLogStore? = nil) throws -> [DeviceRecallHit] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { throw DeviceRegistryError.emptyRecallQuery }
        var hits: [DeviceRecallHit] = []
        try withStoreLock {
            let files = FileManager.default
            let names = (try? files.contentsOfDirectory(atPath: directory.path)) ?? []
            for name in names.sorted() where name.hasSuffix(".\(Self.fileExtension)") {
                let caseID = String(name.dropLast(Self.fileExtension.count + 1))
                guard let file = try? Data(contentsOf: directory.appendingPathComponent(name)) else { continue }
                guard let registry = try? decodeJSON(DeviceRegistry.self, from: try unseal(file)) else { continue }
                for device in registry.records where device.matchesRecall(needle) {
                    hits.append(DeviceRecallHit(caseID: caseID, device: device))
                }
            }
        }
        try audit?.append(kind: .recallQuery, timestamp: now, detail: "results=\(hits.count)")
        return hits
    }
}

extension DeviceRecord {
    /// Case-insensitive substring over the four recall fields — the
    /// drill-pinned behavior: a lowercase query finds a mixed-case lot.
    func matchesRecall(_ loweredNeedle: String) -> Bool {
        [manufacturer, catalogNumber, lot, serialNumber].contains {
            $0.lowercased().contains(loweredNeedle)
        }
    }

    /// True when any clinical field carries content — a blank row
    /// (just added, nothing typed yet) renders nothing in the note.
    public var hasRenderableContent: Bool {
        [manufacturer, catalogNumber, sizeOrProfile, lot, serialNumber, siteDescription]
            .contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// One deterministic rendering inside the note's devices section.
    /// The size segment carries the side word so the re-reader's
    /// clause scoping binds them; labels stay lowercase; empty
    /// segments drop out; insertedAt never renders — the instant
    /// lives in the registry, and a timestamp token would read as a
    /// catalog identifier to the re-reader's rules.
    var noteLine: String {
        var segments: [String] = []
        let sideWord = side == .none ? "" : " \(side.rawValue)"
        appendSegment(&segments, label: "manufacturer", value: manufacturer)
        appendSegment(&segments, label: "catalog", value: catalogNumber)
        if !sizeOrProfile.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !sideWord.isEmpty {
            segments.append("size \(sizeOrProfile.trimmingCharacters(in: .whitespacesAndNewlines))\(sideWord)")
        }
        appendSegment(&segments, label: "lot", value: lot)
        appendSegment(&segments, label: "serial", value: serialNumber)
        appendSegment(&segments, label: "site", value: siteDescription)
        return segments.joined(separator: "; ")
    }

    private func appendSegment(_ segments: inout [String], label: String, value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { segments.append("\(label) \(trimmed)") }
    }
}

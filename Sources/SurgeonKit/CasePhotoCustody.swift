// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

// PS-3 — THE EYES (part 1): per-case photo custody. Photos are big and
// they are PHI, so they live as FILES under the case's own directory —
// never inside the audit jsonl, never inside a sealed case record —
// each one an AES-GCM sealed envelope under the CASE's photo key, and
// that key itself sealed under the store's master key (the same
// custody pattern the encrypted stores use).
//
// File names are de-identified by construction: angle code + UTC
// timestamp (+ a sequence digit only on same-second collisions). No
// patient name, no original file name, ever crosses into the directory
// listing.

import CryptoKit
import Foundation

/// Per-case photo custody: one directory (the case's own), one sealed
/// key envelope, sealed photo files beside it. The audit trail stays
/// content-free — nothing here writes to it; the app layer records the
/// one `photosCaptured` entry (protocol id + count) after files land.
public struct CasePhotoCustody: Sendable {

    public let photosDirectory: URL
    private let masterKey: SymmetricKey

    public static let envelopeFilename = "photo-key.env"
    public static let photoExtension = "photo"
    public static let photosSubdirectory = "photos"

    /// The de-identified file-name grammar: `<ANGLE-CODE>-<UTC
    /// yyyyMMdd-HHmmss>Z[-sequence].photo`. Angle codes are cataloged
    /// uppercase codes; a patient name can never satisfy it.
    public static func fileName(angleCode: String, capturedAt: Date, sequence: Int = 0) -> String {
        let formatter = photoStampFormatter
        let stamp = formatter.string(from: capturedAt)
        let suffix = sequence > 0 ? "-\(sequence)" : ""
        return "\(angleCode)-\(stamp)Z\(suffix).\(photoExtension)"
    }

    /// True when a file name is exactly the de-identified grammar.
    public static func fileNameIsDeIdentified(_ name: String) -> Bool {
        deIdentifiedNamePattern.firstMatch(
            in: name, range: NSRange(location: 0, length: (name as NSString).length)) != nil
    }

    private static let deIdentifiedNamePattern = try! NSRegularExpression(
        pattern: "^[A-Z0-9]{2,6}-\\d{8}-\\d{6}Z(-\\d{1,4})?\\.photo$")

    /// UTC, second precision — the canonical photo timestamp form.
    private static let photoStampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter
    }()

    public enum CustodyError: Error, CustomStringConvertible {
        case unreadableEnvelope(underlying: String)
        case unwritableEnvelope(underlying: String)
        case unwritablePhoto(name: String, underlying: String)
        case unreadablePhoto(name: String, underlying: String)

        public var description: String {
            switch self {
            case .unreadableEnvelope(let underlying):
                return "The case's photo key envelope could not be opened (\(underlying)). No photo was written; the case's existing photos are untouched."
            case .unwritableEnvelope(let underlying):
                return "The case's photo key envelope could not be created (\(underlying)). No photo was written; nothing was left half-sealed."
            case .unwritablePhoto(let name, let underlying):
                return "Photo '\(name)' could not be written under the case's custody (\(underlying)). Nothing else changed."
            case .unreadablePhoto(let name, let underlying):
                return "Photo '\(name)' could not be opened from the case's custody (\(underlying)). Nothing was changed."
            }
        }
    }

    /// One photo filed under the case's custody.
    public struct StoredPhoto: Equatable, Sendable {
        public let fileName: String
        public let byteCount: Int
    }

    /// - Parameters:
    ///   - caseDirectory: the CASE's own directory — photos land in its
    ///     `photos/` subdirectory, beside the case, never elsewhere.
    ///   - masterKey: the store key the case itself rides (the envelope
    ///     seals the per-case photo key under this).
    public init(caseDirectory: URL, masterKey: SymmetricKey) {
        self.photosDirectory = caseDirectory
            .appendingPathComponent(Self.photosSubdirectory, isDirectory: true)
        self.masterKey = masterKey
    }

    public var envelopeURL: URL {
        photosDirectory.appendingPathComponent(Self.envelopeFilename)
    }

    /// File one photo: sealed under the case's photo key, named by the
    /// de-identified grammar. The envelope is created on first write;
    /// a same-second collision gains a sequence digit.
    @discardableResult
    public func store(_ data: Data, angleCode: String, capturedAt: Date) throws -> StoredPhoto {
        let files = FileManager.default
        try files.createDirectory(at: photosDirectory, withIntermediateDirectories: true,
                                  attributes: [.posixPermissions: 0o700])
        let photoKey = try loadOrCreateEnvelope(files: files)
        guard let sealed = try AES.GCM.seal(data, using: photoKey).combined else {
            throw CustodyError.unwritablePhoto(name: "(sealing)", underlying: "AES-GCM produced no combined representation")
        }

        var sequence = 0
        var url: URL
        var name: String
        repeat {
            name = Self.fileName(angleCode: angleCode, capturedAt: capturedAt, sequence: sequence)
            url = photosDirectory.appendingPathComponent(name)
            sequence += 1
        } while files.fileExists(atPath: url.path) && sequence < 10_000

        do {
            try sealed.write(to: url, options: .atomic)
            try files.setAttributes([FileAttributeKey.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch {
            throw CustodyError.unwritablePhoto(name: name, underlying: error.localizedDescription)
        }
        return StoredPhoto(fileName: name, byteCount: sealed.count)
    }

    /// Open one photo back to its original bytes (the sealed envelope
    /// round-trip the de-ID walk's restore path depends on).
    public func load(_ fileName: String) throws -> Data {
        guard Self.fileNameIsDeIdentified(fileName) else {
            throw CustodyError.unreadablePhoto(name: fileName, underlying: "not a custody photo name")
        }
        let url = photosDirectory.appendingPathComponent(fileName)
        guard let sealed = FileManager.default.contents(atPath: url.path),
              let box = try? AES.GCM.SealedBox(combined: sealed) else {
            throw CustodyError.unreadablePhoto(name: fileName, underlying: "sealed box missing or unreadable")
        }
        do {
            return try AES.GCM.open(box, using: try loadOrCreateEnvelope(files: FileManager.default))
        } catch {
            throw CustodyError.unreadablePhoto(name: fileName, underlying: error.localizedDescription)
        }
    }

    /// The case's filed photo names, sorted — the de-ID walk's listing.
    public func list() -> [String] {
        let files = FileManager.default
        guard let names = try? files.contentsOfDirectory(atPath: photosDirectory.path) else { return [] }
        return names
            .filter { $0.hasSuffix(".\(Self.photoExtension)") && Self.fileNameIsDeIdentified($0) }
            .sorted()
    }

    /// The per-case photo key: loaded from (or created into) the
    /// envelope, sealed under the store's master key. Created
    /// atomically with owner-only permissions.
    private func loadOrCreateEnvelope(files: FileManager) throws -> SymmetricKey {
        let envelopePath = envelopeURL.path
        if files.fileExists(atPath: envelopePath) {
            guard let sealed = files.contents(atPath: envelopePath), !sealed.isEmpty,
                  let box = try? AES.GCM.SealedBox(combined: sealed),
                  let keyData = try? AES.GCM.open(box, using: masterKey) else {
                throw CustodyError.unreadableEnvelope(underlying: "envelope at \(envelopePath)")
            }
            return SymmetricKey(data: keyData)
        }
        let key = SymmetricKey(size: .bits256)
        let keyData = key.withUnsafeBytes { Data($0) }
        guard let sealed = try? AES.GCM.seal(keyData, using: masterKey).combined else {
            throw CustodyError.unwritableEnvelope(underlying: "sealing the photo key failed")
        }
        do {
            if !files.createFile(atPath: envelopePath, contents: sealed,
                                 attributes: [.posixPermissions: 0o600]) {
                throw CustodyError.unwritableEnvelope(underlying: "could not create \(envelopePath)")
            }
        } catch let error as CustodyError {
            throw error
        } catch {
            throw CustodyError.unwritableEnvelope(underlying: error.localizedDescription)
        }
        return key
    }
}

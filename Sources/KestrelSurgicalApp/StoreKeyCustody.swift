// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import CryptoKit
import Foundation

/// Key custody for the encrypted local stores (practice settings,
/// procedures, cases): a random 256-bit symmetric key per store, held as
/// an owner-only (0600) file under `~/.kestrel-surgical/keys/` — OUTSIDE
/// every data directory, never in the repo, never in the store.
///
/// Why a file and not the macOS Keychain: the pilot channel ships
/// ad-hoc-signed builds, and every rebuild changes the app's code
/// identity — the Keychain then challenges each key access with a
/// password prompt, and a denial locks the store out entirely. A
/// 0600 owner-only file on a FileVault-encrypted volume gives the
/// pilot channel the same practical protection with zero prompts and
/// zero lock-outs. The Keychain returns as the custody layer the day a
/// stable Developer ID signature exists; until then this file IS the
/// doctrine, and the check gate pins that no `SecItem` call exists
/// anywhere in the app target.
enum StoreKeyCustody {
    static let keysDirectory = NSString(string: "~/.kestrel-surgical/keys").expandingTildeInPath

    enum CustodyError: Error, CustomStringConvertible {
        case unreadableKey(what: String)
        case unwritableKey(what: String)

        var description: String {
            switch self {
            case .unreadableKey(let what):
                return "The store key file could not be read while \(what). The store will not run without its key; nothing was written."
            case .unwritableKey(let what):
                return "The store key file could not be created while \(what) (permissions on ~/.kestrel-surgical/keys?). The store will not run with a key it cannot keep secret; nothing was written."
            }
        }
    }

    /// Load the store's key, creating it on first use. The key lives at
    /// `~/.kestrel-surgical/keys/<service>.key` with owner-only
    /// permissions (0600), created atomically.
    static func loadOrCreateKey(service: String,
                                makeKey: () -> SymmetricKey) throws -> SymmetricKey {
        let path = (keysDirectory as NSString).appendingPathComponent("\(service).key")
        let fm = FileManager.default

        if fm.fileExists(atPath: path) {
            guard let data = fm.contents(atPath: path), !data.isEmpty else {
                throw CustodyError.unreadableKey(what: "loading '\(service)'")
            }
            return SymmetricKey(data: data)
        }

        let key = makeKey()
        let data = key.withUnsafeBytes { Data($0) }
        do {
            try fm.createDirectory(atPath: keysDirectory, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            if !fm.createFile(atPath: path, contents: data, attributes: [.posixPermissions: 0o600]) {
                throw CustodyError.unwritableKey(what: "creating '\(service)'")
            }
        } catch let error as CustodyError {
            throw error
        } catch {
            throw CustodyError.unwritableKey(what: "creating '\(service)' (\(error.localizedDescription))")
        }
        return key
    }
}

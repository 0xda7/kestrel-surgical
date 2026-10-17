// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import CryptoKit
import Foundation
import SurgeonKit

/// Where the PracticeProcedureStore store's encryption key lives: owner-only
/// (0600) file custody under `~/.kestrel-surgical/keys/` via
/// `StoreKeyCustody` — outside every data directory, never in this
/// repo. Pilot-channel doctrine (ad-hoc builds): the Keychain would
/// challenge each rebuild's new code identity with password prompts
/// and lock stores out on denial; file custody gives the pilot channel
/// the same practical protection with zero prompts. The Keychain
/// returns as custody the day a stable Developer ID signature exists.
enum ProcedureStoreKeychain {
    static let service = "com.northlatch.kestrel-surgical.procedure-store"

    enum KeyError: Error, CustomStringConvertible {
        case custody(what: String)

        var description: String {
            switch self {
            case .custody(let what):
                return "Key custody refused while \(what). The store will not run without its key; nothing was written."
            }
        }
    }

    /// Load the store key, creating it on first use. A random 256-bit
    /// symmetric key held as a 0600 owner-only file.
    static func loadOrCreateKey() throws -> SymmetricKey {
        do {
            return try StoreKeyCustody.loadOrCreateKey(service: service) {
                PracticeProcedureStore.generateKey()
            }
        } catch let error as StoreKeyCustody.CustodyError {
            throw KeyError.custody(what: "\(error)")
        }
    }
}

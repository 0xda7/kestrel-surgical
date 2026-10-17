// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import CryptoKit
import Foundation
import SurgeonKit

/// PS-2 — the device registry store's key, under the same 0600
/// owner-only (0600) file custody under `~/.kestrel-surgical/keys/` via
/// `StoreKeyCustody` as the case, practice, and procedure stores —
/// outside every data directory, never in this repo, and NEVER the
/// macOS keychain (the pilot-channel doctrine: ad-hoc rebuilds change
/// code identity, and the keychain's per-build prompts locked stores
/// out on denial before).
enum DeviceRegistryKeychain {
    enum KeyError: Error {
        case custody(what: String)
    }

    static func loadOrCreateKey() throws -> SymmetricKey {
        do {
            return try StoreKeyCustody.loadOrCreateKey(service: "device-registry") {
                DeviceRegistryStore.generateKey()
            }
        } catch let error as StoreKeyCustody.CustodyError {
            throw KeyError.custody(what: "\(error)")
        }
    }
}

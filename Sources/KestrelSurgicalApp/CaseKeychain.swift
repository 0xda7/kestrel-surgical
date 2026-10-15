// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import CryptoKit
import Foundation
import Security
import SurgeonKit

/// Where the case store's encryption key lives: the macOS Keychain —
/// per-user, protected by the OS, never in the store directory and never
/// in this repo. The store's logic (sealing, recovery, refusal paths) is
/// check-gated in SurgeonKit with injected keys; this file is the one
/// place the real key is born, and if the Keychain refuses, the case
/// store refuses with it — there is no plaintext-key fallback, ever.
enum CaseStoreKeychain {
    static let service = "com.northlatch.kestrel-surgical.case-store"
    static let account = "case-store-key-v1"

    enum KeyError: Error, CustomStringConvertible {
        case keychain(osStatus: OSStatus, what: String)

        var description: String {
            switch self {
            case .keychain(let status, let what):
                return "Keychain refused while \(what) (OSStatus \(status)). The case store will not run without its key; nothing was written."
            }
        }
    }

    /// Load the case-store key, creating it on first use. The key is a
    /// random 256-bit symmetric key stored as a generic-password item.
    static func loadOrCreateKey() throws -> SymmetricKey {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data, !data.isEmpty else {
                throw KeyError.keychain(osStatus: status, what: "reading the case-store key")
            }
            return SymmetricKey(data: data)
        case errSecItemNotFound:
            let key = CaseStore.generateKey()
            // Serialize the raw key material (SymmetricKey has no
            // Codable); store with the same attributes it is read by.
            let data = key.withUnsafeBytes { Data($0) }
            let add: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
                kSecValueData as String: data,
                kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            ]
            let addStatus = SecItemAdd(add as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw KeyError.keychain(osStatus: addStatus, what: "creating the case-store key")
            }
            return key
        default:
            throw KeyError.keychain(osStatus: status, what: "reading the case-store key")
        }
    }
}

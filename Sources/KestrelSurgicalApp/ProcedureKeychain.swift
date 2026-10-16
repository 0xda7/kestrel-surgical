// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import CryptoKit
import Foundation
import Security
import SurgeonKit

/// Where the practice-procedure store's encryption key lives: the macOS
/// Keychain, under its own item — same discipline as the case store's
/// key (CaseKeychain): per-user, OS-protected, never in the store
/// directory and never in this repo. If the Keychain refuses, the
/// procedure store refuses with it — there is no plaintext-key
/// fallback, ever.
enum ProcedureStoreKeychain {
    static let service = "com.northlatch.kestrel-surgical.procedure-store"
    static let account = "procedure-store-key-v1"

    enum KeyError: Error, CustomStringConvertible {
        case keychain(osStatus: OSStatus, what: String)

        var description: String {
            switch self {
            case .keychain(let status, let what):
                return "Keychain refused while \(what) (OSStatus \(status)). The practice procedure store will not run without its key; nothing was written."
            }
        }
    }

    /// Load the procedure-store key, creating it on first use. A random
    /// 256-bit symmetric key stored as a generic-password item.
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
                throw KeyError.keychain(osStatus: status, what: "reading the procedure-store key")
            }
            return SymmetricKey(data: data)
        case errSecItemNotFound:
            let key = PracticeProcedureStore.generateKey()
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
                throw KeyError.keychain(osStatus: addStatus, what: "creating the procedure-store key")
            }
            return key
        default:
            throw KeyError.keychain(osStatus: status, what: "reading the procedure-store key")
        }
    }
}

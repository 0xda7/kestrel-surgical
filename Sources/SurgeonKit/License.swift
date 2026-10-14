// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import CryptoKit
import Foundation

/// The signed facts inside a license key. `product` must equal
/// `LicenseValidator.productIdentifier`; `expiresAt` bounds the window.
public struct LicenseClaims: Sendable, Equatable {
    public let product: String
    public let licensee: String
    public let expiresAt: Date

    public init(product: String, licensee: String, expiresAt: Date) {
        self.product = product
        self.licensee = licensee
        self.expiresAt = expiresAt
    }
}

/// What the product grants. There is no "blocked" case and no error: an
/// invalid, malformed, expired, or absent license degrades to `.trial`,
/// and clinical work continues (E8/S8.2 fail-open-to-trial, ADR-002).
public enum Entitlement: Sendable, Equatable {
    case licensed(LicenseClaims)
    case trial
}

/// Offline license validation: Ed25519 (Curve25519 signing) over the
/// license file's exact claims bytes, verified against the public key
/// baked into this source file. No network, no clock but the caller's
/// `now`, no throwing path — every failure funnels to `.trial`.
public enum LicenseValidator {
    /// The one product this validator grants. A perfectly valid signature
    /// over claims for a different product is still `.trial`.
    public static let productIdentifier = "kestrel-surgical"

    /// Validate license file contents. Never throws, never blocks: any
    /// failure path — absent, malformed, unsigned, wrong product, expired
    /// — returns `.trial`.
    ///
    /// File format (two lines): line 1 is the JSON claims object, line 2 is
    /// the base64 Ed25519 signature over line 1's exact UTF-8 bytes. The
    /// signature is checked BEFORE the claims are trusted.
    public static func validate(_ licenseFileContents: String, now: Date) -> Entitlement {
        guard let baked = bakedPublicKey else { return .trial }
        let lines = licenseFileContents
            .split(omittingEmptySubsequences: true, whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard lines.count == 2,
              let signature = Data(base64Encoded: lines[1]),
              let claims = decodeClaims(lines[0]),
              baked.isValidSignature(signature, for: Data(lines[0].utf8)),
              claims.product == productIdentifier,
              now < claims.expiresAt
        else { return .trial }
        return .licensed(claims)
    }

    // MARK: - Signing trust anchor

    /// The operator's public key (raw Ed25519, base64). Only the public
    /// half lives in the repo; the private half is the operator's signing
    /// secret and is recorded in the mission journal, never committed.
    private static let publicKeyBase64 = "BvaPiRKhy2Ol5Wda3t+lfCpVdLkVl5GZH0SMOCoc/nw="

    /// The baked key, ready to verify. `try?` makes even a corrupt baked
    /// literal degrade to nil — every license unprovable, i.e. `.trial`
    /// everywhere. Even that path cannot throw or block.
    private static let bakedPublicKey = try? Curve25519.Signing.PublicKey(
        rawRepresentation: Data(base64Encoded: publicKeyBase64) ?? Data())

    private static let iso = ISO8601DateFormatter()

    /// Decode the claims line. Returns nil on any malformed shape.
    private static func decodeClaims(_ line: String) -> LicenseClaims? {
        struct WireClaims: Decodable {
            let product: String
            let licensee: String
            let expiresAt: String
        }
        guard let wire = try? JSONDecoder().decode(WireClaims.self, from: Data(line.utf8)),
              let expiresAt = iso.date(from: wire.expiresAt)
        else { return nil }
        return LicenseClaims(product: wire.product, licensee: wire.licensee, expiresAt: expiresAt)
    }
}

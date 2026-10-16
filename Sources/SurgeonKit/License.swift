// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import CryptoKit
import Foundation

/// The signed facts inside a license key. `product` must equal
/// `LicenseValidator.productIdentifier`; `expiresAt` bounds the window;
/// `seats` is the licensed seat count (mission 4.3) — claims that carry
/// no `seats` speak for one seat, the honest default. The count is
/// displayed as signed; enforcement is display-honest only this
/// mission (no multi-user infrastructure exists to enforce against).
public struct LicenseClaims: Sendable, Equatable {
    public let product: String
    public let licensee: String
    public let expiresAt: Date
    public let seats: Int

    public init(product: String, licensee: String, expiresAt: Date, seats: Int = 1) {
        self.product = product
        self.licensee = licensee
        self.expiresAt = expiresAt
        self.seats = seats
    }
}

/// What the product grants. There is no "blocked" case and no error: an
/// invalid, malformed, expired, or absent license degrades to `.trial`,
/// and clinical work continues (E8/S8.2 fail-open-to-trial, ADR-002).
public enum Entitlement: Sendable, Equatable {
    case licensed(LicenseClaims)
    case trial
}

/// Which of the two baked trust anchors verified a license (mission
/// 4.3). The production key signs paid licenses; the pilot key —
/// unencrypted, scriptable, grants nothing the app does not already
/// grant — signs pilot-program licenses (OPERATOR-MANUAL §3). A pilot
/// license grants the same entitlement; the track exists so the
/// entitlement surface can say WHICH anchor vouched.
public enum LicenseTrack: String, Sendable, Equatable {
    case production
    case pilot
}

/// The licensing surface's one read of a license file: the verdict
/// (exactly what `validate` returns — both entry points share one
/// verification core and can never drift), the track that verified it,
/// and — when the verdict is `.trial` — the honest English sentence
/// saying why (absent, malformed, unprovable signature, wrong product,
/// expired). The sentence is engine-truth data the surface renders
/// verbatim; chrome localizes around it, never it.
public struct LicenseInspection: Sendable, Equatable {
    public let entitlement: Entitlement
    public let track: LicenseTrack?
    public let refusalSentence: String?

    public init(entitlement: Entitlement, track: LicenseTrack?, refusalSentence: String?) {
        self.entitlement = entitlement
        self.track = track
        self.refusalSentence = refusalSentence
    }

    /// The entitlement display block: one fact per line, verbatim data
    /// (the check gate pins these strings). The licensee renders
    /// exactly as signed — a PILOT licensee's prefix is displayed,
    /// never stripped; the expiry is ISO-8601 UTC, deterministic, not
    /// locale-formatted; seats display as signed.
    public func displayLines() -> [String] {
        switch entitlement {
        case .licensed(let claims):
            var lines = [
                "Licensee: \(claims.licensee)",
                "Licensed until: \(LicenseValidator.isoString(from: claims.expiresAt))",
                "Seats: \(claims.seats)",
            ]
            lines.append(track == .pilot
                         ? "Track: pilot license (pilot signing key)"
                         : "Track: production license")
            return lines
        case .trial:
            var lines = ["Entitlement: trial-equivalent mode"]
            if let refusalSentence { lines.append(refusalSentence) }
            return lines
        }
    }
}

/// Offline license validation: Ed25519 (Curve25519 signing) over the
/// license file's exact claims bytes, verified against the TWO public
/// keys baked into this source file — production and pilot (mission
/// 4.3; a license signed by either anchor verifies, and the track says
/// which). No network, no clock but the caller's `now`, no throwing
/// path — every failure funnels to `.trial`.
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
        verdict(licenseFileContents, now: now,
                productionKey: bakedProductionKey,
                pilotKeys: [bakedPilotKey]).entitlement
    }

    /// The surface's richer read of a license file — or of no file at
    /// all (`nil`): the same verdict `validate` returns, plus the track
    /// that verified it and the honest refusal sentence when the
    /// verdict is `.trial`. This path never blocks either: it is
    /// `validate` plus the truth about why.
    public static func inspect(_ licenseFileContents: String?, now: Date) -> LicenseInspection {
        let result = verdict(licenseFileContents ?? "", now: now,
                             productionKey: bakedProductionKey,
                             pilotKeys: [bakedPilotKey])
        return LicenseInspection(entitlement: result.entitlement,
                                 track: result.track,
                                 refusalSentence: result.refusalSentence)
    }

    // MARK: - Signing trust anchors

    /// The operator's PRODUCTION public key (raw Ed25519, base64). Only
    /// the public half lives in the repo; the private half is the
    /// operator's pass-phrase-protected signing secret and never
    /// touches this repository.
    private static let productionKeyBase64 = "BvaPiRKhy2Ol5Wda3t+lfCpVdLkVl5GZH0SMOCoc/nw="

    /// The operator's PILOT public key (raw Ed25519, base64 —
    /// OPERATOR-MANUAL §3, MASTER-BUILD-PLAN §7.1). Pilot-program
    /// licenses are signed by the unencrypted pilot key so issuing is
    /// scriptable with no pass phrase; this raw public half is the only
    /// pilot key material in the repo.
    private static let pilotKeyBase64 = "W3ptLu2NN8E2m+t0eVYYKP7B9A2Y2a45QBaO9eYH1b8="

    /// The baked keys, ready to verify. `try?` makes even a corrupt
    /// baked literal degrade to nil — every license unprovable, i.e.
    /// `.trial` everywhere. Even that path cannot throw or block.
    private static let bakedProductionKey = try? Curve25519.Signing.PublicKey(
        rawRepresentation: Data(base64Encoded: productionKeyBase64) ?? Data())
    private static let bakedPilotKey = try? Curve25519.Signing.PublicKey(
        rawRepresentation: Data(base64Encoded: pilotKeyBase64) ?? Data())

    // MARK: - The pilot PUBLIC-TEST vector (check seam, internal)

    /// The check gate's pilot proof path: the suite generates its own
    /// pilot-format keypair and validates a license it signs against
    /// the generated public half — proving the pilot verification path
    /// end-to-end without the operator's private key. The passed keys
    /// REPLACE the baked pilot anchor inside this call only (a
    /// generated-key signature must not pass by accident of the
    /// shipped literal); the shipped raw key stays baked in parallel
    /// and the public no-argument paths never change behavior.
    static func inspect(_ licenseFileContents: String?, now: Date,
                        pilotKeys: [Data]) -> LicenseInspection {
        let keys: [Curve25519.Signing.PublicKey?] = pilotKeys.map {
            try? Curve25519.Signing.PublicKey(rawRepresentation: $0)
        }
        let result = verdict(licenseFileContents ?? "", now: now,
                             productionKey: bakedProductionKey,
                             pilotKeys: keys)
        return LicenseInspection(entitlement: result.entitlement,
                                 track: result.track,
                                 refusalSentence: result.refusalSentence)
    }

    // MARK: - The one verification core

    private struct Verdict {
        let entitlement: Entitlement
        let track: LicenseTrack?
        let refusalSentence: String?
    }

    /// Every entry point funnels through this one core, so the
    /// constitutional verdict (`validate`) and the surface's richer
    /// read (`inspect`) cannot disagree. Failure is a sentence, never
    /// an error: every path that cannot prove a license degrades to
    /// `.trial` — clinical work is never blocked by licensing.
    private static func verdict(_ licenseFileContents: String, now: Date,
                                productionKey: Curve25519.Signing.PublicKey?,
                                pilotKeys: [Curve25519.Signing.PublicKey?]) -> Verdict {
        guard !licenseFileContents.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return Verdict(entitlement: .trial, track: nil,
                           refusalSentence: "No license file is present.")
        }
        let lines = licenseFileContents
            .split(omittingEmptySubsequences: true, whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard lines.count == 2,
              let signature = Data(base64Encoded: lines[1]),
              let claims = decodeClaims(lines[0])
        else {
            return Verdict(entitlement: .trial, track: nil,
                           refusalSentence: "The license file is malformed: it must be exactly two lines — the JSON claims, then the base64 signature.")
        }
        // The signature is checked BEFORE the claims are trusted —
        // first the production anchor, then the pilot anchor.
        let claimsBytes = Data(lines[0].utf8)
        var track: LicenseTrack?
        if let productionKey, productionKey.isValidSignature(signature, for: claimsBytes) {
            track = .production
        } else if let pilotKey = pilotKeys.compactMap({ $0 }).first(where: {
            $0.isValidSignature(signature, for: claimsBytes)
        }) {
            track = .pilot
        }
        guard let track else {
            return Verdict(entitlement: .trial, track: nil,
                           refusalSentence: "The license signature does not match either baked public key (production or pilot).")
        }
        guard claims.product == productIdentifier else {
            return Verdict(entitlement: .trial, track: nil,
                           refusalSentence: "The license is signed, but for product \"\(claims.product)\" — not \(productIdentifier).")
        }
        guard now < claims.expiresAt else {
            return Verdict(entitlement: .trial, track: nil,
                           refusalSentence: "The license expired on \(isoString(from: claims.expiresAt)).")
        }
        return Verdict(entitlement: .licensed(claims), track: track, refusalSentence: nil)
    }

    // MARK: - Formatting

    private static let iso = ISO8601DateFormatter()

    /// Deterministic ISO-8601 UTC rendering — the same wire format the
    /// claims carry, immune to locale, used by the display lines.
    static func isoString(from date: Date) -> String {
        iso.string(from: date)
    }

    /// Decode the claims line. Returns nil on any malformed shape. The
    /// `seats` count is optional on the wire and defaults to 1; no
    /// other validation is invented here — unknown fields stay ignored,
    /// exactly as before.
    private static func decodeClaims(_ line: String) -> LicenseClaims? {
        struct WireClaims: Decodable {
            let product: String
            let licensee: String
            let expiresAt: String
            let seats: Int?
        }
        guard let wire = try? JSONDecoder().decode(WireClaims.self, from: Data(line.utf8)),
              let expiresAt = iso.date(from: wire.expiresAt)
        else { return nil }
        return LicenseClaims(product: wire.product, licensee: wire.licensee,
                             expiresAt: expiresAt, seats: wire.seats ?? 1)
    }
}

// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

/// The provider-pane persistence key, pinned as the single source of truth
/// shared by the app's settings pane and the check gate — a key string that
/// lives in two places is a key that drifts.
public enum ProviderKeys {
    /// The configured OpenAI-compatible endpoint URL string, e.g.
    /// `"http://127.0.0.1:8080/v1"`. Absent or invalid reads back as the
    /// pinned default — never a guess.
    public static let endpoint = "com.northlatch.kestrel-surgical.inference-endpoint"
}

/// The inference-provider configuration core (docs/inference-plan.md §3,
/// ADR-003 §4): the locally configured OpenAI-compatible endpoint the
/// product's verification passes may consult. This type is deliberately
/// ONLY configuration — it holds no client, makes no request, and knows no
/// model name. The deterministic core never calls a model; an endpoint
/// configured here changes nothing about how notes, codes, or knowledge
/// answers are produced. Protocol-level by construction: nothing here can
/// create a build-time dependency on any engine.
public enum InferenceProvider {

    /// The pinned default: a loopback server on the standard
    /// OpenAI-compatible port. The operator edits this only to point at a
    /// different locally running server.
    public static let defaultEndpoint = "http://127.0.0.1:8080/v1"

    // MARK: - Validation

    /// Validate a raw endpoint string. Accepted: an http:// or https:// URL
    /// whose host is a LOOPBACK address on this Mac (`localhost`,
    /// `127.x.x.x`, `::1`); surrounding whitespace is trimmed. Everything
    /// else — empty, non-URL text, other schemes, hostless URLs, and any
    /// named or non-loopback addressed host (LAN or internet, including
    /// look-alikes such as `127.evil.com`) — is refused with a reason
    /// naming the problem, never coerced. The product's privacy posture
    /// ("no cloud service can be configured") is enforced here, at the
    /// single validation seam every read, write, and probe goes through.
    public static func validatedEndpoint(_ raw: String) -> Result<String, String> {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure("The endpoint is empty. Enter the address of a locally running OpenAI-compatible server, for example \(defaultEndpoint).")
        }
        guard let url = URL(string: trimmed) else {
            return .failure("'\(trimmed)' is not a valid URL.")
        }
        let scheme = url.scheme?.lowercased() ?? ""
        guard scheme == "http" || scheme == "https" else {
            return .failure("The endpoint must start with http:// or https:// — found '\(scheme.isEmpty ? "no scheme" : scheme)'.")
        }
        guard let host = url.host, !host.isEmpty else {
            return .failure("The endpoint is missing a host — it should name a server, for example \(defaultEndpoint).")
        }
        guard isLoopbackHost(host) else {
            return .failure("'\(host)' is not a loopback address on this Mac. Only local servers (localhost, 127.x.x.x, ::1) can be configured — the product sends nothing to any other host, so no cloud or LAN endpoint is accepted.")
        }
        return .success(trimmed)
    }

    // MARK: - Persistence

    /// The configured endpoint. A stored value is revalidated on read: an
    /// absent, malformed, or hostile stored value reads back as the pinned
    /// default — the pane fails safe to loopback, never to a guess.
    public static func endpoint(defaults: UserDefaults) -> String {
        let stored = defaults.string(forKey: ProviderKeys.endpoint) ?? ""
        switch validatedEndpoint(stored) {
        case .success(let valid): return valid
        case .failure: return defaultEndpoint
        }
    }

    /// Validate and persist an endpoint. The write happens only for a valid
    /// value; a refusal leaves the stored setting untouched.
    @discardableResult
    public static func setEndpoint(_ raw: String, defaults: UserDefaults) -> Result<String, String> {
        switch validatedEndpoint(raw) {
        case .success(let valid):
            defaults.set(valid, forKey: ProviderKeys.endpoint)
            return .success(valid)
        case .failure(let reason):
            return .failure(reason)
        }
    }

    /// Return the setting to the pinned default.
    public static func resetEndpoint(defaults: UserDefaults) {
        defaults.removeObject(forKey: ProviderKeys.endpoint)
    }

    // MARK: - Local-only posture

    /// True when the endpoint's host is loopback (`localhost`, a real
    /// 127.x.x.x IPv4 address, or `::1`). The product posture is local-only
    /// and — since validation began refusing every other host — this also
    /// describes every endpoint that can be saved; the classification stays
    /// strict on its own so a look-alike host (`127.evil.com`, `127.999.0.1`)
    /// can never wear the local-only badge.
    public static func isLoopback(_ endpoint: String) -> Bool {
        guard case .success(let valid) = validatedEndpoint(endpoint),
              let host = URL(string: valid)?.host else {
            return false
        }
        return isLoopbackHost(host)
    }

    /// Strict loopback test on the bare host: `localhost`, `::1`, or a
    /// well-formed IPv4 address whose first octet is 127. A host that merely
    /// STARTS with "127." (`127.evil.com`, `127.999.0.1`) is not loopback.
    static func isLoopbackHost(_ rawHost: String) -> Bool {
        let host = rawHost.lowercased()
        if host == "localhost" || host == "::1" { return true }
        let octets = host.split(separator: ".", omittingEmptySubsequences: false)
        guard octets.count == 4 else { return false }
        return octets.allSatisfy { octet in
            (1...3).contains(octet.count) && octet.allSatisfy(\.isNumber) && (Int(octet) ?? 256) <= 255
        } && Int(octets[0]) == 127
    }

    // MARK: - Protocol surface

    /// The OpenAI-compatible model-list probe URL for an endpoint
    /// (`{endpoint}/models`, e.g. `http://127.0.0.1:8080/v1/models`) — the
    /// cheapest protocol-level reachability check that proves an
    /// OpenAI-compatible server is actually listening, without naming or
    /// loading any model. Invalid endpoints yield nil; a trailing slash on
    /// the endpoint never doubles.
    public static func modelsProbeURL(for endpoint: String) -> URL? {
        guard case .success(let valid) = validatedEndpoint(endpoint) else { return nil }
        let base = valid.hasSuffix("/") ? String(valid.dropLast()) : valid
        return URL(string: base + "/models")
    }

    /// The OpenAI-compatible chat-completions URL for an endpoint
    /// (`{endpoint}/chat/completions`, e.g.
    /// `http://127.0.0.1:8080/v1/chat/completions`) — where the endpoint
    /// client's POST goes. Same rule as the probe: invalid endpoints
    /// yield nil, and a trailing slash on the endpoint never doubles.
    public static func chatCompletionsURL(for endpoint: String) -> URL? {
        guard case .success(let valid) = validatedEndpoint(endpoint) else { return nil }
        let base = valid.hasSuffix("/") ? String(valid.dropLast()) : valid
        return URL(string: base + "/chat/completions")
    }
}

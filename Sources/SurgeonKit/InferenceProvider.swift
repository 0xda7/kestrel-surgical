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
    /// with a non-empty host; surrounding whitespace is trimmed. Everything
    /// else — empty, non-URL text, other schemes, hostless URLs — is refused
    /// with a reason naming the problem, never coerced.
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

    /// True when the endpoint's host is loopback (`localhost`, any
    /// 127.x.x.x address, or `::1`). The product posture is local-only —
    /// the pane shows its "Local only" badge on loopback endpoints and
    /// states plainly when a configured host is something else.
    public static func isLoopback(_ endpoint: String) -> Bool {
        guard case .success(let valid) = validatedEndpoint(endpoint),
              let host = URL(string: valid)?.host?.lowercased() else {
            return false
        }
        return host == "localhost" || host == "::1" || host.hasPrefix("127.")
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
}

// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

// Mission 2.3 — the ONE `ModelAssistProvider` conformor. It is a
// thin, source-pinned adapter: every call becomes mission 2.2's
// `EndpointClient.chat` — consent-gated BEFORE any socket exists,
// loopback-only through `InferenceProvider.validatedEndpoint`,
// content-free-audited on every attempt — and the client's honest
// errors surface verbatim. This type holds no URL, no session, no
// socket of its own; delete it and the seam is empty again, which is
// exactly what the seam checks pin (one conformor, by name).
//
// The model id is configuration, not a guess: the pinned default is
// what an unconfigured local server answers to, and mission 2.4's
// model manager owns real selection through the same init parameter —
// the seam stays a wire contract (ADR-003: protocol peer, never a
// dependency).

/// The endpoint-backed model-assist provider — the single conformor
/// to mission 2.1's `ModelAssistProvider` seam. Transport only: it
/// speaks the augmentation layer's prompt to the loopback endpoint
/// and returns the assistant's raw content, unparsed.
///
/// `@unchecked Sendable`: the stored `UserDefaults` is documented
/// thread-safe by the system, and the caller-supplied clock closure is
/// pure data (the same instants the replay-log doctrine records) —
/// the unchecked conformance is a boundary statement, not a hedge.
public struct EndpointModelAssist: ModelAssistProvider, @unchecked Sendable {
    /// The pinned default model id. The operator's local engine names
    /// its served model; until mission 2.4's model manager wires the
    /// catalog, the default is used and an engine that rejects it
    /// answers with its own honest HTTP status — refused, never
    /// guessed around.
    public static let defaultModelID = "local"

    public let endpoint: String
    public let model: String
    public let defaults: UserDefaults
    public let audit: AuditLogStore
    public let now: () -> Date
    public let configuration: EndpointClient.Configuration

    /// The provider the app wires: the configured loopback endpoint
    /// (validated on every call by the client, never trusted from
    /// init), the standard defaults (where consent lives), and the
    /// shared audit trail.
    public init(endpoint: String = InferenceProvider.endpoint(defaults: .standard),
                model: String = EndpointModelAssist.defaultModelID,
                defaults: UserDefaults = .standard,
                audit: AuditLogStore = AuditLogStore(directory: AuditLogStore.defaultDirectory()),
                now: @escaping () -> Date = { Date() },
                configuration: EndpointClient.Configuration = .standard) {
        self.endpoint = endpoint
        self.model = model
        self.defaults = defaults
        self.audit = audit
        self.now = now
        self.configuration = configuration
    }

    /// Budget-aware wiring for the app layer: the client configuration
    /// (chat budget from settings, short probe) is assembled here, below
    /// the seam, so no layer above ever constructs a client of its own.
    public static func budgeted(defaults: UserDefaults = .standard) -> EndpointModelAssist {
        EndpointModelAssist(configuration: EndpointClient.Configuration(
            chatTimeout: AgentAugmentation.ChatBudget.current(defaults: defaults),
            probeTimeout: 8))
    }

    public func assist(_ request: ModelAssistRequest) async -> Result<ModelAssistAnswer, EndpointCallError> {
        let client = EndpointClient(
            endpoint: endpoint,
            defaults: defaults,
            audit: audit,
            now: now,
            configuration: configuration)
        let messages = [
            ChatMessage(role: "system", content: AgentAugmentation.systemSentence),
            ChatMessage(role: "user", content: request.prompt),
        ]
        switch await client.chat(model: model, messages: messages, temperature: 0) {
        case .success(let completion):
            return .success(ModelAssistAnswer(content: completion.content))
        case .failure(let error):
            return .failure(error)
        }
    }
}

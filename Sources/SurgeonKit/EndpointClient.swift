// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

// MARK: - Consent (the constitution's consent-gated model calls)

/// The consent-gate persistence keys, pinned as the single source of
/// truth shared by the app's provider pane and the check gate — a key
/// string that lives in two places is a key that drifts (the
/// ProviderKeys/OnboardingKeys convention).
public enum ConsentKeys {
    /// True once the surgeon has granted consent for model calls.
    public static let granted = "com.northlatch.kestrel-surgical.model-consent.granted"
    /// When consent was granted (timeIntervalSince1970), recorded with
    /// the grant for the trail — provenance, never permission by itself.
    public static let grantedAt = "com.northlatch.kestrel-surgical.model-consent.granted-at"
}

/// The consent state: granted (with the recorded instant) or not.
/// Absent and withdrawn read identically — no consent, no call.
public struct ModelConsentState: Sendable, Equatable {
    public let granted: Bool
    public let grantedAt: Date?

    public init(granted: Bool, grantedAt: Date?) {
        self.granted = granted
        self.grantedAt = grantedAt
    }
}

/// The consent gate for model calls (constitution §2.1: the model
/// endpoint is loopback-default, consent-gated, audited). Pure
/// UserDefaults state against an injected defaults instance — the app
/// passes .standard, checks pass a test suite. A grant persists across
/// relaunches; withdrawal removes it entirely, so every future call
/// refuses until a new grant is recorded.
public enum ModelConsentStore {

    /// The sentence every consent refusal carries — one constant so the
    /// gate can pin it and callers can match it.
    public static let refusalSentence =
        "No model call was made: model calls require the surgeon's recorded consent, and none is currently granted. Grant consent in the inference settings to allow calls; withdraw it there at any time."

    /// The persisted state. Absent keys read as not-granted; a missing
    /// or corrupt instant never undoes a recorded grant — the grant is
    /// the fact, the instant is provenance.
    public static func state(defaults: UserDefaults) -> ModelConsentState {
        let granted = defaults.bool(forKey: ConsentKeys.granted)
        let instant = defaults.object(forKey: ConsentKeys.grantedAt) as? Double
        return ModelConsentState(
            granted: granted,
            grantedAt: instant.map(Date.init(timeIntervalSince1970:)))
    }

    /// Record consent as of `at` — caller-supplied, the doctrine the
    /// replay log set: the app passes now, checks pass fixed instants.
    public static func grant(defaults: UserDefaults, at: Date = Date()) {
        defaults.set(true, forKey: ConsentKeys.granted)
        defaults.set(at.timeIntervalSince1970, forKey: ConsentKeys.grantedAt)
    }

    /// Withdraw consent. Every future model call refuses until a new
    /// grant is recorded — withdrawal is immediate and total.
    public static func withdraw(defaults: UserDefaults) {
        defaults.removeObject(forKey: ConsentKeys.granted)
        defaults.removeObject(forKey: ConsentKeys.grantedAt)
    }
}

// MARK: - The wire shape

/// One chat message in the OpenAI wire shape — role + content, nothing
/// else. The client is transport only; what a caller puts here is the
/// caller's decision. In this mission the client moves no patient
/// content at all: its only production caller is the provider pane's
/// probe, which sends none (augmentation passes are mission 2.3).
public struct ChatMessage: Codable, Sendable, Equatable {
    public let role: String
    public let content: String

    public init(role: String, content: String) {
        self.role = role
        self.content = content
    }
}

// MARK: - Errors

/// Every way an endpoint call can end, each with its own honest
/// sentence. Core vocabulary: English like the engine's refusals,
/// check-pinned, rendered verbatim by callers — chrome localizes around
/// the sentence, the sentence itself is data.
public enum EndpointCallError: Error, Equatable, Sendable {
    /// Pre-flight refusal — the consent gate or the loopback-only
    /// validation seam. The sentence is the refusing authority's own,
    /// verbatim.
    case refused(String)
    /// Nothing answered at the validated loopback address.
    case connectionRefused(String)
    /// The endpoint stayed silent past the request timeout.
    case timedOut(String)
    /// The endpoint answered, but not with 2xx. The code is carried so
    /// callers and the audit can name it.
    case httpStatus(Int, String)
    /// The endpoint answered 2xx with a body that is not an OpenAI chat
    /// completion — never guessed around.
    case malformedBody(String)
    /// The attempt could not be recorded in the audit trail. An
    /// unaudited model call is a constitution violation, not a success:
    /// the outcome is reported as this refusal, never as the call's own
    /// result.
    case auditRefused(String)

    /// The honest sentence for this outcome.
    public var sentence: String {
        switch self {
        case .refused(let s), .connectionRefused(let s), .timedOut(let s),
             .malformedBody(let s), .auditRefused(let s):
            return s
        case .httpStatus(_, let s):
            return s
        }
    }
}

// MARK: - The client

/// The OpenAI-compatible chat client (mission 2.2): the transport the
/// agent core's future augmentation passes (2.3) will ride. It speaks
/// POST /v1/chat/completions — body exactly {model, messages,
/// temperature}, no streaming this mission — against any
/// standards-conformant local server, and GET /v1/models as the
/// provider pane's Test Connection probe.
///
/// Three invariants are enforced in the client itself and pinned by
/// EndpointClientChecks:
///
/// 1. LOOPBACK ONLY, at the existing seam. Every URL this client can
///    form routes through `InferenceProvider.validatedEndpoint`; a
///    refused endpoint never reaches a socket. Redirects are never
///    followed and the session carries no proxy, so the validated
///    loopback address is the only network path that exists.
/// 2. CONSENT FIRST. Without a recorded grant nothing is composed,
///    connected, or sent — `ModelConsentStore` is the gate, checked
///    before the endpoint is even parsed.
/// 3. EVERY ATTEMPT IS AUDITED, content-free. Each call — probe and
///    chat, success and failure — commits one `modelCall` entry to the
///    audit store: endpoint host:port, model id (the probe carries the
///    literal label `probe` — it names no model by design), request
///    and response byte counts, and the outcome. Labels and counts
///    only; message content never crosses into the trail.
public struct EndpointClient {

    /// Timeouts: a chat call may run a real inference; the probe is a
    /// reachability check. Both bounded, both honest about running out.
    public struct Configuration: Sendable, Equatable {
        public var chatTimeout: TimeInterval
        public var probeTimeout: TimeInterval

        /// Chat budget: a locally-served model on operator hardware can take
    /// well over 10s on its FIRST call after engine start (weights warm,
    /// KV cache empty — observed live: first assist call timed out at
    /// 10s on a cold engine, the next three succeeded). 45s fits a cold
    /// local engine while still refusing a hung one honestly.
    public static let standard = Configuration(chatTimeout: 45, probeTimeout: 8)

        public init(chatTimeout: TimeInterval = 45, probeTimeout: TimeInterval = 8) {
            self.chatTimeout = chatTimeout
            self.probeTimeout = probeTimeout
        }
    }

    /// A successful chat completion: the assistant's message content,
    /// and the response's byte count as it arrived on the wire.
    public struct ChatCompletion: Sendable, Equatable {
        public let content: String
        public let responseBytes: Int
    }

    /// A successful probe: the raw 2xx body — the presenter counts
    /// models from it; the client names none.
    public struct ProbeAnswer: Sendable, Equatable {
        public let body: Data
    }

    /// The exact /v1/chat/completions body: model, messages,
    /// temperature — nothing else this mission.
    private struct ChatRequestBody: Codable {
        let model: String
        let messages: [ChatMessage]
        let temperature: Double
    }

    public let endpoint: String
    public let defaults: UserDefaults
    public let audit: AuditLogStore
    public let now: () -> Date
    public let configuration: Configuration

    /// - Parameters:
    ///   - endpoint: the raw configured endpoint string; it is validated
    ///     through the seam on every call, never trusted from init.
    ///   - defaults: where consent lives (the app passes .standard).
    ///   - audit: the store every attempt commits its content-free entry
    ///     to. Required, not optional — an endpoint call that cannot be
    ///     audited does not happen.
    ///   - now: caller-supplied clock for audit instants (the app passes
    ///     the real clock; checks pass fixed instants).
    public init(endpoint: String,
                defaults: UserDefaults,
                audit: AuditLogStore,
                now: @escaping () -> Date = { Date() },
                configuration: Configuration = .standard) {
        self.endpoint = endpoint
        self.defaults = defaults
        self.audit = audit
        self.now = now
        self.configuration = configuration
    }

    // MARK: Probe

    /// The Test Connection probe: `GET {endpoint}/models` — the cheapest
    /// protocol-level reachability check that proves an OpenAI-compatible
    /// server is listening, without naming or loading any model.
    public func probe() async -> Result<ProbeAnswer, EndpointCallError> {
        await attempt(
            modelLabel: "probe",
            timeout: configuration.probeTimeout,
            composeURL: InferenceProvider.modelsProbeURL,
            operation: "GET /v1/models") { url, timeout in
                var request = URLRequest(url: url)
                request.httpMethod = "GET"
                request.timeoutInterval = timeout
                return request
            } parse: { data in
                // A 2xx body is a live OpenAI-compatible server; whatever
                // shape it carries is the presenter's to read — the probe
                // never guesses further.
                ProbeAnswer(body: data)
            }
    }

    // MARK: Chat

    /// One chat completion: POST /v1/chat/completions with exactly
    /// {model, messages, temperature}, returning the assistant's message
    /// content from the standard response shape.
    public func chat(model: String,
                     messages: [ChatMessage],
                     temperature: Double) async -> Result<ChatCompletion, EndpointCallError> {
        let body: Data
        do {
            body = try JSONEncoder().encode(
                ChatRequestBody(model: model, messages: messages, temperature: temperature))
        } catch {
            // The caller's arguments failed to encode — refuse before any
            // socket exists. A defect is surfaced, never guessed around.
            return audited(
                .failure(.refused(
                    "The chat request could not be encoded as JSON — no call was made. This is a client defect; report it.")),
                modelLabel: model, hostPort: Self.hostPort(of: endpoint),
                requestBytes: 0, responseBytes: 0, outcomeLabel: "refused")
        }
        return await attempt(
            modelLabel: model,
            timeout: configuration.chatTimeout,
            composeURL: InferenceProvider.chatCompletionsURL,
            operation: "POST /v1/chat/completions") { url, timeout in
                var request = URLRequest(url: url)
                request.httpMethod = "POST"
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = body
                request.timeoutInterval = timeout
                return request
            } parse: { data in
                guard let content = Self.decodeCompletion(data) else { return nil }
                return ChatCompletion(content: content, responseBytes: data.count)
            }
    }

    // MARK: The one path every attempt takes

    /// The single attempt path — consent, seam, compose, perform,
    /// audit — so a network path that skips any of them cannot exist.
    private func attempt<Success>(
        modelLabel: String,
        timeout: TimeInterval,
        composeURL: (String) -> URL?,
        operation: String,
        makeRequest: (URL, TimeInterval) -> URLRequest,
        parse: (Data) -> Success?
    ) async -> Result<Success, EndpointCallError> {

        // 1 — Consent first: the constitution's order. No recorded
        //     consent, no call — nothing is composed, connected, or sent.
        guard ModelConsentStore.state(defaults: defaults).granted else {
            return audited(
                .failure(.refused(ModelConsentStore.refusalSentence)),
                modelLabel: modelLabel, hostPort: Self.hostPort(of: endpoint),
                requestBytes: 0, responseBytes: 0, outcomeLabel: "refused")
        }

        // 2 — The loopback-only seam, verbatim. Every URL this client
        //     forms routes through the existing validation; its refusal
        //     sentence is forwarded untouched.
        let validated: String
        switch InferenceProvider.validatedEndpoint(endpoint) {
        case .success(let valid):
            validated = valid
        case .failure(let reason):
            return audited(
                .failure(.refused(reason)),
                modelLabel: modelLabel, hostPort: Self.hostPort(of: endpoint),
                requestBytes: 0, responseBytes: 0, outcomeLabel: "refused")
        }

        // 3 — Compose. The URL builders re-run the same validation; a nil
        //     after a valid verdict is a defect, refused loudly.
        guard let url = composeURL(validated) else {
            return audited(
                .failure(.refused(
                    "The endpoint URL could not be composed from '\(validated)' — no call was made. This is a client defect; report it.")),
                modelLabel: modelLabel, hostPort: Self.hostPort(of: validated),
                requestBytes: 0, responseBytes: 0, outcomeLabel: "refused")
        }
        let request = makeRequest(url, timeout)
        let requestBytes = request.httpBody?.count ?? 0
        let hostPort = Self.hostPort(of: url.absoluteString)

        // 4 — Perform, through the no-proxy, no-redirect session.
        let session = Self.makeSession()
        defer { session.finishTasksAndInvalidate() }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return audited(
                    .failure(.connectionRefused(
                        "The endpoint answered without an HTTP status — no OpenAI-compatible response was returned.")),
                    modelLabel: modelLabel, hostPort: hostPort,
                    requestBytes: requestBytes, responseBytes: data.count, outcomeLabel: "no-status")
            }
            guard (200..<300).contains(http.statusCode) else {
                var sentence = "The endpoint answered HTTP \(http.statusCode) for \(operation) — OpenAI-compatible servers answer 200."
                if (300..<400).contains(http.statusCode) {
                    sentence += " Redirects are never followed: the client connects only to the loopback address the seam validated."
                }
                return audited(
                    .failure(.httpStatus(http.statusCode, sentence)),
                    modelLabel: modelLabel, hostPort: hostPort,
                    requestBytes: requestBytes, responseBytes: data.count,
                    outcomeLabel: "http-\(http.statusCode)")
            }
            guard let parsed = parse(data) else {
                return audited(
                    .failure(.malformedBody(
                        "The endpoint answered 200 with a body that is not an OpenAI chat completion (no choices[0].message.content) — nothing was guessed from it.")),
                    modelLabel: modelLabel, hostPort: hostPort,
                    requestBytes: requestBytes, responseBytes: data.count, outcomeLabel: "malformed")
            }
            return audited(
                .success(parsed),
                modelLabel: modelLabel, hostPort: hostPort,
                requestBytes: requestBytes, responseBytes: data.count, outcomeLabel: "ok")
        } catch {
            let code = (error as NSError).code
            if code == NSURLErrorTimedOut {
                return audited(
                    .failure(.timedOut(
                        "The endpoint at \(hostPort) did not answer within \(Int(timeout)) second\(timeout.rounded() == 1 ? "" : "s") — the call was abandoned.")),
                    modelLabel: modelLabel, hostPort: hostPort,
                    requestBytes: requestBytes, responseBytes: 0, outcomeLabel: "timeout")
            }
            return audited(
                .failure(.connectionRefused(
                    "No OpenAI-compatible server answered at \(hostPort) — the connection was refused. This is expected when no local engine is running; the product works fully without it.")),
                modelLabel: modelLabel, hostPort: hostPort,
                requestBytes: requestBytes, responseBytes: 0, outcomeLabel: "connection-refused")
        }
    }

    // MARK: Audit (content-free, every attempt)

    /// Commit one content-free entry for an attempt and return its
    /// outcome. The detail carries labels and counts ONLY — endpoint
    /// host:port, model id, byte counts, outcome — in the house
    /// `key=value;…` shape. A store refusal surfaces as
    /// `.auditRefused`: an unaudited call is reported as refused, never
    /// as success.
    private func audited<Success>(
        _ outcome: Result<Success, EndpointCallError>,
        modelLabel: String,
        hostPort: String,
        requestBytes: Int,
        responseBytes: Int,
        outcomeLabel: String
    ) -> Result<Success, EndpointCallError> {
        let detail = "endpoint=\(hostPort);model=\(modelLabel);requestBytes=\(requestBytes);responseBytes=\(responseBytes);outcome=\(outcomeLabel)"
        do {
            try audit.append(kind: .modelCall, timestamp: now(), detail: detail)
        } catch {
            return .failure(.auditRefused(
                "The model call could not be recorded in the audit trail (\(error)) — an unaudited call is reported as refused, not as success."))
        }
        return outcome
    }

    // MARK: Response decoding

    /// The standard response shape: choices[0].message.content. Anything
    /// else — undecodable JSON, no choices, no message content — is nil,
    /// which the attempt path reports as malformed, never guessed.
    private static func decodeCompletion(_ data: Data) -> String? {
        struct Body: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable { let content: String? }
                let message: Message?
            }
            let choices: [Choice]?
        }
        guard let body = try? JSONDecoder().decode(Body.self, from: data) else { return nil }
        return body.choices?.first?.message?.content
    }

    // MARK: Session (no proxy, no redirects)

    /// The only session this client speaks through:
    /// - `connectionProxyDictionary` emptied — a system proxy would be a
    ///   network path around the loopback address the seam validated;
    /// - a delegate that answers `nil` to every redirect — a 3xx from
    ///   the loopback server surfaces as its own honest non-2xx status,
    ///   and no second connection to anywhere else can ever open.
    private static func makeSession() -> URLSession {
        final class NeverFollowRedirects: NSObject, URLSessionTaskDelegate {
            func urlSession(_ session: URLSession,
                            task: URLSessionTask,
                            willPerformHTTPRedirection response: HTTPURLResponse,
                            newRequest request: URLRequest,
                            completionHandler: @escaping (URLRequest?) -> Void) {
                completionHandler(nil)
            }
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.connectionProxyDictionary = [:]
        return URLSession(configuration: configuration,
                          delegate: NeverFollowRedirects(),
                          delegateQueue: nil)
    }

    // MARK: Host:port

    /// "host:port" for the audit trail — the endpoint's authority only,
    /// never its path or query. Unparseable input reads back as "-",
    /// never a guess.
    static func hostPort(of endpoint: String) -> String {
        guard let components = URLComponents(string: endpoint),
              let host = components.host, !host.isEmpty else { return "-" }
        let port = components.port ?? (components.scheme?.lowercased() == "https" ? 443 : 80)
        return "\(host):\(port)"
    }
}

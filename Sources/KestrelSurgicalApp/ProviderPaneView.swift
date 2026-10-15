// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import SurgeonKit
import SwiftUI

/// Settings pane: the locally configured OpenAI-compatible endpoint
/// (docs/inference-plan.md §3, ADR-003 §4). Configuration only — the
/// verification pass that will consume this endpoint is future work; the
/// deterministic core never calls a model today, with or without this
/// setting. The pane says the local-only posture plainly and offers no
/// cloud option, because none exists.
struct ProviderPaneView: View {
    @StateObject private var probe = ProviderProbe()
    @State private var endpointText = InferenceProvider.endpoint(defaults: .standard)
    @State private var savedConfirmation = false

    private var validation: Result<String, String> {
        InferenceProvider.validatedEndpoint(endpointText)
    }

    private var savedEndpoint: String {
        InferenceProvider.endpoint(defaults: .standard)
    }

    var body: some View {
        Form {
            Section {
                header
                endpointRow
                if case .failure(let reason) = validation {
                    Label(reason, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
                probeStatus
                actionRow
            } footer: {
                doctrineFooter
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 430)
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text("Inference")
                    .font(.title3.bold())
                localityBadge
            }
            Text("Local endpoint for verification passes only")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .padding(.bottom, 2)
    }

    /// Loopback endpoints wear the local-only badge; anything else gets the
    /// plain statement that it is not a local address — the posture is
    /// stated, never silently stretched.
    @ViewBuilder
    private var localityBadge: some View {
        if InferenceProvider.isLoopback(savedEndpoint) {
            Label("Local only — nothing leaves this Mac", systemImage: "lock.shield")
                .font(.caption.bold())
                .foregroundStyle(.green)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.green.opacity(0.12)))
                .overlay(Capsule().strokeBorder(Color.green.opacity(0.5)))
                .help("The configured endpoint is a loopback address on this Mac")
        } else {
            Label("Not a loopback address — local-only posture", systemImage: "exclamationmark.shield.fill")
                .font(.caption.bold())
                .foregroundStyle(.orange)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.orange.opacity(0.12)))
                .overlay(Capsule().strokeBorder(Color.orange.opacity(0.5)))
                .help("The configured host is not on this Mac; the product posture is local-only")
        }
    }

    // MARK: - Endpoint editing

    private var endpointRow: some View {
        HStack(spacing: 10) {
            TextField("Endpoint", text: $endpointText)
                .textFieldStyle(.roundedBorder)
                .onSubmit(save)
            Button("Save", action: save)
                .disabled(isUnchangedOrInvalid)
                .help("Validate and store the endpoint")
        }
    }

    private var isUnchangedOrInvalid: Bool {
        guard case .success(let valid) = validation else { return true }
        return valid == savedEndpoint
    }

    private func save() {
        guard case .success = InferenceProvider.setEndpoint(endpointText, defaults: .standard) else { return }
        if case .success(let valid) = validation {
            endpointText = valid
        }
        savedConfirmation = true
    }

    private func reset() {
        InferenceProvider.resetEndpoint(defaults: .standard)
        endpointText = InferenceProvider.defaultEndpoint
        savedConfirmation = true
    }

    // MARK: - Probe

    /// True when the field currently holds a refused value.
    private var isInvalid: Bool {
        if case .failure = validation { return true }
        return false
    }

    /// Test Connection exercises the endpoint exactly as a verification
    /// pass would: the protocol-level `GET {endpoint}/models` — proving an
    /// OpenAI-compatible server answers, without naming or loading a model.
    private var probeStatus: some View {
        HStack(spacing: 10) {
            Button {
                if case .success(let valid) = validation {
                    probe.test(endpoint: valid)
                }
            } label: {
                if probe.phase == .testing {
                    Text("Testing…")
                } else {
                    Text("Test Connection")
                }
            }
            .disabled(isInvalid || probe.phase == .testing)
            switch probe.phase {
            case .idle:
                if savedConfirmation {
                    Text("Saved.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    Text("No server is contacted until you test.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            case .testing:
                Text("Contacting the endpoint…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            case .reachable(let detail):
                Label(detail, systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            case .unreachable(let detail):
                Label(detail, systemImage: "xmark.octagon.fill")
                    .foregroundStyle(.orange)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var actionRow: some View {
        HStack {
            Button("Reset to Default") { reset() }
                .help("Return to \(InferenceProvider.defaultEndpoint)")
            Spacer()
        }
    }

    // MARK: - Doctrine

    private var doctrineFooter: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("This endpoint is used only for verification passes against an OpenAI-compatible server you run locally (ADR-003 §4: protocol-level, never a build-time dependency). Operative notes, CPT suggestions, and knowledge-base answers are produced entirely by the deterministic core on this Mac — none of them call a model, and none of them change when this endpoint is unreachable.")
            Text("There are no cloud options, and the field enforces it: only loopback addresses on this Mac (localhost, 127.x.x.x, ::1) can be saved — anything else is refused. Local servers need no API key — none is stored.")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The connection probe: one `GET {endpoint}/models` request, surfaced
/// verbatim. This is the app's only network touch, it fires only when the
/// operator clicks Test Connection, and it targets whatever endpoint the
/// operator configured. URL composition lives in SurgeonKit
/// (`InferenceProvider.modelsProbeURL`) where the check gate can pin it;
/// this controller only performs the request and reports what happened.
@MainActor
final class ProviderProbe: ObservableObject {
    enum Phase: Equatable {
        case idle
        case testing
        case reachable(String)
        case unreachable(String)
    }

    @Published private(set) var phase: Phase = .idle

    func test(endpoint: String) {
        guard let url = InferenceProvider.modelsProbeURL(for: endpoint) else {
            phase = .unreachable("The endpoint is not a valid http(s) URL.")
            return
        }
        phase = .testing
        Task {
            var request = URLRequest(url: url)
            request.timeoutInterval = 4
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    phase = .unreachable("The endpoint answered without an HTTP status.")
                    return
                }
                guard (200..<300).contains(http.statusCode) else {
                    phase = .unreachable("The server answered HTTP \(http.statusCode) — an OpenAI-compatible server should return 200 for GET /models.")
                    return
                }
                let count = Self.modelCount(in: data)
                let detail = count.map { "Reachable — server lists \($0) model(s) at \(url.absoluteString)." }
                    ?? "Reachable at \(url.absoluteString)."
                phase = .reachable(detail)
            } catch {
                phase = .unreachable("No OpenAI-compatible server answered at \(url.absoluteString) — \(error.localizedDescription). This is expected if no local engine is running; the product works fully without it.")
            }
        }
    }

    /// Count `{"data": […]}` entries if the body is the OpenAI-compatible
    /// model list; nil when the JSON is another shape — reported as plain
    /// reachability, never guessed further.
    private static func modelCount(in data: Data) -> Int? {
        guard let body = try? JSONDecoder().decode(ModelList.self, from: data) else { return nil }
        return body.data.count
    }

    private struct ModelList: Decodable {
        let data: [ModelEntry]
    }

    private struct ModelEntry: Decodable {
        let id: String?
    }
}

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
    @EnvironmentObject var chrome: ChromeLanguage
    @ObservedObject var ner: NERModelController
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
            nerModelSection
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 520)
        .task { await ner.ensureProbed() }
    }

    // MARK: - Neural NER model (mission 2.6: the operator-owned artifact)

    /// The artifact state surface: installed/verified-by-hash vs absent,
    /// the operator's install path spelled out, and NO fetch — the app
    /// never downloads a model; the operator places it by hand.
    private var nerModelSection: some View {
        Section {
            nerModelStateRow
            nerModelPathRow
        } header: {
            Text(chrome.s(.nerModelSectionTitle))
        } footer: {
            Text(chrome.s(.nerModelPathCaption))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var nerModelStateRow: some View {
        switch ner.state {
        case .absent:
            Label(chrome.s(.nerModelAbsentLine), systemImage: "shield.fill")
                .foregroundStyle(.secondary)
                .font(.callout)
        case .presentHashMismatch:
            Label(chrome.s(.nerModelMismatchLine), systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        case .verified:
            if ner.loadFailure != nil {
                Label(chrome.s(.nerModelLoadFailedLine), systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Label(chrome.s(.nerModelVerifiedLine), systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green)
                    .font(.callout)
            }
        case nil:
            Text(chrome.s(.settingsTesting))
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private var nerModelPathRow: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(chrome.s(.nerModelPathLabel))
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(ner.displayPath)
                .font(.system(.callout, design: .monospaced))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text(chrome.s(.settingsInference))
                    .font(.title3.bold())
                localityBadge
            }
            Text(chrome.s(.settingsEndpointCaption))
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
            Label(chrome.s(.settingsLoopbackGood), systemImage: "lock.shield")
                .font(.caption.bold())
                .foregroundStyle(.green)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.green.opacity(0.12)))
                .overlay(Capsule().strokeBorder(Color.green.opacity(0.5)))
                .help("The configured endpoint is a loopback address on this Mac")
        } else {
            Label(chrome.s(.settingsLoopbackBad), systemImage: "exclamationmark.shield.fill")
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
            TextField(chrome.s(.settingsEndpointField), text: $endpointText)
                .textFieldStyle(.roundedBorder)
                .onSubmit(save)
            Button(chrome.s(.settingsSave), action: save)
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
                    probe.test(endpoint: valid, copy: ProviderProbe.Copy(
                        badURL: chrome.s(.settingsBadURL),
                        noStatus: chrome.s(.settingsNoStatus),
                        reachableModels: chrome.s(.settingsReachableModels),
                        reachable: chrome.s(.settingsReachable),
                        unreachableSuffix: chrome.s(.settingsUnreachableSuffix)))
                }
            } label: {
                if probe.phase == .testing {
                    Text(chrome.s(.settingsTesting))
                } else {
                    Text(chrome.s(.settingsTestButton))
                }
            }
            .disabled(isInvalid || probe.phase == .testing)
            switch probe.phase {
            case .idle:
                if savedConfirmation {
                    Text(chrome.s(.settingsSaved))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    Text(chrome.s(.settingsNoContact))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            case .testing:
                Text(chrome.s(.settingsContacting))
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
            Button(chrome.s(.settingsReset)) { reset() }
                .help(chrome.s(.settingsResetHelp))
            Spacer()
        }
    }

    // MARK: - Doctrine

    private var doctrineFooter: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(chrome.s(.settingsBodyOne))
            Text(chrome.s(.settingsBodyTwo))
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

    /// The localized sentences the probe reports with — supplied by the
    /// view at call time so this controller owns transport only, never
    /// chrome.
    struct Copy {
        let badURL: String
        let noStatus: String
        let reachableModels: String
        let reachable: String
        let unreachableSuffix: String
    }

    func test(endpoint: String, copy: Copy) {
        guard let url = InferenceProvider.modelsProbeURL(for: endpoint) else {
            phase = .unreachable(copy.badURL)
            return
        }
        phase = .testing
        Task {
            var request = URLRequest(url: url)
            request.timeoutInterval = 4
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    phase = .unreachable(copy.noStatus)
                    return
                }
                guard (200..<300).contains(http.statusCode) else {
                    phase = .unreachable("HTTP \(http.statusCode) — OpenAI-compatible: 200 for GET /models.")
                    return
                }
                let count = Self.modelCount(in: data)
                // Localized sentence + the URL verbatim (a URL is data,
                // not prose).
                let detail = count.map { "\(copy.reachableModels) \(url.absoluteString) (\($0))." }
                    ?? "\(copy.reachable) \(url.absoluteString)."
                phase = .reachable(detail)
            } catch {
                phase = .unreachable("\(copy.unreachableSuffix) (\(url.absoluteString) — \(error.localizedDescription))")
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

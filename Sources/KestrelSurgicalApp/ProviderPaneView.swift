// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import SurgeonKit
import SwiftUI

/// Settings pane: the locally configured OpenAI-compatible endpoint
/// (docs/inference-plan.md §3, ADR-003 §4) and the consent gate every
/// model call answers to (mission 2.2). Configuration and consent only —
/// the verification pass that will consume this endpoint is future
/// work; the deterministic core never calls a model today, with or
/// without this setting. The pane says the local-only posture plainly
/// and offers no cloud option, because none exists.
struct ProviderPaneView: View {
    @EnvironmentObject var chrome: ChromeLanguage
    @ObservedObject var ner: NERModelController
    @StateObject private var probe = ProviderProbe()
    @State private var endpointText = InferenceProvider.endpoint(defaults: .standard)
    @State private var savedConfirmation = false
    @State private var strictness = AgentAugmentation.Strictness.current(defaults: .standard)
    @State private var chatBudget = AgentAugmentation.ChatBudget.current(defaults: .standard)
    @State private var consent = ModelConsentStore.state(defaults: .standard)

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
            Section {
                consentState
                consentAction
            } header: {
                Text(chrome.s(.settingsConsentTitle))
                    .font(.headline)
            } footer: {
                Text(chrome.s(.settingsConsentCaption))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            aiValidationSection
            nerModelSection
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 560)
        .task { await ner.ensureProbed() }
        .onChange(of: strictness) { AgentAugmentation.Strictness.set($0) }
        .onChange(of: chatBudget) { AgentAugmentation.ChatBudget.set($0) }
    }

    // MARK: - AI answer validation (the operator's dials)

    /// Strictness and patience, the operator's own knobs: strict is
    /// the original gate the product shipped with; loose is the
    /// testing mode that keeps every good line. The budget is how
    /// long the app waits for the model — 45s shipped default, up to
    /// 600s for large CPU models.
    private var aiValidationSection: some View {
        Section {
            Picker(chrome.s(.augStrictnessLabel), selection: $strictness) {
                Text(chrome.s(.augStrictnessStrict)).tag(AgentAugmentation.Strictness.strict)
                Text(chrome.s(.augStrictnessLoose)).tag(AgentAugmentation.Strictness.loose)
            }
            Stepper(value: $chatBudget, in: AgentAugmentation.ChatBudget.range, step: 5) {
                Text("\(chrome.s(.augBudgetLabel)): \(Int(chatBudget)) s")
            }
        } header: {
            Text(chrome.s(.augValidationTitle))
                .font(.headline)
        } footer: {
            Text(chrome.s(.augValidationCaption))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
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

    // MARK: - Consent (mission 2.2)

    /// The consent state, stated plainly: granted (calls may proceed) or
    /// not (no call will be made). The label mirrors what the client
    /// itself enforces — the pane has no say in the matter; it only
    /// records the surgeon's decision.
    @ViewBuilder
    private var consentState: some View {
        if consent.granted {
            Label(chrome.s(.settingsConsentGranted), systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .font(.callout)
        } else {
            Label(chrome.s(.settingsConsentAbsent), systemImage: "lock.fill")
                .foregroundStyle(.secondary)
                .font(.callout)
        }
    }

    private var consentAction: some View {
        HStack {
            if consent.granted {
                Button(chrome.s(.settingsConsentWithdraw), action: withdrawConsent)
                    .help(chrome.s(.settingsConsentWithdrawHelp))
            } else {
                Button(chrome.s(.settingsConsentGrant), action: grantConsent)
                    .help(chrome.s(.settingsConsentGrantHelp))
            }
            Spacer()
        }
    }

    private func grantConsent() {
        ModelConsentStore.grant(defaults: .standard)
        consent = ModelConsentStore.state(defaults: .standard)
    }

    private func withdrawConsent() {
        ModelConsentStore.withdraw(defaults: .standard)
        consent = ModelConsentStore.state(defaults: .standard)
    }

    // MARK: - Probe

    /// True when the field currently holds a refused value.
    private var isInvalid: Bool {
        if case .failure = validation { return true }
        return false
    }

    /// Test Connection exercises the endpoint exactly as a verification
    /// pass would: the protocol-level `GET {endpoint}/models` through the
    /// REAL SurgeonKit client — proving an OpenAI-compatible server
    /// answers, without naming or loading a model. The client enforces
    /// consent, the loopback seam, timeouts, and the audit entry; this
    /// view only renders what came back.
    private var probeStatus: some View {
        HStack(spacing: 10) {
            Button {
                if case .success(let valid) = validation {
                    probe.test(endpoint: valid, copy: ProviderProbe.Copy(
                        reachableModels: chrome.s(.settingsReachableModels),
                        reachable: chrome.s(.settingsReachable)))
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

/// The connection probe: one `GET {endpoint}/models` through the REAL
/// SurgeonKit client (`EndpointClient` — the same transport a
/// verification pass will ride), surfaced verbatim. This controller owns
/// presentation only: the client enforces the consent gate, the
/// loopback-only validation seam, timeouts, and the content-free audit
/// entry every attempt commits. URL composition stays in SurgeonKit
/// (`InferenceProvider.modelsProbeURL`) where the check gate can pin it;
/// the app layer performs no networking of its own.
@MainActor
final class ProviderProbe: ObservableObject {
    enum Phase: Equatable {
        case idle
        case testing
        case reachable(String)
        case unreachable(String)
    }

    @Published private(set) var phase: Phase = .idle

    /// The localized sentences the probe reports success with — supplied
    /// by the view at call time so this controller owns transport only,
    /// never chrome. Failure sentences come from the client verbatim:
    /// core refusal vocabulary is data, like the URL, not chrome.
    struct Copy {
        let reachableModels: String
        let reachable: String
    }

    func test(endpoint: String, copy: Copy) {
        phase = .testing
        let client = EndpointClient(
            endpoint: endpoint,
            defaults: .standard,
            audit: AuditLogStore(directory: AuditLogStore.defaultDirectory()))
        Task {
            let outcome = await client.probe()
            guard let url = InferenceProvider.modelsProbeURL(for: endpoint) else { return }
            switch outcome {
            case .success(let answer):
                let count = Self.modelCount(in: answer.body)
                // Localized sentence + the URL verbatim (a URL is data,
                // not prose).
                let detail = count.map { "\(copy.reachableModels) \(url.absoluteString) (\($0))." }
                    ?? "\(copy.reachable) \(url.absoluteString)."
                phase = .reachable(detail)
            case .failure(let error):
                // Honest red, verbatim: the client's sentence names what
                // happened (consent, seam, connection, status, timeout).
                phase = .unreachable(error.sentence)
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

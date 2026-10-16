// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import SurgeonKit
import SwiftUI

// Mission 2.4 — the Model Manager surface: Settings ▸ Models. It shows
// the check-pinned catalog (artifact facts, the honest VRAM/RAM
// guidance, and each entry's G-gate badge — the exit demo is "pick a
// model; the badge shows its gate status"), and it drives the
// SurgeonKit artifact store for operator-initiated downloads. The pane
// performs NO networking of its own — the store owns transport, pinned
// by check — and NOTHING here loads or executes a model: the manager
// manages artifacts only (inference wiring is mission 2.3+).

/// The Settings window's panes behind ⌘,: the existing inference pane
/// first (unchanged), the Model Manager second, the Procedure Manager
/// third (mission 3.1 — the practice's own procedures), the Practice
/// tab fourth (mission 4.1 — profile + surgeon roster, the roster
/// feeding de-identification), the Admin Console fifth (mission 4.2 —
/// role-gated, show-only), the Data pane sixth (mission 4.4 —
/// backup, restore, retention, wipe), and the License tab seventh
/// (mission 4.3 — import a license file, see the entitlement it
/// grants, fail-open-to-trial).
struct SettingsTabsView: View {
    @EnvironmentObject var chrome: ChromeLanguage
    @ObservedObject var ner: NERModelController
    @ObservedObject var procedures: ProcedureLibraryController
    @ObservedObject var practice: PracticeSettingsController
    @ObservedObject var data: DataLifecycleController
    @ObservedObject var license: LicenseController

    var body: some View {
        TabView {
            ProviderPaneView(ner: ner)
                .tabItem { Label(chrome.s(.settingsInferenceTab), systemImage: "network") }
            ModelManagerPaneView()
                .tabItem { Label(chrome.s(.settingsModelsTab), systemImage: "shippingbox") }
            ProcedureManagerPaneView(controller: procedures)
                .tabItem { Label(chrome.s(.settingsProceduresTab), systemImage: "list.bullet.rectangle") }
            PracticePaneView(controller: practice)
                .tabItem { Label(chrome.s(.settingsPracticeTab), systemImage: "person.2") }
            AdminConsolePaneView()
                .tabItem { Label(chrome.s(.settingsAdminTab), systemImage: "lock.shield") }
            DataLifecyclePaneView(controller: data)
                .tabItem { Label(chrome.s(.settingsDataTab), systemImage: "externaldrive") }
            LicensePaneView(controller: license)
                .tabItem { Label(chrome.s(.settingsLicenseTab), systemImage: "key") }
        }
    }
}

/// The pane's model: the SurgeonKit artifact store plus the live
/// per-entry state, refreshed from disk (the store derives states from
/// files alone — no network on refresh, pinned by check).
@MainActor
final class ModelManagerModel: ObservableObject {
    let store = ModelArtifactStore()
    let machine = HostMachineProfile.current()
    @Published var states: [String: ModelArtifactState] = [:]
    @Published var livePhase: [String: ModelArtifactPhase] = [:]
    @Published var failureSentence: [String: String] = [:]

    init() {
        refreshStates()
    }

    /// Re-read every entry's state from disk. Zero network activity.
    func refreshStates() {
        var next: [String: ModelArtifactState] = [:]
        for entry in store.catalog {
            next[entry.id] = store.state(of: entry)
        }
        states = next
    }

    /// The operator's explicit download command — the ONLY action that
    /// can start network activity, and only through the store.
    func download(_ entry: ModelCatalogEntry) {
        guard livePhase[entry.id] == nil else { return }
        failureSentence[entry.id] = nil
        livePhase[entry.id] = .downloading(file: entry.files.first?.name ?? entry.id)
        Task {
            let result = await store.download(entry) { [weak self] phase in
                Task { @MainActor in
                    self?.livePhase[entry.id] = phase
                }
            }
            let failure: String?
            if case .failure(let error) = result {
                failure = error.sentence
            } else {
                failure = nil
            }
            livePhase[entry.id] = nil
            failureSentence[entry.id] = failure
            refreshStates()
        }
    }
}

struct ModelManagerPaneView: View {
    @EnvironmentObject var chrome: ChromeLanguage
    @StateObject private var model = ModelManagerModel()

    var body: some View {
        Form {
            Section {
                Text(chrome.s(.modelsIntro))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(model.store.catalog) { entry in
                Section {
                    specRow(entry)
                    badgeRow(entry)
                    guidanceRow(entry)
                    stateRow(entry)
                    downloadRow(entry)
                } header: {
                    Text(entry.name)
                        .font(.headline)
                }
            }
            Section {
                Text(pathNote())
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
        .formStyle(.grouped)
        .frame(width: 620, height: 660)
    }

    // MARK: - Rows

    /// The artifact facts, from the pinned catalog data: quantization,
    /// parameters, disk size, context, license.
    private func specRow(_ entry: ModelCatalogEntry) -> some View {
        Text(specLine(entry))
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The G-gate badge: gate, status label, and the evidence line the
    /// status rests on — rendered verbatim as data (check-pinned truth,
    /// the engine-refusal doctrine; chrome localizes around it).
    private func badgeRow(_ entry: ModelCatalogEntry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(chrome.s(.modelsBadgeHeading))
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Label(entry.badge.label, systemImage: badgeSymbol(entry.badge.status))
                    .font(.caption.bold())
                    .foregroundStyle(badgeColor(entry.badge.status))
            }
            Text("\(entry.badge.gate) — \(entry.badge.evidence)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The honest VRAM/RAM guidance against this machine — verdict and
    /// numbers, rendered verbatim as data.
    private func guidanceRow(_ entry: ModelCatalogEntry) -> some View {
        let guidance = entry.guidance(for: model.machine)
        return Label(guidance.detail,
                     systemImage: guidance.verdict == .impractical ? "exclamationmark.triangle.fill" : "memorychip")
            .font(.callout)
            .foregroundStyle(guidance.verdict == .impractical ? Color.orange : Color.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The lifecycle state: absent / downloading / verifying /
    /// verified-ready, or the refusal sentence verbatim when corrupt.
    @ViewBuilder
    private func stateRow(_ entry: ModelCatalogEntry) -> some View {
        if model.livePhase[entry.id] != nil {
            Label(liveStateText(entry), systemImage: "arrow.down.circle")
                .font(.callout)
                .foregroundStyle(.secondary)
        } else if let failure = model.failureSentence[entry.id] {
            VStack(alignment: .leading, spacing: 4) {
                Text(chrome.s(.modelsStateCorruptRefusedPrefix))
                    .font(.caption.bold())
                    .foregroundStyle(.orange)
                Text(failure)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            switch model.states[entry.id] ?? .absent {
            case .corruptRefused(let sentence):
                VStack(alignment: .leading, spacing: 4) {
                    Text(chrome.s(.modelsStateCorruptRefusedPrefix))
                        .font(.caption.bold())
                        .foregroundStyle(.orange)
                    Text(sentence)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            case .verifiedReady:
                Label(chrome.s(.modelsStateVerifiedReady), systemImage: "checkmark.seal.fill")
                    .font(.callout)
                    .foregroundStyle(.green)
            case .downloading:
                Label(chrome.s(.modelsStateDownloading), systemImage: "arrow.down.circle.dotted")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            case .absent:
                Label(chrome.s(.modelsStateAbsent), systemImage: "tray")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            case .verifying:
                Label(chrome.s(.modelsStateVerifying), systemImage: "checkmark.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// The operator's download command. Enabled unless an operator
    /// action is already in flight or the artifact is verified — a
    /// verified artifact needs nothing.
    private func downloadRow(_ entry: ModelCatalogEntry) -> some View {
        Button(chrome.s(.modelsDownloadButton)) {
            model.download(entry)
        }
        .disabled(model.livePhase[entry.id] != nil
                  || model.states[entry.id] == .verifiedReady)
        .help(chrome.s(.modelsDownloadButton))
    }

    // MARK: - Composed strings (data, per the table's format keys)

    private func specLine(_ entry: ModelCatalogEntry) -> String {
        let size = ByteCountFormatter.string(fromByteCount: Int64(entry.totalByteCount), countStyle: .file)
        let params = NumberFormatter.localizedString(from: NSNumber(value: entry.parameterCountMillions), number: .decimal)
        if let context = entry.contextWindowTokens {
            let tokens = NumberFormatter.localizedString(from: NSNumber(value: context), number: .decimal)
            return String(format: chrome.s(.modelsSpecFormat),
                          entry.quantization, params, size, tokens, entry.license)
        }
        return String(format: chrome.s(.modelsSpecFormatNoContext),
                      entry.quantization, params, size, entry.license)
    }

    private func liveStateText(_ entry: ModelCatalogEntry) -> String {
        switch model.livePhase[entry.id] {
        case .verifying: return chrome.s(.modelsStateVerifying)
        default: return chrome.s(.modelsStateDownloading)
        }
    }

    private func pathNote() -> String {
        String(format: chrome.s(.modelsPathNote), model.store.directory.path)
    }

    // MARK: - Badge styling (semantic colors only)

    private func badgeSymbol(_ status: ModelGateBadgeStatus) -> String {
        switch status {
        case .notEvaluated: return "circle.dashed"
        case .notYetPrimary: return "clock.badge.exclamationmark"
        }
    }

    private func badgeColor(_ status: ModelGateBadgeStatus) -> Color {
        switch status {
        case .notEvaluated: return .secondary
        case .notYetPrimary: return .orange
        }
    }
}

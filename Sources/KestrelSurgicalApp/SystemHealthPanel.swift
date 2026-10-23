// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import MedKitNER
import Speech
import SurgeonKit
import SwiftUI

/// The operator's one-glance system health (Pass E): every failure
/// mode that ever bit a human on this machine, surfaced BEFORE a human
/// finds it. Six probes, one screen, honest states only — each row is
/// either OK (with its evidence) or carries the exact sentence that
/// names what to do. Nothing here decides anything: it reports.
@MainActor
final class SystemHealthController: ObservableObject {

    struct Row: Identifiable, Equatable {
        let id: String
        let ok: Bool
        let sentence: String
    }

    @Published private(set) var rows: [Row] = []
    @Published private(set) var probing = false

    /// Probe everything. Cheap checks run synchronously; the engine
    /// probe is bounded by the client's own timeout. Every sentence is
    /// selectable where rendered — support means copyable.
    func probeAll() {
        probing = true
        defer { probing = false }

        var out: [Row] = []

        // 1. EULA consent — recorded and current?
        let eulaOK = EULAAcceptanceStore.isAccepted(at: EULAAcceptanceStore.defaultDirectory())
        out.append(Row(id: "eula", ok: eulaOK,
                       sentence: eulaOK ? "Accepted (current template)." : "Not accepted — the acceptance gate stands until the current terms are recorded."))

        // 2. Case store — can the encrypted store actually unlock AND load?
        // Constructing CaseStore proves nothing (its init cannot fail), so
        // the probe runs a real load: it decrypts the manifest and every
        // indexable case, quarantining damage — a refusal surfaces here.
        if let key = try? CaseStoreKeychain.loadOrCreateKey(),
           (try? CaseStore(directory: CaseStore.defaultDirectory(), key: key).load()) != nil {
            out.append(Row(id: "store", ok: true, sentence: "Case store unlocked and loaded (0600 file custody)."))
        } else {
            out.append(Row(id: "store", ok: false,
                           sentence: "Case store refused to unlock — key custody failed; see Help ▸ Known Issues."))
        }

        // 3. Clinical-entity battery — verified artifacts?
        let battery = ClinicalEntityBattery.states()
        let batteryOK = battery.allSatisfy { if case .verified = $0 { return true }; return false }
        let failed = battery.compactMap { state -> String? in
            if case .absent(let domain, _, _) = state { return "\(domain.rawValue): absent" }
            if case .hashMismatch(let domain, _, _) = state { return "\(domain.rawValue): checksum mismatch" }
            return nil
        }
        out.append(Row(id: "battery", ok: batteryOK,
                       sentence: batteryOK ? "OpenMed 3 battery verified (disease/anatomy/chemical)."
                                           : "Battery not verified: \(failed.joined(separator: ", ")) — assist chips stay off, the deterministic floor is unaffected."))

        // 4. Dictation — on-device speech ready? (permission resolved
        // LIVE, never assumed; the row lands when the async answer does)
        let recognizer = SFSpeechRecognizer()
        Task { @MainActor in
            let permission = await DictationController.currentPermission()
            let readiness = DictationAvailability.readiness(
                permission: permission,
                onDeviceSupported: recognizer?.supportsOnDeviceRecognition ?? false,
                recognizerPresent: recognizer != nil)
            var ok = false
            if case .ready = readiness { ok = true }
            self.rows.append(Row(id: "dictation", ok: ok,
                                 sentence: ok ? "On-device dictation ready (permission granted)."
                                              : "Dictation not ready — permission or the on-device speech model (System Settings ▸ Keyboard ▸ Dictation), then re-probe."))
        }

        // 5. License — trial or licensed, honestly stated.
        let inspection = LicenseValidator.inspect(
            LicenseFileStore.persistedContents(at: LicenseFileStore.defaultDirectory()), now: Date())
        if case .licensed(let claims) = inspection.entitlement {
            out.append(Row(id: "license", ok: true,
                           sentence: "Licensed: \(claims.licensee). Fail-open-to-trial stands regardless."))
        } else {
            out.append(Row(id: "license", ok: true,
                           sentence: "Trial mode (fail-open-to-trial: clinical work is never blocked by licensing)."))
        }

        rows = out

        // 6. Engine — async, bounded; lands when it lands.
        let client = EndpointClient(
            endpoint: InferenceProvider.defaultEndpoint,
            defaults: .standard,
            audit: AuditLogStore(directory: AuditLogStore.defaultDirectory()))
        Task { @MainActor in
            let sentence: String
            let ok: Bool
            switch await client.probe() {
            case .success:
                ok = true
                sentence = "Engine reachable at \(InferenceProvider.defaultEndpoint) — model assist available."
            case .failure(let error):
                ok = false
                sentence = "Engine not reachable: \(error.sentence) The app is fully functional without it."
            }
            self.rows.append(Row(id: "engine", ok: ok, sentence: sentence))
        }
    }
}

/// The panel: rows of state, selectable sentences, re-probe button.
/// Role-gated by the console it lives in.
struct SystemHealthPanel: View {
    @EnvironmentObject var chrome: ChromeLanguage
    @StateObject private var controller = SystemHealthController()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(chrome.s(.healthHeading))
                    .font(.headline)
                Spacer()
                Button(chrome.s(.healthReprobe)) { controller.probeAll() }
                    .disabled(controller.probing)
                if controller.probing { ProgressView().controlSize(.small) }
            }
            if controller.rows.isEmpty {
                Text(chrome.s(.healthEmpty))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ForEach(controller.rows) { row in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: row.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(row.ok ? .green : .orange)
                    Text(row.sentence)
                        .font(.callout)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .onAppear { if controller.rows.isEmpty { controller.probeAll() } }
    }
}

// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import SurgeonKit
import SwiftUI

/// PS-1 — the local-anesthetic dose sheet: the surgeon's live toxicity
/// interlock. Pick agent, weight, concentration, planned volume; the
/// engine computes the verdict against the published ceiling and the
/// sentence renders verbatim — including a REFUSED that cannot be
/// clicked past into a recording. The sentence is selectable text:
/// copy it into the record, the anesthesia log, or a colleague's
/// message. This sheet computes and states; it never prescribes.
struct LADoseSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var chrome: ChromeLanguage

    @State private var agent: LocalAnestheticDosing.Agent = .lidocainePlain
    @State private var weightText = ""
    @State private var concentrationMgPerMl: Double = 10
    @State private var volumeText = ""
    @State private var recorded = false

    private var weightKg: Double { Double(weightText.replacingOccurrences(of: ",", with: ".")) ?? 0 }
    private var volumeMl: Double { Double(volumeText.replacingOccurrences(of: ",", with: ".")) ?? 0 }

    private var verdict: LocalAnestheticDosing.Verdict {
        LocalAnestheticDosing.verdict(agent: agent, concentrationMgPerMl: concentrationMgPerMl,
                                      volumeMl: volumeMl, weightKg: weightKg)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(chrome.s(.laDoseTitle))
                    .font(.title3.bold())
                Spacer()
                Button(chrome.s(.laDoseDone)) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(12)
            Divider()
            Form {
                Section(chrome.s(.laDoseInputs)) {
                    Picker(chrome.s(.laDoseAgent), selection: $agent) {
                        ForEach(LocalAnestheticDosing.Agent.allCases) { a in
                            Text(a.rawValue).tag(a)
                        }
                    }
                    TextField(chrome.s(.laDoseWeight), text: $weightText)
                        .textFieldStyle(.roundedBorder)
                    Picker(chrome.s(.laDoseConcentration), selection: $concentrationMgPerMl) {
                        Text("0.5% (5 mg/mL)").tag(5.0)
                        Text("1% (10 mg/mL)").tag(10.0)
                        Text("2% (20 mg/mL)").tag(20.0)
                        Text("0.25% (2.5 mg/mL)").tag(2.5)
                        Text("0.5% bupi (5 mg/mL)").tag(5.0)
                    }
                    TextField(chrome.s(.laDoseVolume), text: $volumeText)
                        .textFieldStyle(.roundedBorder)
                }
                Section(chrome.s(.laDoseVerdict)) {
                    verdictRow
                    Button(chrome.s(.laDoseRecord)) { recordVerdict() }
                        .disabled(recorded)
                    if recorded {
                        Text(chrome.s(.laDoseRecorded))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 460, height: 430)
    }

    @ViewBuilder
    private var verdictRow: some View {
        let v = verdict
        let s = LocalAnestheticDosing.sentence(for: v, agent: agent, weightKg: weightKg)
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon(for: v))
                .foregroundStyle(color(for: v))
            Text(s)
                .font(.callout)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Record the check as one content-free audit entry — the drug math
    /// (agent, class, mg, ceiling) is not patient data; no identifiers
    /// ride the trail. An over-ceiling dose records exactly like the
    /// rest: the trail proves the check happened; the refusal stands.
    private func recordVerdict() {
        let v = verdict
        let klass: String
        switch v {
        case .ok: klass = "ok"
        case .approaching: klass = "approaching"
        case .exceeded: klass = "exceeded"
        }
        let detail = "agent=\(agent.rawValue);verdict=\(klass);mg=\(Int((concentrationMgPerMl * volumeMl).rounded()));ceiling=\(Int(LocalAnestheticDosing.effectiveCeilingMg(agent: agent, weightKg: weightKg).rounded()))"
        let store = AuditLogStore(directory: AuditLogStore.defaultDirectory())
        _ = try? store.append(kind: .doseChecked, timestamp: Date(), detail: detail)
        recorded = true
    }

    private func icon(for v: LocalAnestheticDosing.Verdict) -> String {
        switch v {
        case .ok: return "checkmark.circle.fill"
        case .approaching: return "exclamationmark.triangle.fill"
        case .exceeded: return "xmark.octagon.fill"
        }
    }

    private func color(for v: LocalAnestheticDosing.Verdict) -> Color {
        switch v {
        case .ok: return .green
        case .approaching: return .orange
        case .exceeded: return .red
        }
    }
}

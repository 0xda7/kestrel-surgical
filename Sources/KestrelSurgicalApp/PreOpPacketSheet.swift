// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

// PS-5 — the pre-op packet sheet. Opened by the packet command from
// Cases and from Review, it assembles deterministically (practice
// library + procedure data only — no model call), renders the three
// draft documents with their provenance, and refuses export by name
// until the surgeon signs. Every write the sheet causes lands in the
// audit trail through the scribe model — assembly, signature, and
// the export itself after its bytes land (write-then-commit). No
// alerts: refusals are selectable sentences, per the copyability
// doctrine.

import AppKit
import SurgeonKit
import SwiftUI

struct PreOpPacketSheet: View {
    @EnvironmentObject var chrome: ChromeLanguage
    @ObservedObject var model: ScribeModel
    @ObservedObject var practice: PracticeSettingsController
    let procedure: SurgicalProcedure
    @State private var selectedSurgeonID: String?
    @State private var exportError: String?
    @Environment(\.dismiss) private var dismiss

    private var surgeons: [SurgeonEntry] {
        practice.roster.filter { $0.role == .surgeon }
    }

    private var packet: PreOpPacket? { model.preOpPacket }

    var body: some View {
        VStack(spacing: 0) {
            header
            if let notice = noticeText {
                noticeBanner(notice)
            }
            Divider()
            documents
            Divider()
            actionBar
        }
        .frame(minWidth: 680, minHeight: 560)
        .onAppear(perform: assembleIfNeeded)
    }

    // MARK: - Assembly

    /// Assemble once per procedure: deterministic templates, so a
    /// re-open of the same procedure never re-derives over a packet
    /// the surgeon may already be reviewing.
    private func assembleIfNeeded() {
        selectedSurgeonID = selectedSurgeonID ?? surgeons.first?.id
        if model.preOpPacket?.procedure.id != procedure.id {
            model.assemblePacket(procedure: procedure,
                                 profile: practice.profile,
                                 roster: practice.roster,
                                 language: model.commsLanguage)
        }
        if selectedSurgeonID == nil, !surgeons.isEmpty {
            selectedSurgeonID = surgeons.first?.id
        }
    }

    // MARK: - Header + notices

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(chrome.s(.packetSheetTitle))
                    .font(.title2.bold())
                Text(procedure.name)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(String(format: chrome.s(.packetLanguageFormat), languageLabel))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let packet, packet.isSigned, let signature = packet.signature {
                Label(String(format: chrome.s(.packetSignedFormat), signature.surgeonName),
                      systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green)
                    .help(chrome.s(.packetSignedFormat))
            } else {
                Label(chrome.s(.packetDraftBadge), systemImage: "pencil.line")
                    .foregroundStyle(.orange)
                    .help(chrome.s(.packetDraftBadge))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var languageLabel: String {
        model.commsLanguage == .en ? "English" : "Español"
    }

    /// The one banner the sheet shows: the assembly/signing refusal,
    /// the named unsigned-export refusal, or a write failure —
    /// selectable text, never an alert.
    private var noticeText: String? {
        if let exportError { return exportError }
        return model.packetNotice
    }

    private func noticeBanner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(text)
                .font(.callout)
                .textSelection(.enabled)
                .lineLimit(4)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.08))
    }

    // MARK: - Documents

    private var documents: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let packet {
                    ordersSection(packet)
                    consentSection(packet)
                    instructionsSection(packet)
                } else {
                    Label(chrome.s(.followUpNoSchedule), systemImage: "doc.badge.ellipsis")
                        .foregroundStyle(.secondary)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func ordersSection(_ packet: PreOpPacket) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(chrome.s(.packetOrdersHeading))
                .font(.title3.bold())
            ForEach(packet.orders.items) { item in
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.label)
                        .font(.body)
                        .textSelection(.enabled)
                    Text(String(format: chrome.s(.packetProvenanceFormat), item.source))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
        }
    }

    private func consentSection(_ packet: PreOpPacket) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(chrome.s(.packetConsentHeading))
                .font(.title3.bold())
            Text(ConsentDocumentComposer.rendered(packet.consent))
                .font(.body)
                .textSelection(.enabled)
        }
    }

    private func instructionsSection(_ packet: PreOpPacket) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(chrome.s(.packetInstructionsHeading))
                .font(.title3.bold())
            Text(InstructionsRenderer.plainText(packet.instructions))
                .font(.body)
                .textSelection(.enabled)
        }
    }

    // MARK: - Actions

    private var actionBar: some View {
        HStack(spacing: 12) {
            if !surgeons.isEmpty {
                Picker(chrome.s(.packetSurgeonPicker), selection: $selectedSurgeonID) {
                    ForEach(surgeons) { surgeon in
                        Text(surgeon.name).tag(Optional(surgeon.id))
                    }
                }
                .frame(width: 220)
                .help(chrome.s(.packetSurgeonPicker))
                Button(chrome.s(.packetSignButton)) { sign() }
                    .buttonStyle(.bordered)
                    .disabled(packet?.isSigned != false)
                    .help(chrome.s(.packetSignButton))
            } else {
                Text(chrome.s(.packetNoSurgeonNotice))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            Button(chrome.s(.packetExportButton)) { export() }
                .buttonStyle(.borderedProminent)
                .disabled(packet?.isSigned != true)
                .help(chrome.s(.packetExportButton))
            Button(chrome.s(.commsDone)) { dismiss() }
                .help(chrome.s(.commsDone))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func sign() {
        guard let id = selectedSurgeonID,
              let surgeon = surgeons.first(where: { $0.id == id }) else { return }
        model.signPacket(as: surgeon)
    }

    /// Export through the system save panel (the comms surface's own
    /// pattern): the unsigned packet never reaches here (the button
    /// refuses), and the audit entry commits only after the bytes
    /// landed. Cancel is a no-op; a write failure is a selectable
    /// notice, never a lost file.
    private func export() {
        switch model.preparePacketExport() {
        case .failure(let refusal):
            exportError = refusal.description
            return
        case .success(let prepared):
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.plainText]
            panel.nameFieldStringValue = "pre-op-packet-\(procedure.id)-\(model.commsLanguage.rawValue).txt"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            do {
                try prepared.text.write(to: url, atomically: true, encoding: .utf8)
            } catch {
                exportError = error.localizedDescription
                return
            }
            model.commitPacketExport(prepared.entry)
        }
    }
}

// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import AppKit
import SurgeonKit
import SwiftUI

// Mission 4.2 — the Admin Console surface: Settings ▸ Admin. It reads
// the REAL audit store through the SurgeonKit `AdminConsole` and owns
// no logic of its own: the viewer renders the trail verbatim, the
// health indicator reports exactly what the store's load proved, the
// stats are the core's content-free derivations, and the compliance
// export runs the core's audited write-then-commit sequence. The
// surface NEVER repairs and NEVER appends — show-only, check-pinned.

/// The console's controller: mirrors the core's report into published
/// state, applies the role gate before anything loads, and drives the
/// compliance export's folder panel (this layer picks the destination;
/// the core writes and audits).
@MainActor
final class AdminConsoleController: ObservableObject {
    /// The compliance export's outcome, as data the view renders in
    /// the live language: the written bundle's facts, or the core's
    /// refusal sentence (verbatim, already operator-facing English —
    /// the engine-sentence boundary).
    enum ExportOutcome {
        case done(files: Int, path: String)
        case refused(sentence: String)
    }

    /// The compliance export's outcome — surfaced as an alert, never
    /// silent.
    @Published var exportOutcome: ExportOutcome?

    /// The one report the surface renders (nil only while refused).
    @Published private(set) var report: AdminConsoleReport?

    /// The gate's refusal, verbatim — non-nil means the console does
    /// not open for this account; nothing is loaded or shown.
    @Published private(set) var gateRefusal: String?

    private let console = AdminConsole(store: AuditLogStore(directory: AuditLogStore.defaultDirectory()))
    /// Mission 4.1's role store lands on its own branch; the seam (and
    /// the shipped single-user operator default) lives in SurgeonKit —
    /// the supervisor wires the union at merge.
    private let roleSource = PracticeRoleSource()

    init() {
        refresh()
    }

    /// Re-read the real store and re-verify the chain. The gate runs
    /// FIRST: a refused role never even loads the trail.
    func refresh() {
        if case .refused(let sentence) = AdminConsoleGate.access(role: roleSource.currentRole()) {
            gateRefusal = sentence
            report = nil
            return
        }
        gateRefusal = nil
        report = console.report()
    }

    /// The compliance bundle export: the operator picks the folder, the
    /// core runs the audited sequence (prove → prepare → write →
    /// commit). Cancel is a no-op; every outcome surfaces.
    func exportBundle() {
        guard gateRefusal == nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        switch console.exportComplianceBundle(to: url) {
        case .success(let facts):
            exportOutcome = .done(files: facts.filesWritten.count, path: url.path)
            refresh()
        case .failure(let refusal):
            exportOutcome = .refused(sentence: refusal.description)
        }
    }
}

/// Settings ▸ Admin: chain health, usage stats, the live audit-trail
/// viewer, and the compliance bundle export. Every string reads the
/// live language through AppChrome; the store's own findings and the
/// trail's own labels render verbatim as data.
struct AdminConsolePaneView: View {
    @EnvironmentObject var chrome: ChromeLanguage
    /// PS-2 — the device registry's controller (recall query + shared
    /// store), injected by the Settings scene.
    @EnvironmentObject var devices: DevicesController
    /// The recall query's one field.
    @State private var recallQuery = ""
    @StateObject private var controller = AdminConsoleController()

    var body: some View {
        Group {
            if let refusal = controller.gateRefusal {
                gateRefused(refusal)
            } else if let report = controller.report {
                console(report)
            } else {
                EmptyView()
            }
        }
        .frame(minWidth: 520, minHeight: 560)
        .inlineNotice(
            title: chrome.s(noticeTitleKey),
            message: noticeSentence,
            onDismiss: { controller.exportOutcome = nil })
    }

    /// The export alert's title key — done or refused, from the data.
    private var noticeTitleKey: AppChromeKey {
        if case .done = controller.exportOutcome { return .adminExportDoneTitle }
        return .adminExportRefusedTitle
    }

    /// The export alert's message — facts composed in the live
    /// language, or the core's sentence verbatim.
    private var noticeSentence: String {
        switch controller.exportOutcome {
        case .done(let files, let path):
            String(format: chrome.s(.adminExportDoneFormat), files, path)
        case .refused(let sentence):
            sentence
        case nil:
            ""
        }
    }

    // MARK: Gate refusal

    /// The role gate's refusal — the console does not open; the honest
    /// sentence is the whole content.
    private func gateRefused(_ sentence: String) -> some View {
        VStack(spacing: 12) {
            Label(chrome.s(.adminGateRefusedTitle), systemImage: "lock.fill")
                .font(.headline)
            Text(sentence)
                .font(.callout)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: The console

    private func console(_ report: AdminConsoleReport) -> some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    SystemHealthPanel()
                    healthSection(report.health)
                    statsSection(report.stats)
                    recallSection()
                    viewerSection(report.rows)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            footer
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(chrome.s(.adminConsoleIntro))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Health

    /// The health indicator — exactly what the store's load proved:
    /// verified with its facts, fresh named as fresh, damaged with the
    /// finding count and the store's own first finding sentence. The
    /// console shows damage; it never repairs it.
    @ViewBuilder
    private func healthSection(_ health: AuditChainHealth) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(chrome.s(.adminHealthHeading))
                .font(.headline)
            switch health {
            case .verified(let count, let head):
                Label(String(format: chrome.s(.adminHealthVerifiedFormat),
                             count, String(head.prefix(12))),
                      systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green)
            case .fresh:
                Label(chrome.s(.adminHealthFresh), systemImage: "circle.dashed")
                    .foregroundStyle(.secondary)
            case .damaged(let findingCount, let firstFinding):
                VStack(alignment: .leading, spacing: 4) {
                    Label(String(format: chrome.s(.adminHealthDamagedFormat), findingCount),
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    Text(chrome.s(.adminHealthFirstFindingLabel))
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    Text(firstFinding)
                        .font(.callout)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(chrome.s(.adminHealthShowOnlyNote))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: Stats

    /// The core's content-free usage numbers — labels and counts the
    /// trail itself carries; day and kind rows are the trail's own
    /// identifiers, rendered as data.
    private func statsSection(_ stats: AuditUsageStats) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(chrome.s(.adminStatsHeading))
                .font(.headline)
            if stats.totalEntries == 0 {
                Text(chrome.s(.adminStatsEmpty))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                Text(String(format: chrome.s(.adminStatsTotalFormat), stats.totalEntries))
                    .font(.callout)
                Text(String(format: chrome.s(.adminStatsModelCallsFormat), stats.modelCallTotal))
                    .font(.callout)
                Text(chrome.s(.adminStatsExportsByDayHeading))
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                ForEach(stats.exportsByDay.keys.sorted(), id: \.self) { day in
                    Text(day + " · " + String(stats.exportsByDay[day]!))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: Viewer

    /// The live audit-trail viewer — every entry the store re-proved,
    /// verbatim: kind, UTC timestamp, detail. Chronological, like the
    /// chain itself; the trail's own strings render as data.
    private func viewerSection(_ rows: [AuditViewerRow]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(chrome.s(.adminViewerHeading))
                .font(.headline)
            Text(chrome.s(.adminViewerNote))
                .font(.caption)
                .foregroundStyle(.secondary)
            if rows.isEmpty {
                Text(chrome.s(.adminViewerEmpty))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.timestamp + "  " + row.kind)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Text(row.detail)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.03)))
                }
            }
        }
    }

    // MARK: PS-2 — The recall query (the FDA-recall answer machine)

    /// One field over every case's device registry: which cases carry
    /// a device matching any part of a manufacturer, catalog number,
    /// lot, or serial number. Show-only; the query lands exactly one
    /// content-free `recallQuery` audit entry (result count); results
    /// and refusals render verbatim as selectable data.
    private func recallSection() -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(chrome.s(.adminRecallHeading))
                .font(.headline)
            Text(chrome.s(.adminRecallIntro))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                TextField(chrome.s(.adminRecallField), text: $recallQuery)
                    .textFieldStyle(.roundedBorder)
                Button(chrome.s(.adminRecallButton)) {
                    devices.runRecall(query: recallQuery)
                }
                .help(chrome.s(.adminRecallHelp))
            }
            if let refusal = devices.recallRefusal {
                Text(refusal)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let hits = devices.recallHits {
                Text(String(format: chrome.s(.adminRecallResultsFormat), hits.count))
                    .font(.callout)
                if hits.isEmpty {
                    Text(chrome.s(.adminRecallEmpty))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(hits) { hit in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(hit.caseID)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                            Text(hit.summaryLine)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.03)))
                    }
                }
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack {
            Button {
                controller.refresh()
            } label: {
                Label(chrome.s(.adminRefreshButton), systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(chrome.s(.adminRefreshHelp))
            Spacer()
            Button {
                controller.exportBundle()
            } label: {
                Label(chrome.s(.adminExportButton), systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .help(chrome.s(.adminExportHelp))
        }
        .padding(12)
    }
}

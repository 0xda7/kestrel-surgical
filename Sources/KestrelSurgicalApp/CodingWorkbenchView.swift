// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import AppKit
import SurgeonKit
import SwiftUI
import UniformTypeIdentifiers

/// The coding workbench (mission 3.2): the coding step's own surface.
/// The engine's deterministic suggestions come FIRST — they are the
/// starting point — with every modifier rendered as the sentence the
/// core itself applied; the bilateral/bundling warnings fire here as
/// named banners carrying those same sentences verbatim; catalog
/// search (favorites first) covers the codes the library owns; and the
/// approved set leaves only as an AUDITED claim bundle. This sheet owns
/// no logic: it renders `ScribeModel`, which holds and forwards to the
/// check-gated core (the ReviewView discipline). Engine sentences and
/// refusal banners are data rendered verbatim — the stated ChromeParity
/// boundary; every other string is chrome in both languages.
struct CodingWorkbenchView: View {
    @ObservedObject var model: ScribeModel
    @EnvironmentObject var chrome: ChromeLanguage

    /// The live search text; empty lists the whole catalog.
    @State private var searchQuery = ""

    /// The interlock refusal that stopped a claim export (SafetyInterlocks'
    /// own sentence), surfaced until dismissed.
    @State private var exportRefusal: String?

    /// A failed bundle write, surfaced — never a silent loss.
    @State private var exportError: String?

    /// The pending confirmation's picked side (the review screen's own
    /// default: the side the codes imply, confirmed explicitly).
    @State private var confirmSide = "bilateral"

    // MARK: - Plastic coding state (PS-4)

    /// The plastic section's documented facts — the surgeon enters
    /// what the note documents; the engine derives everything else.
    @State private var plasticShape: PlasticShapeKind = .adjacentTissueTransfer
    @State private var plasticSizeText = ""
    @State private var plasticSiteText = ""
    @State private var plasticLaterality = "none"
    @State private var plasticSession: PlasticSessionKind = .initial
    @State private var plasticMethod: PlasticRepairMethod = .flap

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    suggestionsSection
                    interlockSection
                    plasticSection
                    searchSection
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            exportBar
        }
        .frame(minWidth: 640, minHeight: 560)
    }

    // MARK: - Header

    private var header: some View {
        HStack {
            Text(chrome.s(.workbenchTitle))
                .font(.headline)
            Spacer()
            Button(chrome.s(.close)) { exportRefusal = nil; exportError = nil; dismissSheet() }
                .help(chrome.s(.close))
        }
        .padding(12)
    }

    @Environment(\.dismiss) private var dismissSheet

    // MARK: - The engine's suggestions (the starting point)

    /// The deterministic suggestions first, each card showing the WHY —
    /// the core's own rationale sentences — beside the approve toggle.
    /// Approval selects from what the core stands behind, nothing else.
    @ViewBuilder
    private var suggestionsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(chrome.s(.workbenchSuggestionsHeading))
                .font(.headline)
            caption(chrome.s(.workbenchModifierNote))
            let coding = model.coding
            if coding.suggestions.isEmpty && coding.refusals.isEmpty {
                caption(chrome.s(.reviewNoSuggestions))
            }
            ForEach(coding.suggestions, id: \.rendered) { suggestion in
                suggestionCard(suggestion)
            }
            ForEach(coding.refusals, id: \.self) { refusal in
                warningBanner(refusal)
            }
            warningsBlock
        }
    }

    /// The named warnings — bilateral and bundling, the sentences the
    /// core produced, sliced verbatim from its own rationale. A label
    /// names what the core derived; it never rewrites the sentence.
    @ViewBuilder
    private var warningsBlock: some View {
        let labeled = model.codingWarnings
        if labeled.contains(where: { $0.kind == .bilateral || $0.kind == .bundling }) {
            VStack(alignment: .leading, spacing: 6) {
                Text(chrome.s(.workbenchWarningsHeading))
                    .font(.caption.smallCaps())
                    .foregroundStyle(.secondary)
                ForEach(Array(labeled.enumerated()), id: \.offset) { _, warning in
                    switch warning.kind {
                    case .bilateral, .bundling:
                        labeledWarning(warning)
                    default:
                        // Refusal warnings already render above as the
                        // engine's own banners — one rendering, not two.
                        EmptyView()
                    }
                }
            }
        }
    }

    private func labeledWarning(_ warning: CodingWarning) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(chrome.s(warning.kind == .bilateral
                          ? .workbenchWarningBilateral : .workbenchWarningBundling))
                .font(.caption.weight(.semibold).smallCaps())
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 4).fill(Color.orange.opacity(0.18)))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.orange.opacity(0.5)))
            // The core's own sentence — data, verbatim.
            Text(warning.sentence)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }

    private func suggestionCard(_ suggestion: CPTSuggestion) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(suggestion.rendered)
                    .font(.system(.body, design: .monospaced).bold())
                    .textSelection(.enabled)
                // The WHY — the core's rationale, its own sentences.
                Text(suggestion.rationale)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            Spacer()
            Toggle(chrome.s(.reviewApprove), isOn: approvalBinding(suggestion))
                .toggleStyle(.switch)
                .labelsHidden()
                .help("\(chrome.s(.reviewApproveHelp)) \(suggestion.rendered)")
                .accessibilityLabel("\(chrome.s(.reviewApprove)) \(suggestion.rendered)")
                .accessibilityHint(suggestion.rationale)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.3)))
    }

    private func approvalBinding(_ suggestion: CPTSuggestion) -> Binding<Bool> {
        Binding(
            get: { model.isApproved(suggestion) },
            set: { _ in model.toggleApproval(suggestion) })
    }

    // MARK: - Interlock coordination (mission 3.3's gate, not a copy)

    /// The coding-step bilateral confirmation — the SAME derivation and
    /// the same acts the review screen's interlock section renders
    /// (`ScribeModel.interlockPreview`, `confirmLaterality`,
    /// `clearLateralityConfirmation`): the workbench coordinates with
    /// SafetyInterlocks, it never duplicates them.
    @ViewBuilder
    private var interlockSection: some View {
        if let interlock = model.interlockPreview,
           interlock.bilateralImplied || interlock.confirmation != nil {
            VStack(alignment: .leading, spacing: 8) {
                Text(chrome.s(.interlockBilateralHeading))
                    .font(.headline)
                caption(chrome.s(.interlockBilateralNote))
                if let confirmation = interlock.confirmation {
                    HStack {
                        Text("\(chrome.s(.interlockConfirmedPrefix)): \(sideLabel(confirmation.side))")
                            .font(.callout.weight(.semibold))
                        Spacer()
                        Button(chrome.s(.interlockClearConfirmation)) {
                            model.clearLateralityConfirmation()
                        }
                        .help(chrome.s(.interlockClearHelp))
                    }
                } else {
                    Picker(chrome.s(.fieldLaterality), selection: $confirmSide) {
                        Text(chrome.s(.sideLeft)).tag("left")
                        Text(chrome.s(.sideRight)).tag("right")
                        Text(chrome.s(.sideBilateral)).tag("bilateral")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .accessibilityLabel(chrome.s(.fieldLaterality))
                    Button(chrome.s(.interlockConfirmSide)) {
                        model.confirmLaterality(confirmSide)
                    }
                    .help(chrome.s(.interlockConfirmSideHelp))
                    caption(chrome.s(.interlockUnconfirmedNote))
                }
                if let refusal = interlock.confirmationRefusal {
                    warningBanner(refusal)
                }
            }
        }
    }

    /// A canonical side's display name — the laterality picker's
    /// vocabulary, never a second one.
    private func sideLabel(_ side: String) -> String {
        switch side {
        case "left": return chrome.s(.sideLeft)
        case "right": return chrome.s(.sideRight)
        default: return chrome.s(.sideBilateral)
        }
    }

    // MARK: - Plastic coding (PS-4)

    /// The plastic surgery section: the documented facts in (defect
    /// size, site, laterality, session, and — for Mohs shapes — the
    /// repair method), the engine's suggestions out, each card
    /// carrying the core's own rule sentence beside the code (the
    /// modifier-note pattern), and the ambiguity refusals as
    /// selectable banners in the refusal-banner vocabulary. The sheet
    /// renders the model's derivation; it never runs the engine.
    private var plasticSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(chrome.s(.plasticHeading))
                .font(.headline)
            caption(chrome.s(.plasticNote))
            Picker(chrome.s(.plasticShapeLabel), selection: $plasticShape) {
                Text(chrome.s(.plasticShapeATT)).tag(PlasticShapeKind.adjacentTissueTransfer)
                Text(chrome.s(.plasticShapeMohs)).tag(PlasticShapeKind.mohsDefectRepair)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel(chrome.s(.plasticShapeLabel))
            TextField(chrome.s(.plasticSizePrompt), text: $plasticSizeText)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(chrome.s(.plasticSizePrompt))
            TextField(chrome.s(.plasticSitePrompt), text: $plasticSiteText)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(chrome.s(.plasticSitePrompt))
            Picker(chrome.s(.fieldLaterality), selection: $plasticLaterality) {
                Text(chrome.s(.plasticLateralityUndocumented)).tag("none")
                Text(chrome.s(.sideLeft)).tag("left")
                Text(chrome.s(.sideRight)).tag("right")
                Text(chrome.s(.sideBilateral)).tag("bilateral")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel(chrome.s(.fieldLaterality))
            Picker(chrome.s(.plasticSessionLabel), selection: $plasticSession) {
                ForEach(Array(PlasticSessionKind.allCases.enumerated()), id: \.offset) { _, session in
                    Text(sessionLabel(session)).tag(session)
                }
            }
            .accessibilityLabel(chrome.s(.plasticSessionLabel))
            if plasticShape == .mohsDefectRepair {
                Picker(chrome.s(.plasticMethodLabel), selection: $plasticMethod) {
                    ForEach(Array(PlasticRepairMethod.allCases.enumerated()), id: \.offset) { _, method in
                        Text(methodLabel(method)).tag(method)
                    }
                }
                .accessibilityLabel(chrome.s(.plasticMethodLabel))
            }
            Button(chrome.s(.plasticRunButton)) { runPlasticCoding() }
                .help(chrome.s(.plasticRunHelp))
            if let outcome = model.plasticCoding {
                // One rendering per code — duplicate-unit suggestions
                // (each-additional graft units) keep their own cards.
                ForEach(Array(outcome.suggestions.enumerated()), id: \.offset) { _, suggestion in
                    suggestionCard(suggestion)
                }
                ForEach(outcome.refusals, id: \.self) { refusal in
                    warningBanner(refusal)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.25)))
    }

    /// Forward the documented facts to the core — the sheet collects,
    /// the model forwards, the engine derives.
    private func runPlasticCoding() {
        model.runPlasticCoding(
            shape: plasticShape,
            defectSizeText: plasticSizeText,
            siteText: plasticSiteText,
            laterality: plasticLaterality == "none" ? nil : plasticLaterality,
            session: plasticSession,
            repairMethod: plasticShape == .mohsDefectRepair ? plasticMethod : nil)
    }

    /// The session picker's label vocabulary — the chrome table's.
    private func sessionLabel(_ session: PlasticSessionKind) -> String {
        switch session {
        case .initial: return chrome.s(.plasticSessionInitial)
        case .staged: return chrome.s(.plasticSessionStaged)
        case .repeatSameSession: return chrome.s(.plasticSessionRepeat)
        }
    }

    /// The method picker's label vocabulary — the chrome table's.
    private func methodLabel(_ method: PlasticRepairMethod) -> String {
        switch method {
        case .layeredRepair: return chrome.s(.plasticMethodLayeredRepair)
        case .graft: return chrome.s(.plasticMethodGraft)
        case .flap: return chrome.s(.plasticMethodFlap)
        case .graftAndFlapDocumented: return chrome.s(.plasticMethodGraftAndFlap)
        }
    }

    // MARK: - Catalog search (favorites first)

    private var searchSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(chrome.s(.workbenchSearchPrompt), text: $searchQuery)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(chrome.s(.workbenchSearchPrompt))
            caption(chrome.s(.workbenchFavoritesNote))
            let results = model.workbenchSearch(searchQuery)
            if results.isEmpty {
                caption(chrome.s(.dictateMatchNone))
            }
            ForEach(results) { row in
                searchRow(row)
            }
        }
    }

    private func searchRow(_ row: CodingSearchResult) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                model.toggleFavorite(procedureID: row.id)
            } label: {
                Image(systemName: row.isFavorite ? "star.fill" : "star")
                    .foregroundStyle(row.isFavorite ? Color.yellow : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(chrome.s(.workbenchFavoriteToggleHelp))
            .accessibilityLabel(chrome.s(.workbenchFavoriteToggle))
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name)
                    .font(.body.weight(row.isFavorite ? .semibold : .regular))
                if let code = row.cptCode {
                    Text(code)
                        .font(.system(.callout, design: .monospaced))
                        .foregroundStyle(.secondary)
                } else if let noCode = row.noCodeRefusal {
                    // The core's own refusal for a component-coded row —
                    // data rendered verbatim, never a plausible fake code.
                    Text(noCode)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
        }
        .padding(.vertical, 2)
    }

    // MARK: - The audited claim-bundle export

    private var exportBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let refusal = exportRefusal {
                Text(chrome.s(.workbenchExportRefusedTitle))
                    .font(.caption.smallCaps().weight(.semibold))
                    .foregroundStyle(.secondary)
                // SafetyInterlocks' own sentence — data, verbatim.
                warningBanner(refusal)
            }
            if let failure = exportError {
                warningBanner(failure)
            }
            HStack {
                caption(String(format: chrome.s(.workbenchApprovedCountFormat),
                               model.approvedCodes.count))
                Spacer()
                if model.approvedCodes.isEmpty {
                    caption(chrome.s(.workbenchNoApprovedCodes))
                } else {
                    Button(chrome.s(.workbenchExportClaimBundle)) { exportClaimBundle() }
                        .help(chrome.s(.workbenchExportClaimBundleHelp))
                }
            }
        }
        .padding(12)
    }

    /// The audited sequence (NoteExporter's discipline): prepare the
    /// bundle and its audit entry, refuse on the interlock derivation's
    /// live refusal, write through the save panel, and commit the audit
    /// entry ONLY after the bytes landed — a failed write is never
    /// recorded as a performed export.
    private func exportClaimBundle() {
        exportRefusal = nil
        exportError = nil
        let prepared = model.prepareClaimBundleExport()
        if let refusal = prepared.refusal {
            exportRefusal = refusal
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "claim-bundle.txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try prepared.document.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            exportError = error.localizedDescription
            return
        }
        model.commitClaimBundleExport(prepared)
    }

    // MARK: - Small shared shapes (ReviewView's visual vocabulary)

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The refusal banner: the engine's own sentence, verbatim, as
    /// SELECTABLE text — the PS-1 copyability doctrine (an
    /// uncopyable refusal is a bug; the operator copies these).
    private func warningBanner(_ sentence: String) -> some View {
        Text(sentence)
            .font(.callout)
            .textSelection(.enabled)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.12)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.orange.opacity(0.4)))
            .fixedSize(horizontal: false, vertical: true)
    }
}

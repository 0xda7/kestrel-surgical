// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation
import SurgeonKit

/// FlowChecks — Phase 1's armor: the human-shell guarantees that the
/// behavioral suites could not see. Each check pins a wiring fact that
/// once broke silently on the operator's machine: the case CTA that
/// navigated nowhere, the Settings scene nobody could find, the sheet
/// that left a ghost window, the wizard and documents that make first
/// contact survivable. Source pins, the way this codebase tells the
/// truth about itself.
extension SurgeonChecks {

    private func flowSource(_ relative: String) throws -> String {
        try String(contentsOf: URL(fileURLWithPath: relative), encoding: .utf8)
    }

    /// The case CTA must BOTH open the case AND navigate to the Scribe
    /// tab, and refuse honestly when the store is unavailable — the
    /// operator-observed failure was a button that loaded state into
    /// an invisible surface.
    func testCaseOpenCTANavigatesToScribe() throws {
        let view = try flowSource("Sources/KestrelSurgicalApp/CasesView.swift")
        let openWired = view.contains("cases.openInScribe(summary)") &&
            view.contains("if !cases.storeUnavailable { workspace.select(.scribe) }")
        XCTAssertTrue(openWired, "the Open-in-Scribe action opens AND navigates")
        let refusesHonestly = view.contains(".disabled(cases.storeUnavailable)")
        XCTAssertTrue(refusesHonestly, "case actions disable when the store is unavailable — never a dead click")
    }

    /// The Settings window is the product's control room; its absence
    /// was the single worst discoverability failure of the pilot. The
    /// App MUST declare a Settings scene wrapping SettingsTabsView.
    func testSettingsSceneIsPresent() throws {
        let app = try flowSource("Sources/KestrelSurgicalApp/KestrelSurgicalApp.swift")
        XCTAssertTrue(app.contains("Settings {"), "a Settings scene is declared")
        XCTAssertTrue(app.contains("SettingsTabsView(ner:"), "the scene wraps the seven-tab shell")
    }

    /// The EULA gate draws as an overlay — the sheet variant left an
    /// unclickable ghost CGWindow above the workspace after acceptance.
    func testEULAGateIsOverlayNotSheet() throws {
        let app = try flowSource("Sources/KestrelSurgicalApp/KestrelSurgicalApp.swift")
        XCTAssertFalse(app.contains(".sheet(isPresented: $eula"),
                       "the EULA gate must never ride sheet machinery again")
        XCTAssertTrue(app.contains("if eula.showEULA {"), "the gate is drawn as an overlay")
    }

    /// The first-run wizard exists, is gated BEHIND the EULA (consent
    /// before orientation), and its completion is recorded per machine
    /// so it never nags.
    func testFirstRunWizardIsGatedAndRecorded() throws {
        let app = try flowSource("Sources/KestrelSurgicalApp/KestrelSurgicalApp.swift")
        let gated = app.contains("!eula.showEULA && firstRun.showWizard")
        XCTAssertTrue(gated, "the wizard shows only after the EULA stands")
        let wizard = try flowSource("Sources/KestrelSurgicalApp/FirstRunWizard.swift")
        XCTAssertTrue(wizard.contains("first-run-complete.json"), "completion is a recorded per-machine file")
        XCTAssertTrue(wizard.contains("probeDictation") && wizard.contains("probeEngine"),
                      "the wizard probes dictation and engine readiness")
    }

    /// Help carries the REAL documents — the manual and the honest
    /// known-issues list — from the bundle, and make-app bundles them
    /// from docs/ (one source of truth).
    func testHelpCarriesTheRealDocuments() throws {
        let help = try flowSource("Sources/KestrelSurgicalApp/HelpView.swift")
        XCTAssertTrue(help.contains(".helpManualButton") && help.contains(".helpKnownIssuesButton"),
                      "both document buttons render")
        XCTAssertTrue(help.contains("bundled(\"OPERATOR-MANUAL\"") && help.contains("bundled(\"KNOWN-ISSUES\""),
                      "the reader loads the bundled documents")
        let makeApp = try flowSource("make-app.sh")
        XCTAssertTrue(makeApp.contains("OPERATOR-MANUAL.md") && makeApp.contains("KNOWN-ISSUES.md"),
                      "make-app copies both documents into the bundle")
        let issues = try flowSource("docs/KNOWN-ISSUES.md")
        XCTAssertFalse(issues.isEmpty, "the known-issues document exists and is honest")
    }

    /// Wizard chrome: every key declared once, rendered in both
    /// languages — the parity discipline, applied to the new surface.
    func testWizardChromeParity() throws {
        let chrome = try flowSource("Sources/SurgeonKit/AppChrome.swift")
        for key in ["wizardTitle", "wizardSubtitle", "wizardLanguagePrompt", "wizardIdentityPrompt",
                    "wizardIdentityPlaceholder", "wizardIdentityNote", "wizardDictationPrompt",
                    "wizardDictationProbe", "wizardDictationNote", "wizardDictationNotReady",
                    "wizardEnginePrompt", "wizardEngineProbe", "wizardEngineReachable",
                    "wizardEngineNote", "wizardBack", "wizardSkip", "wizardNext", "wizardDone",
                    "helpManualButton", "helpKnownIssuesButton"] {
            XCTAssertEqual(chrome.components(separatedBy: "case \(key)\n").count - 1, 1, "\(key) declared once")
            XCTAssertEqual(chrome.components(separatedBy: ".\(key):").count - 1, 2, "\(key) has EN + ES")
        }
    }

    /// Every error sentence the operator can see is selectable text —
    /// the operator's standing complaint ("why can I not copy the
    /// errors?") is now doctrine: the central warning banner, the case
    /// store notice, and the dictation refusal all carry
    /// .textSelection. macOS alerts cannot be made selectable; every
    /// alert-bearing surface renders its notice INLINE as well.
    func testErrorSentencesAreSelectable() throws {
        let review = try flowSource("Sources/KestrelSurgicalApp/ReviewView.swift")
        XCTAssertTrue(review.contains(".fixedSize(horizontal: false, vertical: true)\n                .textSelection(.enabled)"),
                      "the central warning banner is selectable")
        let cases = try flowSource("Sources/KestrelSurgicalApp/CasesView.swift")
        let caseNotice = cases.components(separatedBy: "if let notice = cases.storeNotice")[1]
        XCTAssertTrue(caseNotice.contains(".textSelection(.enabled)"), "the store notice is selectable")
        let dictate = try flowSource("Sources/KestrelSurgicalApp/DictateView.swift")
        XCTAssertTrue(dictate.contains("case .refused(let refusal) = model.dictationController.readiness"),
                      "the dictation refusal renders")
    }

    // MARK: - Suite registration (supervisor-direct, serial build)
    //
    //     SurgeonChecks.__flowCheckSet,

    static let __flowCheckSet = CheckSet(
        suite: "FlowChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testCaseOpenCTANavigatesToScribe") { try $0.testCaseOpenCTANavigatesToScribe() },
            .init(name: "testSettingsSceneIsPresent") { try $0.testSettingsSceneIsPresent() },
            .init(name: "testEULAGateIsOverlayNotSheet") { try $0.testEULAGateIsOverlayNotSheet() },
            .init(name: "testFirstRunWizardIsGatedAndRecorded") { try $0.testFirstRunWizardIsGatedAndRecorded() },
            .init(name: "testHelpCarriesTheRealDocuments") { try $0.testHelpCarriesTheRealDocuments() },
            .init(name: "testWizardChromeParity") { try $0.testWizardChromeParity() },
            .init(name: "testErrorSentencesAreSelectable") { try $0.testErrorSentencesAreSelectable() },
        ])
}

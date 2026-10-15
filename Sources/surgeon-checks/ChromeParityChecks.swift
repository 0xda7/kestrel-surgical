// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation
@testable import SurgeonKit

// Mission 1.4 checks — chrome parity, four surfaces:
//
// - FULL EN/ES CHROME (kills the "language choice ignored" finding):
//   every user-facing string lives in the AppChrome table (both
//   languages, parity-audited per key), the app layer holds no bare
//   string literals in user-facing positions, and the language switch
//   is live — one choice, the whole UI follows, persisted through the
//   same key onboarding wrote.
// - DYNAMIC TYPE: only semantic font styles (a fixed point size is a
//   size the system cannot scale).
// - DARK MODE: only semantic colors (no hard-coded black/white/RGB
//   paints that break either appearance).
// - VOICEOVER: every action-first control carries a label — a text
//   label it renders, an accessibilityLabel, or a help tooltip.
//
// All scans read the app layer's real source (the ReleaseChecks
// precedent): a claim about chrome is checked against the chrome that
// ships. The one stated boundary: engine refusal messages are the
// deterministic core's check-pinned clinical vocabulary and stay
// English — chrome is bilingual, core logic output is not chrome.

extension SurgeonChecks {

    private var chromeRepoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func appSources() throws -> String {
        let dir = chromeRepoRoot.appendingPathComponent("Sources/KestrelSurgicalApp")
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        return try files.map { try String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
    }

    /// Strings that are identical in every language by nature: the
    /// universal OK, language names in their own language, and the
    /// product's own name.
    private var universalLiterals: Set<String> { ["OK", "English", "Español", "Kestrel Surgical"] }

    // MARK: - The table

    /// Every key carries both languages, ends in the same punctuation
    /// class, and the Spanish side reads Spanish — the same audit every
    /// localized table answers to.
    func testAppChromeTableCarriesBothLanguages() {
        XCTAssertGreaterThanOrEqual(AppChromeKey.allCases.count, 150,
                                    "the app surface is large; a shrinking table means strings moved out of it")
        for key in AppChromeKey.allCases {
            let en = AppChrome.string(key, language: .en)
            let es = AppChrome.string(key, language: .es)
            auditLocalizedPair(en, es, "appChrome.\(key.rawValue)")
            XCTAssertEqual(AppChrome.string(key, language: .en), en,
                           "appChrome.\(key.rawValue): lookups are deterministic")
        }
    }

    /// The app layer holds no bare chrome literals: every user-facing
    /// string position (Text/Button/Label/TextField/Toggle/Picker/Menu/
    /// Section with a letter-starting literal) must read from a table —
    /// AppChrome, WorkspaceChrome, or interpolated data. A new string
    /// pasted as a literal fails here, which is exactly how a language
    /// drifts. Universal literals (OK, native language names, the
    /// product name) are allowed.
    func testAppLayerHoldsNoBareChromeLiterals() throws {
        let source = try appSources()
        let pattern = try NSRegularExpression(
            pattern: #"(Text|Button|Label|TextField|Toggle|Picker|Menu|Section)\("[A-Za-zÁÉÍÓÚÑáéíóúñ][^"]*""#)
        let range = NSRange(source.startIndex..., in: source)
        var offenders: [String] = []
        for match in pattern.matches(in: source, range: range) {
            guard let swiftRange = Range(match.range, in: source) else { continue }
            let fragment = String(source[swiftRange])
            guard let firstQuote = fragment.firstIndex(of: "\"") else { continue }
            let rest = fragment[fragment.index(after: firstQuote)...]
            let quoted = String(rest.prefix { $0 != "\"" })
            if universalLiterals.contains(quoted) { continue }
            // Find the line for a useful failure message.
            let line = source[..<swiftRange.lowerBound].filter { $0 == "\n" }.count + 1
            offenders.append("line \(line): \(fragment))")
        }
        XCTAssertTrue(offenders.isEmpty,
                      "bare chrome literals found (every user-facing string must come from AppChrome/WorkspaceChrome): \(offenders.joined(separator: " | "))")
    }

    /// The language switch is live and persisted: the stored choice
    /// round-trips (the same key onboarding wrote), and the app layer
    /// actually wires a switch — the Language menu drives ChromeLanguage,
    /// which every scene receives and every surface reads.
    func testLanguageSwitchIsLiveAndPersisted() throws {
        // Persistence (core, real defaults suite):
        let suiteName = "chrome-parity-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        XCTAssertNil(FirstLaunchStore.state(defaults: defaults).language, "fresh defaults carry no language")
        FirstLaunchStore.setLanguage(.es, defaults: defaults)
        XCTAssertEqual(FirstLaunchStore.state(defaults: defaults).language, .es,
                       "the switch persists immediately — a quit mid-session keeps the choice")

        // The live wiring (source pins — the glue is what rots):
        let source = try appSources()
        XCTAssertTrue(source.contains("final class ChromeLanguage"),
                      "the live language controller must exist")
        XCTAssertTrue(source.contains("Menu(chrome.s(.menuLanguage))"),
                      "the App menu carries the Language submenu")
        XCTAssertTrue(source.contains("chrome.choose(.en)") && source.contains("chrome.choose(.es)"),
                      "the Language menu items must drive the live controller")
        XCTAssertTrue(source.contains(".environmentObject(chromeLanguage)"),
                      "every scene must receive the language controller")
        XCTAssertTrue(source.contains("AppChrome.string(key, language: language)"),
                      "the controller's lookup runs through the parity-checked table")
        // The sidebar renders section titles in the live language.
        XCTAssertTrue(source.contains("WorkspaceChrome.sectionTitle(section, language: language)"),
                      "the sidebar must render catalog titles in the live language")
    }

    // MARK: - Dynamic type & dark mode

    /// Dynamic type: only semantic font styles. A fixed point size is a
    /// size the system cannot scale for the surgeon who needs it larger.
    func testDynamicTypeUsesSemanticFontStylesOnly() throws {
        let source = try appSources()
        XCTAssertFalse(source.contains(".system(size:"),
                       "fixed font sizes break Dynamic Type — use semantic styles (.body, .title2, …)")
        XCTAssertFalse(source.contains("Font.custom("),
                       "custom fonts opt out of Dynamic Type unless explicitly scaled")
    }

    /// Dark mode: only semantic colors. Hard-coded black/white/RGB paints
    /// break one of the two appearances. (White text ON a colored badge
    /// fill is contrast, not theming, and stays.)
    func testDarkModeUsesSemanticColorsOnly() throws {
        let source = try appSources()
        for forbidden in ["Color.black", "Color(red:", ".background(Color.white", ".background(.white)", "NSColor("] {
            XCTAssertFalse(source.contains(forbidden),
                           "'\(forbidden)' paints a fixed color that breaks one appearance — use semantic colors")
        }
    }

    // MARK: - VoiceOver

    /// Every action-first control (Button with a custom label block)
    /// must describe itself: a text label it renders, an
    /// accessibilityLabel, or a help tooltip — within reach of the
    /// control. An icon-only control with none of those is a control
    /// VoiceOver cannot name.
    func testEveryControlIsVoiceOverDescribable() throws {
        let source = try appSources()
        let lines = source.components(separatedBy: "\n")
        var offenders: [String] = []
        for (index, line) in lines.enumerated() where line.contains("Button {") {
            let window = lines[(index + 1)..<min(index + 15, lines.count)].joined(separator: "\n")
            let described = window.contains(".help(")
                || window.contains(".accessibilityLabel(")
                || window.contains("Label(")
                || window.contains("Text(")
            if !described {
                offenders.append("line \(index + 1): \(line.trimmingCharacters(in: .whitespaces))")
            }
        }
        XCTAssertTrue(offenders.isEmpty,
                      "controls VoiceOver cannot name (add a text label, accessibilityLabel, or help): \(offenders.joined(separator: " | "))")
    }

    // MARK: - Spot pins

    /// High-visibility chrome pinned verbatim in both languages — a
    /// silent rewording of the surfaces a surgeon reads all day trips
    /// here, the same doctrine the onboarding and comms tables follow.
    func testChromeSpotPins() {
        XCTAssertEqual(AppChrome.string(.stepDictate, language: .en), "Dictate")
        XCTAssertEqual(AppChrome.string(.stepDictate, language: .es), "Dictar")
        XCTAssertEqual(AppChrome.string(.stepReview, language: .en), "Review")
        XCTAssertEqual(AppChrome.string(.stepOutput, language: .es), "Exportar")
        XCTAssertEqual(AppChrome.string(.casesTitle, language: .es), "Casos")
        XCTAssertEqual(AppChrome.string(.outputRiskRed, language: .en), "D · supervised export")
        XCTAssertEqual(AppChrome.string(.outputRiskRed, language: .es), "D · exportación supervisada")
        XCTAssertEqual(AppChrome.string(.menuNewNote, language: .en), "New Note")
        XCTAssertEqual(AppChrome.string(.menuNewNote, language: .es), "Nota nueva")
        XCTAssertEqual(AppChrome.string(.fieldLaterality, language: .es), "Lateralidad")
        XCTAssertEqual(AppChrome.string(.sideLeft, language: .es), "Izquierda")
        XCTAssertEqual(AppChrome.string(.signSurgeonField, language: .en), "Signing surgeon (required)")
    }

    static let __chromeParityCheckSet = CheckSet(
        suite: "ChromeParityChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testAppChromeTableCarriesBothLanguages") { $0.testAppChromeTableCarriesBothLanguages() },
            .init(name: "testAppLayerHoldsNoBareChromeLiterals") { try $0.testAppLayerHoldsNoBareChromeLiterals() },
            .init(name: "testLanguageSwitchIsLiveAndPersisted") { try $0.testLanguageSwitchIsLiveAndPersisted() },
            .init(name: "testDynamicTypeUsesSemanticFontStylesOnly") { try $0.testDynamicTypeUsesSemanticFontStylesOnly() },
            .init(name: "testDarkModeUsesSemanticColorsOnly") { try $0.testDarkModeUsesSemanticColorsOnly() },
            .init(name: "testEveryControlIsVoiceOverDescribable") { try $0.testEveryControlIsVoiceOverDescribable() },
            .init(name: "testChromeSpotPins") { $0.testChromeSpotPins() },
        ])
}

// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation
@testable import SurgeonKit

// PS-4 checks — the plastic golden set + the engine that shows its
// reasoning. Plastic-surgery CPT is the denial machine, so these
// checks pin the three invariants that make the workbench honest
// there:
//
// - THE LADDER IS A CLINICAL CONSTANT: known defect sizes tier to
//   exact codes, with the 10.0 / 10.1 / 30.0 / 30.1 boundaries pinned
//   on each side, per site family — the cm tiers never re-derive.
// - MODIFIERS CARRY THEIR REASON: -50 fires on BOTH shapes (the
//   plastic engine and the library engine, byte-identical sentence),
//   -58 on staged, -76 on repeat — each suggestion's rule sentence
//   contains the why, verbatim.
// - AMBIGUITY REFUSES BY NAME: a missing measurement asks for the
//   measurement; a site that could tier two ways states BOTH
//   candidates; a conflicting laterality never codes a side; graft
//   and flap on one defect never stack. A guess would be the cardinal
//   sin these refusals exist to prevent.
//
// G3 numbers are pinned IN the gate (the G3 harness pattern): the
// plastic golden set's recall AND precision must be 1.000 — a
// regression in the numbers is a red gate. Determinism is pinned at
// engine and report level. Source pins prove the workbench renders
// the engine's sentences (selectable refusals, EN/ES chrome) and
// never re-derives them. All fixtures are synthetic (Dr. Synth).

extension SurgeonChecks {

    // MARK: - Fixtures + helpers

    /// One plastic input through the real engine — the convenience
    /// every check below codes with.
    private func plastic(_ shape: PlasticShapeKind,
                         _ size: Double?,
                         _ site: String?,
                         laterality: String? = nil,
                         session: PlasticSessionKind = .initial,
                         method: PlasticRepairMethod? = nil) -> PlasticCodingOutcome {
        PlasticCoding.suggest([
            PlasticCodingInput(shape: shape, defectSizeCM2: size, siteText: site,
                               laterality: laterality, session: session, repairMethod: method),
        ])
    }

    /// The repo root, located from this file (the ChromeParityChecks
    /// precedent) — source pins read the shipped sources.
    private var plasticRepoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func plasticSource(_ relative: String) throws -> String {
        try String(contentsOf: plasticRepoRoot.appendingPathComponent(relative),
                   encoding: .utf8)
    }

    // MARK: - The ladder (criterion: known defect sizes tier exactly)

    /// Known defect sizes tier to exact codes with the boundaries
    /// pinned on each side: 10.0 vs 10.1 (low vs high tier, per site
    /// family) and 30.0 vs 30.1 (high tier vs 14300 any-site). Four
    /// tier boundaries, cm values stated in the assertion messages.
    func testATTSizeLadderTiersKnownDefectSizesExactly() {
        let ladderPins: [(size: Double, site: String, code: String, why: String)] = [
            (10.0, "scalp", "14000", "10.0 cm² is the low tier's ceiling, head or neck"),
            (10.1, "forehead", "14001", "10.1 cm² opens the high tier, head or neck"),
            (8.0, "cheek", "14000", "mid-low-tier head or neck"),
            (30.0, "neck", "14001", "30.0 cm² is the high tier's ceiling, head or neck"),
            (30.1, "face", "14300", "over 30.0 cm² codes any site"),
            (10.0, "nose", "14020", "low-tier boundary, eyelids/nose/ears/lips"),
            (10.1, "lip", "14021", "high-tier boundary, eyelids/nose/ears/lips"),
            (10.0, "forearm", "14040", "low-tier boundary, trunk/arms/legs"),
            (10.1, "thigh", "14041", "high-tier boundary, trunk/arms/legs"),
            (10.0, "finger", "14060", "low-tier boundary, hands/feet"),
            (10.1, "toe", "14061", "high-tier boundary, hands/feet"),
        ]
        for pin in ladderPins {
            let outcome = plastic(.adjacentTissueTransfer, pin.size, pin.site)
            XCTAssertEqual(outcome.refusals, [], "\(pin.why): no refusal for a measured, classifiable defect")
            XCTAssertEqual(outcome.suggestions.count, 1, "\(pin.why): exactly one tier")
            XCTAssertEqual(outcome.suggestions.first?.code, pin.code,
                           "\(pin.site) at \(pin.size) cm² — \(pin.why)")
            XCTAssertEqual(outcome.suggestions.first?.modifiers, [],
                           "\(pin.why): an unmodified documented fact carries no modifier")
        }
        // Over 30.0 cm² is family-blind: every family tiers 14300.
        for site in ["cheek", "nose", "forearm", "hand"] {
            XCTAssertEqual(plastic(.adjacentTissueTransfer, 45.0, site).suggestions.first?.code,
                           "14300", "over 30.0 cm² codes any site — site only breaks ties under 30.0")
        }
    }

    /// The ladder is DATA carrying its rule sentences: all nine codes
    /// present, every (family, tier) pair resolves to exactly one row,
    /// every row's rule sentence names the procedure and the site
    /// family, and suggestions quote their row's sentence verbatim —
    /// visible reasoning as data, not as re-derivation.
    func testATTCatalogCarriesTheFullLadderAsRuleSentenceData() {
        let codes = Set(PlasticCoding.attLadder.map(\.code))
        XCTAssertEqual(codes,
                       ["14000", "14001", "14020", "14021", "14040", "14041", "14060", "14061", "14300"],
                       "the full 14000-series ladder plus 14300 — nothing missing, nothing extra")
        XCTAssertEqual(PlasticCoding.attLadder.count, 9)
        for family in PlasticSiteFamily.allCases {
            for size in [8.0, 20.0, 45.0] {
                let row = PlasticCoding.attRow(family: family, size: size)
                XCTAssertEqual(PlasticCoding.attLadder.filter {
                    $0.family == row.family && $0.sizeClass == row.sizeClass
                }.count, 1,
                "exactly one row tiers \(family.rawValue) at \(size) cm² — the table never offers two")
                XCTAssertTrue(row.ruleSentence.contains("adjacent tissue transfer"),
                              "every row's rule sentence names the procedure")
                if let rowFamily = row.family {
                    XCTAssertEqual(rowFamily, family,
                                   "under 30.0 cm² the family tiers its own row")
                    XCTAssertTrue(row.ruleSentence.contains(rowFamily.phrase),
                                  "a family row's rule sentence names its site family")
                } else {
                    XCTAssertTrue(row.ruleSentence.contains("any site"),
                                  "the over-30.0 row is family-blind by descriptor")
                }
            }
        }
        // The suggestion quotes its row's rule sentence, verbatim.
        let outcome = plastic(.adjacentTissueTransfer, 8.0, "cheek")
        let row = PlasticCoding.attRow(family: .headNeck, size: 8.0)
        XCTAssertEqual(outcome.suggestions.first?.rationale,
                       "code 14000 — \(row.ruleSentence); measured defect 8.0 cm².",
                       "the rule sentence rides the suggestion byte-for-byte — reasoning as data")
    }

    // MARK: - Ambiguity refuses by name (never a guess)

    /// A missing defect size refuses ASKING FOR THE MEASUREMENT — for
    /// both shapes, byte-pinned — and never suggests a tier.
    func testMissingDefectSizeRefusesByNameAskingForTheMeasurement() {
        let att = plastic(.adjacentTissueTransfer, nil, "cheek")
        XCTAssertEqual(att.suggestions, [], "no measurement, no tier — never a guess")
        XCTAssertEqual(att.refusals, [
            "Adjacent tissue transfer: defect size in cm² is required to tier the 14000-series ladder — refusing rather than guessing a tier; measure the defect surface area and re-enter.",
        ])
        XCTAssertTrue((att.refusals.first ?? "").contains("measure"),
                      "the refusal asks for the measurement itself, by name")

        let mohs = plastic(.mohsDefectRepair, nil, "nose", method: .flap)
        XCTAssertEqual(mohs.suggestions, [])
        XCTAssertEqual(mohs.refusals, [
            "Mohs defect reconstruction: defect size in cm² is required to tier the reconstruction — refusing rather than guessing a tier; measure the defect surface area and re-enter.",
        ])
    }

    /// A documented site that could tier two ways refuses stating BOTH
    /// candidates (size-resolved, tier phrases included) — the engine
    /// never picks the likelier family. Three families name all three.
    func testTwoWayTierOverlapRefusesStatingBothCandidates() {
        let twoWay = plastic(.adjacentTissueTransfer, 8.0, "nose and cheek")
        XCTAssertEqual(twoWay.suggestions, [], "a two-way overlap never tiers one way")
        XCTAssertEqual(twoWay.refusals, [
            "Adjacent tissue transfer: the documented site spans more than one tier family — with defect 8.0 cm², both 14000 (head or neck, up to 10.0 cm²) and 14020 (eyelids, nose, ears, or lips, up to 10.0 cm²) claim this defect; refusing rather than tiering it two ways.",
        ])
        XCTAssertTrue((twoWay.refusals.first ?? "").contains("14000") && (twoWay.refusals.first ?? "").contains("14020"),
                      "both candidates are stated in the refusal")

        let mohs = plastic(.mohsDefectRepair, 4.0, "nose and cheek", method: .flap)
        XCTAssertEqual(mohs.suggestions, [])
        XCTAssertEqual(mohs.refusals.first,
                       "Mohs defect reconstruction: the documented site spans more than one tier family — with defect 4.0 cm², both 14000 (head or neck, up to 10.0 cm²) and 14020 (eyelids, nose, ears, or lips, up to 10.0 cm²) claim this defect; refusing rather than tiering it two ways.")

        let threeWay = plastic(.adjacentTissueTransfer, 8.0, "nose, cheek, and hand")
        XCTAssertEqual(threeWay.suggestions, [])
        XCTAssertTrue((threeWay.refusals.first ?? "").contains("14000")
                      && (threeWay.refusals.first ?? "").contains("14020")
                      && (threeWay.refusals.first ?? "").contains("14060")
                      && (threeWay.refusals.first ?? "").contains("all claim this defect"),
                      "every candidate is stated when three families claim the defect")

        let noFamily = plastic(.adjacentTissueTransfer, 8.0, "unspecified region")
        XCTAssertEqual(noFamily.suggestions, [])
        XCTAssertTrue((noFamily.refusals.first ?? "").contains("names no plastic-catalog site family"),
                      "a site naming no family refuses for the site, by name")
    }

    /// A laterality statement naming more than one side refuses and
    /// never codes LT/RT/-50; single-side and bilateral statements
    /// code with their documented modifier.
    func testConflictingLateralityRefusesRatherThanCodingASide() {
        for conflicting in ["left and right", "Left, then Right", "left plus bilateral"] {
            let outcome = plastic(.adjacentTissueTransfer, 8.0, "cheek", laterality: conflicting)
            XCTAssertEqual(outcome.suggestions, [],
                           "'\(conflicting)' must not code a side — a coded wrong side is the same wrong-site hazard downstream")
            XCTAssertEqual(outcome.refusals, [
                "Conflicting laterality: the documentation names more than one side without a single bilateral statement — refusing rather than guessing the side; state the side, or state bilateral explicitly.",
            ])
        }
        XCTAssertEqual(plastic(.adjacentTissueTransfer, 8.0, "cheek", laterality: "left")
            .suggestions.first?.modifiers, ["LT"], "a single documented left codes LT")
        XCTAssertEqual(plastic(.adjacentTissueTransfer, 8.0, "cheek", laterality: "bilateral")
            .suggestions.first?.modifiers, ["50"], "an explicit bilateral statement codes 50")
    }

    // MARK: - The modifier web (reasons ride the suggestions)

    /// -50 fires on BOTH shapes — the plastic engine and the library
    /// engine (breast reduction through CPTAssist) — with the SAME
    /// byte-identical reason sentence. One vocabulary, never two.
    func testBilateralModifierFiresOnBothShapesWithTheReasonSentence() throws {
        let plasticSide = plastic(.adjacentTissueTransfer, 8.0, "hand", laterality: "bilateral")
        XCTAssertEqual(plasticSide.suggestions.first?.rendered, "14060-50",
                       "bilateral ATT of the hands codes 14060 with modifier 50")
        XCTAssertEqual(plasticSide.suggestions.first?.rationale,
                       "code 14060 — \(PlasticCoding.attRow(family: .handsFeet, size: 8.0).ruleSentence); measured defect 8.0 cm²; bilateral procedure → modifier 50.",
                       "the rule sentence carries the reason for the modifier, verbatim")

        let reduction = try XCTUnwrap(ProcedureCatalog.standard.procedure(id: "reduction-mammoplasty"))
        let librarySide = CPTAssist.suggest([CPTInput(procedure: reduction, laterality: "bilateral")])
        XCTAssertEqual(librarySide.suggestions.first?.rendered, "19318-50",
                       "bilateral breast reduction codes 19318 with modifier 50 — the library shape")
        XCTAssertTrue(librarySide.suggestions.first?.rationale
            .contains("bilateral procedure → modifier 50") ?? false,
            "the library engine's sentence…")
        XCTAssertTrue(plasticSide.suggestions.first?.rationale
            .contains("bilateral procedure → modifier 50") ?? false,
            "…and the plastic engine's sentence are the same bytes — one modifier vocabulary")
    }

    /// A staged session (sequential excision) codes -58 with the
    /// reason in the sentence; modifiers combine in order (-50-58).
    func testStagedModifierFiresWithTheReasonSentence() {
        let staged = plastic(.adjacentTissueTransfer, 8.0, "cheek", session: .staged)
        XCTAssertEqual(staged.suggestions.first?.rendered, "14000-58",
                       "a planned staged procedure codes modifier 58")
        XCTAssertTrue(staged.suggestions.first?.rationale
            .contains("planned staged procedure — sequential excision in the postoperative period → modifier 58") == true,
            "the reason rides the sentence: staged, sequential, postoperative")

        let combined = plastic(.mohsDefectRepair, 4.0, "nose",
                               laterality: "bilateral", session: .staged, method: .flap)
        XCTAssertEqual(combined.suggestions.first?.rendered, "14020-50-58",
                       "bilateral AND staged carry both modifiers, in order")
    }

    /// A same-session repeat codes -76 with the reason in the sentence.
    func testRepeatModifierFiresWithTheReasonSentence() {
        let repeated = plastic(.adjacentTissueTransfer, 4.0, "ear", session: .repeatSameSession)
        XCTAssertEqual(repeated.suggestions.first?.rendered, "14020-76",
                       "the same procedure repeated in the same session codes modifier 76")
        XCTAssertTrue(repeated.suggestions.first?.rationale
            .contains("same procedure repeated by the same physician in the same session → modifier 76") == true,
            "the reason rides the sentence: same procedure, same physician, same session")
        XCTAssertEqual(plastic(.mohsDefectRepair, 60.0, "forearm", session: .repeatSameSession, method: .graft)
            .suggestions.first?.rendered, "15100-76",
            "the repeat modifier rides the Mohs graft shape too")
    }

    // MARK: - Mohs repair stacking (one reconstruction per defect)

    /// Repair-only vs graft vs flap on the same defect: each method
    /// codes its own table exactly once, the graft arithmetic is
    /// part-thereof math, carried tables refuse honestly where the
    /// catalog does not carry a family, and two documented methods
    /// refuse rather than stack.
    func testMohsRepairStackingRulesTierEachMethodOnce() {
        // Flap → the ATT ladder, with the stacking rule visible.
        let flap = plastic(.mohsDefectRepair, 4.0, "nose", method: .flap)
        XCTAssertEqual(flap.suggestions.map(\.code), ["14020"],
                       "the flap IS the adjacent-tissue-transfer ladder")
        XCTAssertTrue(flap.suggestions[0].rationale
            .contains("Mohs defect reconstruction — one reconstruction codes per defect"),
            "the stacking rule rides every Mohs suggestion")

        // Graft → the split-thickness table, part-thereof arithmetic.
        XCTAssertEqual(plastic(.mohsDefectRepair, 100.0, "forearm", method: .graft)
            .suggestions.map(\.code), ["15100"],
            "100.0 cm² is the first unit exactly — no additional unit owed")
        let stsg = plastic(.mohsDefectRepair, 250.0, "trunk", method: .graft)
        XCTAssertEqual(stsg.suggestions.map(\.code), ["15100", "15101", "15101"],
                       "250.0 cm² owes two additional 100.0 cm² units (part thereof)")
        XCTAssertTrue(stsg.suggestions[1].rationale.contains("(unit 1 of 2)"))
        XCTAssertTrue(stsg.suggestions[2].rationale.contains("(unit 2 of 2)"),
                      "each additional unit is labeled — the arithmetic stays visible")

        // Graft of eyelid/nose/ear/lip → the full-thickness 2.5 cm² table.
        let ftsg = plastic(.mohsDefectRepair, 6.0, "lip", method: .graft)
        XCTAssertEqual(ftsg.suggestions.map(\.code), ["15260", "15261", "15261"],
                       "6.0 cm² of lip owes the first 2.5 cm² unit plus two additional")

        // Layered repair → the carried 13100-series subset, boundaries included.
        for (size, code) in [(7.5, "13100"), (7.6, "13101"), (12.5, "13101"),
                             (12.6, "13102"), (25.0, "13102")] {
            XCTAssertEqual(plastic(.mohsDefectRepair, size, "forearm", method: .layeredRepair)
                .suggestions.first?.code, code,
                "layered repair at \(size) cm² tiers \(code) — the repair ladder's own boundaries")
        }

        // Carried tables refuse honestly where the catalog does not carry a family.
        let graftHand = plastic(.mohsDefectRepair, 10.0, "hand", method: .graft)
        XCTAssertEqual(graftHand.suggestions, [])
        XCTAssertEqual(graftHand.refusals, [
            "Mohs defect reconstruction by graft, hands or feet: the graft table for this site family is not carried by the plastic catalog — a human coder assigns the graft code set; no suggestion invented.",
        ])
        let overCarried = plastic(.mohsDefectRepair, 30.0, "forearm", method: .layeredRepair)
        XCTAssertEqual(overCarried.suggestions, [])
        XCTAssertEqual(overCarried.refusals, [
            "Mohs defect reconstruction by layered repair: defect 30.0 cm² exceeds the carried layered-repair table (up to 25.0 cm²) — a human coder assigns the repair code set; no suggestion invented.",
        ])

        // Two documented methods refuse rather than stack; no method refuses for the method.
        let stacked = plastic(.mohsDefectRepair, 4.0, "nose", method: .graftAndFlapDocumented)
        XCTAssertEqual(stacked.suggestions, [])
        XCTAssertEqual(stacked.refusals, [
            "Mohs defect reconstruction: graft and flap are both documented on the same defect — only one reconstruction codes per defect; refusing rather than stacking.",
        ])
        let methodless = plastic(.mohsDefectRepair, 4.0, "nose", method: nil)
        XCTAssertEqual(methodless.suggestions, [])
        XCTAssertEqual(methodless.refusals, [
            "Mohs defect reconstruction: the repair method (layered repair, graft, or flap) is required — refusing rather than guessing the reconstruction.",
        ])
    }

    // MARK: - G3 numbers pinned in the gate

    /// The extended golden set's numbers, measured IN the gate: every
    /// class recall AND precision 1.000, refusals byte-exact, nothing
    /// invented, nothing missed, at least 12 plastic shapes — a
    /// regression in any number here is a red gate.
    func testG3PlasticGoldenSetNumbersArePinned() {
        let report = PlasticEvalHarness.evaluate()
        print(report.renderedReport())
        for score in report.scores {
            XCTAssertEqual(score.recall, 1.0,
                           "\(score.kind.rawValue): \(score.planted - score.recalled) of \(score.planted)"
                               + " expected pairs missed — the plastic engine changed under the golden set")
            XCTAssertEqual(score.precision, 1.0,
                           "\(score.kind.rawValue): \(score.produced - score.precise) of \(score.produced)"
                               + " produced pairs were never expected — invented or over-decorated codes")
        }
        XCTAssertEqual(report.overallRecall, 1.0)
        XCTAssertEqual(report.overallPrecision, 1.0)
        XCTAssertEqual(report.refusalExact, report.refusalExpected,
                       "every refusal fixture must produce its pinned sentence exactly")
        XCTAssertEqual(report.inventedCodes, 0, "an invented code is the cardinal coding sin")
        XCTAssertEqual(report.missedSuggestions, 0)
        XCTAssertGreaterThanOrEqual(report.fixtures, 12,
                                    "the plastic golden set carries at least 12 new shapes")
        let text = report.renderedReport()
        XCTAssertTrue(text.contains("G3 plastic eval — recall/precision by case class"),
                      "the report names itself")
        XCTAssertTrue(text.contains("overall recall: 1.000"))
        XCTAssertTrue(text.contains("overall precision: 1.000"))
    }

    /// The report is a fixed measurement: two full evaluations render
    /// to identical bytes — no clock, no randomness, no drift.
    func testG3PlasticReportIsDeterministicByteForByte() {
        let first = PlasticEvalHarness.evaluate()
        let second = PlasticEvalHarness.evaluate()
        XCTAssertEqual(first, second)
        XCTAssertEqual(first.renderedReport(), second.renderedReport())
    }

    /// The engine itself is deterministic across calls — suggestions
    /// AND refusals, ladder, stacking, and ambiguity shapes alike.
    func testPlasticEngineIsDeterministicAcrossCalls() {
        let battery: [PlasticCodingInput] = [
            PlasticCodingInput(shape: .adjacentTissueTransfer, defectSizeCM2: 10.1, siteText: "lip",
                               laterality: "bilateral", session: .staged, repairMethod: nil),
            PlasticCodingInput(shape: .mohsDefectRepair, defectSizeCM2: 250.0, siteText: "trunk",
                               laterality: nil, session: .repeatSameSession, repairMethod: .graft),
            PlasticCodingInput(shape: .mohsDefectRepair, defectSizeCM2: nil, siteText: "nose",
                               laterality: nil, session: .initial, repairMethod: .flap),
            PlasticCodingInput(shape: .adjacentTissueTransfer, defectSizeCM2: 8.0, siteText: "nose and cheek",
                               laterality: "left and right", session: .initial, repairMethod: nil),
        ]
        let first = PlasticCoding.suggest(battery)
        let second = PlasticCoding.suggest(battery)
        XCTAssertEqual(first, second, "the same documented facts always derive the same answer, byte-for-byte")
        XCTAssertEqual(first.refusals.count, 2,
                       "the refusal battery refuses: missing size, conflicting laterality (the conflict gate precedes the overlap gate)")
    }

    // MARK: - The surface renders, never re-derives (source pins)

    /// Source pins: the workbench's plastic section renders the
    /// engine's rule sentences through the existing suggestion card
    /// and its refusals as SELECTABLE banners; every chrome string
    /// lives in the AppChrome table in BOTH languages; the sheet
    /// never runs the engine — ScribeModel forwards, the engine
    /// derives; and the tier constants are named clinical constants,
    /// never bare literals in the math.
    func testWorkbenchRendersPlasticRuleSentencesAndRefusals() throws {
        let view = try plasticSource("Sources/KestrelSurgicalApp/CodingWorkbenchView.swift")
        XCTAssertTrue(view.contains("plasticSection"), "the plastic section exists in the workbench")
        XCTAssertTrue(view.contains("chrome.s(.plasticHeading)"), "its heading is chrome, both languages")
        XCTAssertTrue(view.contains("chrome.s(.plasticRunButton)"), "its action is chrome, both languages")
        XCTAssertTrue(view.contains("model.runPlasticCoding"), "the sheet forwards to the model")
        XCTAssertTrue(view.contains("outcome.suggestions") && view.contains("outcome.refusals"),
                      "it renders the engine's suggestions AND refusals")
        XCTAssertTrue(view.contains("suggestionCard(suggestion)"),
                      "plastic suggestions render through the modifier-note card — one pattern")
        XCTAssertTrue(view.contains(".textSelection(.enabled)"),
                      "refusal banners are selectable — the copyability doctrine")
        XCTAssertFalse(view.contains("PlasticCoding.suggest"),
                       "the sheet never runs the engine itself")
        XCTAssertFalse(view.contains("PlasticCodingInput("),
                       "the sheet never builds engine inputs — it collects documented facts")

        let model = try plasticSource("Sources/KestrelSurgicalApp/ScribeModel.swift")
        XCTAssertTrue(model.contains("PlasticCoding.suggest"),
                      "ScribeModel forwards to the real engine — one derivation path")

        let chrome = try plasticSource("Sources/SurgeonKit/AppChrome.swift")
        let plasticKeys = ["plasticHeading", "plasticNote", "plasticShapeLabel", "plasticShapeATT",
                           "plasticShapeMohs", "plasticSizePrompt", "plasticSitePrompt",
                           "plasticLateralityUndocumented", "plasticSessionLabel", "plasticSessionInitial",
                           "plasticSessionStaged", "plasticSessionRepeat", "plasticMethodLabel",
                           "plasticMethodLayeredRepair", "plasticMethodGraft", "plasticMethodFlap",
                           "plasticMethodGraftAndFlap", "plasticRunButton", "plasticRunHelp"]
        for key in plasticKeys {
            let occurrences = chrome.components(separatedBy: key).count - 1
            XCTAssertGreaterThanOrEqual(occurrences, 3,
                                        "AppChrome carries \(key) as a case AND in both language tables")
        }
        XCTAssertTrue(chrome.contains(".plasticHeading: \"Plastic surgery coding\""),
                      "the EN table carries the plastic heading")
        XCTAssertTrue(chrome.contains(".plasticHeading: \"Codificación de cirugía plástica\""),
                      "the ES table carries the plastic heading")

        let engine = try plasticSource("Sources/SurgeonKit/PlasticCoding.swift")
        XCTAssertTrue(engine.contains("static let attLowTierCeilingCM2 = 10.0"),
                      "the 10.0 cm² tier boundary is a named clinical constant")
        XCTAssertTrue(engine.contains("static let attHighTierCeilingCM2 = 30.0"),
                      "the 30.0 cm² tier boundary is a named clinical constant")
        XCTAssertTrue(engine.contains("clinical constants"),
                      "the constants carry their source comment")
    }

    // The registration line lives in the mission journal for the
    // supervisor to apply at merge (the parallel-merge protocol): the
    // registry in Sources/surgeon-checks/main.swift is NOT edited on
    // this branch. Post-registration expectation on this tree: the
    // baseline 474 checks / 3 failures preserved + these 13 checks,
    // 0 failures among them (487 executed, 3 pre-existing failures).
    //
    //     SurgeonChecks.__plasticCodingCheckSet,

    static let __plasticCodingCheckSet = CheckSet(
        suite: "PlasticCodingChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testATTSizeLadderTiersKnownDefectSizesExactly") { $0.testATTSizeLadderTiersKnownDefectSizesExactly() },
            .init(name: "testATTCatalogCarriesTheFullLadderAsRuleSentenceData") { $0.testATTCatalogCarriesTheFullLadderAsRuleSentenceData() },
            .init(name: "testMissingDefectSizeRefusesByNameAskingForTheMeasurement") { $0.testMissingDefectSizeRefusesByNameAskingForTheMeasurement() },
            .init(name: "testTwoWayTierOverlapRefusesStatingBothCandidates") { $0.testTwoWayTierOverlapRefusesStatingBothCandidates() },
            .init(name: "testConflictingLateralityRefusesRatherThanCodingASide") { $0.testConflictingLateralityRefusesRatherThanCodingASide() },
            .init(name: "testBilateralModifierFiresOnBothShapesWithTheReasonSentence") { try $0.testBilateralModifierFiresOnBothShapesWithTheReasonSentence() },
            .init(name: "testStagedModifierFiresWithTheReasonSentence") { $0.testStagedModifierFiresWithTheReasonSentence() },
            .init(name: "testRepeatModifierFiresWithTheReasonSentence") { $0.testRepeatModifierFiresWithTheReasonSentence() },
            .init(name: "testMohsRepairStackingRulesTierEachMethodOnce") { $0.testMohsRepairStackingRulesTierEachMethodOnce() },
            .init(name: "testG3PlasticGoldenSetNumbersArePinned") { $0.testG3PlasticGoldenSetNumbersArePinned() },
            .init(name: "testG3PlasticReportIsDeterministicByteForByte") { $0.testG3PlasticReportIsDeterministicByteForByte() },
            .init(name: "testPlasticEngineIsDeterministicAcrossCalls") { $0.testPlasticEngineIsDeterministicAcrossCalls() },
            .init(name: "testWorkbenchRendersPlasticRuleSentencesAndRefusals") { try $0.testWorkbenchRendersPlasticRuleSentencesAndRefusals() },
        ])
}

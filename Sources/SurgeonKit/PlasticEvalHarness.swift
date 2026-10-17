// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

// G3 plastic golden-set evaluation harness (PS-4): the plastic arm of
// the G3 doctrine (evals/eval-strategy.md §1, corpus G3). The same
// machine CPTEvalHarness answers to, pointed at the plastic coding
// engine — recall AND precision over a fixed fixture table, refusal
// sentences exact, invented codes counted on their own line. The
// golden set GREW: every plastic shape the workbench surfaces is a
// fixture class here, so a regression in the numbers is a red gate.
//
// Doctrine (fixed, same teeth as the G3 core arm):
// - DETERMINISTIC, ZERO RANDOMNESS. The fixture table is fixed data;
//   nothing here calls random() or reads a clock.
// - ALL SYNTHETIC. Invented coding cases in the Dr. Synth convention.
// - GROUND TRUTH BY CONSTRUCTION. Expected pairs are authored against
//   the plastic catalog's own data (codes, tier constants); a
//   disagreement is investigated, never bent.
// - HONESTY OVER FLATTERY. Missed expectations (recall) and invented
//   or over-decorated codes (precision) are counted on separate lines.
// - REFUSALS ARE EXACT. A refusal fixture expects the engine's pinned
//   sentence byte-for-byte; a suggestion where a refusal was expected
//   counts as an invented code — the cardinal sin this engine exists
//   to prevent.

import Foundation

/// The plastic case classes G3 covers — every shape PS-4's workbench
/// section surfaces, each its own line in the report.
enum PlasticEvalCaseClass: String, Sendable, Equatable, CaseIterable {
    /// The 14000-series ladder: known defect sizes tier to exact codes
    /// per site family, boundaries included.
    case attLadder
    /// Mohs repair stacking: one reconstruction codes per defect —
    /// flap, graft (with unit arithmetic), or layered repair.
    case mohsRepair
    /// Documented bilateral plastic surgery → modifier 50.
    case plasticBilateral
    /// A planned staged procedure (sequential excision) → modifier 58.
    case stagedSession
    /// The same procedure repeated in the same session → modifier 76.
    case repeatSession
    /// Ambiguity refusals — the missing measurement, the two-way tier
    /// overlap, the conflicting side, the stacked reconstructions.
    case ambiguityRefusal
}

/// One expected (code, modifiers) pair — exact, modifiers included: an
/// over-decorated suggestion is not the expected code.
struct PlasticEvalExpected: Sendable, Equatable {
    let code: String
    let modifiers: [String]

    init(_ code: String, _ modifiers: [String]) {
        self.code = code
        self.modifiers = modifiers
    }
}

/// One fixed plastic coding case: the inputs, the expected
/// suggestions, and the expected refusals (exact pinned sentences, in
/// engine order).
struct PlasticEvalFixture: Sendable {
    let name: String
    let caseClass: PlasticEvalCaseClass
    let inputs: [PlasticCodingInput]
    let expectedSuggestions: [PlasticEvalExpected]
    let expectedRefusals: [String]
}

/// Per-class score. `planted`/`recalled` count expected pairs;
/// `produced`/`precise` count the engine's pairs.
struct PlasticEvalClassScore: Sendable, Equatable {
    let kind: PlasticEvalCaseClass
    let planted: Int
    let recalled: Int
    let produced: Int
    let precise: Int

    var recall: Double { planted == 0 ? 1.0 : Double(recalled) / Double(planted) }
    var precision: Double { produced == 0 ? 1.0 : Double(precise) / Double(produced) }
}

/// One deterministic G3 plastic measurement block.
struct PlasticEvalReport: Sendable, Equatable {
    let fixtures: Int
    let scores: [PlasticEvalClassScore]
    /// Expected suggestion pairs across all fixtures.
    var expectedSuggestions: Int { scores.reduce(0) { $0 + $1.planted } }
    /// Refusal sentences expected across all fixtures.
    let refusalExpected: Int
    /// Refusal sentences produced exactly as pinned (arrays equal).
    let refusalExact: Int
    /// Produced pairs the ground truth does not carry — invented or
    /// over-decorated codes. Must be zero; reported on its own line.
    let inventedCodes: Int
    /// Expected pairs the engine did not produce exactly.
    let missedSuggestions: Int

    var overallRecall: Double {
        let planted = scores.reduce(0) { $0 + $1.planted }
        return planted == 0 ? 1.0 : Double(scores.reduce(0) { $0 + $1.recalled }) / Double(planted)
    }

    var overallPrecision: Double {
        let produced = scores.reduce(0) { $0 + $1.produced }
        return produced == 0 ? 1.0 : Double(scores.reduce(0) { $0 + $1.precise }) / Double(produced)
    }

    /// One human-readable block, identical every run: per-class
    /// planted/produced/recall/precision, overall lines, the worst
    /// class named, and the refusal/honesty counts on their own lines.
    func renderedReport() -> String {
        let classWidth = max(
            "class".count,
            (scores.map { $0.kind.rawValue.count }.max() ?? 0) + 1)
        var lines = [
            "G3 plastic eval — recall/precision by case class",
            "fixtures: \(fixtures) · expected suggestions: \(expectedSuggestions) · expected refusals: \(refusalExpected)",
            "\(PlasticEvalHarness.pad("class", classWidth)) planted produced recall precision",
        ]
        for score in scores {
            lines.append(
                "\(PlasticEvalHarness.pad(score.kind.rawValue, classWidth))"
                    + " \(PlasticEvalHarness.cell(score.planted)) \(PlasticEvalHarness.cell(score.produced))"
                    + " \(String(format: "%.3f", score.recall))"
                    + " \(String(format: "%.3f", score.precision))")
        }
        lines.append("overall recall: \(String(format: "%.3f", overallRecall))"
                     + " · overall precision: \(String(format: "%.3f", overallPrecision))")
        if let worst = scores.min(by: { lhs, rhs in
            (min(lhs.recall, lhs.precision), lhs.kind.rawValue)
                < (min(rhs.recall, rhs.precision), rhs.kind.rawValue)
        }) {
            lines.append(
                "worst class: \(worst.kind.rawValue)"
                    + " (recall \(String(format: "%.3f", worst.recall))"
                    + " / precision \(String(format: "%.3f", worst.precision)))")
        }
        lines.append(
            "refusals exact: \(refusalExact)/\(refusalExpected)"
            + " · invented codes: \(inventedCodes)"
            + " · missed suggestions: \(missedSuggestions)")
        return lines.joined(separator: "\n")
    }
}

/// The G3 plastic harness: the fixed fixture table plus the scorer.
/// Scoring runs the REAL engine (`PlasticCoding.suggest`) — the same
/// function the workbench's plastic section renders — never a copy of
/// its rules.
enum PlasticEvalHarness {

    // MARK: - The fixture table (fixed data, synthetic throughout)

    /// A fixed plastic input — the one-shape convenience every fixture
    /// below uses.
    private static func one(_ shape: PlasticShapeKind,
                            _ size: Double?,
                            _ site: String?,
                            _ laterality: String? = nil,
                            _ session: PlasticSessionKind = .initial,
                            _ method: PlasticRepairMethod? = nil) -> [PlasticCodingInput] {
        [PlasticCodingInput(shape: shape, defectSizeCM2: size, siteText: site,
                            laterality: laterality, session: session, repairMethod: method)]
    }

    static let fixtures: [PlasticEvalFixture] = [
        // The 14000-series ladder — known sizes, exact codes, every
        // tier boundary pinned by a fixture on each side of it.
        PlasticEvalFixture(
            name: "ATT head/neck 8.0 cm² → 14000",
            caseClass: .attLadder,
            inputs: one(.adjacentTissueTransfer, 8.0, "cheek"),
            expectedSuggestions: [PlasticEvalExpected("14000", [])],
            expectedRefusals: []),
        PlasticEvalFixture(
            name: "ATT head/neck 10.0 cm² → 14000 (low-tier boundary)",
            caseClass: .attLadder,
            inputs: one(.adjacentTissueTransfer, 10.0, "scalp"),
            expectedSuggestions: [PlasticEvalExpected("14000", [])],
            expectedRefusals: []),
        PlasticEvalFixture(
            name: "ATT head/neck 10.1 cm² → 14001 (high-tier boundary)",
            caseClass: .attLadder,
            inputs: one(.adjacentTissueTransfer, 10.1, "forehead"),
            expectedSuggestions: [PlasticEvalExpected("14001", [])],
            expectedRefusals: []),
        PlasticEvalFixture(
            name: "ATT head/neck 30.0 cm² → 14001 (high-tier ceiling)",
            caseClass: .attLadder,
            inputs: one(.adjacentTissueTransfer, 30.0, "neck"),
            expectedSuggestions: [PlasticEvalExpected("14001", [])],
            expectedRefusals: []),
        PlasticEvalFixture(
            name: "ATT head/neck 30.1 cm² → 14300 (any site over 30.0)",
            caseClass: .attLadder,
            inputs: one(.adjacentTissueTransfer, 30.1, "face"),
            expectedSuggestions: [PlasticEvalExpected("14300", [])],
            expectedRefusals: []),
        PlasticEvalFixture(
            name: "ATT eyelids/nose/ears/lips 10.0 cm² → 14020",
            caseClass: .attLadder,
            inputs: one(.adjacentTissueTransfer, 10.0, "nose"),
            expectedSuggestions: [PlasticEvalExpected("14020", [])],
            expectedRefusals: []),
        PlasticEvalFixture(
            name: "ATT eyelids/nose/ears/lips 10.1 cm² → 14021",
            caseClass: .attLadder,
            inputs: one(.adjacentTissueTransfer, 10.1, "lip"),
            expectedSuggestions: [PlasticEvalExpected("14021", [])],
            expectedRefusals: []),
        PlasticEvalFixture(
            name: "ATT trunk/arms/legs 10.0 cm² → 14040",
            caseClass: .attLadder,
            inputs: one(.adjacentTissueTransfer, 10.0, "forearm"),
            expectedSuggestions: [PlasticEvalExpected("14040", [])],
            expectedRefusals: []),
        PlasticEvalFixture(
            name: "ATT trunk/arms/legs 10.1 cm² → 14041",
            caseClass: .attLadder,
            inputs: one(.adjacentTissueTransfer, 10.1, "thigh"),
            expectedSuggestions: [PlasticEvalExpected("14041", [])],
            expectedRefusals: []),
        PlasticEvalFixture(
            name: "ATT hands/feet 10.0 cm² → 14060",
            caseClass: .attLadder,
            inputs: one(.adjacentTissueTransfer, 10.0, "finger"),
            expectedSuggestions: [PlasticEvalExpected("14060", [])],
            expectedRefusals: []),
        PlasticEvalFixture(
            name: "ATT hands/feet 10.1 cm² → 14061",
            caseClass: .attLadder,
            inputs: one(.adjacentTissueTransfer, 10.1, "toe"),
            expectedSuggestions: [PlasticEvalExpected("14061", [])],
            expectedRefusals: []),
        // Mohs repair stacking — one reconstruction per defect.
        PlasticEvalFixture(
            name: "Mohs flap of the nose 4.0 cm² → the ATT ladder (14020)",
            caseClass: .mohsRepair,
            inputs: one(.mohsDefectRepair, 4.0, "nose", nil, .initial, .flap),
            expectedSuggestions: [PlasticEvalExpected("14020", [])],
            expectedRefusals: []),
        PlasticEvalFixture(
            name: "Mohs graft forearm 100.0 cm² → 15100 only",
            caseClass: .mohsRepair,
            inputs: one(.mohsDefectRepair, 100.0, "forearm", nil, .initial, .graft),
            expectedSuggestions: [PlasticEvalExpected("15100", [])],
            expectedRefusals: []),
        PlasticEvalFixture(
            name: "Mohs graft trunk 250.0 cm² → 15100 + 15101 ×2 (part-thereof math)",
            caseClass: .mohsRepair,
            inputs: one(.mohsDefectRepair, 250.0, "trunk", nil, .initial, .graft),
            expectedSuggestions: [
                PlasticEvalExpected("15100", []),
                PlasticEvalExpected("15101", []),
                PlasticEvalExpected("15101", []),
            ],
            expectedRefusals: []),
        PlasticEvalFixture(
            name: "Mohs graft lip 6.0 cm² → 15260 + 15261 ×2 (2.5 cm² units)",
            caseClass: .mohsRepair,
            inputs: one(.mohsDefectRepair, 6.0, "lip", nil, .initial, .graft),
            expectedSuggestions: [
                PlasticEvalExpected("15260", []),
                PlasticEvalExpected("15261", []),
                PlasticEvalExpected("15261", []),
            ],
            expectedRefusals: []),
        PlasticEvalFixture(
            name: "Mohs layered repair forearm 9.0 cm² → 13101",
            caseClass: .mohsRepair,
            inputs: one(.mohsDefectRepair, 9.0, "forearm", nil, .initial, .layeredRepair),
            expectedSuggestions: [PlasticEvalExpected("13101", [])],
            expectedRefusals: []),
        // The modifier web — bilateral, staged, repeat.
        PlasticEvalFixture(
            name: "bilateral ATT of the hands 8.0 cm² → 14060-50",
            caseClass: .plasticBilateral,
            inputs: one(.adjacentTissueTransfer, 8.0, "hand", "bilateral"),
            expectedSuggestions: [PlasticEvalExpected("14060", ["50"])],
            expectedRefusals: []),
        PlasticEvalFixture(
            name: "bilateral Mohs flap of the nose 4.0 cm² → 14020-50",
            caseClass: .plasticBilateral,
            inputs: one(.mohsDefectRepair, 4.0, "nose", "bilateral", .initial, .flap),
            expectedSuggestions: [PlasticEvalExpected("14020", ["50"])],
            expectedRefusals: []),
        PlasticEvalFixture(
            name: "staged ATT of the cheek 8.0 cm² (sequential excision) → 14000-58",
            caseClass: .stagedSession,
            inputs: one(.adjacentTissueTransfer, 8.0, "cheek", nil, .staged),
            expectedSuggestions: [PlasticEvalExpected("14000", ["58"])],
            expectedRefusals: []),
        PlasticEvalFixture(
            name: "staged bilateral Mohs flap → 14020-50-58 (modifiers combine)",
            caseClass: .stagedSession,
            inputs: one(.mohsDefectRepair, 4.0, "nose", "bilateral", .staged, .flap),
            expectedSuggestions: [PlasticEvalExpected("14020", ["50", "58"])],
            expectedRefusals: []),
        PlasticEvalFixture(
            name: "repeat ATT of the ear 4.0 cm², same session → 14020-76",
            caseClass: .repeatSession,
            inputs: one(.adjacentTissueTransfer, 4.0, "ear", nil, .repeatSameSession),
            expectedSuggestions: [PlasticEvalExpected("14020", ["76"])],
            expectedRefusals: []),
        PlasticEvalFixture(
            name: "repeat Mohs graft forearm 60.0 cm², same session → 15100-76",
            caseClass: .repeatSession,
            inputs: one(.mohsDefectRepair, 60.0, "forearm", nil, .repeatSameSession, .graft),
            expectedSuggestions: [PlasticEvalExpected("15100", ["76"])],
            expectedRefusals: []),
        // Ambiguity refusals — exact pinned sentences, never guesses.
        PlasticEvalFixture(
            name: "ATT without a measured defect size refuses by name",
            caseClass: .ambiguityRefusal,
            inputs: one(.adjacentTissueTransfer, nil, "cheek"),
            expectedSuggestions: [],
            expectedRefusals: [
                "Adjacent tissue transfer: defect size in cm² is required to tier the 14000-series ladder — refusing rather than guessing a tier; measure the defect surface area and re-enter.",
            ]),
        PlasticEvalFixture(
            name: "Mohs repair without a measured defect size refuses by name",
            caseClass: .ambiguityRefusal,
            inputs: one(.mohsDefectRepair, nil, "nose", nil, .initial, .flap),
            expectedSuggestions: [],
            expectedRefusals: [
                "Mohs defect reconstruction: defect size in cm² is required to tier the reconstruction — refusing rather than guessing a tier; measure the defect surface area and re-enter.",
            ]),
        PlasticEvalFixture(
            name: "site spanning nose and cheek refuses with both candidates",
            caseClass: .ambiguityRefusal,
            inputs: one(.adjacentTissueTransfer, 8.0, "nose and cheek"),
            expectedSuggestions: [],
            expectedRefusals: [
                "Adjacent tissue transfer: the documented site spans more than one tier family — with defect 8.0 cm², both 14000 (head or neck, up to 10.0 cm²) and 14020 (eyelids, nose, ears, or lips, up to 10.0 cm²) claim this defect; refusing rather than tiering it two ways.",
            ]),
        PlasticEvalFixture(
            name: "laterality naming left and right refuses",
            caseClass: .ambiguityRefusal,
            inputs: one(.adjacentTissueTransfer, 8.0, "cheek", "left and right"),
            expectedSuggestions: [],
            expectedRefusals: [
                "Conflicting laterality: the documentation names more than one side without a single bilateral statement — refusing rather than guessing the side; state the side, or state bilateral explicitly.",
            ]),
        PlasticEvalFixture(
            name: "graft and flap documented on the same defect refuses",
            caseClass: .ambiguityRefusal,
            inputs: one(.mohsDefectRepair, 4.0, "nose", nil, .initial, .graftAndFlapDocumented),
            expectedSuggestions: [],
            expectedRefusals: [
                "Mohs defect reconstruction: graft and flap are both documented on the same defect — only one reconstruction codes per defect; refusing rather than stacking.",
            ]),
        PlasticEvalFixture(
            name: "layered repair over the carried table refuses honestly",
            caseClass: .ambiguityRefusal,
            inputs: one(.mohsDefectRepair, 30.0, "forearm", nil, .initial, .layeredRepair),
            expectedSuggestions: [],
            expectedRefusals: [
                "Mohs defect reconstruction by layered repair: defect 30.0 cm² exceeds the carried layered-repair table (up to 25.0 cm²) — a human coder assigns the repair code set; no suggestion invented.",
            ]),
    ]

    // MARK: - Scoring

    /// Score the real engine over the fixed table. Pure, synchronous,
    /// deterministic — the same call always returns the same report.
    static func evaluate() -> PlasticEvalReport {
        var planted: [PlasticEvalCaseClass: Int] = [:]
        var recalled: [PlasticEvalCaseClass: Int] = [:]
        var produced: [PlasticEvalCaseClass: Int] = [:]
        var precise: [PlasticEvalCaseClass: Int] = [:]
        var refusalExpected = 0
        var refusalExact = 0
        var invented = 0
        var missed = 0

        for fixture in fixtures {
            let result = PlasticCoding.suggest(fixture.inputs)
            let producedPairs = result.suggestions.map { PlasticEvalExpected($0.code, $0.modifiers) }
            let expectedPairs = fixture.expectedSuggestions

            var producedMatched = Array(repeating: false, count: producedPairs.count)
            for expected in expectedPairs {
                if let at = producedPairs.enumerated()
                    .first(where: { $0.element == expected && !producedMatched[$0.offset] })?.offset {
                    producedMatched[at] = true
                    recalled[fixture.caseClass, default: 0] += 1
                } else {
                    missed += 1
                }
            }
            produced[fixture.caseClass, default: 0] += producedPairs.count
            precise[fixture.caseClass, default: 0] += producedMatched.filter(\.self).count
            planted[fixture.caseClass, default: 0] += expectedPairs.count
            invented += producedMatched.filter { !$0 }.count

            refusalExpected += fixture.expectedRefusals.count
            if result.refusals == fixture.expectedRefusals {
                refusalExact += fixture.expectedRefusals.count
            }
        }

        let scores = PlasticEvalCaseClass.allCases.map { kind in
            PlasticEvalClassScore(
                kind: kind,
                planted: planted[kind] ?? 0,
                recalled: recalled[kind] ?? 0,
                produced: produced[kind] ?? 0,
                precise: precise[kind] ?? 0)
        }
        return PlasticEvalReport(
            fixtures: fixtures.count,
            scores: scores,
            refusalExpected: refusalExpected,
            refusalExact: refusalExact,
            inventedCodes: invented,
            missedSuggestions: missed)
    }

    // MARK: - Report formatting (the G2/G3 exact helpers, same shapes)

    static func pad(_ text: String, _ width: Int) -> String {
        text.padding(toLength: max(width, text.count), withPad: " ", startingAt: 0)
    }

    static func cell(_ value: Int) -> String {
        String(value).padding(toLength: 8, withPad: " ", startingAt: 0)
    }
}

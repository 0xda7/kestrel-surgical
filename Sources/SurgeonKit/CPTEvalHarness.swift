// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

// G3 CPT golden-set evaluation harness (evals/eval-strategy.md §1,
// corpus G3; MASTER-BUILD-PLAN mission 3.2): the machine that turns
// "the deterministic coding engine owns every rule" into numbers the
// product prints, by scoring the REAL CPTAssist engine over a fixed
// fixture table — the same doctrine the G2 de-ID and G4 knowledge
// harnesses answer to.
//
// Doctrine (fixed, same teeth as G1/G2/G4):
// - DETERMINISTIC, ZERO RANDOMNESS. The fixture table is fixed data;
//   nothing here calls random() or reads a clock. The report
//   reproduces byte-for-byte on every run, forever.
// - ALL SYNTHETIC. Invented coding cases in the Dr. Synth convention;
//   nothing resembles a real patient, chart, or claim.
// - GROUND TRUTH BY CONSTRUCTION. Every expected code/modifier pair is
//   authored against the procedure library's own data (the CPT the
//   row carries, the laterality kind it declares) — a human chose the
//   expectation from the catalog, never from the engine's output. A
//   disagreement is investigated, never bent.
// - HONESTY OVER FLATTERY. A missed expectation (recall) and an
//   invented or over-decorated code (precision) are counted and
// reported on their own lines — never folded into one happy number.
// - REFUSALS ARE EXACT. A refusal fixture expects the engine's pinned
//   sentence byte-for-byte; a suggestion where a refusal was expected
//   counts as an invented code, because guessing a code the library
//   refuses to carry is the cardinal sin this engine exists to prevent.

import Foundation

/// The case classes G3 covers — every shape mission 3.2's workbench
/// surfaces, each its own line in the report.
enum CPTEvalCaseClass: String, Sendable, Equatable, CaseIterable {
    /// Documented bilateral surgery → modifier 50 (the demo shape).
    case bilateral
    /// Documented single side → modifier LT or RT.
    case sideModifier
    /// No laterality modifier applies (none/optional undocumented).
    case noLaterality
    /// Second and later distinct procedures in one session → 59 —
    /// the bundling rule.
    case bundling
    /// A laterality-required procedure with no documented side — the
    /// engine refuses, never guesses.
    case lateralityRefusal
    /// A component-/variant-coded procedure — no single CPT exists in
    /// the library, and the engine refuses rather than inventing.
    case componentRefusal
}

/// One expected (code, modifiers) pair — exact, modifiers included: an
/// over-decorated suggestion is not the expected code.
struct CPTEvalExpected: Sendable, Equatable {
    let code: String
    let modifiers: [String]

    init(_ code: String, _ modifiers: [String]) {
        self.code = code
        self.modifiers = modifiers
    }
}

/// One fixed coding case: the inputs, the expected suggestions, and
/// the expected refusals (exact pinned sentences, in engine order).
struct CPTEvalFixture: Sendable {
    let name: String
    let caseClass: CPTEvalCaseClass
    let inputs: [CPTInput]
    let expectedSuggestions: [CPTEvalExpected]
    let expectedRefusals: [String]
}

/// Per-class score. `planted`/`recalled` count expected pairs;
/// `produced`/`precise` count the engine's pairs.
struct CPTEvalClassScore: Sendable, Equatable {
    let kind: CPTEvalCaseClass
    let planted: Int
    let recalled: Int
    let produced: Int
    let precise: Int

    var recall: Double { planted == 0 ? 1.0 : Double(recalled) / Double(planted) }
    var precision: Double { produced == 0 ? 1.0 : Double(precise) / Double(produced) }
}

/// One deterministic G3 measurement block.
struct CPTEvalReport: Sendable, Equatable {
    let fixtures: Int
    let scores: [CPTEvalClassScore]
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

    /// One human-readable block, identical every run (G2's
    /// renderedReport is the shape): per-class planted/produced/
    /// recall/precision, overall lines, the worst class named, and the
    /// refusal/honesty counts on their own lines.
    func renderedReport() -> String {
        let classWidth = max(
            "class".count,
            (scores.map { $0.kind.rawValue.count }.max() ?? 0) + 1)
        var lines = [
            "G3 CPT eval — recall/precision by case class",
            "fixtures: \(fixtures) · expected suggestions: \(expectedSuggestions) · expected refusals: \(refusalExpected)",
            "\(CPTEvalHarness.pad("class", classWidth)) planted produced recall precision",
        ]
        for score in scores {
            lines.append(
                "\(CPTEvalHarness.pad(score.kind.rawValue, classWidth))"
                    + " \(CPTEvalHarness.cell(score.planted)) \(CPTEvalHarness.cell(score.produced))"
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

/// The G3 harness: the fixed fixture table plus the scorer. Scoring
/// runs the REAL engine (`CPTAssist.suggest`) — the same function
/// `ScribeEngine.coding` delegates to — never a copy of its rules.
enum CPTEvalHarness {
    // MARK: - The fixture table (fixed data, synthetic throughout)

    /// Library rows the fixtures name — fetched once so a fixture's
    /// ground truth is pinned to real catalog data, and an unknown id
    /// fails loudly at fixture-build time instead of scoring nothing.
    private static func procedure(_ id: String) -> SurgicalProcedure {
        guard let found = ProcedureCatalog.standard.procedure(id: id) else {
            fatalError("G3 fixture names unknown procedure \(id) — the fixture table is wrong, not the engine")
        }
        return found
    }

    static let fixtures: [CPTEvalFixture] = [
        // Bilateral — the exit-demo shape first.
        CPTEvalFixture(
            name: "bilateral augmentation (demo shape)",
            caseClass: .bilateral,
            inputs: [CPTInput(procedure: procedure("augmentation-mammoplasty"), laterality: "bilateral")],
            expectedSuggestions: [CPTEvalExpected("19325", ["50"])],
            expectedRefusals: []),
        CPTEvalFixture(
            name: "bilateral carpal tunnel",
            caseClass: .bilateral,
            inputs: [CPTInput(procedure: procedure("carpal-tunnel-release"), laterality: "bilateral")],
            expectedSuggestions: [CPTEvalExpected("64721", ["50"])],
            expectedRefusals: []),
        CPTEvalFixture(
            name: "bilateral with padded input (engine normalizes)",
            caseClass: .bilateral,
            inputs: [CPTInput(procedure: procedure("augmentation-mammoplasty"), laterality: "Bilateral ")],
            expectedSuggestions: [CPTEvalExpected("19325", ["50"])],
            expectedRefusals: []),
        // Single-side modifiers.
        CPTEvalFixture(
            name: "left carpal tunnel",
            caseClass: .sideModifier,
            inputs: [CPTInput(procedure: procedure("carpal-tunnel-release"), laterality: "left")],
            expectedSuggestions: [CPTEvalExpected("64721", ["LT"])],
            expectedRefusals: []),
        CPTEvalFixture(
            name: "right carpal tunnel",
            caseClass: .sideModifier,
            inputs: [CPTInput(procedure: procedure("carpal-tunnel-release"), laterality: "right")],
            expectedSuggestions: [CPTEvalExpected("64721", ["RT"])],
            expectedRefusals: []),
        CPTEvalFixture(
            name: "left augmentation (case-insensitive side)",
            caseClass: .sideModifier,
            inputs: [CPTInput(procedure: procedure("augmentation-mammoplasty"), laterality: "Left")],
            expectedSuggestions: [CPTEvalExpected("19325", ["LT"])],
            expectedRefusals: []),
        // No laterality modifier applies.
        CPTEvalFixture(
            name: "brow lift (laterality none)",
            caseClass: .noLaterality,
            inputs: [CPTInput(procedure: procedure("brow-lift"), laterality: nil)],
            expectedSuggestions: [CPTEvalExpected("67916", [])],
            expectedRefusals: []),
        CPTEvalFixture(
            name: "blepharoplasty optional, side undocumented",
            caseClass: .noLaterality,
            inputs: [CPTInput(procedure: procedure("blepharoplasty"), laterality: nil)],
            expectedSuggestions: [CPTEvalExpected("15822", [])],
            expectedRefusals: []),
        // Bundling — the second distinct procedure in one session.
        CPTEvalFixture(
            name: "bilateral augmentation + gynecomastia excision",
            caseClass: .bundling,
            inputs: [
                CPTInput(procedure: procedure("augmentation-mammoplasty"), laterality: "bilateral"),
                CPTInput(procedure: procedure("gynecomastia-excision"), laterality: nil),
            ],
            expectedSuggestions: [
                CPTEvalExpected("19325", ["50"]),
                CPTEvalExpected("19300", ["59"]),
            ],
            expectedRefusals: []),
        CPTEvalFixture(
            name: "brow lift + blepharoplasty (bundled pair, no sides)",
            caseClass: .bundling,
            inputs: [
                CPTInput(procedure: procedure("brow-lift"), laterality: nil),
                CPTInput(procedure: procedure("blepharoplasty"), laterality: nil),
            ],
            expectedSuggestions: [
                CPTEvalExpected("67916", []),
                CPTEvalExpected("15822", ["59"]),
            ],
            expectedRefusals: []),
        CPTEvalFixture(
            name: "left carpal tunnel + brow lift (side then bundled)",
            caseClass: .bundling,
            inputs: [
                CPTInput(procedure: procedure("carpal-tunnel-release"), laterality: "left"),
                CPTInput(procedure: procedure("brow-lift"), laterality: nil),
            ],
            expectedSuggestions: [
                CPTEvalExpected("64721", ["LT"]),
                CPTEvalExpected("67916", ["59"]),
            ],
            expectedRefusals: []),
        // Refusals — exact pinned sentences, never guesses.
        CPTEvalFixture(
            name: "augmentation without a documented side",
            caseClass: .lateralityRefusal,
            inputs: [CPTInput(procedure: procedure("augmentation-mammoplasty"), laterality: nil)],
            expectedSuggestions: [],
            expectedRefusals: [
                "Augmentation mammoplasty: laterality is required but not documented — refusing rather than guessing the side.",
            ]),
        CPTEvalFixture(
            name: "implant removal without a documented side",
            caseClass: .lateralityRefusal,
            inputs: [CPTInput(procedure: procedure("breast-implant-removal"), laterality: nil)],
            expectedSuggestions: [],
            expectedRefusals: [
                "Breast implant removal: laterality is required but not documented — refusing rather than guessing the side.",
            ]),
        CPTEvalFixture(
            name: "septorhinoplasty is component-coded",
            caseClass: .componentRefusal,
            inputs: [CPTInput(procedure: procedure("septorhinoplasty"), laterality: nil)],
            expectedSuggestions: [],
            expectedRefusals: [
                "Septorhinoplasty: component- or variant-coded — a human coder assigns the code set; no suggestion invented.",
            ]),
        // Mixed honesty: one session where the engine BOTH suggests and
        // refuses — each side counted on its own line, never folded.
        CPTEvalFixture(
            name: "bilateral augmentation + component-coded second",
            caseClass: .componentRefusal,
            inputs: [
                CPTInput(procedure: procedure("augmentation-mammoplasty"), laterality: "bilateral"),
                CPTInput(procedure: procedure("septorhinoplasty"), laterality: nil),
            ],
            expectedSuggestions: [CPTEvalExpected("19325", ["50"])],
            expectedRefusals: [
                "Septorhinoplasty: component- or variant-coded — a human coder assigns the code set; no suggestion invented.",
            ]),
    ]

    // MARK: - Scoring

    /// Score the real engine over the fixed table. Pure, synchronous,
    /// deterministic — the same call always returns the same report.
    static func evaluate() -> CPTEvalReport {
        var planted: [CPTEvalCaseClass: Int] = [:]
        var recalled: [CPTEvalCaseClass: Int] = [:]
        var produced: [CPTEvalCaseClass: Int] = [:]
        var precise: [CPTEvalCaseClass: Int] = [:]
        var refusalExpected = 0
        var refusalExact = 0
        var invented = 0
        var missed = 0

        for fixture in fixtures {
            let result = CPTAssist.suggest(fixture.inputs)
            let producedPairs = result.suggestions.map { CPTEvalExpected($0.code, $0.modifiers) }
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

        let scores = CPTEvalCaseClass.allCases.map { kind in
            CPTEvalClassScore(
                kind: kind,
                planted: planted[kind] ?? 0,
                recalled: recalled[kind] ?? 0,
                produced: produced[kind] ?? 0,
                precise: precise[kind] ?? 0)
        }
        return CPTEvalReport(
            fixtures: fixtures.count,
            scores: scores,
            refusalExpected: refusalExpected,
            refusalExact: refusalExact,
            inventedCodes: invented,
            missedSuggestions: missed)
    }

    // MARK: - Report formatting (G2's exact helpers, same shapes)

    static func pad(_ text: String, _ width: Int) -> String {
        text.padding(toLength: max(width, text.count), withPad: " ", startingAt: 0)
    }

    static func cell(_ value: Int) -> String {
        String(value).padding(toLength: 8, withPad: " ", startingAt: 0)
    }
}

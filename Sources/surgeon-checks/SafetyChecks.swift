// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation
import SurgeonKit

/// SafetyChecks — PS-1's armor: the dose arithmetic, the ceilings, and
/// the gates, pinned with known-value math and a ceiling drill. Every
/// safety number in the product has its pin here.
extension SurgeonChecks {

    // MARK: - Local anesthetic dosing (known-value pins)

    /// 70 kg, lidocaine 1% (10 mg/mL), 20 mL = 200 mg against a
    /// 300 mg ceiling (4.5 mg/kg = 315 scaled, absolute cap 300
    /// applies) → 66.7% → OK with the exact margin.
    func testLidocainePlainKnownValue() throws {
        let v = LocalAnestheticDosing.verdict(agent: .lidocainePlain,
                                              concentrationMgPerMl: 10, volumeMl: 20, weightKg: 70)
        guard case .ok(let mg, let ceiling, let margin) = v else {
            XCTFail("200 mg lidocaine plain at 70 kg must be ok"); return
        }
        XCTAssertEqual(mg, 200, accuracy: 0.001)
        XCTAssertEqual(ceiling, 300, accuracy: 0.001, "absolute cap 300 governs over 4.5×70=315")
        XCTAssertEqual(margin, 100, accuracy: 0.001)
    }

    /// 70 kg, lidocaine 1% with epi, 40 mL = 400 mg against 490
    /// (7 mg/kg) → 81.6% → still OK; 45 mL = 450 mg → 91.8% →
    /// APPROACHING with the exact margin.
    func testApproachingThresholdAt85Percent() throws {
        let okV = LocalAnestheticDosing.verdict(agent: .lidocaineWithEpinephrine,
                                                concentrationMgPerMl: 10, volumeMl: 40, weightKg: 70)
        guard case .ok = okV else { XCTFail("400/490 = 81.6% is ok"); return }
        let nearV = LocalAnestheticDosing.verdict(agent: .lidocaineWithEpinephrine,
                                                  concentrationMgPerMl: 10, volumeMl: 45, weightKg: 70)
        guard case .approaching(let mg, let ceiling, let margin) = nearV else {
            XCTFail("450/490 = 91.8% must be approaching"); return
        }
        XCTAssertEqual(mg, 450, accuracy: 0.001)
        XCTAssertEqual(ceiling, 490, accuracy: 0.001)
        XCTAssertEqual(margin, 40, accuracy: 0.001)
    }

    /// 70 kg, lidocaine 1% plain, 50 mL = 500 mg against the 300 mg
    /// ceiling → REFUSED, over by exactly 200 mg, and the sentence
    /// carries every number.
    func testOverCeilingRefusesWithNumbers() throws {
        let v = LocalAnestheticDosing.verdict(agent: .lidocainePlain,
                                              concentrationMgPerMl: 10, volumeMl: 50, weightKg: 70)
        guard case .exceeded(let mg, let ceiling, let over) = v else {
            XCTFail("500 mg over a 300 mg ceiling must refuse"); return
        }
        XCTAssertEqual(mg, 500, accuracy: 0.001)
        XCTAssertEqual(ceiling, 300, accuracy: 0.001)
        XCTAssertEqual(over, 200, accuracy: 0.001)
        let s = LocalAnestheticDosing.sentence(for: v, agent: .lidocainePlain, weightKg: 70)
        XCTAssertTrue(s.contains("REFUSED") && s.contains("500") && s.contains("300") && s.contains("200"),
                      "the refusal sentence names mg, ceiling, and over-by")
    }

    /// Tumescent discipline: 70 kg at Klein's 35 mg/kg = 2450 mg; a
    /// 1000 mg tumescent dose is well within; the same dose as PLAIN
    /// lidocaine refuses — the agent choice changes the discipline.
    func testTumescentCeilingDiffersFromPlain() throws {
        XCTAssertEqual(LocalAnestheticDosing.effectiveCeilingMg(agent: .lidocaineTumescent, weightKg: 70),
                       2450, accuracy: 0.001)
        guard case .ok = LocalAnestheticDosing.verdict(agent: .lidocaineTumescent,
                                                       concentrationMgPerMl: 5, volumeMl: 200, weightKg: 70) else {
            XCTFail("1000 mg tumescent at 70 kg is within Klein's ceiling"); return
        }
        guard case .exceeded = LocalAnestheticDosing.verdict(agent: .lidocainePlain,
                                                             concentrationMgPerMl: 5, volumeMl: 200, weightKg: 70) else {
            XCTFail("1000 mg as PLAIN lidocaine must refuse"); return
        }
    }

    /// The published ceilings, pinned verbatim — a changed constant is
    /// a red gate, by design (the ceiling drill below proves it bites).
    func testCeilingsArePinnedToPublishedValues() {
        XCTAssertEqual(LocalAnestheticDosing.Agent.lidocainePlain.ceilingMgPerKg, 4.5)
        XCTAssertEqual(LocalAnestheticDosing.Agent.lidocaineWithEpinephrine.ceilingMgPerKg, 7.0)
        XCTAssertEqual(LocalAnestheticDosing.Agent.lidocaineTumescent.ceilingMgPerKg, 35.0)
        XCTAssertEqual(LocalAnestheticDosing.Agent.bupivacainePlain.ceilingMgPerKg, 2.5)
        XCTAssertEqual(LocalAnestheticDosing.Agent.bupivacaineWithEpinephrine.ceilingMgPerKg, 3.0)
        XCTAssertEqual(LocalAnestheticDosing.Agent.bupivacainePlain.absoluteCapMg, 175)
    }

    /// Non-physical inputs (zero/negative weight) refuse outright —
    /// refuse-don't-guess extends to the math's domain.
    func testNonPhysicalInputsRefuse() {
        guard case .exceeded = LocalAnestheticDosing.verdict(agent: .lidocainePlain,
                                                             concentrationMgPerMl: 10, volumeMl: 5, weightKg: 0) else {
            XCTFail("zero weight must refuse, never divide-by-guess"); return
        }
    }

    // MARK: - VTE gate

    /// Caprini-class arithmetic: age 61–74 (2) + major surgery (2) = 4
    /// → High; adding prior VTE (3) = 7 → Highest. Bands pinned.
    func testVTEKnownScoresAndBands() {
        let high: Set<VTERiskGate.Factor> = [.age61to74, .majorSurgery]
        XCTAssertEqual(VTERiskGate.score(high), 4)
        XCTAssertEqual(VTERiskGate.RiskClass.from(score: 4), .high)
        var highest = high
        highest.insert(.priorVTE)
        XCTAssertEqual(VTERiskGate.score(highest), 7)
        XCTAssertEqual(VTERiskGate.RiskClass.from(score: 7), .highest)
        XCTAssertEqual(VTERiskGate.RiskClass.from(score: 0), .low)
        XCTAssertEqual(VTERiskGate.RiskClass.from(score: 2), .moderate)
        let s = VTERiskGate.sentence(score: 4)
        XCTAssertTrue(s.contains("High") && s.contains("4"),
                      "the sentence names class and score")
        XCTAssertTrue(s.contains("surgeon of record"),
                      "prophylaxis stays the surgeon's call, stated")
    }

    // MARK: - Nicotine gate

    /// Flap/graft + current use → conversation required and recorded;
    /// non-elective classes and non-users → silent.
    func testNicotineGateRequiresConversationForElectiveTissue() {
        XCTAssertTrue(NicotineGate.conversationRequired(procedure: .flapOrGraft, status: .current))
        XCTAssertTrue(NicotineGate.conversationRequired(procedure: .implant, status: .recentCessation))
        XCTAssertFalse(NicotineGate.conversationRequired(procedure: .other, status: .current))
        XCTAssertFalse(NicotineGate.conversationRequired(procedure: .flapOrGraft, status: .none))
        let s = NicotineGate.sentence(procedure: .flapOrGraft, status: .current)
        XCTAssertTrue(s.contains("recorded") && s.contains("surgeon of record"),
                      "the gate records a conversation, never blocks surgery")
        XCTAssertEqual(NicotineGate.sentence(procedure: .flapOrGraft, status: .none), "",
                       "no nicotine, no sentence — silence is honesty too")
    }

    // MARK: - Surface pins

    /// The dose sheet and safety section exist and render the engines'
    /// sentences verbatim (never paraphrased).
    func testSafetySurfacesRenderEngineTruth() throws {
        let sheet = try safetySource("Sources/KestrelSurgicalApp/LADoseSheet.swift")
        XCTAssertTrue(sheet.contains("LocalAnestheticDosing.verdict"), "the sheet computes through the engine")
        XCTAssertTrue(sheet.contains("sentence(for:"), "the engine's sentence renders verbatim")
        let review = try safetySource("Sources/KestrelSurgicalApp/ReviewView.swift")
        XCTAssertTrue(review.contains("safetySection"), "the review carries the safety section")
    }

    private func safetySource(_ relative: String) throws -> String {
        try String(contentsOf: URL(fileURLWithPath: relative), encoding: .utf8)
    }

    // MARK: - Suite registration (supervisor-direct, serial build)
    //
    //     SurgeonChecks.__safetyCheckSet,

    static let __safetyCheckSet = CheckSet(
        suite: "SafetyChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testLidocainePlainKnownValue") { try $0.testLidocainePlainKnownValue() },
            .init(name: "testApproachingThresholdAt85Percent") { try $0.testApproachingThresholdAt85Percent() },
            .init(name: "testOverCeilingRefusesWithNumbers") { try $0.testOverCeilingRefusesWithNumbers() },
            .init(name: "testTumescentCeilingDiffersFromPlain") { try $0.testTumescentCeilingDiffersFromPlain() },
            .init(name: "testCeilingsArePinnedToPublishedValues") { $0.testCeilingsArePinnedToPublishedValues() },
            .init(name: "testNonPhysicalInputsRefuse") { $0.testNonPhysicalInputsRefuse() },
            .init(name: "testVTEKnownScoresAndBands") { $0.testVTEKnownScoresAndBands() },
            .init(name: "testNicotineGateRequiresConversationForElectiveTissue") { $0.testNicotineGateRequiresConversationForElectiveTissue() },
            .init(name: "testSafetySurfacesRenderEngineTruth") { try $0.testSafetySurfacesRenderEngineTruth() },
        ])
}

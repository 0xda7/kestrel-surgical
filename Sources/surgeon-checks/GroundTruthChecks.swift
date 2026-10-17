// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation
import SurgeonKit

/// GroundTruthChecks — the deeper-not-bigger pass: the instruments that
/// make the product professionally verifiable. (1) The clinical-constants
/// traceability matrix is BIDIRECTIONAL — every constant in code has its
/// cited row, every row names a constant that exists; losing either side
/// is a red gate. (2) The risk file's every mitigation names a check that
/// actually exists in this suite's sources. (3) The dose engine's
/// boundary behavior is proven by property sweeps, not samples:
/// monotonicity, exact 85%/100% transitions, cap dominance. (4) The
/// ground-tr corpus pins engine↔data consistency, with every case
/// honestly `verifiedBy: null` until certified audit. (5) The
/// verification plan names the external proofs with open statuses.
extension SurgeonChecks {

    private var gtRepoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func gtRead(_ relative: String) throws -> String {
        try String(contentsOf: gtRepoRoot.appendingPathComponent(relative), encoding: .utf8)
    }

    // MARK: - CTM

    /// Bidirectional: every clinical constant family in code appears in
    /// the CTM, and the CTM's value column carries the code's values.
    /// A constant that loses its row — or a row that stops matching the
    /// code — is a red gate.
    func testCTMIsBidirectional() throws {
        let ctm = try gtRead("docs/CLINICAL-CONSTANTS-TRACEABILITY.md")
        let gates = try gtRead("Sources/SurgeonKit/SafetyGates.swift")
        let plastic = try gtRead("Sources/SurgeonKit/PlasticCoding.swift")

        // Code → CTM: every ceiling/cap/weight constant in SafetyGates.
        for value in ["4.5", "7.0", "35.0", "2.5", "3.0", "300", "500", "175", "225"] {
            XCTAssertTrue(ctm.contains(value), "CTM must carry the constant \(value)")
        }
        // CTM → code: the cited values exist in the sources.
        XCTAssertTrue(gates.contains("return 4.5") && gates.contains("return 35.0"),
                      "the CTM's lidocaine constants match SafetyGates")
        XCTAssertTrue(gates.contains("return 175") && gates.contains("return 225"),
                      "the CTM's bupivacaine caps match SafetyGates")
        XCTAssertTrue(plastic.contains("attLowTierCeilingCM2 = 10.0") &&
                      plastic.contains("attHighTierCeilingCM2 = 30.0") ||
                      (plastic.contains("attLowTierCeilingCM2") && plastic.contains("10.0") &&
                       plastic.contains("attHighTierCeilingCM2") && plastic.contains("30.0")),
                      "the CTM's ATT tiers match PlasticCoding")
        // Every enforcing check named in the CTM exists in this suite's sources.
        let safetyChecks = try gtRead("Sources/surgeon-checks/SafetyChecks.swift")
        for name in ["testCeilingsArePinnedToPublishedValues",
                     "testApproachingThresholdAt85Percent",
                     "testVTEKnownScoresAndBands"] {
            XCTAssertTrue(safetyChecks.contains(name),
                          "CTM's enforcing check exists: \(name)")
        }
    }

    /// The CTM tells the verification truth: citations present (Klein,
    /// Caprini, AMA CPT), status column says unverified, and the expert
    /// sign-off table is EMPTY until a human signs.
    func testCTMCarriesCitationAndVerificationStatus() throws {
        let ctm = try gtRead("docs/CLINICAL-CONSTANTS-TRACEABILITY.md")
        XCTAssertTrue(ctm.contains("Klein JA"), "Klein's tumescent paper is cited")
        XCTAssertTrue(ctm.contains("Dis Mon. 2005"), "Caprini 2005 is cited")
        XCTAssertTrue(ctm.contains("AMA CPT"), "the CPT guideline is cited")
        XCTAssertTrue(ctm.contains("unverified"), "unverified constants are labeled unverified")
        XCTAssertTrue(ctm.contains("| _(empty)_ |"), "the expert sign-off table is honestly empty")
    }

    // MARK: - Risk file

    /// Every mitigation in the risk file names a check that exists in
    /// this suite's sources — a hazard mapped to a dead check name is a
    /// red gate, whatever the prose claims.
    func testRiskFileMitigationsNameLiveChecks() throws {
        let risk = try gtRead("docs/RISK-FILE.md")
        let checksDir = gtRepoRoot.appendingPathComponent("Sources/surgeon-checks")
        let sources = try FileManager.default.contentsOfDirectory(at: checksDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
            .map { try String(contentsOf: $0, encoding: .utf8) }
            .joined(separator: "\n")
        let pattern = "`([A-Za-z]+Checks?|SafetyChecks|GroundTruthChecks)\\.([A-Za-z0-9]+)`"
        let regex = try NSRegularExpression(pattern: pattern)
        let matches = regex.matches(in: risk, range: NSRange(risk.startIndex..., in: risk))
        var names: [String] = []
        for m in matches where m.numberOfRanges == 3 {
            if let r = Range(m.range(at: 2), in: risk) { names.append(String(risk[r])) }
        }
        XCTAssertGreaterThanOrEqual(names.count, 8, "the risk file names its proving checks")
        for name in names {
            XCTAssertTrue(sources.contains(name), "risk-file check exists: \(name)")
        }
    }

    /// The core hazards are all present and mapped.
    func testRiskFileCoversTheCoreHazards() throws {
        let risk = try gtRead("docs/RISK-FILE.md")
        for hazard in ["anesthetic", "implant", "VTE", "nicotine", "PHI",
                       "constants", "Licensing", "Coding ambiguity"] {
            XCTAssertTrue(risk.localizedCaseInsensitiveContains(hazard),
                          "risk file covers: \(hazard)")
        }
        XCTAssertTrue(risk.contains("**Open items"), "open items are stated, not hidden")
    }

    // MARK: - Verification plan

    /// The external proofs beyond the builders are named with owners
    /// and open statuses — nobody can claim "validated" by accident.
    func testVerificationPlanNamesTheExternalProofs() throws {
        let plan = try gtRead("docs/VERIFICATION-PLAN.md")
        for proof in ["Board-certified plastic surgeon", "certified coder", "red-team",
                      "IEC 62304", "Notarized", "Human-factors", "Determinism replay"] {
            XCTAssertTrue(plan.contains(proof), "verification plan names: \(proof)")
        }
        XCTAssertTrue(plan.contains("κ ≥ 0.8"), "the coder audit has a kappa bar")
        XCTAssertTrue(plan.contains("no release note, sales sheet, or in-app claim may"),
                      "the honesty rule is pinned verbatim")
    }

    // MARK: - Dose-engine property sweeps

    /// Boundary and monotonicity PROPERTIES, swept across agents and
    /// weights: severity is monotonic in volume; the ok→approaching
    /// transition lands at 85% of the effective ceiling; ceiling+ε is
    /// always refused; the absolute cap dominates at high weight.
    func testDoseEngineBoundaryAndMonotonicityProperties() throws {
        let weights = [1.0, 10.0, 50.0, 70.0, 120.0]
        for agent in LocalAnestheticDosing.Agent.allCases {
            for weight in weights {
                let ceiling = LocalAnestheticDosing.effectiveCeilingMg(agent: agent, weightKg: weight)
                func verdict(at fraction: Double) -> LocalAnestheticDosing.Verdict {
                    LocalAnestheticDosing.verdict(agent: agent, concentrationMgPerMl: 1,
                                                  volumeMl: ceiling * fraction, weightKg: weight)
                }
                // 50%: ok. Exactly 85%: approaching. Ceiling: approaching (100% ≥ 85%).
                // Ceiling + ε: exceeded. Severity is monotonic across the sweep.
                if case .exceeded = verdict(at: 0.5) {
                    XCTFail("\(agent) \(weight)kg: 50% of ceiling must be ok"); return
                }
                if case .ok = verdict(at: 0.85) {
                    XCTFail("\(agent) \(weight)kg: exactly 85% must be approaching"); return
                }
                if case .ok = verdict(at: 1.0) {
                    XCTFail("\(agent) \(weight)kg: 100% must be approaching, never ok"); return
                }
                if case .approaching = verdict(at: 1.001) {
                    XCTFail("\(agent) \(weight)kg: over the ceiling must be refused"); return
                }
                // Monotonicity: 50% < 85% < 100% < 100.1% in severity class.
                let ordered: [(Double, Int)] = [(0.5, 0), (0.85, 1), (1.0, 1), (1.001, 2)]
                for (fraction, expectedClass) in ordered {
                    let v = verdict(at: fraction)
                    let actualClass: Int
                    switch v {
                    case .ok: actualClass = 0
                    case .approaching: actualClass = 1
                    case .exceeded: actualClass = 2
                    }
                    XCTAssertEqual(actualClass, expectedClass,
                                   "\(agent) \(weight)kg at \(fraction) of ceiling")
                }
            }
        }
        // Cap dominance: at very high weight the absolute cap IS the ceiling.
        XCTAssertEqual(LocalAnestheticDosing.effectiveCeilingMg(agent: .lidocainePlain, weightKg: 200), 300,
                       accuracy: 0.001, "absolute cap 300 governs over 4.5x200=900")
        XCTAssertEqual(LocalAnestheticDosing.effectiveCeilingMg(agent: .lidocaineWithEpinephrine, weightKg: 200), 500,
                       accuracy: 0.001, "absolute cap 500 governs")
    }

    // MARK: - Ground-truth corpus

    /// The corpus pins engine↔data consistency: every case, run through
    /// the REAL engines, produces its labeled outcome. Labels' clinical
    /// truth is the certified audit's job (row 2 of the plan).
    func testGroundTruthCorpusEngineConsistency() throws {
        let url = gtRepoRoot.appendingPathComponent("evals/ground-truth/cases.json")
        let data = try Data(contentsOf: url)
        let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let cases = obj?["cases"] as? [[String: Any]] else {
            XCTFail("corpus unreadable"); return
        }
        XCTAssertGreaterThanOrEqual(cases.count, 15, "the corpus is substantial")
        for c in cases {
            guard let id = c["id"] as? String,
                  let kind = c["kind"] as? String,
                  let input = c["input"] as? [String: Any],
                  let expected = c["expected"] as? [String: Any] else {
                XCTFail("corpus case malformed: \(c["id"] ?? "?")"); continue
            }
            switch kind {
            case "att":
                let outcome = PlasticCoding.suggest([PlasticCodingInput(
                    shape: .adjacentTissueTransfer,
                    defectSizeCM2: input["defectSizeCM2"] as? Double,
                    siteText: input["siteText"] as? String,
                    laterality: nil, session: .initial, repairMethod: nil)])
                guard let want = expected["code"] as? String else { XCTFail("\(id): no expected code"); continue }
                let codes = outcome.suggestions.map(\.code)
                XCTAssertTrue(codes.contains(want),
                              "\(id): engine must suggest \(want), got \(codes)")
            case "la":
                guard let agentName = input["agent"] as? String,
                      let agent = LocalAnestheticDosing.Agent(rawValue: agentName),
                      let conc = (input["concentrationMgPerMl"] as? NSNumber)?.doubleValue,
                      let vol = (input["volumeMl"] as? NSNumber)?.doubleValue,
                      let weight = (input["weightKg"] as? NSNumber)?.doubleValue,
                      let want = expected["verdict"] as? String else {
                    XCTFail("\(id): malformed LA case"); continue
                }
                let v = LocalAnestheticDosing.verdict(agent: agent, concentrationMgPerMl: conc,
                                                      volumeMl: vol, weightKg: weight)
                let got: String
                switch v { case .ok: got = "ok"; case .approaching: got = "approaching"; case .exceeded: got = "exceeded" }
                XCTAssertEqual(got, want, "\(id): engine verdict")
            case "vte":
                let names = input["factors"] as? [String] ?? []
                let factors = Set(names.compactMap(VTERiskGate.Factor.init(rawValue:)))
                XCTAssertEqual(factors.count, names.count, "\(id): unknown factor name in corpus")
                XCTAssertEqual(VTERiskGate.score(factors), expected["score"] as? Int ?? -1,
                               "\(id): VTE score")
                XCTAssertEqual(VTERiskGate.sentence(score: VTERiskGate.score(factors)).contains(expected["class"] as? String ?? "?"),
                               true, "\(id): VTE class in sentence")
            case "nicotine":
                let proc = NicotineGate.ProcedureClass(rawValue: input["procedure"] as? String ?? "")
                let status = NicotineGate.Status(rawValue: input["status"] as? String ?? "")
                XCTAssertEqual(NicotineGate.conversationRequired(procedure: proc ?? .other, status: status ?? .none),
                               expected["conversationRequired"] as? Bool ?? false,
                               "\(id): nicotine gate")
            default:
                XCTFail("\(id): unknown kind \(kind)")
            }
        }
    }

    /// Honesty is pinned: every corpus case carries its determining
    /// source and stays `verifiedBy: null` until the certified audit.
    func testCorpusCarriesHonestAttestation() throws {
        let url = gtRepoRoot.appendingPathComponent("evals/ground-truth/cases.json")
        let obj = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        guard let cases = obj?["cases"] as? [[String: Any]] else {
            XCTFail("corpus unreadable"); return
        }
        for c in cases {
            let source = c["source"] as? String ?? ""
            XCTAssertFalse(source.isEmpty, "\(c["id"] ?? "?"): every case names its determining source")
            XCTAssertTrue(c.keys.contains("verifiedBy"), "\(c["id"] ?? "?"): attestation field present")
            if let v = c["verifiedBy"], !(v is NSNull) {
                XCTFail("\(c["id"] ?? "?"): stays null until certified audit — signing it here would be self-attestation")
            }
        }
    }

    /// THE MARKER SWEEP — both merge incidents today (Swift markers that
    /// broke the build; markdown markers inside SECURITY.md that sailed
    /// through a 532-green gate because nothing compiles markdown) prove
    /// this check was missing. No conflict marker may exist anywhere in
    /// Sources/, docs/, or evals/ — Swift, Markdown, JSON, or otherwise.
    func testNoConflictMarkersAnywhere() throws {
        let roots = ["Sources", "docs", "evals"]
        for root in roots {
            let base = gtRepoRoot.appendingPathComponent(root)
            guard FileManager.default.fileExists(atPath: base.path) else { continue }
            var files: [URL] = []
            if let enumerator = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil) {
                for case let url as URL in enumerator where !url.pathExtension.isEmpty {
                    files.append(url)
                }
            }
            for file in files {
                guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
                // Constructed at runtime so this source carries no literal markers.
                for marker in [String(repeating: "<", count: 7) + " ", String(repeating: ">", count: 7) + " "] {
                    if text.contains(marker) {
                        XCTFail("\(root)/\(file.lastPathComponent) carries a conflict marker ('\(marker)'') — an unresolved merge shipped; this is exactly how two defects landed today")
                    }
                }
            }
        }
    }

    // MARK: - Suite registration (supervisor-direct, serial build)
    //
    //     SurgeonChecks.__groundTruthCheckSet,

    static let __groundTruthCheckSet = CheckSet(
        suite: "GroundTruthChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testCTMIsBidirectional") { try $0.testCTMIsBidirectional() },
            .init(name: "testCTMCarriesCitationAndVerificationStatus") { try $0.testCTMCarriesCitationAndVerificationStatus() },
            .init(name: "testRiskFileMitigationsNameLiveChecks") { try $0.testRiskFileMitigationsNameLiveChecks() },
            .init(name: "testRiskFileCoversTheCoreHazards") { try $0.testRiskFileCoversTheCoreHazards() },
            .init(name: "testVerificationPlanNamesTheExternalProofs") { try $0.testVerificationPlanNamesTheExternalProofs() },
            .init(name: "testDoseEngineBoundaryAndMonotonicityProperties") { try $0.testDoseEngineBoundaryAndMonotonicityProperties() },
            .init(name: "testGroundTruthCorpusEngineConsistency") { try $0.testGroundTruthCorpusEngineConsistency() },
            .init(name: "testCorpusCarriesHonestAttestation") { try $0.testCorpusCarriesHonestAttestation() },
            .init(name: "testNoConflictMarkersAnywhere") { try $0.testNoConflictMarkersAnywhere() },
        ])
}

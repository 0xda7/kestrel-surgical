// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation
@testable import SurgeonKit

// Mission 3.2 checks — the coding workbench + the G3 golden set. The
// exit demo is three acts — code a bilateral case, warnings fire,
// export a claim bundle — so these checks are built around the three
// invariants that make the demo honest:
//
// - THE ENGINE OWNS EVERY RULE: G3 scores the real CPTAssist over a
//   fixed golden table (recall AND precision, refusal sentences exact);
//   the workbench's warnings are byte-slices of the engine's own
//   sentences, and source pins prove no second rule engine exists.
// - THE SURGEON SELECTS, NEVER INVENTS: approval stays a subset of the
//   core's suggestions (the 2.1 override rule), surfacing the refusal
//   as a warning at the coding step.
// - EVERY EXIT IS AUDITED: the claim bundle exports through the same
//   write-then-commit sequence as the note — a prepared-but-uncommitted
//   entry appears nowhere, a failed write is never recorded — and the
//   export coordinates with SafetyInterlocks (3.3): an unconfirmed or
//   contradicted bilateral case refuses with SafetyInterlocks' own
//   sentence before any bytes leave.
//
// Determinism is pinned three ways (claim-bundle bytes, search order,
// warning derivation — byte-identical across calls). All fixtures are
// synthetic (the fictional Dr. Synth convention); the bilateral
// dictation is the bundled demo shape.

extension SurgeonChecks {

    // MARK: - Fixtures

    /// The bilateral augmentation dictation — the demo case's shape:
    /// documented bilateral, one 350 cc implant line, a -50 suggestion.
    private var workbenchBilateralDictation: String {
        """
        This is Dr. Synth dictating. Preoperative diagnosis: bilateral mammary hypoplasia. \
        Postoperative diagnosis: same. We proceeded with bilateral breast augmentation. \
        Three hundred fifty cc — dictated as 350 cc — high profile silicone gel implants \
        from Mentor, lot number SY7N421, were placed in the subpectoral plane. \
        Estimated blood loss was approximately 75 mL. There were no complications. \
        The patient was discharged home.
        """
    }

    /// A fixed instant every timestamped fixture shares — the core
    /// never reads a clock.
    private var workbenchFixedInstant: Date {
        Date(timeIntervalSince1970: 1_800_000_000)
    }

    /// The repo root, located from this file (the ChromeParityChecks
    /// precedent) — source pins read the shipped sources.
    private var workbenchRepoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func workbenchSource(_ relative: String) throws -> String {
        try String(contentsOf: workbenchRepoRoot.appendingPathComponent(relative),
                   encoding: .utf8)
    }

    /// A throwaway audit store directory (the EndpointClientChecks
    /// pattern) — removed when the check ends.
    private func freshWorkbenchAuditDir() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("kestrel-workbench-checks-\(UUID().uuidString)",
                                    isDirectory: true)
        return dir
    }

    // MARK: - G3 golden set (criterion 6)

    /// The shipped engine scores perfectly on the golden table: every
    /// expected code+modifier pair produced exactly (recall 1.0 per
    /// class and overall), every produced pair expected (precision 1.0
    /// — nothing invented, nothing over-decorated), every refusal the
    /// pinned sentence byte-for-byte. The report block prints here, so
    /// the gate output carries the numbers the journal records.
    func testG3GoldenSetShippedEngineIsPerfect() {
        let report = CPTEvalHarness.evaluate()
        print(report.renderedReport())
        for score in report.scores {
            XCTAssertEqual(score.recall, 1.0,
                           "\(score.kind.rawValue): \(score.planted - score.recalled) of \(score.planted)"
                               + " expected pairs missed — the engine changed under the golden set")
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
        XCTAssertGreaterThanOrEqual(report.fixtures, 12, "the golden set covers every case class")
        let text = report.renderedReport()
        XCTAssertTrue(text.contains("G3 CPT eval — recall/precision by case class"),
                      "the report names itself")
        XCTAssertTrue(text.contains("overall recall: 1.000"))
        XCTAssertTrue(text.contains("overall precision: 1.000"))
    }

    /// The report is a fixed measurement: two full evaluations render
    /// to identical bytes — no clock, no randomness, no drift.
    func testG3ReportIsDeterministicByteForByte() {
        let first = CPTEvalHarness.evaluate()
        let second = CPTEvalHarness.evaluate()
        XCTAssertEqual(first, second)
        XCTAssertEqual(first.renderedReport(), second.renderedReport())
    }

    // MARK: - Warnings fire (criteria 2 + 3)

    /// The bilateral case fires a named bilateral warning whose
    /// sentence is the BYTE-EXACT slice of the core's own rationale —
    /// recomputed here from the same suggestion, so a rewritten copy in
    /// the workbench cannot pass.
    func testBilateralWarningFiresWithTheCoresOwnSentence() throws {
        let parse = ScribeEngine.begin(dictation: workbenchBilateralDictation)
        let coding = ScribeEngine.coding(from: parse)
        let suggestion = try XCTUnwrap(coding.suggestions.first)
        XCTAssertEqual(suggestion.rendered, "19325-50", "the demo shape codes bilateral with -50")
        let warnings = CodingWorkbenchWarnings.warnings(
            suggestions: coding.suggestions, refusals: coding.refusals)
        let bilateral = try XCTUnwrap(warnings.first { $0.kind == .bilateral })
        let expectedSlice = try XCTUnwrap(
            suggestion.rationale.components(separatedBy: "; ")
                .first { $0.contains("modifier 50") })
        XCTAssertEqual(bilateral.sentence, expectedSlice,
                       "the warning sentence is the core's own bit, verbatim — never rewritten")
        // Determinism: the same derivation always warns identically.
        XCTAssertEqual(warnings, CodingWorkbenchWarnings.warnings(
            suggestions: coding.suggestions, refusals: coding.refusals))
    }

    /// The bundling case fires a named bundling warning with the
    /// modifier-59 sentence — the second distinct procedure in one
    /// session, visible as the core states it.
    func testBundlingWarningFiresWithTheCoresOwnSentence() throws {
        let augmentation = try XCTUnwrap(ProcedureCatalog.standard.procedure(id: "augmentation-mammoplasty"))
        let gynecomastia = try XCTUnwrap(ProcedureCatalog.standard.procedure(id: "gynecomastia-excision"))
        let result = CPTAssist.suggest([
            CPTInput(procedure: augmentation, laterality: "bilateral"),
            CPTInput(procedure: gynecomastia, laterality: nil),
        ])
        XCTAssertEqual(result.suggestions.map(\.rendered), ["19325-50", "19300-59"])
        let warnings = CodingWorkbenchWarnings.warnings(
            suggestions: result.suggestions, refusals: result.refusals)
        XCTAssertEqual(warnings.first { $0.kind == .bilateral }?.sentence,
                       "bilateral procedure → modifier 50.")
        let bundling = try XCTUnwrap(warnings.first { $0.kind == .bundling })
        XCTAssertEqual(bundling.sentence, "distinct procedural service in the same session → modifier 59.")
    }

    /// Warnings never invent and never drop: a plain single-procedure
    /// case warns nothing; the engine's two pinned refusal kinds are
    /// named; an unrecognized refusal still surfaces verbatim as an
    /// engine refusal — a warning is never silently swallowed.
    func testWarningsNeverInventAndNeverDrop() throws {
        let brow = try XCTUnwrap(ProcedureCatalog.standard.procedure(id: "brow-lift"))
        let plain = CPTAssist.suggest([CPTInput(procedure: brow, laterality: nil)])
        XCTAssertEqual(CodingWorkbenchWarnings.warnings(
            suggestions: plain.suggestions, refusals: plain.refusals), [],
            "no modifiers, no refusals — nothing to warn about")

        let augmentation = try XCTUnwrap(ProcedureCatalog.standard.procedure(id: "augmentation-mammoplasty"))
        let septo = try XCTUnwrap(ProcedureCatalog.standard.procedure(id: "septorhinoplasty"))
        let lateralityNil = CPTAssist.suggest([CPTInput(procedure: augmentation, laterality: nil)])
        let kinds = CodingWorkbenchWarnings.warnings(
            suggestions: lateralityNil.suggestions, refusals: lateralityNil.refusals)
            .map(\.kind)
        XCTAssertEqual(kinds, [.lateralityRequiredRefusal],
                       "the laterality-required refusal is named, exactly once")
        let component = CPTAssist.suggest([CPTInput(procedure: septo, laterality: nil)])
        XCTAssertEqual(CodingWorkbenchWarnings.warnings(
            suggestions: component.suggestions, refusals: component.refusals)
            .map(\.kind), [.componentCodedRefusal])

        let unfamiliar = "Coding waits on a procedure. Choose one from the 50 library procedures in the procedure picker on the review screen."
        let surfaced = CodingWorkbenchWarnings.warnings(suggestions: [], refusals: [unfamiliar])
        XCTAssertEqual(surfaced.map(\.kind), [.engineRefusal],
                       "an unrecognized refusal still surfaces — never dropped")
        XCTAssertEqual(surfaced.first?.sentence, unfamiliar,
                       "…and surfaces verbatim — never re-classified by guessing")
    }

    // MARK: - Search + favorites (criteria 1 + 4)

    /// Search matches name, synonym, and CPT code case-insensitively;
    /// favorites surface first; an empty query lists the whole catalog
    /// favorites-first; ordering is deterministic; and the PRACTICE
    /// catalog is searched through the same one path (no parallel
    /// catalog) — mission 3.1's rule holds at the workbench too.
    func testSearchFavoritesFirstDeterministicNoParallelPath() throws {
        let favorites: Set<String> = ["carpal-tunnel-release"]
        let byName = CodingWorkbench.search(query: "carpal", favorites: favorites)
        XCTAssertEqual(byName.first?.id, "carpal-tunnel-release",
                      "the favorite surfaces first on its own name")
        let bySynonym = CodingWorkbench.search(query: "ctr", favorites: favorites)
        XCTAssertEqual(bySynonym.map(\.id), ["carpal-tunnel-release"],
                       "synonyms are searchable")
        let byCode = CodingWorkbench.search(query: "64721", favorites: favorites)
        XCTAssertEqual(byCode.map(\.id), ["carpal-tunnel-release"], "CPT codes are searchable")
        let byShouting = CodingWorkbench.search(query: "CARPAL TUNNEL", favorites: favorites)
        XCTAssertEqual(byShouting.first?.id, "carpal-tunnel-release",
                       "matching is case-insensitive")

        let whole = CodingWorkbench.search(query: "  ", favorites: favorites)
        XCTAssertEqual(whole.count, ProcedureCatalog.standard.available.count,
                       "an empty query lists the whole catalog")
        XCTAssertEqual(whole.first?.id, "carpal-tunnel-release", "…favorites first")
        XCTAssertEqual(Array(whole.dropFirst().map(\.id)),
                       ProcedureCatalog.standard.available.map(\.id)
                           .filter { $0 != "carpal-tunnel-release" },
                       "…then stable catalog order")
        XCTAssertEqual(whole, CodingWorkbench.search(query: "", favorites: favorites),
                       "the derivation is deterministic across calls")

        let custom = SurgicalProcedure(
            id: "practice-flap", name: "Practice flap", synonyms: ["flap"],
            bodyRegion: "Hand", laterality: .optional,
            requiresImplantFields: false, requiresTourniquetField: false,
            cptCode: "15570")
        let practice = CodingWorkbench.search(
            query: "practice flap", favorites: [], catalog: ProcedureCatalog(customProcedures: [custom]))
        XCTAssertEqual(practice.map(\.id), ["practice-flap"],
                       "practice customs are searched through the same one path")
        XCTAssertNil(practice.first?.noCodeRefusal,
                     "a coded custom row carries its code, no refusal line")
    }

    /// Favorites persist across store instances through the pinned
    /// defaults key, and the stored values are catalog identifiers —
    /// the no-PHI invariant. A foreign stored string is preserved
    /// verbatim on read (never normalized away), per the store's
    /// verbatim doctrine.
    func testFavoritesStoreRoundTripsCatalogIdsOnly() {
        let suite = "workbench-favorites-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertNil(defaults.stringArray(forKey: CodingFavoritesKeys.favorites),
                     "a fresh store holds no favorites")
        XCTAssertTrue(CodingFavoritesStore.toggle("augmentation-mammoplasty", defaults: defaults))
        XCTAssertTrue(CodingFavoritesStore.toggle("brow-lift", defaults: defaults))
        XCTAssertEqual(CodingFavoritesStore.favorites(defaults: defaults),
                       ["augmentation-mammoplasty", "brow-lift"],
                       "favorites survive store instances (same key, same defaults)")
        XCTAssertFalse(CodingFavoritesStore.toggle("augmentation-mammoplasty", defaults: defaults),
                       "toggling again unfavorites")

        let catalogIDs = Set(ProcedureCatalog.standard.available.map(\.id))
        let stored = defaults.stringArray(forKey: CodingFavoritesKeys.favorites) ?? []
        XCTAssertTrue(stored.allSatisfy { catalogIDs.contains($0) },
                      "stored keys are catalog identifiers only — no PHI rides the favorites")

        // Verbatim preservation: a foreign stored string reads back as-is.
        defaults.set(["keep-me", "brow-lift"], forKey: CodingFavoritesKeys.favorites)
        XCTAssertEqual(CodingFavoritesStore.favorites(defaults: defaults),
                       ["keep-me", "brow-lift"],
                       "the store reads what is there; it never normalizes stored data away")
    }

    // MARK: - Refuse-don't-guess at the workbench seam (invariant 2)

    /// A code the core did not suggest cannot be approved — the 2.1
    /// override rule the workbench's approve toggles ride: the pipeline
    /// refuses the invented-code approval, applies nothing, and the
    /// refusal surfaces at the coding step as a named warning.
    func testApprovalStillRefusesInventedCodes() throws {
        let output = AgentPipeline.run(input: PipelineInput(dictation: workbenchBilateralDictation))
        let suggestions = output.coding.suggestions
        XCTAssertFalse(suggestions.isEmpty, "the bilateral demo carries the engine's suggestion")

        let invented = CPTSuggestion(code: "99999", modifiers: [], rationale: "invented")
        let approveInvented = PipelineOverride(
            stage: .codeSuggest,
            oldValue: .cptSuggestions(suggestions),
            newValue: .cptSuggestions([invented]),
            surgeon: "Dr. A. Synth",
            at: workbenchFixedInstant)
        let refused = AgentPipeline.run(input: PipelineInput(dictation: workbenchBilateralDictation),
                                        overrides: [approveInvented])
        XCTAssertEqual(refused.approvedCodes, [], "an invented code is never approved")
        XCTAssertEqual(refused.log.overrides, [],
                       "the refused override was not applied — nor recorded as if it were")
        let surfaced = try XCTUnwrap(refused.refusals.first { $0.contains("never invents") },
                                     "the refusal surfaces by name")
        let asWarnings = CodingWorkbenchWarnings.warnings(
            suggestions: refused.coding.suggestions, refusals: refused.refusals)
        XCTAssertEqual(asWarnings.first { $0.kind == .engineRefusal }?.sentence,
                       surfaced,
                       "…and the coding step surfaces it as a warning, verbatim")
    }

    // MARK: - Claim bundle bytes + audit (criterion 5)

    /// The claim bundle's bytes are a pure function of (codes,
    /// procedure, instant) — pinned exactly, including the empty-set
    /// honesty line and the trailing newline.
    func testClaimBundleByteShape() {
        let augmentation = ProcedureCatalog.standard.procedure(id: "augmentation-mammoplasty")!
        let coding = CPTAssist.suggest([CPTInput(procedure: augmentation, laterality: "bilateral")])
        let bundle = ClaimBundleComposer.compose(
            approvedCodes: coding.suggestions, procedureID: augmentation.id,
            at: workbenchFixedInstant)
        let expected = """
            Kestrel Surgical — claim bundle
            generated: 2027-01-15T08:00:00Z
            codes:
            19325-50 — code 19325 from the procedure library; bilateral procedure → modifier 50.
            total: 1 approved code

            """
        XCTAssertEqual(bundle, expected,
                       "the bundle is codes + modifiers + rationale lines — deterministic bytes")
        XCTAssertEqual(bundle, ClaimBundleComposer.compose(
            approvedCodes: coding.suggestions, procedureID: augmentation.id,
            at: workbenchFixedInstant), "the same inputs always export the same bundle")
        let empty = ClaimBundleComposer.compose(approvedCodes: [], procedureID: nil,
                                                at: workbenchFixedInstant)
        XCTAssertTrue(empty.contains("none — no codes approved"),
                      "an empty approval exports honestly, never a padded bundle")
        XCTAssertTrue(empty.contains("total: 0 approved codes"))
    }

    /// The claim export is audited exactly like every PHI exit:
    /// prepared-but-not-committed appears NOWHERE; the commit appends
    /// exactly one `claimBundleExported` entry whose detail is counts
    /// and labels only; the entry hash re-derives; the chain still
    /// verifies; and the app layer writes BEFORE it commits (source
    /// pin — a skipped commit is drill-red, not silent).
    func testClaimExportAuditedWriteThenCommit() throws {
        let dir = freshWorkbenchAuditDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = AuditLogStore(directory: dir)

        let augmentation = try XCTUnwrap(ProcedureCatalog.standard.procedure(id: "augmentation-mammoplasty"))
        let coding = CPTAssist.suggest([CPTInput(procedure: augmentation, laterality: "bilateral")])
        let head = AuditLog.genesisPreviousHash
        let entry = ClaimBundleComposer.auditEntry(
            approvedCodes: coding.suggestions, procedureID: augmentation.id,
            previousHash: head, timestamp: workbenchFixedInstant)

        func loadedEntries() throws -> [AuditEntry] {
            switch store.load() {
            case .success(let loaded): return loaded.log.entries
            case .failure(let refusal): throw refusal
            }
        }

        // Prepared, not committed: the store holds nothing.
        XCTAssertFalse(try loadedEntries().contains { $0.kind == .claimBundleExported },
                       "a prepared-but-uncommitted entry appears nowhere")

        try store.append(contentsOf: [entry])
        let claimEntries = try loadedEntries().filter { $0.kind == .claimBundleExported }
        XCTAssertEqual(claimEntries.count, 1, "the commit appends exactly one entry")
        XCTAssertEqual(claimEntries.first?.detail, "codes=1;procedure=augmentation-mammoplasty",
                       "counts and labels only — no PHI in the audit trail")
        XCTAssertEqual(claimEntries.first?.entryHash,
                       AuditLog.hash(kind: .claimBundleExported,
                                     timestamp: workbenchFixedInstant,
                                     detail: "codes=1;procedure=augmentation-mammoplasty",
                                     previousHash: head),
                       "the entry hash is the canonical derivation")
        let reloaded = AuditLog(entries: try loadedEntries())
        if case .failure(let index) = reloaded.verify() {
            XCTFail("the chain no longer proves itself after the append — first failing index \(index)")
        }

        // The app layer's audited sequence: write first, commit after.
        let view = try workbenchSource("Sources/KestrelSurgicalApp/CodingWorkbenchView.swift")
        let writeAt = try XCTUnwrap(view.range(of: "try prepared.document.write(to: url"))
        let commitAt = try XCTUnwrap(view.range(of: "model.commitClaimBundleExport(prepared)"))
        XCTAssertLessThan(writeAt.lowerBound, commitAt.lowerBound,
                          "the audit entry commits only after the bytes landed on disk")
    }

    // MARK: - No second rule engine (invariant 1)

    /// Source pins: the workbench core never derives modifiers (no
    /// modifier literals, no modifiers list touched — it slices the
    /// engine's sentences), the app-layer sheet never calls the engine
    /// directly (it renders the model), and the claim export's
    /// interlock gate is SafetyInterlocks' own derivation.
    func testWorkbenchRendersNeverReDerives() throws {
        let core = try workbenchSource("Sources/SurgeonKit/CodingWorkbench.swift")
        for forbidden in ["modifiers.append", ".modifiers", "\"50\"", "\"59\"", "\"LT\"", "\"RT\""] {
            XCTAssertFalse(core.contains(forbidden),
                           "CodingWorkbench.swift contains '\(forbidden)' — modifier logic is the engine's, never the surface's")
        }
        XCTAssertTrue(core.contains("confirmationRefusal"),
                      "the claim export coordinates with SafetyInterlocks' own derivation")

        let sheet = try workbenchSource("Sources/KestrelSurgicalApp/CodingWorkbenchView.swift")
        XCTAssertFalse(sheet.contains("CPTAssist"),
                       "the app layer renders the model; it never runs the engine itself")
        XCTAssertFalse(sheet.contains(".modifiers"),
                       "the sheet never reads modifier lists — sentences are rendered, not re-derived")
    }

    // MARK: - Export coordinates with SafetyInterlocks (invariant 5)

    /// A bilateral case with no coding-step confirmation refuses the
    /// claim export with SafetyInterlocks' OWN sentence — byte-equal to
    /// the interlock preview's refusal — and a matching confirmation
    /// clears the blocker. Coordination, not a second gate.
    func testExportCoordinatesWithSafetyInterlocks() throws {
        let parse = ScribeEngine.begin(dictation: workbenchBilateralDictation)
        let renderings = ScribeEngine.coding(from: parse).suggestions.map(\.rendered)

        let unconfirmed = SafetyInterlocks.signingPreview(
            parse: parse, codeRenderings: renderings, confirmation: nil)
        XCTAssertEqual(unconfirmed.bilateralImplied, true)
        let refusal = try XCTUnwrap(unconfirmed.confirmationRefusal)
        XCTAssertTrue(refusal.contains("Bilateral confirmation required"),
                      "the interlock derivation names the gap")
        XCTAssertEqual(ClaimBundleComposer.exportBlocker(interlockPreview: unconfirmed),
                       refusal,
                       "the export blocker is SafetyInterlocks' sentence, verbatim — never new rule text")

        let confirmed = SafetyInterlocks.signingPreview(
            parse: parse, codeRenderings: renderings,
            confirmation: LateralityConfirmation(
                side: "bilateral", surgeon: "Dr. A. Synth", at: workbenchFixedInstant))
        XCTAssertNil(confirmed.confirmationRefusal, "a matching confirmation is clean")
        XCTAssertNil(ClaimBundleComposer.exportBlocker(interlockPreview: confirmed),
                     "a confirmed bilateral case exports")

        XCTAssertNil(ClaimBundleComposer.exportBlocker(interlockPreview: nil),
                     "no interlock derivation, no blocker — unilateral cases export without friction")
    }

    // The registration line lives in the mission journal for the
    // supervisor to apply at merge (the parallel-merge protocol): the
    // registry in Sources/surgeon-checks/main.swift is NOT edited on
    // this branch. Post-registration expectation: 346 + 12 checks, 0
    // failures (the 346 baseline + the 12 below).
    //
    //     SurgeonChecks.__codingWorkbenchCheckSet,

    static let __codingWorkbenchCheckSet = CheckSet(
        suite: "CodingWorkbenchChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testG3GoldenSetShippedEngineIsPerfect") { $0.testG3GoldenSetShippedEngineIsPerfect() },
            .init(name: "testG3ReportIsDeterministicByteForByte") { $0.testG3ReportIsDeterministicByteForByte() },
            .init(name: "testBilateralWarningFiresWithTheCoresOwnSentence") { try $0.testBilateralWarningFiresWithTheCoresOwnSentence() },
            .init(name: "testBundlingWarningFiresWithTheCoresOwnSentence") { try $0.testBundlingWarningFiresWithTheCoresOwnSentence() },
            .init(name: "testWarningsNeverInventAndNeverDrop") { try $0.testWarningsNeverInventAndNeverDrop() },
            .init(name: "testSearchFavoritesFirstDeterministicNoParallelPath") { try $0.testSearchFavoritesFirstDeterministicNoParallelPath() },
            .init(name: "testFavoritesStoreRoundTripsCatalogIdsOnly") { $0.testFavoritesStoreRoundTripsCatalogIdsOnly() },
            .init(name: "testApprovalStillRefusesInventedCodes") { try $0.testApprovalStillRefusesInventedCodes() },
            .init(name: "testClaimBundleByteShape") { $0.testClaimBundleByteShape() },
            .init(name: "testClaimExportAuditedWriteThenCommit") { try $0.testClaimExportAuditedWriteThenCommit() },
            .init(name: "testWorkbenchRendersNeverReDerives") { try $0.testWorkbenchRendersNeverReDerives() },
            .init(name: "testExportCoordinatesWithSafetyInterlocks") { try $0.testExportCoordinatesWithSafetyInterlocks() },
        ])
}

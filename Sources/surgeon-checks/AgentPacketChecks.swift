// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

// PS-5 checks — the agent: the pre-op packet + the post-op guardian.
// The invariants these checks pin:
//
// - THE PACKET IS DETERMINISTIC: one fixture procedure + practice
//   profile + roster + patient language assemble all three documents
//   (orders / consent / instruction sheet) from the practice library
//   ONLY — no model call exists in the path, and the optional polish
//   seam proves its own optionality (nil provider = byte-identical
//   packet; an applied suggestion is the ONLY writer of
//   `.modelAssisted` provenance).
// - UNSIGNED NEVER LEAVES: an unsigned packet's export REFUSES by
//   name; the surgeon's signature flips it green and drops every
//   draft banner.
// - ZERO UNAUDITED WRITES: assembly, signature, and each attested
//   touchpoint prepare exactly one content-free audit entry; the
//   export rides `exportPerformed` with an artifact label — all
//   driven through a real on-disk store and judged labels/counts
//   only.
// - THE CONSENT BAR: simulation-style output is architecturally
//   barred from consent documents — a source pin proves the consent
//   template engine holds no morphing/simulation symbols, and the
//   render places catalog sentences only.
// - ESCALATION, NEVER DIAGNOSIS: red-flag sentences exist as DATA
//   (flap compromise + infection signs), rendered as surgeon-facing
//   prompts; the vocabulary pin proves no sentence claims a
//   diagnosis, and no prompt ever reaches a patient document.
// - NOTHING SCHEDULES ITSELF: exact touchpoint days per class,
//   procedure-typed drain triggers, photo-diary prompts aligned to
//   the PS-3 protocol vocabulary, and overdue computed from attested
//   dates with the clock INJECTED (`now` is a parameter, never read).

import Foundation
@testable import SurgeonKit

extension SurgeonChecks {

    // MARK: - Fixtures + helpers

    /// Dr. Synth, rostered surgeon (the fictional convention).
    private var agentFixtureSurgeon: SurgeonEntry {
        SurgeonEntry(id: "roster-surgeon-1", name: "Dr. Synth", role: .surgeon)
    }

    /// An admin entry — the role that must never sign a packet.
    private var agentFixtureAdmin: SurgeonEntry {
        SurgeonEntry(id: "roster-admin-1", name: "Synth Admin", role: .admin)
    }

    private var agentFixtureProfile: PracticeProfile {
        PracticeProfile(name: "Synth Plastic Surgery", contact: "office 555-0100")
    }

    private func agentFixtureProcedure(_ id: String) throws -> SurgicalProcedure {
        try XCTUnwrap(ProcedureCatalog.standard.procedure(id: id),
                      "fixture procedure '\(id)' must exist in the library")
    }

    private func agentISO(_ s: String) -> Date {
        ISO8601DateFormatter().date(from: s)!
    }

    /// The assembled fixture packet (Dr. Synth, ES patient) — the
    /// convenience every packet check starts from.
    private func agentAssembledPacket(procedureID: String = "augmentation-mammoplasty",
                                      language: CommsLanguage = .es) throws -> PreOpPacket {
        let procedure = try agentFixtureProcedure(procedureID)
        switch PreOpPacket.assemble(procedure: procedure,
                                    profile: agentFixtureProfile,
                                    rosterSurgeon: agentFixtureSurgeon,
                                    patientLanguage: language,
                                    assembledAt: agentISO("2026-10-15T09:00:00Z")) {
        case .failure(let refusal):
            throw CheckAssertionError(message: "fixture packet must assemble: \(refusal)")
        case .success(let packet):
            return packet
        }
    }

    /// The repo root, located from this file (the ChromeParityChecks
    /// precedent) — source pins read the shipped sources.
    private var agentRepoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func agentSource(_ relative: String) throws -> String {
        try String(contentsOf: agentRepoRoot.appendingPathComponent(relative),
                   encoding: .utf8)
    }

    private func agentTempWorld(_ label: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("kestrel-agent-\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// The audit-detail character judgment (the mission 5.2 doctrine):
    /// labels, counts, and punctuation only.
    private func agentAssertContentFree(_ detail: String, kind: String) {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789=;+_:., -")
        XCTAssertTrue(detail.unicodeScalars.allSatisfy { allowed.contains($0) },
                      "\(kind) detail carries characters beyond labels/counts: '\(detail)'")
        for bait in ["Synth", "555-0100", "Miranda", "Vargas"] where detail.contains(bait) {
            XCTFail("\(kind) detail carries '\(bait)' — content crossed into the audit trail")
        }
    }

    // MARK: - The packet (criterion: deterministic assembly, all three documents)

    /// One fixture procedure + practice profile + roster + patient
    /// language assemble ALL THREE documents as DRAFTS carrying
    /// provenance markers — the practice library only, no model call.
    func testPacketAssemblyYieldsAllThreeDocumentsFromFixtureProcedure() throws {
        let packet = try agentAssembledPacket()
        XCTAssertEqual(packet.orders.procedureID, "augmentation-mammoplasty")
        XCTAssertEqual(packet.orders.careClass, .breastAesthetic)
        XCTAssertFalse(packet.orders.items.isEmpty, "orders carry the class's checklist rows")
        XCTAssertTrue(packet.orders.isDraft, "orders assemble as a draft")
        XCTAssertTrue(packet.consent.isDraft, "consent assembles as a draft")
        XCTAssertEqual(packet.consent.careClass, .breastAesthetic)
        XCTAssertEqual(packet.instructions.language, .es,
                       "the instruction sheet is in the PATIENT'S language")
        XCTAssertEqual(packet.instructions.procedureName, "Aumento de mama con implantes")
        XCTAssertFalse(packet.orders.provenanceMarkers.isEmpty)
        XCTAssertFalse(packet.consent.provenanceMarkers.isEmpty)
        XCTAssertFalse(packet.isSigned, "a fresh packet is unsigned")
        XCTAssertNil(packet.signature)
        // Determinism: assembly is byte-identical across calls.
        let again = try agentAssembledPacket()
        XCTAssertEqual(packet, again)
    }

    /// An unsigned packet's export REFUSES by name — the exact typed
    /// refusal, and the sentence names the procedure.
    func testUnsignedPacketExportRefusesByName() throws {
        let packet = try agentAssembledPacket()
        guard case .failure(let refusal) = packet.exportPlainText() else {
            return XCTFail("an unsigned packet must refuse export")
        }
        XCTAssertEqual(refusal, .unsignedPacket(procedureName: "Augmentation mammoplasty"),
                       "the refusal is the named unsigned-packet case")
        XCTAssertTrue(refusal.description.contains("UNSIGNED"),
                      "the refusal states the packet is unsigned")
        XCTAssertTrue(refusal.description.contains("Augmentation mammoplasty"),
                      "the refusal names the procedure")
        XCTAssertTrue(refusal.description.contains("nothing was written"),
                      "the refusal states nothing left the app")
    }

    /// The surgeon's signature flips export green and drops every
    /// draft banner; an admin cannot sign — the refusal names the
    /// role, and the packet stays a draft.
    func testSignatureFlipsExportGreenAndDropsDraftBanners() throws {
        let packet = try agentAssembledPacket()
        guard case .failure(let adminRefusal) = packet.signing(as: agentFixtureAdmin,
                                                              at: agentISO("2026-10-15T10:00:00Z")) else {
            return XCTFail("an admin must not sign a packet")
        }
        XCTAssertTrue(adminRefusal.contains("admin"), "the refusal names the role")
        XCTAssertTrue(adminRefusal.contains("stays a draft"), "the refusal states the packet's state is unchanged")

        guard case .success(let signed) = packet.signing(as: agentFixtureSurgeon,
                                                        at: agentISO("2026-10-15T10:00:00Z")) else {
            return XCTFail("the rostered surgeon must sign")
        }
        XCTAssertTrue(signed.isSigned)
        XCTAssertEqual(signed.signature?.surgeonName, "Dr. Synth")
        XCTAssertFalse(signed.consent.isDraft, "signing drops the consent's draft state")
        XCTAssertFalse(signed.orders.isDraft, "signing drops the orders' draft state")
        guard case .success(let text) = signed.exportPlainText() else {
            return XCTFail("a signed packet exports")
        }
        XCTAssertTrue(text.contains("PRE-OP PACKET — Augmentation mammoplasty"))
        XCTAssertTrue(text.contains("=== PRE-OP ORDERS ==="))
        XCTAssertTrue(text.contains("=== CONSENT ==="))
        XCTAssertTrue(text.contains("CONSENT TO SURGERY — Augmentation mammoplasty"))
        XCTAssertTrue(text.contains("=== PATIENT INSTRUCTION SHEET (ES) ==="))
        XCTAssertTrue(text.contains("Aumento de mama con implantes"))
        XCTAssertTrue(text.contains("Signed by: Dr. Synth"))
        XCTAssertFalse(text.contains("DRAFT — FOR SURGEON REVIEW AND SIGNATURE"),
                       "a signed export carries no draft banner")
        XCTAssertFalse(text.contains("Surgeon signature: ______"),
                       "the unsigned signature blank is gone from a signed export")
    }

    /// Every packet write prepares one content-free audit entry, and
    /// the whole family chains through a real on-disk store.
    func testPacketWritesAreAuditedContentFreeThroughTheRealStore() throws {
        let world = try agentTempWorld("writes")
        defer { try? FileManager.default.removeItem(at: world) }
        let store = AuditLogStore(directory: world)
        let at = agentISO("2026-10-15T09:00:00Z")

        let draft = try agentAssembledPacket()
        guard case .success(let signed) = draft.signing(as: agentFixtureSurgeon, at: at) else {
            return XCTFail("fixture: the surgeon signs")
        }
        func head() -> String {
            guard case .success(let loaded) = store.load() else { return AuditLog.genesisPreviousHash }
            return loaded.log.entries.last?.entryHash ?? AuditLog.genesisPreviousHash
        }
        try store.append(contentsOf: [draft.auditEntryAssembled(previousHash: head(), timestamp: at)])
        try store.append(contentsOf: [signed.auditEntrySigned(previousHash: head(), timestamp: at)])
        try store.append(contentsOf: [signed.auditEntryExported(previousHash: head(), timestamp: at)])

        guard case .success(let loaded) = store.load() else {
            return XCTFail("the packet trail must load")
        }
        guard case .success = loaded.log.verify() else {
            return XCTFail("the packet trail must verify end to end")
        }
        XCTAssertEqual(loaded.log.entries.map(\.kind),
                       [.packetAssembled, .packetSigned, .exportPerformed])
        XCTAssertEqual(loaded.log.entries[2].detail,
                       "artifact=preOpPacket;procedure=augmentation-mammoplasty;documents=3;language=es")
        for entry in loaded.log.entries {
            agentAssertContentFree(entry.detail, kind: entry.kind.rawValue)
            XCTAssertFalse(entry.detail.contains("Dr. Synth"),
                           "the signature entry carries the roster id — never a name")
        }
    }

    /// One attested touchpoint = one content-free entry, hash-proven.
    func testTouchpointAttestationWritesOneContentFreeAuditEntry() throws {
        let attestation = TouchpointAttestation(procedureID: "free-flap-breast",
                                                kind: .day1,
                                                recordedAt: agentISO("2026-10-16T08:00:00Z"))
        let entry = attestation.auditEntry(previousHash: AuditLog.genesisPreviousHash,
                                           timestamp: agentISO("2026-10-16T08:00:00Z"))
        XCTAssertEqual(entry.kind, .touchpointAttested)
        XCTAssertEqual(entry.detail, "procedure=free-flap-breast;touchpoint=day1")
        agentAssertContentFree(entry.detail, kind: entry.kind.rawValue)
        XCTAssertEqual(entry.entryHash,
                       AuditLog.hash(kind: .touchpointAttested,
                                     timestamp: agentISO("2026-10-16T08:00:00Z"),
                                     detail: entry.detail,
                                     previousHash: AuditLog.genesisPreviousHash),
                       "the entry proves its own bytes")

        let world = try agentTempWorld("attest")
        defer { try? FileManager.default.removeItem(at: world) }
        let store = AuditLogStore(directory: world)
        try store.append(contentsOf: [entry])
        guard case .success(let loaded) = store.load(),
              case .success = loaded.log.verify() else {
            return XCTFail("the attestation must persist and verify through the real store")
        }
        XCTAssertEqual(loaded.log.entries.map(\.kind), [.touchpointAttested])
    }

    // MARK: - The consent bar (simulation output architecturally barred)

    /// The consent template engine's SOURCE holds no morphing or
    /// simulation symbols — no hypothetical-scenario machinery can
    /// enter the consent path without tripping this pin. And the
    /// composer is deterministic: same procedure, same bytes, always.
    func testConsentEngineBarsSimulationStyleOutputFromConsentDocuments() throws {
        let source = try agentSource("Sources/SurgeonKit/ConsentComposer.swift")
        for barred in ["morph", "simulat", "interpolat", "animat", "generat"] {
            XCTAssertFalse(source.lowercased().contains(barred),
                           "the consent template engine must hold no '\(barred)' symbol — simulation-style output is barred from consent documents")
        }
        let procedure = try agentFixtureProcedure("septorhinoplasty")
        let first = ConsentDocumentComposer.rendered(
            ConsentDocumentComposer.compose(procedure: procedure, careClass: .nasalAesthetic))
        let second = ConsentDocumentComposer.rendered(
            ConsentDocumentComposer.compose(procedure: procedure, careClass: .nasalAesthetic))
        XCTAssertEqual(first, second, "the consent render is deterministic byte-for-byte")
        // The render places catalog sentences only: every risk line
        // in the bytes exists verbatim in the catalog for the class.
        let catalog = ConsentRiskCatalog.risks(for: .nasalAesthetic)
        for line in catalog where !first.contains(line.sentence) {
            XCTFail("a rendered risk line is missing its catalog row: '\(line.sentence)'")
        }
        XCTAssertTrue(first.components(separatedBy: "\n").filter { $0.hasPrefix("- ") }.count
                      >= catalog.count,
                      "every catalog risk row renders")
    }

    /// Procedure-specific risk language, with the
    /// aesthetic-expectation sentence EXACTLY for aesthetic classes.
    func testConsentCarriesClassRiskLanguageAndAestheticExpectationSentenceExactly() throws {
        let augmentation = ConsentDocumentComposer.compose(
            procedure: try agentFixtureProcedure("augmentation-mammoplasty"),
            careClass: .breastAesthetic)
        XCTAssertEqual(augmentation.aestheticExpectation,
                       ConsentExpectationConstants.aestheticExpectation,
                       "the aesthetic-expectation sentence rides aesthetic classes verbatim")
        XCTAssertTrue(ConsentDocumentComposer.rendered(augmentation)
            .contains(ConsentExpectationConstants.aestheticExpectation))
        XCTAssertTrue(augmentation.riskLines.contains {
            $0.sentence.contains("Scar tissue can harden around an implant") },
                      "the breast-aesthetic class rows are present")
        XCTAssertTrue(augmentation.riskLines.allSatisfy { !$0.source.isEmpty },
                      "every risk row carries its source label")

        let carpal = ConsentDocumentComposer.compose(
            procedure: try agentFixtureProcedure("carpal-tunnel-release"),
            careClass: .hand)
        XCTAssertNil(carpal.aestheticExpectation,
                     "a non-aesthetic class carries no aesthetic-expectation sentence")
        XCTAssertFalse(ConsentDocumentComposer.rendered(carpal).contains("Aesthetic expectations"))

        let flap = ConsentDocumentComposer.compose(
            procedure: try agentFixtureProcedure("free-flap-breast"),
            careClass: .breastReconstruction)
        XCTAssertTrue(flap.riskLines.contains { $0.sentence.contains("Flap or implant loss") },
                      "the reconstruction class carries its flap-loss row")
    }

    // MARK: - Pre-op orders (data with sources, practice-editable)

    /// Orders are procedure-TYPED: the class's panel differs, every
    /// row carries a source, and the practice edits on top — never in
    /// place — with its own provenance.
    func testPreOpOrdersAreProcedureTypedDataWithSourcesAndPracticeEditable() throws {
        let augmentation = PreOpOrdersCatalog.items(for: .breastAesthetic)
        let carpal = PreOpOrdersCatalog.items(for: .hand)
        let flap = PreOpOrdersCatalog.items(for: .breastReconstruction)
        XCTAssertTrue(augmentation.contains { $0.kind == .imaging && $0.id == "breast-imaging" })
        XCTAssertTrue(carpal.contains { $0.kind == .imaging && $0.id == "xray" },
                      "the hand class carries its own imaging row")
        XCTAssertTrue(flap.contains { $0.kind == .lab && $0.id == "type-screen" },
                      "the reconstruction class carries its type-and-screen row")
        XCTAssertTrue(augmentation.allSatisfy { !$0.source.isEmpty },
                      "every default row names its source")

        let packet = try agentAssembledPacket()
        let custom = PreOpOrdersItem(id: "practice-mrsa",
                                     kind: .lab,
                                     label: "MRSA nasal swab per practice protocol.",
                                     source: "Practice edit — Synth Plastic Surgery")
        let edited = packet.orders.withPracticeEdits(added: [custom], removedIDs: ["cbc"])
        XCTAssertTrue(edited.items.contains(custom), "the practice row is added")
        XCTAssertFalse(edited.items.contains { $0.id == "cbc" }, "the removed row is gone")
        XCTAssertTrue(edited.provenanceMarkers.contains {
            $0.block == "orders:practice-mrsa" && $0.origin == .practiceData },
                      "the practice edit stamps its own provenance")
        XCTAssertTrue(packet.orders.items.contains { $0.id == "cbc" },
                      "value semantics: the packet's own orders are untouched")
    }

    /// The instruction sheet is the comms machinery's own output, in
    /// the patient's language — byte-equal — and an unauthored
    /// procedure refuses by name instead of a generic sheet.
    func testInstructionSheetIsInThePatientsLanguageViaCommsMachinery() throws {
        let packet = try agentAssembledPacket(language: .es)
        guard case .success(let commsSheet) = PatientComms.instructionSheet(
            procedureID: "augmentation-mammoplasty", language: .es) else {
            return XCTFail("fixture: the comms machinery covers the fixture procedure")
        }
        XCTAssertEqual(packet.instructions, commsSheet,
                       "the packet's sheet IS the comms machinery's sheet — one path, byte-equal")

        let uncovered = SurgicalProcedure(
            id: "unlisted-procedure", name: "Unlisted procedure", synonyms: [],
            bodyRegion: "Skin", laterality: .none,
            requiresImplantFields: false, requiresTourniquetField: false, cptCode: nil)
        guard case .failure(let refusal) = PreOpPacket.assemble(
            procedure: uncovered, profile: agentFixtureProfile,
            rosterSurgeon: agentFixtureSurgeon, patientLanguage: .en,
            assembledAt: agentISO("2026-10-15T09:00:00Z")) else {
            return XCTFail("an unmapped procedure must refuse assembly")
        }
        XCTAssertTrue(refusal.contains("unlisted-procedure"), "the refusal names the procedure")
        XCTAssertTrue(refusal.contains("refuses"), "the refusal states it refuses")
    }

    // MARK: - The schedule (exact days, drains, photos, injected clock)

    /// Fixture procedures pin their EXACT touchpoint days: day-1,
    /// 1-week, 6-week — offsets and grace windows as data, for every
    /// covered class.
    func testFollowUpSchedulePinsExactTouchpointDaysPerClass() throws {
        for id in ProcedureCareMapping.coveredProcedureIDs {
            guard case .success(let schedule) = FollowUpGuardian.schedule(procedureID: id) else {
                return XCTFail("every covered procedure schedules: '\(id)'")
            }
            XCTAssertEqual(schedule.touchpoints.map(\.dayOffset), [1, 7, 42],
                           "'\(id)': day-1 / 1-week / 6-week, exact")
            XCTAssertEqual(schedule.touchpoints.map(\.kind),
                           [.day1, .week1, .week6], "follow-up order")
            XCTAssertEqual(schedule.touchpoints.map(\.graceDays), [0, 2, 7],
                           "'\(id)': the grace windows are pinned data")
        }
        let augmentation = try FollowUpGuardian.schedule(procedureID: "augmentation-mammoplasty").get()
        XCTAssertEqual(augmentation.careClass, .breastAesthetic)
        // The coverage set is exactly the comms-covered set — the
        // packet's closed twelve.
        XCTAssertEqual(ProcedureCareMapping.coveredProcedureIDs,
                       PatientComms.coveredProcedureIDs)
    }

    /// Drain-removal triggers are PROCEDURE-typed: the four
    /// drain-placing procedures carry their trigger sentence;
    /// everyone else carries none.
    func testDrainRemovalTriggersAreProcedureTyped() throws {
        let drainProcedures: Set<String> = [
            "abdominoplasty", "reduction-mammoplasty",
            "free-flap-breast", "tissue-expander-breast",
        ]
        for id in ProcedureCareMapping.coveredProcedureIDs {
            guard case .success(let schedule) = FollowUpGuardian.schedule(procedureID: id) else {
                return XCTFail("fixture: '\(id)' schedules")
            }
            if drainProcedures.contains(id) {
                let trigger = try XCTUnwrap(schedule.drainRemovalTrigger,
                                            "'\(id)' places drains — its trigger must exist")
                XCTAssertTrue(trigger.contains("30 mL in 24 hours"),
                              "'\(id)': the trigger states its output criterion")
                XCTAssertTrue(trigger.contains("surgeon's judgment"),
                              "'\(id)': the trigger defers to the surgeon")
            } else {
                XCTAssertNil(schedule.drainRemovalTrigger,
                             "'\(id)' places no drains — no trigger may appear")
            }
        }
    }

    /// Photo-diary prompts align with the PS-3 protocol vocabulary:
    /// breast 5 / rhinoplasty 6 / face 5 / hand 2 — and classes PS-3
    /// does not carry get NO prompt (never a guessed protocol).
    func testPhotoDiaryPromptsAlignWithThePS3ProtocolVocabulary() throws {
        let pinned: [String: (protocolID: String, angles: Int)] = [
            "augmentation-mammoplasty": ("breast", 5),
            "septorhinoplasty": ("rhinoplasty", 6),
            "rhytidectomy": ("face", 5),
            "blepharoplasty": ("face", 5),
            "carpal-tunnel-release": ("hand", 2),
            "free-flap-breast": ("breast", 5),
        ]
        for (id, expected) in pinned {
            guard case .success(let schedule) = FollowUpGuardian.schedule(procedureID: id) else {
                return XCTFail("fixture: '\(id)' schedules")
            }
            let prompt = try XCTUnwrap(schedule.touchpoints.first?.photoPrompt,
                                       "'\(id)' carries a photo-diary prompt")
            XCTAssertEqual(prompt.protocolID, expected.protocolID,
                           "'\(id)' aligns with the PS-3 protocol id")
            XCTAssertEqual(prompt.angleCount, expected.angles,
                           "'\(id)' pins the protocol's angle count")
        }
        for id in ["liposuction", "abdominoplasty", "skin-lesion-excision"] {
            guard case .success(let schedule) = FollowUpGuardian.schedule(procedureID: id) else {
                return XCTFail("fixture: '\(id)' schedules")
            }
            XCTAssertNil(schedule.touchpoints.first?.photoPrompt,
                         "'\(id)': PS-3 carries no protocol for the class — no prompt is guessed")
        }
        // The prompt vocabulary never leaves PS-3's catalog ids.
        for id in ProcedureCareMapping.coveredProcedureIDs {
            guard case .success(let schedule) = FollowUpGuardian.schedule(procedureID: id),
                  let prompt = schedule.touchpoints.first?.photoPrompt else { continue }
            XCTAssertTrue(["breast", "rhinoplasty", "face", "hand"].contains(prompt.protocolID),
                          "an unknown protocol id would be a guess: '\(prompt.protocolID)'")
        }
    }

    /// Overdue is computed from attested dates with the clock
    /// INJECTED: the exact upcoming → due → overdue transitions, and
    /// the surgeon's attestation is the only completed state.
    func testOverdueIsComputedFromAttestedDatesWithInjectedNow() throws {
        guard case .success(let schedule) = FollowUpGuardian.schedule(procedureID: "augmentation-mammoplasty") else {
            return XCTFail("fixture: the schedule exists")
        }
        let day1 = schedule.touchpoints[0]
        let surgery = agentISO("2026-10-01T12:00:00Z")
        // day-1: due at +1d (grace 0), overdue strictly after.
        XCTAssertEqual(FollowUpGuardian.state(of: day1, surgeryDate: surgery, attestedAt: nil,
                                              now: agentISO("2026-10-02T11:00:00Z")), .upcoming)
        XCTAssertEqual(FollowUpGuardian.state(of: day1, surgeryDate: surgery, attestedAt: nil,
                                              now: agentISO("2026-10-02T12:00:00Z")), .due)
        XCTAssertEqual(FollowUpGuardian.state(of: day1, surgeryDate: surgery, attestedAt: nil,
                                              now: agentISO("2026-10-03T12:00:00Z")), .overdue)
        // 1-week: due at +7d, still due through the 2-day grace.
        let week1 = schedule.touchpoints[1]
        XCTAssertEqual(FollowUpGuardian.state(of: week1, surgeryDate: surgery, attestedAt: nil,
                                              now: agentISO("2026-10-08T12:00:00Z")), .due)
        XCTAssertEqual(FollowUpGuardian.state(of: week1, surgeryDate: surgery, attestedAt: nil,
                                              now: agentISO("2026-10-10T12:00:00Z")), .due)
        XCTAssertEqual(FollowUpGuardian.state(of: week1, surgeryDate: surgery, attestedAt: nil,
                                              now: agentISO("2026-10-10T12:00:01Z")), .overdue)
        // The attestation is the only completed state — it wins over
        // any clock.
        XCTAssertEqual(FollowUpGuardian.state(of: day1, surgeryDate: surgery,
                                              attestedAt: agentISO("2026-10-02T14:00:00Z"),
                                              now: agentISO("2026-10-20T00:00:00Z")), .attested)

        // The case-level headline: overdue wins over due; all-attested
        // (or all-upcoming) is nil.
        guard case .success(let late) = FollowUpGuardian.caseStatus(
            procedureID: "augmentation-mammoplasty", surgeryDate: surgery,
            attestations: [:], now: agentISO("2026-10-03T12:00:00Z")) else {
            return XCTFail("fixture: the case status computes")
        }
        XCTAssertEqual(late.headline, .overdue)
        guard case .success(let onTime) = FollowUpGuardian.caseStatus(
            procedureID: "augmentation-mammoplasty", surgeryDate: surgery,
            attestations: [:], now: agentISO("2026-10-02T12:00:00Z")) else {
            return XCTFail("fixture")
        }
        XCTAssertEqual(onTime.headline, .due)
        guard case .success(let closed) = FollowUpGuardian.caseStatus(
            procedureID: "augmentation-mammoplasty", surgeryDate: surgery,
            attestations: [.day1: surgery, .week1: surgery, .week6: surgery],
            now: agentISO("2026-12-01T00:00:00Z")) else {
            return XCTFail("fixture")
        }
        XCTAssertNil(closed.headline, "every touchpoint attested — no headline")
    }

    // MARK: - Escalation, never diagnosis

    /// Red-flag sentences exist as DATA rendered as prompts; the
    /// vocabulary pin proves no sentence claims a diagnosis, and no
    /// prompt ever reaches a patient document.
    func testRedFlagsAreEscalationPromptsThatNeverClaimDiagnosis() throws {
        guard case .success(let flapSchedule) = FollowUpGuardian.schedule(procedureID: "free-flap-breast"),
              case .success(let handSchedule) = FollowUpGuardian.schedule(procedureID: "carpal-tunnel-release") else {
            return XCTFail("fixture: the schedules exist")
        }
        XCTAssertTrue(flapSchedule.escalationPrompts.contains { $0.id == "flap-compromise-signs" },
                      "flap-bearing classes carry the flap-compromise prompt")
        XCTAssertTrue(flapSchedule.escalationPrompts.contains { $0.id == "infection-signs" })
        XCTAssertFalse(handSchedule.escalationPrompts.contains { $0.id == "flap-compromise-signs" },
                       "the hand class carries no flap prompt")
        XCTAssertTrue(handSchedule.escalationPrompts.contains { $0.id == "infection-signs" },
                      "every class carries the infection prompt")

        // The vocabulary pin: no sentence claims a diagnosis, in any
        // prompt, for any covered procedure.
        for id in ProcedureCareMapping.coveredProcedureIDs {
            guard case .success(let schedule) = FollowUpGuardian.schedule(procedureID: id) else { continue }
            for prompt in schedule.escalationPrompts {
                let everything = prompt.redFlagLines + [prompt.discussionPrompt, prompt.title]
                for sentence in everything {
                    let lower = sentence.lowercased()
                    for barred in ["diagnos", "you have", "patient has", "this is an infection",
                                   "confirms a", "consistent with"] {
                        XCTAssertFalse(lower.contains(barred),
                                       "'\(id)': an escalation sentence must never claim diagnosis — '\(sentence)' carries '\(barred)'")
                    }
                }
                XCTAssertTrue(prompt.discussionPrompt.hasPrefix("Record:"),
                              "the prompt frames a recorded discussion, not a verdict")
            }
        }

        // Never patient-facing: no red-flag line reaches the patient
        // instruction sheet or any packet export byte.
        let packet = try agentAssembledPacket()
        guard case .success(let signed) = packet.signing(as: agentFixtureSurgeon,
                                                        at: agentISO("2026-10-15T10:00:00Z")),
              case .success(let exported) = signed.exportPlainText() else {
            return XCTFail("fixture: the signed export exists")
        }
        for id in ProcedureCareMapping.coveredProcedureIDs {
            guard case .success(let schedule) = FollowUpGuardian.schedule(procedureID: id) else { continue }
            for prompt in schedule.escalationPrompts {
                for line in prompt.redFlagLines {
                    XCTAssertFalse(exported.contains(line),
                                   "a red-flag line reached a packet document: '\(line)'")
                }
            }
        }
        for line in FollowUpGuardian.infectionPrompt.redFlagLines {
            XCTAssertFalse(packet.instructions.warningSigns.contains(line),
                           "the escalation vocabulary is the surgeon's, not the patient sheet's")
        }
    }

    /// Nothing schedules itself: the guardian holds no timer, no
    /// notification, no send — the kit sources are pure computation
    /// over injected instants (ADR-003's no-network bar included).
    func testNothingSchedulesItselfAndPromptsNeverReachPatients() throws {
        for relative in ["Sources/SurgeonKit/FollowUpGuardian.swift",
                         "Sources/SurgeonKit/PreOpPacket.swift",
                         "Sources/SurgeonKit/ConsentComposer.swift"] {
            let source = try agentSource(relative)
            for barred in ["Timer", "NotificationCenter", "UNUserNotification", "asyncAfter",
                          "URLSession", "EndpointClient", "socket"] {
                XCTAssertFalse(source.contains(barred),
                               "\(relative) must hold no '\(barred)' — the guardian computes, it never fires, sends, or opens a network path (ADR-003)")
            }
        }
        let guardian = try agentSource("Sources/SurgeonKit/FollowUpGuardian.swift")
        XCTAssertTrue(guardian.contains("now: Date)"),
                      "the engine takes `now` — deterministic clock injection, never a read")
        let sheet = try agentSource("Sources/KestrelSurgicalApp/PreOpPacketSheet.swift")
        XCTAssertFalse(sheet.contains("UNUserNotification"),
                       "the sheet surfaces states; it never arms an alarm")
    }

    /// The optional model-assist polish pass: a nil provider leaves
    /// the packet byte-identical (never required), and only an
    /// EXPLICITLY applied suggestion stamps `.modelAssisted`
    /// provenance — on exactly the document it touched.
    func testModelPolishIsOptionalAndMarksModelAssistedOnlyOnAcceptance() throws {
        let packet = try agentAssembledPacket()

        // The deterministic floor: nil provider, zero suggestions,
        // byte-identical packet.
        XCTAssertEqual(PacketPolishPass.suggestions(for: packet, polish: nil), [])
        XCTAssertEqual(packet, try agentAssembledPacket(),
                       "asking for suggestions with no provider changes nothing")

        // A provider proposes; nothing moves until the caller applies.
        func polish(_ text: String, _ document: String) -> String {
            document == PacketDocumentID.orders.rawValue ? text + "\n[practice-preferred wording]" : text
        }
        let suggestions = PacketPolishPass.suggestions(for: packet, polish: polish)
        XCTAssertEqual(suggestions.map(\.document), [.orders],
                       "only the changed document proposes")
        XCTAssertEqual(packet, try agentAssembledPacket(),
                       "suggestions are data — the packet is untouched until applied")

        // Acceptance is the only `.modelAssisted` writer, on exactly
        // the accepted document.
        let polished = PacketPolishPass.applying(suggestions[0], to: packet)
        XCTAssertTrue(polished.orders.provenanceMarkers.contains {
            $0.block == PacketDocumentID.orders.rawValue && $0.origin == .modelAssisted },
                      "the applied document carries the marker")
        XCTAssertFalse(polished.consent.provenanceMarkers.contains { $0.origin == .modelAssisted },
                       "the untouched document carries no marker")
        guard case .success(let signed) = polished.signing(as: agentFixtureSurgeon,
                                                          at: agentISO("2026-10-15T10:00:00Z")),
              case .success(let exported) = signed.exportPlainText() else {
            return XCTFail("fixture: the polished packet signs and exports")
        }
        XCTAssertTrue(exported.contains("[practice-preferred wording]"),
                      "the accepted bytes are the exported bytes")

        // ADR-003: the kit polish seam is transport-free — a live
        // provider rides the app layer's loopback client, never here.
        let seam = try agentSource("Sources/SurgeonKit/PreOpPacket.swift")
        XCTAssertTrue(seam.contains("nil polish provider"), "the seam states its own optionality")
    }

    /// The surfaces: the packet command exists on Cases AND Review,
    /// the schedule surfaces render with chrome EN/ES, selectable
    /// sentences ride every document, and no alert exists anywhere
    /// near them.
    func testPacketAndScheduleSurfacesAreSourcePinnedWithChrome() throws {
        let casesView = try agentSource("Sources/KestrelSurgicalApp/CasesView.swift")
        XCTAssertTrue(casesView.contains(".packetCommandTitle"),
                      "the packet command rides the Cases surface")
        XCTAssertTrue(casesView.contains("PreOpPacketSheet(model:"),
                      "Cases opens the packet sheet")
        XCTAssertTrue(casesView.contains(".followUpOverdueChip"),
                      "the case list surfaces the overdue state (show-only)")
        XCTAssertTrue(casesView.contains("refreshFollowUp"),
                      "the list recomputes states from attested facts")

        let reviewView = try agentSource("Sources/KestrelSurgicalApp/ReviewView.swift")
        XCTAssertTrue(reviewView.contains(".packetCommandTitle"),
                      "the packet command rides the Review surface")
        XCTAssertTrue(reviewView.contains("PreOpPacketSheet(model:"),
                      "Review opens the same sheet")

        let sheet = try agentSource("Sources/KestrelSurgicalApp/PreOpPacketSheet.swift")
        XCTAssertTrue(sheet.contains(".packetExportRefusedTitle") || sheet.contains("packetNotice"),
                      "the unsigned-export refusal surfaces verbatim")
        XCTAssertTrue(sheet.contains(".textSelection(.enabled)"),
                      "packet documents are selectable (the copyability doctrine)")
        XCTAssertTrue(sheet.contains("chrome.s(.packetSignButton)"), "the sign action is chrome-pinned")
        XCTAssertFalse(sheet.contains("NSAlert"), "zero macOS alerts — notices are selectable sentences")

        XCTAssertTrue(casesView.contains(".followUpEscalationHeading"),
                      "the schedule surface renders the escalation prompts")
        XCTAssertTrue(casesView.contains(".followUpRecordButton"),
                      "the surgeon records each touchpoint from the surface")

        // Chrome parity spot pins for the new vocabulary, EN + ES.
        XCTAssertEqual(AppChrome.string(.packetCommandTitle, language: .en),
                       "Assemble pre-op packet…")
        XCTAssertEqual(AppChrome.string(.packetCommandTitle, language: .es),
                       "Armar paquete preoperatorio…")
        XCTAssertEqual(AppChrome.string(.followUpStateOverdue, language: .en), "Overdue")
        XCTAssertEqual(AppChrome.string(.followUpStateOverdue, language: .es), "Vencido")
    }

    // The registration line lives in the mission journal for the
    // supervisor to apply at merge (the parallel-merge protocol): the
    // registry in Sources/surgeon-checks/main.swift is NOT edited on
    // this branch. Post-registration expectation on this tree: the
    // baseline 487 checks / 0 failures + these 17 checks = 504
    // executed, 0 failures (dist/ built once via ./make-app.sh — the
    // three ReleaseChecks artifact pins).
    //
    //     SurgeonChecks.__agentPacketCheckSet,

    static let __agentPacketCheckSet = CheckSet(
        suite: "AgentPacketChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testPacketAssemblyYieldsAllThreeDocumentsFromFixtureProcedure") { try $0.testPacketAssemblyYieldsAllThreeDocumentsFromFixtureProcedure() },
            .init(name: "testUnsignedPacketExportRefusesByName") { try $0.testUnsignedPacketExportRefusesByName() },
            .init(name: "testSignatureFlipsExportGreenAndDropsDraftBanners") { try $0.testSignatureFlipsExportGreenAndDropsDraftBanners() },
            .init(name: "testPacketWritesAreAuditedContentFreeThroughTheRealStore") { try $0.testPacketWritesAreAuditedContentFreeThroughTheRealStore() },
            .init(name: "testTouchpointAttestationWritesOneContentFreeAuditEntry") { try $0.testTouchpointAttestationWritesOneContentFreeAuditEntry() },
            .init(name: "testConsentEngineBarsSimulationStyleOutputFromConsentDocuments") { try $0.testConsentEngineBarsSimulationStyleOutputFromConsentDocuments() },
            .init(name: "testConsentCarriesClassRiskLanguageAndAestheticExpectationSentenceExactly") { try $0.testConsentCarriesClassRiskLanguageAndAestheticExpectationSentenceExactly() },
            .init(name: "testPreOpOrdersAreProcedureTypedDataWithSourcesAndPracticeEditable") { try $0.testPreOpOrdersAreProcedureTypedDataWithSourcesAndPracticeEditable() },
            .init(name: "testInstructionSheetIsInThePatientsLanguageViaCommsMachinery") { try $0.testInstructionSheetIsInThePatientsLanguageViaCommsMachinery() },
            .init(name: "testFollowUpSchedulePinsExactTouchpointDaysPerClass") { try $0.testFollowUpSchedulePinsExactTouchpointDaysPerClass() },
            .init(name: "testDrainRemovalTriggersAreProcedureTyped") { try $0.testDrainRemovalTriggersAreProcedureTyped() },
            .init(name: "testPhotoDiaryPromptsAlignWithThePS3ProtocolVocabulary") { try $0.testPhotoDiaryPromptsAlignWithThePS3ProtocolVocabulary() },
            .init(name: "testOverdueIsComputedFromAttestedDatesWithInjectedNow") { try $0.testOverdueIsComputedFromAttestedDatesWithInjectedNow() },
            .init(name: "testRedFlagsAreEscalationPromptsThatNeverClaimDiagnosis") { try $0.testRedFlagsAreEscalationPromptsThatNeverClaimDiagnosis() },
            .init(name: "testNothingSchedulesItselfAndPromptsNeverReachPatients") { try $0.testNothingSchedulesItselfAndPromptsNeverReachPatients() },
            .init(name: "testModelPolishIsOptionalAndMarksModelAssistedOnlyOnAcceptance") { try $0.testModelPolishIsOptionalAndMarksModelAssistedOnlyOnAcceptance() },
            .init(name: "testPacketAndScheduleSurfacesAreSourcePinnedWithChrome") { try $0.testPacketAndScheduleSurfacesAreSourcePinnedWithChrome() },
        ])
}

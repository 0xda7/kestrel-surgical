// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation
@testable import SurgeonKit

// Mission 5.1 checks — the PHI Guardian workspace. The exit demo is one
// sentence — walk a document candidate-by-candidate — so these checks
// prove the TRUTH underneath it:
//
// - SAME PIPELINE, BYTE FOR BYTE: the walk's candidates, renderings,
//   grade, and report come from exactly one `DeIdentifier.process` call
//   (the teaching copy's own mode/profile/roster); a zero-decision
//   session's AFTER is byte-identical to the core's scrubbed output.
// - REJECTION RESTORES BYTES: rejecting EVERY candidate returns the
//   AFTER to the ORIGINAL document, byte for byte — the strongest form
//   of "rejection restores the original text".
// - DECISIONS ARE RECORDED, NONE SILENT: every keep/restore/edit
//   carries candidate id, action, and caller-supplied instant, in
//   order; the effective state is the last decision per candidate.
// - SURROGATE EDITS RE-SEAL DETERMINISTICALLY: the seal is SHA-256 over
//   the AFTER text plus the decision records with timestamps ABSENT —
//   replaying the same decisions reproduces the same seal at any later
//   instant; pinned renderings, unknown ids, and empty values refuse.
// - REPLAY RE-VALIDATES: a recorded trail replays byte-exact; a record
//   the session would refuse is refused again and drops out.
// - NO PARALLEL SCRUB LOGIC: PHIGuardian.swift holds exactly ONE
//   DeIdentifier.process call, no detection, no replacement rules, no
//   network construct anywhere in the surface (ADR-003).
// - THE SURFACES ARE WIRED: the PHI Guardian window, the Output-step
//   door into it, and all 32 new chrome keys in both languages.

extension SurgeonChecks {

    // MARK: - Fixtures & helpers

    /// A document with something walkable in every interesting class:
    /// value surrogates (name, phone, email, MRN, SSN, serial), pinned
    /// renderings (date, street address), and review candidates
    /// (sentence-initial capitalized tokens the core leaves in).
    private static let phiguardDocument = """
        Dr. Elena Vargas underwent left carpal tunnel release on 10/14/2026. \
        Contact at 415-555-0199 or evargas@protonmail.example. MRN: A-77219. \
        SSN: 078-05-1120. Device serial: SN-4471-A. \
        The patient lives at 412 Mesa Street. Vargas tolerated the \
        procedure well and was discharged home the same day.
        """

    private static let phiguardRoster: Set<String> = ["Elena Vargas"]

    /// The walk under test: the teaching copy's own pipeline shape.
    private func phiguardWalk() -> PHIGuardianWalk {
        PHIGuardian.walk(document: Self.phiguardDocument,
                         knownNames: Self.phiguardRoster)
    }

    /// Fixed instants so decision recording is pinned to exact values.
    private static let phiguardInstantA = Date(timeIntervalSince1970: 1_700_000_000)
    private static let phiguardInstantB = Date(timeIntervalSince1970: 1_700_000_061)
    private static let phiguardInstantC = Date(timeIntervalSince1970: 1_700_000_122)

    private func phiguardSource(_ relative: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
    }

    private func phiguardCandidate(_ walk: PHIGuardianWalk, kind: DeIdKind) -> PHIGuardianCandidate? {
        walk.candidates.first { $0.kind == kind && $0.surrogateEditable }
    }

    // MARK: - The core pipeline

    /// The walk is the teaching copy's pipeline, not a second engine:
    /// candidates, renderings, grade, and report all come from one core
    /// call, and a zero-decision session renders the core's own bytes.
    func testWalkRidesTheSameCorePipelineByteForByte() {
        let core = DeIdentifier.process(Self.phiguardDocument, mode: .surrogate,
                                        profile: .teaching, knownNames: Self.phiguardRoster)
        let walk = phiguardWalk()
        XCTAssertEqual(walk.coreScrubbed, core.scrubbed,
                       "the walk's full-accept AFTER must be the core's scrubbed output, byte for byte")
        XCTAssertEqual(walk.candidates.count, core.findings.count,
                       "one walkable candidate per core finding — no more, no fewer")
        XCTAssertEqual(walk.candidates.map(\.kind), core.findings.map(\.kind),
                       "candidates align with findings by index, in document order")
        XCTAssertEqual(walk.riskGrade, core.riskGrade,
                       "the grade the surface renders is the core's grade")
        XCTAssertEqual(walk.redactionReport, core.redactionReport(),
                       "the report the surface renders is the core's report")

        let session = PHIGuardianSession(walk: walk)
        XCTAssertEqual(session.after, core.scrubbed,
                       "zero decisions: the AFTER is the core's scrubbed output unchanged")

        // Review candidates render their own original text (the core
        // deliberately leaves them in) — the surface must not "fix" them.
        for candidate in walk.candidates where candidate.kind == .reviewCandidate {
            XCTAssertEqual(candidate.rendered, candidate.original,
                           "review candidates render their original text — the core leaves them in")
        }
    }

    /// Stable identity: NERLink's offset vocabulary (class + document
    /// UTF-8 bounds), unique, document-ordered, and the original text
    /// provably lives at those offsets.
    func testCandidatesCarryStableOffsetIDsInDocumentOrder() {
        let walk = phiguardWalk()
        let bytes = Array(Self.phiguardDocument.utf8)
        var previousUpper = -1
        for candidate in walk.candidates {
            XCTAssertEqual(
                candidate.id,
                "phig:\(candidate.kind.rawValue):\(candidate.documentLowerBound):\(candidate.documentUpperBound)",
                "the id is class + document offsets — NERLink's vocabulary, no text inside")
            XCTAssertLessThanOrEqual(previousUpper, candidate.documentLowerBound,
                                     "candidates are ordered by document position and never overlap")
            previousUpper = candidate.documentUpperBound
            XCTAssertTrue(candidate.documentLowerBound < candidate.documentUpperBound,
                          "every candidate span is non-empty")
            let slice = String(decoding: bytes[candidate.documentLowerBound..<candidate.documentUpperBound],
                               as: UTF8.self)
            XCTAssertEqual(slice, candidate.original,
                           "the candidate's original IS the document text at its offsets")
        }
        XCTAssertEqual(Set(walk.candidates.map(\.id)).count, walk.candidates.count,
                       "candidate ids are unique")
        // Determinism: the same document and roster walk identically.
        XCTAssertEqual(phiguardWalk(), walk,
                       "the walk is deterministic — same document, same candidates, every time")
        // The roster rides the same pipeline: the rostered name is
        // walked as a personName precisely because the core found it
        // (the "Dr. …" pattern span wins the overlap; it still contains
        // the rostered name — one finding, one candidate).
        XCTAssertTrue(walk.candidates.contains {
            $0.kind == .personName && $0.original.contains("Elena Vargas")
        }, "the practice roster feeds the walk through the core, as it feeds the teaching copy")
    }

    // MARK: - Rejection

    /// The strongest form of "rejection restores the original text":
    /// rejecting EVERY candidate returns the AFTER to the ORIGINAL
    /// document, byte for byte.
    func testRejectionRestoresTheOriginalBytesEverywhere() throws {
        let walk = phiguardWalk()
        var session = PHIGuardianSession(walk: walk)
        XCTAssertTrue(walk.candidates.contains { !$0.surrogateEditable && $0.kind != .reviewCandidate },
                      "fixture carries pinned candidates (date/address) so restore covers them too")
        for candidate in walk.candidates {
            XCTAssertTrue(session.restore(candidate.id, at: Self.phiguardInstantA),
                          "restore accepts every real candidate id")
        }
        XCTAssertEqual(session.after, Self.phiguardDocument,
                       "rejecting every candidate returns the original document byte for byte")
        XCTAssertEqual(session.decisions.count, walk.candidates.count,
                       "every rejection is recorded — none silent")

        // A single rejection restores exactly that span: everything
        // except the rejected candidate stays the core's rendering.
        var single = PHIGuardianSession(walk: walk)
        let phone = try XCTUnwrap(phiguardCandidate(walk, kind: .phone))
        XCTAssertTrue(single.restore(phone.id, at: Self.phiguardInstantB))
        XCTAssertTrue(single.after.contains(phone.original),
                      "the rejected original is back in the AFTER")
        XCTAssertFalse(single.after.contains(phone.rendered),
                       "the core's surrogate for the rejected candidate is gone")
        XCTAssertEqual(single.after, single.afterSegments.map(\.text).joined(),
                       "segment view and text view of the AFTER agree")
    }

    // MARK: - Decision recording

    /// Every decision records candidate id, action, and when — in
    /// order, none silent — and the effective state is the LAST
    /// decision per candidate.
    func testEveryDecisionRecordsCandidateIDActionAndWhen() throws {
        let walk = phiguardWalk()
        let name = try XCTUnwrap(phiguardCandidate(walk, kind: .personName))
        let phone = try XCTUnwrap(phiguardCandidate(walk, kind: .phone))
        let mrn = try XCTUnwrap(phiguardCandidate(walk, kind: .mrn))
        var session = PHIGuardianSession(walk: walk)

        XCTAssertTrue(session.keep(name.id, at: Self.phiguardInstantA))
        XCTAssertTrue(session.restore(phone.id, at: Self.phiguardInstantB))
        XCTAssertTrue(session.editSurrogate(mrn.id, to: "SYN-EDITED-01", at: Self.phiguardInstantC))

        XCTAssertEqual(session.decisions.map(\.candidateID), [name.id, phone.id, mrn.id],
                       "decisions are recorded in the order they were made")
        XCTAssertEqual(session.decisions.map(\.action), [.kept, .restored, .surrogateEdited],
                       "each record carries its action")
        XCTAssertEqual(session.decisions.map(\.instant),
                       [Self.phiguardInstantA, Self.phiguardInstantB, Self.phiguardInstantC],
                       "each record carries the caller-supplied when")
        XCTAssertEqual(session.decisions[2].editedSurrogate, "SYN-EDITED-01",
                       "an edit records the new surrogate value")
        XCTAssertNil(session.decisions[0].editedSurrogate,
                     "non-edit records carry no edited value")

        // Re-deciding appends — the trail is append-only, never rewritten.
        XCTAssertTrue(session.keep(phone.id, at: Self.phiguardInstantC))
        XCTAssertEqual(session.decisions.count, 4, "the re-decision is recorded too — none silent")
        XCTAssertEqual(session.effectiveDecisions.count, 3,
                       "effective state: one standing decision per decided candidate")
        XCTAssertEqual(session.effectiveDecisions.first { $0.candidateID == phone.id }?.action, .kept,
                       "the LAST decision on a candidate is the one that stands")

        // Recorded ids never carry text — the trail is PHI-free by shape.
        for decision in session.decisions {
            XCTAssertFalse(decision.candidateID.contains("Vargas"),
                           "candidate ids carry class and offsets, never the original text")
        }
    }

    // MARK: - Surrogate editing & the seal

    /// An edited surrogate replaces the rendering, changes the seal, and
    /// re-seals DETERMINISTICALLY: replaying the same decisions — even
    /// at different instants — reproduces the same seal byte-exact.
    func testSurrogateEditsReSealDeterministically() throws {
        let walk = phiguardWalk()
        let phone = try XCTUnwrap(phiguardCandidate(walk, kind: .phone),
                                  "fixture carries an editable phone surrogate")
        let name = try XCTUnwrap(phiguardCandidate(walk, kind: .personName),
                                 "fixture carries an editable name surrogate")
        var session = PHIGuardianSession(walk: walk)
        let plainSeal = session.artifact.seal

        XCTAssertTrue(session.editSurrogate(phone.id, to: "555-0199", at: Self.phiguardInstantA))
        XCTAssertTrue(session.after.contains("555-0199"),
                      "the edited surrogate stands in the AFTER")
        XCTAssertFalse(session.after.contains(phone.rendered),
                       "the core's phone surrogate is replaced by the edit")
        XCTAssertNotEqual(session.artifact.seal, plainSeal,
                          "the edit re-seals the artifact")

        // Same decisions, same seal — replayed twice, and replayed at
        // DIFFERENT instants (timestamps are outside the seal).
        let replayed = PHIGuardianSession.replay(walk, decisions: session.decisions)
        XCTAssertEqual(replayed.seal, session.artifact.seal,
                       "replay reproduces the seal byte-exact")
        let laterInstant = Self.phiguardInstantA.addingTimeInterval(86_400)
        let shifted = [PHIGuardianDecision(candidateID: phone.id, action: .surrogateEdited,
                                           editedSurrogate: "555-0199", instant: laterInstant)]
        XCTAssertEqual(PHIGuardianSession.replay(walk, decisions: shifted).seal,
                       session.artifact.seal,
                       "the seal never reads the clock — same decisions at a later instant re-seal identically")

        // A second, independent session with the same decisions seals identically.
        var twin = PHIGuardianSession(walk: walk)
        XCTAssertTrue(twin.editSurrogate(phone.id, to: "555-0199", at: Self.phiguardInstantA))
        XCTAssertEqual(twin.artifact.seal, session.artifact.seal,
                       "two sessions, same decisions, same seal — no hidden state")

        // Last edit wins; the seal follows the standing state.
        XCTAssertTrue(session.editSurrogate(phone.id, to: "555-0111", at: Self.phiguardInstantB))
        XCTAssertFalse(session.after.contains("555-0199"),
                       "a superseded edit no longer renders")
        XCTAssertTrue(session.editSurrogate(name.id, to: "P. Ibáñez", at: Self.phiguardInstantC))
        XCTAssertTrue(session.after.contains("P. Ibáñez"),
                      "name surrogates are editable too")
        XCTAssertEqual(PHIGuardianSession.replay(walk, decisions: session.decisions).after,
                       session.after,
                       "replay with superseded edits reproduces the standing AFTER")
    }

    /// Refuse, don't guess: pinned renderings, unknown ids, and empty
    /// or whitespace edits refuse — nothing recorded, nothing changed.
    func testSurrogateEditRefusesPinnedUnknownAndEmpty() throws {
        let walk = phiguardWalk()
        let pinned = try XCTUnwrap(walk.candidates.first {
            !$0.surrogateEditable && $0.kind != .reviewCandidate
        }, "fixture carries a pinned rendering (a shifted date or an address label)")
        let review = try XCTUnwrap(walk.candidates.first { $0.kind == .reviewCandidate })
        let editable = try XCTUnwrap(phiguardCandidate(walk, kind: .ssn))

        var session = PHIGuardianSession(walk: walk)
        let before = session.after
        XCTAssertFalse(session.editSurrogate(pinned.id, to: "EDIT", at: Self.phiguardInstantA),
                       "a pinned rendering refuses the edit")
        XCTAssertFalse(session.editSurrogate(review.id, to: "EDIT", at: Self.phiguardInstantA),
                       "a review candidate is not a value surrogate — refuses")
        XCTAssertFalse(session.editSurrogate("phig:nope:0:4", to: "EDIT", at: Self.phiguardInstantA),
                       "an unknown candidate id refuses")
        XCTAssertFalse(session.editSurrogate(editable.id, to: "   ", at: Self.phiguardInstantA),
                       "a whitespace edit refuses")
        XCTAssertFalse(session.editSurrogate(editable.id, to: "", at: Self.phiguardInstantA),
                       "an empty edit refuses")
        XCTAssertFalse(session.keep("phig:nope:0:4", at: Self.phiguardInstantA),
                       "keep on an unknown id refuses and records nothing")
        XCTAssertFalse(session.restore("phig:nope:0:4", at: Self.phiguardInstantA),
                       "restore on an unknown id refuses and records nothing")
        XCTAssertTrue(session.decisions.isEmpty,
                      "every refusal left the trail untouched")
        XCTAssertEqual(session.after, before,
                       "every refusal left the AFTER untouched")
    }

    // MARK: - Replay

    /// The recorded trail replays byte-exact over a fresh walk, and
    /// replay re-validates: a record the session would refuse is
    /// refused again and drops out of the replayed artifact.
    func testReplayReproducesArtifactsAndRevalidatesRefusals() throws {
        let walk = phiguardWalk()
        let name = try XCTUnwrap(phiguardCandidate(walk, kind: .personName))
        let email = try XCTUnwrap(phiguardCandidate(walk, kind: .email))
        var session = PHIGuardianSession(walk: walk)
        session.keep(name.id, at: Self.phiguardInstantA)
        session.restore(email.id, at: Self.phiguardInstantB)
        session.editSurrogate(email.id, to: "walked@example.com", at: Self.phiguardInstantC)

        let replayed = PHIGuardianSession.replay(walk, decisions: session.decisions)
        XCTAssertEqual(replayed, session.artifact,
                       "replay reproduces the whole artifact — AFTER, trail, grade, seal")

        // A hand-crafted invalid record is refused again on replay.
        let pinned = try XCTUnwrap(walk.candidates.first {
            !$0.surrogateEditable && $0.kind != .reviewCandidate
        })
        let forged = [PHIGuardianDecision(candidateID: pinned.id, action: .surrogateEdited,
                                          editedSurrogate: "EDIT", instant: Self.phiguardInstantA),
                      PHIGuardianDecision(candidateID: "phig:nope:0:4", action: .restored,
                                          instant: Self.phiguardInstantA)]
        let scrubbed = PHIGuardianSession.replay(walk, decisions: forged)
        XCTAssertEqual(scrubbed.decisions, [],
                       "records the session refuses are dropped from the replayed trail")
        XCTAssertEqual(scrubbed.after, walk.coreScrubbed,
                       "nothing from a refused record reaches the replayed AFTER")
    }

    // MARK: - Segmentation (the diff the surgeon sees)

    /// The BEFORE/AFTER panes are the segments: verbatim text and
    /// candidate runs join back to the document and the AFTER, and a
    /// candidate's run carries exactly its standing rendering.
    func testSegmentsJoinToBeforeAndAfterAndMarkCandidates() throws {
        let walk = phiguardWalk()
        XCTAssertEqual(walk.segments.map(\.text).joined(), Self.phiguardDocument,
                       "BEFORE segments join to the original document")
        XCTAssertEqual(Set(walk.segments.compactMap(\.candidateID)), Set(walk.candidates.map(\.id)),
                       "every candidate is marked in the BEFORE, and nothing else is")

        var session = PHIGuardianSession(walk: walk)
        XCTAssertEqual(session.afterSegments.map(\.text).joined(), session.after,
                       "AFTER segments join to the AFTER text")
        XCTAssertEqual(session.afterSegments.map { $0.candidateID ?? "" },
                       walk.segments.map { $0.candidateID ?? "" },
                       "BEFORE and AFTER mark the same candidates in the same order")

        let phone = try XCTUnwrap(phiguardCandidate(walk, kind: .phone))
        XCTAssertTrue(session.restore(phone.id, at: Self.phiguardInstantA))
        XCTAssertTrue(session.editSurrogate(
            try XCTUnwrap(phiguardCandidate(walk, kind: .mrn)).id,
            to: "SYN-WALK-42", at: Self.phiguardInstantB))
        let afterRuns = session.afterSegments.filter { $0.candidateID != nil }
        XCTAssertEqual(afterRuns.first { $0.candidateID == phone.id }?.text, phone.original,
                       "a rejected candidate's run carries the restored original")
        XCTAssertTrue(afterRuns.contains { $0.text == "SYN-WALK-42" },
                      "an edited candidate's run carries the edited surrogate")
        XCTAssertEqual(afterRuns.count, walk.candidates.count,
                       "one run per candidate in the AFTER")
    }

    // MARK: - Discipline pins

    /// Local-only, and NO parallel scrub logic: PHIGuardian.swift holds
    /// exactly one DeIdentifier.process call, no detection, no
    /// replacement rules; the surface sources carry no network
    /// construct (ADR-003).
    func testGuardianIsLocalOnlyWithNoParallelScrubLogic() throws {
        let core = try phiguardSource("Sources/SurgeonKit/PHIGuardian.swift")
        XCTAssertEqual(core.components(separatedBy: "DeIdentifier.process(").count - 1, 1,
                       "exactly ONE core scrub call — the walk is the core pipeline, not a second engine")
        XCTAssertFalse(core.contains("NSRegularExpression"),
                       "the Guardian holds no detection patterns of its own")
        XCTAssertFalse(core.contains("maskLabel"),
                       "the Guardian renders no replacement labels of its own")
        XCTAssertFalse(core.contains("func replacement"),
                       "the Guardian derives no replacement rules of its own")
        let surface = try phiguardSource("Sources/KestrelSurgicalApp/PHIGuardianWorkspaceView.swift")
        for file in [core, surface] {
            for forbidden in ["URLSession", "URLRequest", "NWConnection", "dataTask", "http://", "https://"] {
                XCTAssertFalse(file.contains(forbidden),
                               "the PHI Guardian is local-only (ADR-003): '\(forbidden)' has no business here")
            }
        }
    }

    /// The surfaces tell the truth: the PHI Guardian window exists and
    /// is reachable from the Output step, and all 32 new chrome keys
    /// carry both languages.
    func testSurfacesAreWiredAndChromeCarriesBothLanguages() throws {
        XCTAssertEqual(WorkspaceWindowID.phiguard, "phiguard",
                       "the PHI Guardian window id is pinned in the core catalog")
        let app = try phiguardSource("Sources/KestrelSurgicalApp/KestrelSurgicalApp.swift")
        XCTAssertTrue(app.contains("WindowGroup(\"PHI Guardian\", id: WorkspaceWindowID.phiguard)"),
                      "the PHI Guardian workspace is a first-class window scene")
        let output = try phiguardSource("Sources/KestrelSurgicalApp/OutputView.swift")
        XCTAssertTrue(output.contains("chrome.s(.phiguardOpenWorkspace)"),
                      "the Output step carries the door into the Guardian")
        XCTAssertTrue(output.contains("openWindow(id: WorkspaceWindowID.phiguard)"),
                      "the door opens the pinned window, not a raw id")
        // The roster feeds the walk (the teaching copy's own doctrine —
        // a severed feed is a red): the model's walk derivation passes
        // the roster through the same feed the six teaching sites use.
        let model = try phiguardSource("Sources/KestrelSurgicalApp/ScribeModel.swift")
        XCTAssertTrue(model.contains("let roster = practiceRosterNames()"),
                      "the walk binds the practice roster before calling the core")
        XCTAssertTrue(model.contains("PHIGuardian.walk(document: parse.dictation, knownNames: roster,"),
                      "the walk's core call is roster-fed — the feed cannot silently sever")

        let rawKeys = [
            "phiguardTitle", "phiguardIntro", "phiguardEmpty", "phiguardBeforeHeading",
            "phiguardAfterHeading", "phiguardWalkHeading", "phiguardCandidateCounterFormat",
            "phiguardPrevious", "phiguardNext", "phiguardNoCandidates", "phiguardOriginalLabel",
            "phiguardRenderedLabel", "phiguardKindLabel", "phiguardAcceptButton",
            "phiguardRejectButton", "phiguardAcceptedTag", "phiguardRejectedTag",
            "phiguardEditedTag", "phiguardSurrogateFieldLabel", "phiguardSurrogateApplyButton",
            "phiguardSurrogateNote", "phiguardPinnedNote", "phiguardEditRefusedSentence",
            "phiguardDecisionsHeading", "phiguardNoDecisions", "phiguardDecisionKept",
            "phiguardDecisionRestored", "phiguardDecisionEdited", "phiguardSealFormat",
            "phiguardReportHeading", "phiguardOpenWorkspace", "phiguardOpenHelp",
        ]
        XCTAssertEqual(rawKeys.count, 32, "the mission's chrome vocabulary, complete")
        let keys = rawKeys.compactMap(AppChromeKey.init(rawValue:))
        XCTAssertEqual(keys.count, 32,
                       "every raw key resolves — no misspelled case can hide as data")
        for key in keys {
            for language in CommsLanguage.allCases {
                let value = AppChrome.string(key, language: language)
                XCTAssertFalse(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                               "appChrome.\(key.rawValue): \(language.rawValue) is empty")
            }
            XCTAssertEqual(AppChrome.string(key, language: .en), AppChrome.string(key, language: .en),
                           "appChrome.\(key.rawValue): lookups are deterministic")
        }
    }

    static let __phiguardCheckSet = CheckSet(
        suite: "PHIGuardianChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testWalkRidesTheSameCorePipelineByteForByte") { $0.testWalkRidesTheSameCorePipelineByteForByte() },
            .init(name: "testCandidatesCarryStableOffsetIDsInDocumentOrder") { $0.testCandidatesCarryStableOffsetIDsInDocumentOrder() },
            .init(name: "testRejectionRestoresTheOriginalBytesEverywhere") { try $0.testRejectionRestoresTheOriginalBytesEverywhere() },
            .init(name: "testEveryDecisionRecordsCandidateIDActionAndWhen") { try $0.testEveryDecisionRecordsCandidateIDActionAndWhen() },
            .init(name: "testSurrogateEditsReSealDeterministically") { try $0.testSurrogateEditsReSealDeterministically() },
            .init(name: "testSurrogateEditRefusesPinnedUnknownAndEmpty") { try $0.testSurrogateEditRefusesPinnedUnknownAndEmpty() },
            .init(name: "testReplayReproducesArtifactsAndRevalidatesRefusals") { try $0.testReplayReproducesArtifactsAndRevalidatesRefusals() },
            .init(name: "testSegmentsJoinToBeforeAndAfterAndMarkCandidates") { try $0.testSegmentsJoinToBeforeAndAfterAndMarkCandidates() },
            .init(name: "testGuardianIsLocalOnlyWithNoParallelScrubLogic") { try $0.testGuardianIsLocalOnlyWithNoParallelScrubLogic() },
            .init(name: "testSurfacesAreWiredAndChromeCarriesBothLanguages") { try $0.testSurfacesAreWiredAndChromeCarriesBothLanguages() },
        ])
}

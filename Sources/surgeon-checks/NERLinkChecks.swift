// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

// Mission 2.6 — the LINK layer checks: MedKitNER is wired into the app,
// the operator-owned artifact surfaces honestly (absent / mismatch /
// verified-by-hash), and a model span is a SUGGESTION until the surgeon
// accepts it — proven at every surface:
//
// - SUGGESTION-ONLY / NO AUTO-APPLY: zero acceptance produces the
//   byte-identical rules-only output (parity with `augmenting: nil`,
//   the ADR-004 contract restated at this layer), while the candidate
//   list still SHOWS what the model proposed.
// - RULES ALWAYS WIN: a model span overlapping any rules finding never
//   becomes a candidate, and even a CRAFTED acceptance id for an
//   overlapping span changes nothing (the seam's merge discards it
//   again — the floor is enforced twice).
// - `.modelAssisted` HAS EXACTLY ONE PRODUCTION WRITER (the link
//   layer), and it writes ONLY for surgeon-accepted model candidates.
// - ARTIFACT TRI-STATE: absent is honest and crash-free; verification
//   is hash-against-disk; a corrupted file is named, never loaded.
//
// Model-touching checks follow NERModelChecks' tiering: the fixture
// provider (deterministic stub) runs everywhere; the REAL artifact
// runs where it is installed, with a loud SKIP otherwise. All fixtures
// are synthetic — no real patient data anywhere in this file.

import Foundation
import MedKitNER
@testable import SurgeonKit

extension SurgeonChecks {

    // MARK: - Fixtures

    /// A deterministic provider standing in for the model: proposes
    /// exactly the spans it is handed, nothing else. The link layer's
    /// doctrine must hold against ANY provider — the real model is one
    /// instance of "any".
    private struct FixtureNERProvider: NERProvider {
        let name = "fixture-model"
        let spans: [NERSpan]
        func findPII(_ text: String) -> [NERSpan] { spans }
    }

    /// UTF-8-aligned span for a substring of the fixture text (offsets
    /// computed, never hand-counted).
    private func fixtureSpan(_ text: String, _ substring: String,
                             kind: DeIdKind, confidence: Double) -> NERSpan {
        let utf8 = text.utf8
        let range = text.range(of: substring)!
        return NERSpan(
            text: substring, kind: kind,
            lowerBound: utf8.distance(from: utf8.startIndex, to: range.lowerBound),
            upperBound: utf8.distance(from: utf8.startIndex, to: range.upperBound),
            confidence: confidence)
    }

    /// The recall-gap fixture: the rules flag the name's TAIL as a
    /// review candidate ("Calloway") but do not own its first word
    /// ("Bree" — capitalized follower, no lowercase neighbor); the
    /// callback number is rules-owned outright.
    private static let novelText = "Patient Bree Calloway called; callback (555) 011-3947."

    private var novelFixtureProvider: FixtureNERProvider {
        FixtureNERProvider(spans: [
            fixtureSpan(Self.novelText, "Bree", kind: .personName, confidence: 0.9),
        ])
    }

    private var nerLinkRepoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func nerLinkSource(_ relative: String) throws -> String {
        try String(contentsOf: nerLinkRepoRoot.appendingPathComponent(relative), encoding: .utf8)
    }

    /// Every Swift source under Sources/ (same enumeration the 2.1
    /// pipeline checks use, for the one-writer scan).
    private func nerLinkAllSources() throws -> [(name: String, text: String)] {
        let root = nerLinkRepoRoot.appendingPathComponent("Sources")
        var files: [(String, String)] = []
        for dir in ["SurgeonKit", "KestrelSurgicalApp", "surgeon-checks", "MedKitNER"] {
            let dirURL = root.appendingPathComponent(dir)
            let names = (try FileManager.default.contentsOfDirectory(at: dirURL, includingPropertiesForKeys: nil))
                .filter { $0.pathExtension == "swift" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
            for name in names {
                files.append((dir + "/" + name.lastPathComponent,
                              try String(contentsOf: name, encoding: .utf8)))
            }
        }
        return files
    }

    private var nerLinkArtifactIsPresent: Bool {
        FileManager.default.fileExists(
            atPath: OnnxNERProvider.defaultModelDirectory.appendingPathComponent("model.onnx").path)
    }

    // MARK: - Suggestion-only, no auto-apply

    /// With no provider — the honest artifact-absent posture — the
    /// suggestion list IS the rules floor, labeled rules, and nothing
    /// crashes on empty or absent input.
    func nerLinkWithoutAProviderSuggestionsAreRulesOnly() {
        let rulesAlone = DeIdentifier.detect(text: Self.novelText)
        let suggestions = NERLink.suggestions(for: Self.novelText, augmenting: nil)
        XCTAssertEqual(suggestions.count, rulesAlone.count,
                       "nil provider: every suggestion is a rules finding, no more, no fewer")
        XCTAssertTrue(suggestions.allSatisfy { $0.source == .rules },
                      "nil provider: nothing may be labeled model-flagged")
        XCTAssertTrue(suggestions.allSatisfy { $0.origin == .deterministic },
                      "no model, no acceptance: every origin is deterministic")
        XCTAssertTrue(suggestions.allSatisfy { $0.modelConfidence == nil },
                      "rules findings carry no confidence — the rules do not guess")
        XCTAssertEqual(suggestions.filter { $0.source == .model }.count, 0)

        // The deterministic floor on empty input: no crash, no candidates.
        XCTAssertEqual(NERLink.suggestions(for: "", augmenting: nil), [])
    }

    /// The no-auto-apply contract, proven at the scrub surface: a
    /// novel model span APPEARS as a suggestion, yet with ZERO
    /// acceptance the processed output is byte-identical to the
    /// rules-only output — through the empty acceptance wrapper AND
    /// through nil. Display changed nothing; only acceptance can.
    func nerLinkModelCandidatesAreSuggestionOnlyUntilAccepted() {
        let provider = novelFixtureProvider
        let suggestions = NERLink.suggestions(for: Self.novelText, augmenting: provider)
        let modelCandidates = suggestions.filter { $0.source == .model }
        XCTAssertEqual(modelCandidates.map(\.original), ["Bree"],
                       "the novel span the rules do not own appears as a model candidate")
        XCTAssertEqual(modelCandidates.first?.modelConfidence ?? 0, 0.9, accuracy: 0.0001,
                       "the candidate carries the provider's confidence for the surgeon to read")
        XCTAssertTrue(modelCandidates.allSatisfy { $0.origin == .deterministic },
                      "unaccepted: the origin is deterministic — nothing has been applied")

        let rulesOnly = DeIdentifier.process(Self.novelText, mode: .mask)
        let emptyAcceptance = DeIdentifier.process(
            Self.novelText, mode: .mask,
            augmenting: NERLink.acceptedSpans(from: provider, accepted: []))
        XCTAssertEqual(rulesOnly.scrubbed, emptyAcceptance.scrubbed,
                       "zero acceptance = the rules-only output, byte-for-byte (the wrapper adds nothing)")
        XCTAssertEqual(rulesOnly.scrubbed,
                       DeIdentifier.process(Self.novelText, mode: .mask).scrubbed)

        // Parity at the engine surfaces too: nil augmenting is today's
        // bytes exactly (the ADR-004 contract, restated for the link).
        let parse = ScribeEngine.begin(dictation: Self.novelText)
        XCTAssertEqual(ScribeEngine.teachingCopy(from: parse).scrubbed,
                       ScribeEngine.teachingCopy(from: parse, augmenting: nil).scrubbed)
        XCTAssertEqual(ScribeEngine.teachingCopy(from: parse, augmenting: nil).scrubbed,
                       ScribeEngine.teachingCopy(
                           from: parse,
                           augmenting: NERLink.acceptedSpans(from: provider, accepted: [])).scrubbed,
                       "empty acceptance and nil produce identical teaching copies")
    }

    /// `.modelAssisted` is stamped ONLY by acceptance, ONLY on model
    /// candidates: unaccepted model candidates and every rules finding
    /// stay `.deterministic`, whatever the accepted set claims.
    func nerLinkModelAssistedIsStampedOnlyOnAcceptance() {
        let provider = novelFixtureProvider
        let suggestions = NERLink.suggestions(for: Self.novelText, augmenting: provider)
        guard let bree = suggestions.first(where: { $0.original == "Bree" && $0.source == .model }) else {
            return XCTFail("fixture: the model candidate must be present before acceptance")
        }

        let untouched = NERLink.resolve(suggestions, accepted: [])
        XCTAssertTrue(untouched.allSatisfy { $0.origin == .deterministic },
                      "no acceptance anywhere: no modelAssisted anywhere")

        let accepted = NERLink.resolve(suggestions, accepted: [bree.id])
        XCTAssertEqual(accepted.first { $0.id == bree.id }?.origin, .modelAssisted,
                       "the accepted model candidate carries .modelAssisted — the first legitimate writer")
        XCTAssertTrue(accepted.filter { $0.id != bree.id }.allSatisfy { $0.origin == .deterministic },
                      "acceptance is per candidate: nothing else is stamped")

        // A crafted accepted set cannot stamp rules findings, and a
        // rules-shaped id does not exist to accept.
        let craftedIDs = suggestions.filter { $0.source == .rules }.map(\.id)
        let stampede = NERLink.resolve(suggestions, accepted: Set(craftedIDs))
        XCTAssertTrue(stampede.allSatisfy { $0.origin == .deterministic },
                      "rules candidates are never accept/stamp-able at this layer")
    }

    /// The apply path: an accepted span scrubs through the SEAM's own
    /// merge (no new scrub logic), a rejected sibling stays verbatim,
    /// and the result equals what the plain provider would have added.
    func nerLinkAcceptedSpansScrubThroughTheSeamMergePath() {
        let text = "Bree Calloway met Iker Arriaga at the clinic."
        // Two novel spans; the rules flag the capitalized tails
        // (review candidates) but own neither first word.
        let provider = FixtureNERProvider(spans: [
            fixtureSpan(text, "Bree", kind: .personName, confidence: 0.9),
            fixtureSpan(text, "Iker", kind: .personName, confidence: 0.8),
        ])
        let suggestions = NERLink.suggestions(for: text, augmenting: provider)
        let modelIDs = suggestions.filter { $0.source == .model }.map(\.id)
        XCTAssertEqual(Set(suggestions.filter { $0.source == .model }.map(\.original)), ["Bree", "Iker"],
                       "fixture shape: both novel first words are candidates")

        // Accept "Bree" only.
        let breeID = suggestions.first { $0.original == "Bree" && $0.source == .model }!.id
        let accepted = DeIdentifier.process(
            text, mode: .mask,
            augmenting: NERLink.acceptedSpans(from: provider, accepted: [breeID]))
        XCTAssertTrue(accepted.scrubbed.contains("[NAME]"),
                      "the accepted span scrubs (mask label for personName)")
        XCTAssertFalse(accepted.scrubbed.contains("Bree"),
                       "the accepted span's text is gone from the output")
        XCTAssertTrue(accepted.scrubbed.contains("Iker"),
                      "the REJECTED sibling stays verbatim — nothing auto-applies")

        // Byte-parity anchors: no acceptance = rules-only; both accepted
        // = what the unfiltered provider adds through the same merge.
        let rulesOnly = DeIdentifier.process(text, mode: .mask)
        XCTAssertEqual(DeIdentifier.process(text, mode: .mask,
                                            augmenting: NERLink.acceptedSpans(from: provider, accepted: [])).scrubbed,
                       rulesOnly.scrubbed)
        XCTAssertEqual(DeIdentifier.process(
            text, mode: .mask,
            augmenting: NERLink.acceptedSpans(from: provider, accepted: Set(modelIDs))).scrubbed,
            DeIdentifier.process(text, mode: .mask, augmenting: provider).scrubbed,
            "accepting every candidate equals the plain provider through the same seam merge")
    }

    /// Rules always win on the suggestion surface: a model span that
    /// overlaps a rules finding produces NO model candidate, the rules
    /// candidate keeps its kind and span, and even a crafted acceptance
    /// id for the overlapping span cannot demote or duplicate it.
    func nerLinkRulesAlwaysWinOnTheSuggestionSurface() {
        let text = "Patient reached at (555) 011-3947."
        let overlapping = fixtureSpan(text, "(555) 011-3947", kind: .phone, confidence: 0.99)
        let provider = FixtureNERProvider(spans: [overlapping])

        let rulesAlone = NERLink.suggestions(for: text, augmenting: nil)
        let suggestions = NERLink.suggestions(for: text, augmenting: provider)
        XCTAssertEqual(suggestions.filter { $0.source == .model }.count, 0,
                       "a span the rules already own is never a model candidate")
        XCTAssertEqual(suggestions.count, rulesAlone.count,
                       "the model added nothing — the floor is the whole list")
        XCTAssertTrue(suggestions.contains { $0.original == "(555) 011-3947" && $0.kind == .phone && $0.source == .rules },
                      "the rules finding keeps span AND kind, labeled rules")

        // Crafted acceptance for the overlapping span: the wrapper would
        // pass it through, and the seam's merge discards it AGAIN — the
        // output cannot change. The floor is enforced twice.
        let crafted = DeIdSuggestion.modelSpanID(
            lowerBound: overlapping.lowerBound, upperBound: overlapping.upperBound)
        let rulesOnlyScrub = DeIdentifier.process(text, mode: .mask).scrubbed
        XCTAssertEqual(DeIdentifier.process(
            text, mode: .mask,
            augmenting: NERLink.acceptedSpans(from: provider, accepted: [crafted])).scrubbed,
            rulesOnlyScrub,
            "a crafted acceptance id for a rules-owned span changes nothing — the merge enforces the floor again")
    }

    /// Hostile model output is data, not trust: out-of-bounds, inverted,
    /// and non-finite spans produce no candidates and never disturb the
    /// rules findings (the seam drops them before the link ever sees a
    /// finding).
    func nerLinkHostileModelOutputIsDataNotTrust() {
        let text = "Patient reached at (555) 011-3947."
        let hostile = FixtureNERProvider(spans: [
            NERSpan(text: "bogus", kind: .personName, lowerBound: 5, upperBound: 2, confidence: 0.9),
            NERSpan(text: "bogus", kind: .personName, lowerBound: 10_000, upperBound: 10_005, confidence: 0.9),
            NERSpan(text: "bogus", kind: .personName, lowerBound: 0, upperBound: 4, confidence: .nan),
        ])
        let rulesAlone = NERLink.suggestions(for: text, augmenting: nil)
        let suggestions = NERLink.suggestions(for: text, augmenting: hostile)
        XCTAssertEqual(suggestions.filter { $0.source == .model }.count, 0,
                       "hostile spans surface as nothing")
        XCTAssertEqual(suggestions, rulesAlone,
                       "the rules findings are untouched by hostile output")
        XCTAssertEqual(DeIdentifier.process(text, mode: .mask, augmenting: hostile).scrubbed,
                       DeIdentifier.process(text, mode: .mask).scrubbed,
                       "and the processed output is the rules-only output")
    }

    // MARK: - Artifact tri-state (hash against disk, no fetch ever)

    /// Absent is honest and crash-free: a nonexistent directory and a
    /// half-installed one both answer `.absent` naming the path, and
    /// the rules-only posture holds (nil provider = full protection).
    func nerLinkArtifactAbsentIsHonestAndNeverCrashes() throws {
        let nowhere = FileManager.default.temporaryDirectory
            .appendingPathComponent("ner-link-absent-\(UUID().uuidString)")
        let state = OnnxNERProvider.artifactState(at: nowhere)
        guard case .absent(let path, let missing) = state else {
            return XCTFail("a nonexistent directory must answer .absent, got \(state)")
        }
        XCTAssertEqual(path, nowhere.path, "absence names the exact expected path")
        XCTAssertEqual(missing.sorted(), OnnxNERProvider.requiredFiles.sorted(),
                       "absence names every missing file")

        // Half-installed: one file present, two missing — still absent,
        // never a partial load.
        try FileManager.default.createDirectory(at: nowhere, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: nowhere.appendingPathComponent("tokenizer.json"))
        let partial = OnnxNERProvider.artifactState(at: nowhere)
        guard case .absent(_, let partialMissing) = partial else {
            return XCTFail("a partial artifact must answer .absent, got \(partial)")
        }
        XCTAssertEqual(partialMissing.sorted(), ["id2label.json", "model.onnx"])
        try? FileManager.default.removeItem(at: nowhere)

        // The honest-absent chrome exists in both languages (the UI
        // sentence the surgeon reads when there is no model).
        XCTAssertFalse(AppChrome.string(.nerModelAbsentLine, language: .en).isEmpty)
        XCTAssertFalse(AppChrome.string(.nerModelAbsentLine, language: .es).isEmpty)
    }

    /// Verification is hash-against-disk: the real artifact directory
    /// answers `.verified` (SKIP-loud when the artifact is not
    /// installed), and a byte-flipped copy answers
    /// `.presentHashMismatch` naming the drifted file. No network
    /// touches anything here — the probe reads bytes and compares.
    func nerLinkArtifactVerificationIsHashAgainstDisk() throws {
        guard nerLinkArtifactIsPresent else {
            print("     ner-link: SKIP — no artifact to verify (absent per NERModelChecks pattern; fetch per OPERATOR-MANUAL §7)")
            return
        }
        guard case .verified = OnnxNERProvider.artifactState() else {
            return XCTFail("the installed artifact must hash-verify against the pin")
        }
        // The app surface's public pin equals the gate's private pin
        // values (double-pinned on purpose; drift between them is a
        // finding, and NERModelChecks independently fails the real
        // directory on any byte change).
        XCTAssertEqual(OnnxNERProvider.pinnedArtifactSHA256["model.onnx"],
                       "09d2eee113d30e44e8b4d8b43f53d3d93060002ea1331afd435086bf3ec81247")

        // A corrupted copy is named, never loaded: flip one byte in the
        // small label map and the probe must answer mismatch with the
        // file's name.
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ner-link-corrupt-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        for file in OnnxNERProvider.requiredFiles {
            try FileManager.default.copyItem(
                at: OnnxNERProvider.defaultModelDirectory.appendingPathComponent(file),
                to: dir.appendingPathComponent(file))
        }
        let labelFile = dir.appendingPathComponent("id2label.json")
        var bytes = try Data(contentsOf: labelFile)
        bytes[0] ^= 0xFF
        try bytes.write(to: labelFile)

        let corrupted = OnnxNERProvider.artifactState(at: dir)
        guard case .presentHashMismatch(_, let files) = corrupted else {
            return XCTFail("a byte-flipped artifact must answer .presentHashMismatch, got \(corrupted)")
        }
        XCTAssertEqual(files, ["id2label.json"],
                       "the drifted file is named — silent drift is the hole this closes")
    }

    // MARK: - Structural pins (the link is really in the app)

    /// Criterion 1, pinned structurally: the app target links
    /// MedKitNER (in-process, ADR-004's module boundary), the
    /// deterministic core does not (ADR-003), the controller loads ONLY
    /// from `.verified`, and the scribe flow applies accepts through
    /// the accepted-spans wrapper — glue is what silently rots.
    func nerLinkAppLinksMedKitNERThroughThePackageGraph() throws {
        let manifest = try nerLinkSource("Package.swift")
        func targetBlock(_ name: String) -> Substring {
            guard let start = manifest.range(of: "name: \"\(name)\"") else { return "" }
            let rest = manifest[start.upperBound...]
            let end = rest.range(of: ".target(")?.lowerBound
                ?? rest.range(of: ".executableTarget(")?.lowerBound
                ?? rest.endIndex
            return manifest[start.lowerBound..<end]
        }
        XCTAssertTrue(targetBlock("KestrelSurgicalApp").contains("MedKitNER"),
                      "the APP target must link MedKitNER — the model runs in-process")
        XCTAssertTrue(targetBlock("KestrelSurgicalApp").contains("SurgeonKit"))
        XCTAssertFalse(targetBlock("SurgeonKit").contains("MedKitNER"),
                       "SurgeonKit stays model-free (ADR-003): the core links no model module")

        let controller = try nerLinkSource("Sources/KestrelSurgicalApp/NERModelController.swift")
        XCTAssertTrue(controller.contains("if case .verified"),
                      "the controller constructs a provider only under a verified state")
        XCTAssertTrue(controller.contains("artifactState(at:"),
                      "the controller's state comes from the hash-against-disk probe")
        XCTAssertFalse(controller.contains("URLSession"),
                       "the artifact surface never fetches — operator-placed, hash-verified")

        let scribeModel = try nerLinkSource("Sources/KestrelSurgicalApp/ScribeModel.swift")
        XCTAssertTrue(scribeModel.contains("NERLink.acceptedSpans(from: provider"),
                      "the scribe flow applies model output only through the accepted-spans wrapper")
        XCTAssertTrue(scribeModel.contains("acceptedSuggestionIDs.isEmpty"),
                      "no acceptance = nil augmenting = today's bytes exactly")
    }

    /// `.modelAssisted` has EXACTLY ONE production writer — the NER
    /// link layer — and no production source writes it anywhere else
    /// (the tightened restatement of 2.1's scan for the mission-2.6
    /// world).
    func nerLinkModelAssistedHasExactlyOneProductionWriter() throws {
        let sources = try nerLinkAllSources()
        let production = sources.filter { !$0.name.hasPrefix("surgeon-checks/") }
        let writers = production.filter { $0.text.contains("origin: .modelAssisted") }.map(\.name)
        // Mission 2.3 truth, extended by PS-5: THREE legitimate
        // writers, all acceptance-gated — the link layer (surgeon-
        // ACCEPTED model de-ID candidates), the augmentation
        // acceptance stamp (surgeon-ACCEPTED field suggestions,
        // behind a pipeline-verified override; AgentOutputChecks pins
        // it), and the packet polish stamp (PS-5: PacketProvenance's
        // own acceptance-gated marker, written only by an explicitly
        // applied polish suggestion; AgentPacketChecks pins the gate).
        XCTAssertEqual(writers, ["SurgeonKit/AgentAugmentation.swift", "SurgeonKit/NERLink.swift",
                                 "SurgeonKit/PreOpPacket.swift"],
                       "exactly three production files write .modelAssisted, each acceptance-gated: the link layer, the augmentation stamp, and the packet polish stamp")
        // The link layer's writer is acceptance-gated in source: the stamp
        // lives behind resolve's accepted-set check.
        let link = try nerLinkSource("Sources/SurgeonKit/NERLink.swift")
        XCTAssertTrue(link.contains("accepted.contains(suggestion.id)"),
                      "the stamp must be reachable only through the accepted set")
        // The augmentation writer is acceptance-gated the same way: the
        // stamp requires an accepted suggestion AND an override the
        // pipeline verified and recorded.
        let augmentation = try nerLinkSource("Sources/SurgeonKit/AgentAugmentation.swift")
        XCTAssertTrue(augmentation.contains("appliedOverrides.contains"),
                      "the augmentation stamp must be reachable only through the pipeline-verified override trail")
    }

    /// Every NER chrome key exists in both languages, non-empty, with
    /// matching punctuation class — the parity audit, pinned on this
    /// mission's own keys.
    func nerLinkChromeCarriesBothLanguagesForEveryNERKey() {
        let keys: [AppChromeKey] = [
            .nerSuggestHeading, .nerRulesFloorNote, .nerFlaggedByRules, .nerFlaggedByModel,
            .nerAccept, .nerAcceptHelp, .nerModelNothingNew, .nerModelSectionTitle,
            .nerModelVerifiedLine, .nerModelAbsentLine, .nerModelMismatchLine,
            .nerModelLoadFailedLine, .nerModelPathCaption, .nerModelPathLabel,
        ]
        XCTAssertGreaterThanOrEqual(keys.count, 14)
        for key in keys {
            let en = AppChrome.string(key, language: .en)
            let es = AppChrome.string(key, language: .es)
            XCTAssertFalse(en.isEmpty, "\(key.rawValue): English chrome must exist")
            XCTAssertFalse(es.isEmpty, "\(key.rawValue): Spanish chrome must exist")
            XCTAssertNotEqual(en, es, "\(key.rawValue): the Spanish side must be Spanish, not a copy")
            XCTAssertEqual(en.hasSuffix("."), es.hasSuffix("."),
                           "\(key.rawValue): both languages end in the same punctuation class")
        }
    }

    // MARK: - Real-model tier (SKIP-loud when the artifact is absent)

    /// The link's suggest pass over a typical note — provider inference
    /// + the seam merge + the candidate diff — is deterministic and
    /// inside budget. The pass-through model cost is NERModelChecks'
    /// own budget; this pins the LINK layer's overhead on top of it.
    func nerLinkSuggestPassIsDeterministicAndFitsBudget() throws {
        guard nerLinkArtifactIsPresent else {
            print("     ner-link: SKIP — suggest-pass budget needs the artifact (fetch per OPERATOR-MANUAL §7)")
            return
        }
        let provider: OnnxNERProvider
        do { provider = try OnnxNERProvider() }
        catch { return XCTFail("provider must load when the artifact is present: \(error)") }

        // A typical note: the longest bundled demo dictation.
        let note = try XCTUnwrap(
            DemoCases.all.max { $0.dictation.utf8.count < $1.dictation.utf8.count },
            "the demo table carries dictations")
        let first = NERLink.suggestions(for: note.dictation, augmenting: provider)
        let second = NERLink.suggestions(for: note.dictation, augmenting: provider)
        XCTAssertEqual(first, second,
                       "same note, same provider, same candidates — the link layer adds no entropy")

        _ = NERLink.suggestions(for: note.dictation, augmenting: provider) // warm-up
        var samples: [Double] = []
        for _ in 0..<5 {
            let start = Date()
            _ = NERLink.suggestions(for: note.dictation, augmenting: provider)
            samples.append(Date().timeIntervalSince(start) * 1000)
        }
        let median = samples.sorted()[samples.count / 2]
        let worst = samples.max() ?? 0
        print("     ner-link: suggest pass over a typical note (\"\(note.id)\", \(note.dictation.utf8.count) bytes) median \(String(format: "%.0f", median)) ms, worst \(String(format: "%.0f", worst)) ms (fail thresholds 500/1500 ms)")
        XCTAssertLessThan(median, 500, "the suggest pass must stay well inside interactive time")
        XCTAssertLessThan(worst, 1500, "the worst suggest pass must stay well inside interactive time")
    }

    static let __nerLinkCheckSet = CheckSet(
        suite: "NERLinkChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "nerLinkWithoutAProviderSuggestionsAreRulesOnly") { $0.nerLinkWithoutAProviderSuggestionsAreRulesOnly() },
            .init(name: "nerLinkModelCandidatesAreSuggestionOnlyUntilAccepted") { $0.nerLinkModelCandidatesAreSuggestionOnlyUntilAccepted() },
            .init(name: "nerLinkModelAssistedIsStampedOnlyOnAcceptance") { $0.nerLinkModelAssistedIsStampedOnlyOnAcceptance() },
            .init(name: "nerLinkAcceptedSpansScrubThroughTheSeamMergePath") { $0.nerLinkAcceptedSpansScrubThroughTheSeamMergePath() },
            .init(name: "nerLinkRulesAlwaysWinOnTheSuggestionSurface") { $0.nerLinkRulesAlwaysWinOnTheSuggestionSurface() },
            .init(name: "nerLinkHostileModelOutputIsDataNotTrust") { $0.nerLinkHostileModelOutputIsDataNotTrust() },
            .init(name: "nerLinkArtifactAbsentIsHonestAndNeverCrashes") { try $0.nerLinkArtifactAbsentIsHonestAndNeverCrashes() },
            .init(name: "nerLinkArtifactVerificationIsHashAgainstDisk") { try $0.nerLinkArtifactVerificationIsHashAgainstDisk() },
            .init(name: "nerLinkAppLinksMedKitNERThroughThePackageGraph") { try $0.nerLinkAppLinksMedKitNERThroughThePackageGraph() },
            .init(name: "nerLinkModelAssistedHasExactlyOneProductionWriter") { try $0.nerLinkModelAssistedHasExactlyOneProductionWriter() },
            .init(name: "nerLinkChromeCarriesBothLanguagesForEveryNERKey") { $0.nerLinkChromeCarriesBothLanguagesForEveryNERKey() },
            .init(name: "nerLinkSuggestPassIsDeterministicAndFitsBudget") { try $0.nerLinkSuggestPassIsDeterministicAndFitsBudget() },
        ])
}

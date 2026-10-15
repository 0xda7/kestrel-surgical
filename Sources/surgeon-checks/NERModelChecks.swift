// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

// NER v1 checks (ADR-004, docs/inference-plan.md §3): the ONNX
// token-classification provider runs behind the NERProvider seam, the rules
// stay the deterministic floor, and the artifact is operator-owned and
// hash-pinned. Two tiers, both honest about what ran:
//
// - ALWAYS RUN (no artifact needed): the tokenizer pipeline (WordPiece,
//   Bert normalization, byte-exact offsets, windowing) and the OpenMed
//   label→DeIdKind mapping (fail-closed to review candidates).
// - ARTIFACT-GATED (need ~/KimiK3_Nvidia/models/... fetched per
//   OPERATOR-MANUAL §7): session load, determinism, novel-span recall
//   behind the seam, the G2 floor comparison, and inference budgets. When
//   the artifact is absent each of these prints an explicit SKIP note and
//   passes — CI has no model — but presence with the WRONG hash FAILS
//   (silent artifact drift is the hole this closes), and on the operator's
//   machine, where the artifact exists, every one of them runs for real.
//
// All fixtures are synthetic (the G2 corpus value tables and the invented
// names below); nothing here resembles a real patient.

import CryptoKit
import Foundation
import MedKitNER
@testable import SurgeonKit

extension SurgeonChecks {

    // MARK: - Artifact state

    /// The pinned artifact fingerprint (SHA-256 per file). Recorded
    /// 2026-10-15 from the OpenMed onnx-android export
    /// (OpenMed-PII-LiteClinical-Small-66M-v1, fp32). A present artifact
    /// with any other hash is drift and fails the gate; an absent artifact
    /// degrades loudly.
    private static let pinnedArtifactHashes: [String: String] = [
        "model.onnx": "09d2eee113d30e44e8b4d8b43f53d3d93060002ea1331afd435086bf3ec81247",
        "tokenizer.json": "cb374d6bc042c22455946f4e09a89d29882a199fdaf8fb25be00dc8b8857a448",
        "id2label.json": "40f57c6fa3d84775c7d3cd58d6ef3c4736250261f08572cbbaef1290b577c898",
    ]

    /// absent → run the always-run tier only; present → everything.
    private static var artifactIsPresent: Bool {
        FileManager.default.fileExists(
            atPath: OnnxNERProvider.defaultModelDirectory.appendingPathComponent("model.onnx").path)
    }

    private static func sha256(fileAt url: URL) -> String {
        let digest = (try? Data(contentsOf: url)).map { SHA256.hash(data: $0) }
        return digest.map { $0.map { String(format: "%02x", $0) }.joined() } ?? ""
    }

    private func loadProviderIfArtifactPresent() -> OnnxNERProvider? {
        guard Self.artifactIsPresent else {
            print("     ner-model: SKIP — artifact absent at \(OnnxNERProvider.defaultModelDirectory.path) (fetch per OPERATOR-MANUAL §7)")
            return nil
        }
        do { return try OnnxNERProvider() }
        catch {
            XCTFail("the ONNX NER provider must load when the artifact is present: \(error)")
            return nil
        }
    }

    // MARK: - Checks (always run: tokenizer)

    /// A fixed mini-vocab exercising the same pipeline the real artifact's
    /// tokenizer.json drives. Ids are invented; the strings are what matter.
    private static let miniVocab: [String: Int] = [
        "[PAD]": 0, "[UNK]": 1, "[CLS]": 2, "[SEP]": 3,
        "dr": 4, ".": 5, "ada": 6, "sinclair": 7, "##s": 8, ",": 9,
        "phone": 10, "(": 11, ")": 12, "448": 13, "##8": 14, "##21": 15,
        "un": 16, "##afford": 17, "##able": 18, "patient": 19,
        "in": 24, "##igo": 25, "vargas": 22, "tolerated": 23,
    ]

    private static func miniTokenizer() -> BertWordPieceTokenizer {
        BertWordPieceTokenizer(vocab: Self.miniVocab)
    }

    func nerTokenizerProducesWordPiecesWithExactOffsets() throws {
        let tokenizer = Self.miniTokenizer()
        let text = "Dr. Ada Sinclairs, phone 44821."
        let windows = tokenizer.encode(text)
        XCTAssertEqual(windows.count, 1)
        let tokens = try XCTUnwrap(windows.first)
        // [CLS] dr . ada sinclair ##s , phone 448 ##21 . [SEP]
        XCTAssertEqual(tokens.map(\.id), [2, 4, 5, 6, 7, 8, 9, 10, 13, 15, 5, 3])
        XCTAssertEqual(tokens.first?.isSpecial, true, "window opens with [CLS]")
        XCTAssertEqual(tokens.last?.isSpecial, true, "window closes with [SEP]")
        // Offsets: every content token's range slices back to its ORIGINAL
        // substring (##s covers only the 's' it came from).
        // Slices come from the ORIGINAL text (cased, multibyte intact) —
        // normalization only drives vocab matching, never the offsets.
        let expected = ["Dr", ".", "Ada", "Sinclair", "s", ",", "phone", "448", "21", "."]
        var sliced: [String] = []
        for token in tokens where !token.isSpecial {
            let range = try XCTUnwrap(token.range, "content tokens carry ranges")
            sliced.append(String(text[range]))
        }
        XCTAssertEqual(sliced, expected)
        // The union of token ranges reconstructs the non-whitespace text.
        XCTAssertEqual(sliced.joined(), "Dr.AdaSinclairs,phone44821.")
    }

    func nerTokenizerLowercasesStripsAccentsAndKeepsMultibyteOffsets() throws {
        let tokenizer = Self.miniTokenizer()
        // Í → i, ñ → n (lowercase, then NFD + Mn strip): "Íñigo" normalizes
        // to "inigo" → tokens "in ##igo". The token ranges must cover the
        // ORIGINAL multibyte scalars — "in" spans Í (2 UTF-8 bytes) and ñ
        // (2), "##igo" the plain tail — never the normalized string.
        let text = "Íñigo vargas"
        let tokens = try XCTUnwrap(tokenizer.encode(text).first).filter { !$0.isSpecial }
        XCTAssertEqual(tokens.count, 3, "fixture shape: in ##igo vargas, got ids \(tokens.map(\.id))")
        XCTAssertEqual(tokens.map(\.id), [24, 25, 22])
        guard tokens.count == 3 else { return }
        let utf8 = text.utf8
        func offset(_ range: Range<String.Index>, _ bound: (Range<String.Index>) -> String.Index) -> Int {
            utf8.distance(from: utf8.startIndex, to: bound(range))
        }
        let inToken = try XCTUnwrap(tokens[0].range)
        XCTAssertEqual(text[inToken], "Íñ",
                       "the 'in' piece maps back onto the two multibyte scalars it came from")
        XCTAssertEqual(offset(inToken) { $0.lowerBound }, 0)
        XCTAssertEqual(offset(inToken) { $0.upperBound }, 4, "Í (2 bytes) + ñ (2)")
        let igo = try XCTUnwrap(tokens[1].range)
        XCTAssertEqual(text[igo], "igo")
        XCTAssertEqual(offset(igo) { $0.lowerBound }, 4)
        let vargas = try XCTUnwrap(tokens[2].range)
        XCTAssertEqual(text[vargas], "vargas")
        XCTAssertEqual(offset(vargas) { $0.lowerBound }, 8)
    }

    func nerTokenizerRejectsUnsupportedConfigurations() {
        // Refuse rather than guess: a tokenizer.json that is not the exact
        // Bert/WordPiece pipeline this implementation reproduces throws.
        let cases: [[String: Any]] = [
            ["model": ["type": "BPE", "vocab": ["a": 0]]],
            ["model": ["type": "WordPiece", "vocab": ["[UNK]": 1, "[CLS]": 2, "[SEP]": 3]],
             "normalizer": ["type": "NFC"],
             "pre_tokenizer": ["type": "BertPreTokenizer"]],
            ["model": ["type": "WordPiece", "vocab": ["[UNK]": 1, "[CLS]": 2, "[SEP]": 3]],
             "normalizer": ["type": "BertNormalizer", "clean_text": true,
                            "handle_chinese_chars": true, "lowercase": false],
             "pre_tokenizer": ["type": "BertPreTokenizer"]],
        ]
        for object in cases {
            XCTAssertThrowsError(try BertWordPieceTokenizer(object: object),
                                 "unsupported configuration must refuse: \(object)")
        }
    }

    func nerTokenizerWindowsLongTextWithoutLoss() {
        // A long input is encoded as consecutive disjoint windows whose
        // concatenated content is the complete token sequence.
        let tokenizer = Self.miniTokenizer()
        let word = "patient " // → one token per repetition
        let text = String(repeating: word, count: 700)
        let windows = tokenizer.encode(text)
        XCTAssertEqual(windows.count, 2, "700 tokens split at 510 content per window")
        XCTAssertEqual(windows[0].count, 512)
        XCTAssertEqual(windows[0].filter { !$0.isSpecial }.count, 510)
        XCTAssertEqual(windows[1].filter { !$0.isSpecial }.count, 190)
        XCTAssertTrue(windows.allSatisfy { $0.first?.id == 2 && $0.last?.id == 3 })
        // Offsets stay in text order across the window boundary.
        let lastOfFirst = windows[0].filter { !$0.isSpecial }.last?.range
        let firstOfSecond = windows[1].filter { !$0.isSpecial }.first?.range
        XCTAssertLessThan(lastOfFirst!.upperBound, firstOfSecond!.lowerBound)
    }

    // MARK: - Checks (always run: label mapping)

    func nerLabelMappingIsTotalAndFailsClosed() {
        // Every mapped OpenMed entity lands on the rules vocabulary's
        // equivalent class…
        XCTAssertEqual(OnnxNERProvider.deIDKind(forOpenMedLabel: "first_name"), .personName)
        XCTAssertEqual(OnnxNERProvider.deIDKind(forOpenMedLabel: "last_name"), .personName)
        XCTAssertEqual(OnnxNERProvider.deIDKind(forOpenMedLabel: "date"), .date)
        XCTAssertEqual(OnnxNERProvider.deIDKind(forOpenMedLabel: "date_of_birth"), .date)
        XCTAssertEqual(OnnxNERProvider.deIDKind(forOpenMedLabel: "ssn"), .ssn)
        XCTAssertEqual(OnnxNERProvider.deIDKind(forOpenMedLabel: "phone_number"), .phone)
        XCTAssertEqual(OnnxNERProvider.deIDKind(forOpenMedLabel: "fax_number"), .fax)
        XCTAssertEqual(OnnxNERProvider.deIDKind(forOpenMedLabel: "email"), .email)
        XCTAssertEqual(OnnxNERProvider.deIDKind(forOpenMedLabel: "ipv4"), .ip)
        XCTAssertEqual(OnnxNERProvider.deIDKind(forOpenMedLabel: "url"), .url)
        XCTAssertEqual(OnnxNERProvider.deIDKind(forOpenMedLabel: "medical_record_number"), .mrn)
        XCTAssertEqual(OnnxNERProvider.deIDKind(forOpenMedLabel: "health_plan_beneficiary_number"), .patientID)
        XCTAssertEqual(OnnxNERProvider.deIDKind(forOpenMedLabel: "postcode"), .zip)
        XCTAssertEqual(OnnxNERProvider.deIDKind(forOpenMedLabel: "age"), .age)
        XCTAssertEqual(OnnxNERProvider.deIDKind(forOpenMedLabel: "street_address"), .streetAddress)
        XCTAssertEqual(OnnxNERProvider.deIDKind(forOpenMedLabel: "certificate_license_number"), .licenseNumber)
        XCTAssertEqual(OnnxNERProvider.deIDKind(forOpenMedLabel: "device_identifier"), .deviceSerial)
        // …and everything without an equivalent — blood type, biometrics,
        // credentials — routes to human review, never silent scrubbing.
        XCTAssertEqual(OnnxNERProvider.deIDKind(forOpenMedLabel: "blood_type"), .reviewCandidate)
        XCTAssertEqual(OnnxNERProvider.deIDKind(forOpenMedLabel: "biometric_identifier"), .reviewCandidate)
        XCTAssertEqual(OnnxNERProvider.deIDKind(forOpenMedLabel: "password"), .reviewCandidate)
        XCTAssertEqual(OnnxNERProvider.deIDKind(forOpenMedLabel: "credit_debit_card"), .reviewCandidate)
        XCTAssertEqual(OnnxNERProvider.deIDKind(forOpenMedLabel: "anything_new"), .reviewCandidate)
    }

    // MARK: - Checks (artifact-gated)

    func nerArtifactFingerprintMatchesPinOrIsExplicitlyAbsent() {
        // Tri-state, on purpose: absent → loud SKIP (CI has no model);
        // present → the hash pin MUST match (drift fails); there is no
        // fourth state.
        guard Self.artifactIsPresent else {
            print("     ner-model: SKIP — no artifact to pin (fetch per OPERATOR-MANUAL §7)")
            return
        }
        for (file, pinned) in Self.pinnedArtifactHashes {
            let url = OnnxNERProvider.defaultModelDirectory.appendingPathComponent(file)
            let actual = Self.sha256(fileAt: url)
            XCTAssertEqual(actual, pinned,
                           "\(file) hash drift: artifact changed under the gate (re-pin deliberately, with the eval numbers, never silently)")
        }
    }

    func nerOnnxProviderIsDeterministicAndWellFormed() throws {
        guard let provider = loadProviderIfArtifactPresent() else { return }
        let text = "Dr. Ada Sinclair, MRN: 448821, callback (555) 010-2288, "
            + "email ada.sinclair@example.com, seen 2026-03-15."
        let first = provider.findPII(text)
        let second = provider.findPII(text)
        XCTAssertFalse(first.isEmpty, "a PII-dense synthetic passage must produce model spans")
        XCTAssertEqual(first, second, "same input must produce identical spans (CPU determinism contract)")
        let utf8 = text.utf8
        for span in first {
            XCTAssertTrue(span.confidence.isFinite && span.confidence >= 0 && span.confidence <= 1,
                          "confidence must be a finite probability")
            XCTAssertGreaterThanOrEqual(span.lowerBound, 0)
            XCTAssertLessThanOrEqual(span.upperBound, utf8.count)
            XCTAssertLessThan(span.lowerBound, span.upperBound, "spans must be non-empty")
            let lower = try XCTUnwrap(utf8.index(utf8.startIndex, offsetBy: span.lowerBound, limitedBy: utf8.endIndex))
            let upper = try XCTUnwrap(utf8.index(utf8.startIndex, offsetBy: span.upperBound, limitedBy: utf8.endIndex))
            XCTAssertEqual(String(text[lower..<upper]), span.text,
                           "span text must be the input AT the span offsets")
        }
    }

    func nerOnnxProviderProbeOutputIsStable() throws {
        // Diagnostics: fixed synthetic passages through the real model,
        // printed in the gate output (span text, mapped kind, confidence).
        // Stability across two runs is asserted; the printout is how a
        // maintainer sees what the model actually proposes.
        guard let provider = loadProviderIfArtifactPresent() else { return }
        let passages = [
            "Vargas tolerated the procedure well without complication.",
            "Patient Bree Calloway called; callback (555) 011-3947.",
            "El paciente Íñigo Ojeda, DNI 12345678Z, nació el 3 de enero de 2024.",
        ]
        var probeLines: [String] = []
        for passage in passages {
            let spans = provider.findPII(passage)
            probeLines.append(passage)
            for span in spans {
                probeLines.append("  → '\(span.text)' \(span.kind.rawValue) \(String(format: "%.2f", span.confidence))")
            }
        }
        let again = passages.map { provider.findPII($0) }
        XCTAssertEqual(passages.map { provider.findPII($0) }, again, "probe must be stable")
        print("     ner-model probe (synthetic passages, real model):")
        probeLines.forEach { print("     \($0)") }
    }

    func nerOnnxFindsNamesTheRulesDoNotOwn() throws {
        // The recall gap the NER mission exists to close: the FIRST word of
        // a bare multiword name ("Bree" in "Bree Calloway") — the rules'
        // mid-sentence heuristic needs a lowercase follower, so it flags
        // only the name's tail, and "Patient" is a whitelisted sentence
        // starter. The real model behind the seam must own that first word,
        // and the merged result keeps the rules' flags beside it. (A bare
        // sentence-initial surname used to be this gap; the rules now flag
        // it themselves — pinned in SurgeonChecks by
        // testSentenceInitialSurnameIsAReviewCandidate.)
        let text = "Patient Bree Calloway called; callback (555) 011-3947."
        let ruleFindings = DeIdentifier.detect(text: text)
        XCTAssertTrue(ruleFindings.contains { $0.original == "Calloway" && $0.kind == .reviewCandidate },
                      "fixture: the rules flag the name's tail")
        XCTAssertFalse(ruleFindings.contains { $0.original == "Bree" },
                       "fixture: the rules do not own the name's first word")
        guard let provider = loadProviderIfArtifactPresent() else { return }
        let merged = DeIdentifier.detect(text: text, augmenting: provider)
        XCTAssertTrue(
            merged.contains { $0.original == "Bree" && $0.kind == .personName },
            "the model must own the name's first word — names the rules do not own (the v1 recall gap)")
        XCTAssertTrue(
            merged.contains { $0.original == "Calloway" && $0.kind == .reviewCandidate },
            "the rules' flag on the tail survives the model merge (rules floor)")
        // And a rules-dense passage: every rules finding survives the merge
        // verbatim (the floor invariant, against the real model).
        let dense = try XCTUnwrap(DeIdEvalCorpus.passages.first).text
        let rules = DeIdentifier.detect(text: dense)
        XCTAssertGreaterThanOrEqual(rules.count, 5, "fixture must be rules-dense")
        let mergedDense = DeIdentifier.detect(text: dense, augmenting: provider)
        for finding in rules {
            XCTAssertTrue(mergedDense.contains { merged in
                merged.kind == finding.kind
                    && merged.range.lowerBound == finding.range.lowerBound
                    && merged.range.upperBound == finding.range.upperBound
                    && merged.original == finding.original
            }, "rules finding '\(finding.original)' (\(finding.kind.rawValue)) must survive the model merge")
        }
    }

    func nerOnnxG2RecallMeetsOrExceedsTheRulesFloor() throws {
        // The G2 comparison that decides any future primary-path switch
        // (docs/inference-plan.md §4): the model-augmented seam may only
        // ADD recall. Measured over a fixed stratified subsample (every 6th
        // passage — 20 of 120) so the gate stays fast; the full-corpus
        // numbers (rules alone 0.949, shipped 1.000, augmented 1.000,
        // zero residual leaks) were measured live on 2026-10-15 and are
        // recorded in STATUS.md. Three recalls are printed:
        // rules alone, rules + roster (the shipped engine), and augmented.
        // This mission does NOT switch the primary path — the check pins
        // the floor invariant, and the numbers feed the future decision.
        let subsample = DeIdEvalCorpus.passages.enumerated().filter { $0.offset % 6 == 0 }.map(\.element)
        XCTAssertEqual(subsample.count, 20)

        func recall(augmenting provider: (any NERProvider)?, roster: Set<String>) -> (Double, Int) {
            var planted = 0
            var detected = 0
            for passage in subsample {
                let result = DeIdentifier.process(passage.text, mode: .mask, knownNames: roster, augmenting: provider)
                var consumed: Set<Int> = []
                for entry in passage.planted {
                    planted += 1
                    if let hit = zip(result.findings.indices, result.findings)
                        .first(where: { index, finding in
                            finding.kind == entry.kind && finding.original == entry.text
                                && !consumed.contains(index)
                        })?.0 {
                        consumed.insert(hit)
                        detected += 1
                    }
                }
            }
            return (planted == 0 ? 1.0 : Double(detected) / Double(planted), detected)
        }

        let rulesAlone = recall(augmenting: nil, roster: [])
        let shipped = recall(augmenting: nil, roster: DeIdEvalCorpus.knownNamesRoster)
        guard let provider = loadProviderIfArtifactPresent() else {
            print("     ner-model: G2 (rules alone): \(String(format: "%.3f", rulesAlone.0)); shipped engine: \(String(format: "%.3f", shipped.0))")
            return
        }
        let augmented = recall(augmenting: provider, roster: DeIdEvalCorpus.knownNamesRoster)
        print("     ner-model: G2 recall on subsample (20 passages) — rules alone: \(String(format: "%.3f", rulesAlone.0)); shipped engine (rules+roster): \(String(format: "%.3f", shipped.0)); model-augmented: \(String(format: "%.3f", augmented.0))")
        XCTAssertGreaterThanOrEqual(augmented.0, shipped.0,
                                    "the augmented seam must meet or exceed the shipped engine's recall (the floor)")
        // Residual-PII: scrubbing with the model in the loop must still
        // leak none of the planted non-review identifiers.
        var leaks: [String] = []
        for passage in subsample {
            let result = DeIdentifier.process(passage.text, mode: .mask,
                                              knownNames: DeIdEvalCorpus.knownNamesRoster,
                                              augmenting: provider)
            for entry in passage.planted where entry.kind != .reviewCandidate {
                if result.scrubbed.contains(entry.text) {
                    leaks.append("'\(entry.text)' (\(entry.kind.rawValue))")
                }
            }
        }
        XCTAssertTrue(leaks.isEmpty, "augmented scrubbing must leak nothing; survivors: \(leaks)")
    }

    func nerOnnxInferenceFitsBudget() {
        // Generous budget (design ≈ tens of ms per passage on this CPU,
        // 5x+ headroom): what this really fences is a thread explosion or a
        // wrong execution provider, either of which blows through it.
        guard let provider = loadProviderIfArtifactPresent() else { return }
        let passages = DeIdEvalCorpus.passages.prefix(10).map(\.text)
        for passage in passages { _ = provider.findPII(passage) } // warm-up
        var samples: [Double] = []
        for passage in passages {
            let start = Date()
            _ = provider.findPII(passage)
            samples.append(Date().timeIntervalSince(start) * 1000)
        }
        let median = samples.sorted()[samples.count / 2]
        let worst = samples.max() ?? 0
        print("     perf: NER model inference median \(String(format: "%.0f", median)) ms/passage, worst \(String(format: "%.0f", worst)) ms (fail thresholds 1000/3000 ms)")
        XCTAssertLessThan(median, 1000, "median per-passage NER inference must stay modest")
        XCTAssertLessThan(worst, 3000, "worst per-passage NER inference must stay modest")
    }

    static let __nerModelCheckSet = CheckSet(
        suite: "NERModelChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "nerTokenizerProducesWordPiecesWithExactOffsets") { try $0.nerTokenizerProducesWordPiecesWithExactOffsets() },
            .init(name: "nerTokenizerLowercasesStripsAccentsAndKeepsMultibyteOffsets") { try $0.nerTokenizerLowercasesStripsAccentsAndKeepsMultibyteOffsets() },
            .init(name: "nerTokenizerRejectsUnsupportedConfigurations") { $0.nerTokenizerRejectsUnsupportedConfigurations() },
            .init(name: "nerTokenizerWindowsLongTextWithoutLoss") { $0.nerTokenizerWindowsLongTextWithoutLoss() },
            .init(name: "nerLabelMappingIsTotalAndFailsClosed") { $0.nerLabelMappingIsTotalAndFailsClosed() },
            .init(name: "nerArtifactFingerprintMatchesPinOrIsExplicitlyAbsent") { $0.nerArtifactFingerprintMatchesPinOrIsExplicitlyAbsent() },
            .init(name: "nerOnnxProviderIsDeterministicAndWellFormed") { try $0.nerOnnxProviderIsDeterministicAndWellFormed() },
            .init(name: "nerOnnxProviderProbeOutputIsStable") { try $0.nerOnnxProviderProbeOutputIsStable() },
            .init(name: "nerOnnxFindsNamesTheRulesDoNotOwn") { try $0.nerOnnxFindsNamesTheRulesDoNotOwn() },
            .init(name: "nerOnnxG2RecallMeetsOrExceedsTheRulesFloor") { try $0.nerOnnxG2RecallMeetsOrExceedsTheRulesFloor() },
            .init(name: "nerOnnxInferenceFitsBudget") { $0.nerOnnxInferenceFitsBudget() },
        ])
}

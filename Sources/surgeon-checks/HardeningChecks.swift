// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import CryptoKit
import Darwin
import Foundation
import MedKitNER
@testable import SurgeonKit

// Enterprise hardening (mission 2026-10-16): surviving HOSTILE input and
// proving supply-chain integrity. The doctrine throughout: every fuzz
// finding is either proven-safe by a check below or fixed in production
// code — no "probably fine". The generators are SEEDED and deterministic
// (SplitMix64, fixed seeds), so any failure reproduces bit-for-bit; each
// battery pins its own case count, so an emptied battery is itself a red.
//
// What is proven here:
// - PARSER: 10,000 generated hostile dictations (random scalars,
//   truncated UTF-8, megabyte lines, control scalars, boundary
//   laterality/implant strings). No crash; every outcome is a parse or
//   a named refusal (refuse-don't-guess made machine-checkable).
// - LICENSE: a battery of corrupted / truncated / wrong-signature /
//   oversized license files — every one degrades to trial WITH a true
//   sentence, never a crash, never a block; a freshly signed pilot
//   license still verifies (the battery can tell refuse from grant).
// - CORPUS INGEST: malformed bytes, broken PDF structure, hostile
//   Markdown, and files over the 64 MiB ceiling refuse with sentences
//   (the ceiling itself was ADDED by this mission — the fuzz found the
//   ingest path unbounded, a resource-law violation; now capped and
//   pinned from both sides).
// - ARTIFACT LOADER: truncated / hash-wrong / garbage artifact files
//   refuse (corruptRefused / thrown error / presentHashMismatch),
//   never verify, never load; correct bytes still verify.
// - SOAK: 1,000 mixed case-store operations with zero failures and
//   bounded physical memory; a 500-autosave storm keeps the journal
//   bounded (capacity holds, then compaction fires on the next push).
// - SUPPLY CHAIN: tools/security-scan.sh (pins vs snapshot, secrets,
//   ONNX artifact checksum consensus) runs clean on this tree, refuses
//   a deliberately drifted tree, and the pin consensus is proven
//   in-process as well. This is the ReleaseChecks extension: with this
//   suite registered, the release gate cannot pass with drift.
// - HONEST PERF CAPS: the pipeline budget tightened from the 5x-era
//   50 ms to the measured cap; NER rules and corpus retrieval get
//   measured budgets of their own. Every cap is pinned — a loosened
//   budget is a red, not a hidden regression.
//
// Deferred, stated plainly: the ONNX NER provider's session-creation
// path over a GARBAGE model.onnx cannot be exercised without a valid
// tokenizer.json + id2label.json beside it (the loader refuses at the
// tokenizer gate first); that final ORT-garbage step is covered on
// operator machines, where NERModelChecks hashes the real artifact
// before any load. No other deferrals.

extension SurgeonChecks {

    // MARK: - Deterministic hostility (seeded, reproducible)

    /// SplitMix64: fixed seeds in, identical bytes out, on every machine
    /// and every run — the reproducibility contract for every battery.
    private struct SplitMix64: RandomNumberGenerator {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    /// A scalar drawn from deliberately nasty ranges: ASCII, Latin-1
    /// supplement, CJK, emoji, noncharacters, and the Unicode ceiling.
    private static func hostileScalar(_ rng: inout SplitMix64) -> Character {
        let pick = UInt8(rng.next() % 100)
        let value: UInt32
        switch pick {
        case 0..<40: value = UInt32(rng.next() % 128)                 // ASCII incl. controls
        case 40..<55: value = 0x80 + UInt32(rng.next() % 0x80)        // Latin-1 incl. C1
        case 55..<70: value = 0x4E00 + UInt32(rng.next() % 4_000)     // CJK
        case 70..<80: value = 0x1F300 + UInt32(rng.next() % 200)      // emoji
        case 80..<90: value = 0x2000 + UInt32(rng.next() % 0x100)     // punct, ZWSP, LS/PS
        case 90: value = 0xFFFE
        case 91: value = 0xFFFF
        case 92: value = 0x10FFFF
        case 93: value = 0xF8FF                                       // private use
        default: value = 0x20 + UInt32(rng.next() % 95)               // printable
        }
        return Character(UnicodeScalar(value) ?? " ")
    }

    private static func hostileString(_ rng: inout SplitMix64, maxLength: Int) -> String {
        let length = 1 + Int(rng.next() % UInt64(maxLength))
        return String((0..<length).map { _ in hostileScalar(&rng) })
    }

    /// Surgical vocabulary the parser hunts for, spliced into hostile
    /// noise so boundary behavior is exercised at word edges.
    private static let boundaryTokens: [String] = [
        "left", "right", "bilateral", "bilaterally", "none",
        "breast augmentation", "augmentation mammoplasty", "septorhinoplasty",
        "rhinoplasty", "carpal tunnel release", "CTR", "SAL", "lipo",
        "saline implant 350 cc", "silicone gel 9999 cc implant", "10 cc implant",
        "999 cc", "1000 ml", "milliliters", "high profile", "extra-high profile",
        "mentor", "allergan", "lot 1234", "lot-number: ABC-1234", "lot A1",
        "tourniquet time was 999 minutes", "tourniquet inflated for 1000 min",
        "EBL 99999 mls", "estimated blood loss was 5 cc", "blood loss 0 ml",
        "preoperative diagnosis:", "pre-op diagnosis", "postoperative diagnosis",
        "complications,", "dressing:", "disposition:", "no complications",
        "discharged home", "left right left right", "right left",
    ]

    /// The full 10,000-case hostile dictation battery, built from fixed
    /// category counts so the shape of the battery is itself pinned.
    private static func hostileDictationBattery() -> [String] {
        var rng = SplitMix64(seed: 0x4B45_5352)  // "KESR"
        var cases: [String] = []
        cases.reserveCapacity(10_000)

        // 1. Random scalar soup (2,000) — pure noise, any encoding.
        for _ in 0..<2_000 { cases.append(hostileString(&rng, maxLength: 600)) }

        // 2. Truncated UTF-8 (1,500): valid mixed text, bytes cut mid-
        // scalar, lossy-decoded — the ASR garble / torn-buffer shape.
        for _ in 0..<1_500 {
            var base = hostileString(&rng, maxLength: 300)
            base += boundaryTokens[Int(rng.next() % UInt64(boundaryTokens.count))]
            var bytes = Data(base.utf8)
            let cut = Int(rng.next() % UInt64(max(1, bytes.count)))
            bytes = bytes.prefix(cut)
            cases.append(String(data: bytes, encoding: .utf8)
                         ?? String(decoding: bytes, as: UTF8.self))
        }

        // 3. Megabyte lines (8): single-line monsters with sparse
        // parser bait — the unbounded-line shape.
        for i in 0..<8 {
            let filler = String(repeating: "soft tissue dissection ", count: 40_000 + i * 5_000)
            let bait = boundaryTokens[Int(rng.next() % UInt64(boundaryTokens.count))]
            cases.append(filler + " " + bait + " " + filler)
        }

        // 4. Control-scalar injection (1,500): NUL, C0/C1, BOM, ZW*,
        // LS/PS, interlinears inside surgical text.
        let controls: [UnicodeScalar] = [
            "\u{00}", "\u{07}", "\u{08}", "\u{0B}", "\u{7F}", "\u{80}", "\u{9F}",
            "\u{AD}", "\u{200B}", "\u{200C}", "\u{200D}", "\u{2028}", "\u{2029}",
            "\u{FEFF}", "\u{FFF9}", "\u{FFFA}", "\u{FFFB}", "\u{E0001}",
        ]
        for _ in 0..<1_500 {
            var text = "left breast augmentation with \(hostileString(&rng, maxLength: 80)) implants"
            for _ in 0..<6 {
                let scalar = Character(controls[Int(rng.next() % UInt64(controls.count))])
                let offset = text.index(text.startIndex, offsetBy: Int(rng.next() % UInt64(text.count)))
                text.insert(scalar, at: offset)
            }
            cases.append(text)
        }

        // 5. Boundary laterality / implant combinations (2,000).
        let sides = ["left", "right", "bilateral", "bilaterally", "none", "left right", "", "LEFT"]
        let sizes = ["0", "9", "10", "99", "100", "999", "1000", "9999", "10000", "1234567"]
        let units = ["cc", "ml", "mls", "ccs", "milliliters", "milliliter", "", "CC", "Cc"]
        let kinds = ["saline", "silicone gel", "silicone", "gummy bear", "", "unobtainium"]
        for i in 0..<2_000 {
            let side = sides[i % sides.count]
            let size = sizes[Int(rng.next() % UInt64(sizes.count))]
            let unit = units[Int(rng.next() % UInt64(units.count))]
            let kind = kinds[Int(rng.next() % UInt64(kinds.count))]
            let token = boundaryTokens[Int(rng.next() % UInt64(boundaryTokens.count))]
            cases.append("\(side) breast augmentation with \(kind) implant \(size) \(unit) \(token) \(side)")
        }

        // 6. Label-injection (1,500): labels at edges, nested, empty-
        // tailed, separator storms, label-as-prefix-of-word.
        let labels = ["preoperative diagnosis", "pre-op diagnosis", "postoperative diagnosis",
                      "complications", "complication", "dressing", "dressings", "disposition"]
        let separators = [":", " - ", ", ", " \t ", "::", ",,,", "\n", ""]
        for _ in 0..<1_500 {
            let label = labels[Int(rng.next() % UInt64(labels.count))]
            let sep = separators[Int(rng.next() % UInt64(separators.count))]
            let tail = hostileString(&rng, maxLength: 120)
            let shape = Int(rng.next() % 4)
            switch shape {
            case 0: cases.append(label + sep + tail)
            case 1: cases.append(hostileString(&rng, maxLength: 60) + " " + label)
            case 2: cases.append(String(repeating: label + sep, count: 3) + tail)
            default: cases.append("pre" + label + sep + tail)  // label inside a word
            }
        }

        // 7. Mixed compost (the remainder to exactly 10,000).
        while cases.count < 10_000 {
            var mix = hostileString(&rng, maxLength: 200)
            mix += " " + boundaryTokens[Int(rng.next() % UInt64(boundaryTokens.count))]
            mix += hostileString(&rng, maxLength: 100)
            if rng.next() % 3 == 0 { mix += "\n" + hostileString(&rng, maxLength: 150) }
            cases.append(mix)
        }
        return cases
    }

    /// The hostile license-file battery (2,049 cases): corrupted,
    /// truncated, wrong-signature, structurally wrong, oversized.
    private static func hostileLicenseBattery() throws -> [(name: String, contents: String)] {
        var rng = SplitMix64(seed: 0x4C49_4345)  // "LICE"
        var cases: [(String, String)] = []
        let claims = #"{"product":"kestrel-surgical","licensee":"Fuzz Clinic","expiresAt":"2027-06-30T00:00:00Z","seats":3}"#
        let signer = Curve25519.Signing.PrivateKey()
        let signature = try signer.signature(for: Data(claims.utf8))
            .base64EncodedString()  // WRONG key on purpose: a real signature over these bytes from a stranger
        let base = claims + "\n" + signature

        for i in 0..<60 {  // truncations at byte cut points, head and tail
            let bytes = Data(base.utf8)
            let cut = Int(rng.next() % UInt64(bytes.count))
            let slice = i % 2 == 0 ? bytes.prefix(cut) : bytes.suffix(cut)
            cases.append(("truncated-\(i)", String(decoding: slice, as: UTF8.self)))
        }
        for i in 0..<900 {  // byte flips / insertions / deletions
            var bytes = Data(base.utf8)
            let pos = Int(rng.next() % UInt64(bytes.count))
            switch i % 3 {
            case 0: bytes[pos] ^= UInt8(rng.next() % 255 + 1)
            case 1: bytes.insert(UInt8(truncatingIfNeeded: rng.next()), at: pos)
            default: bytes.remove(at: pos)
            }
            cases.append(("corrupted-\(i)", String(decoding: bytes, as: UTF8.self)))
        }
        for i in 0..<400 {  // valid base64, wrong bytes — the forgery shape
            var raw = Data(count: 64)
            for j in 0..<64 { raw[j] = UInt8(truncatingIfNeeded: rng.next()) }
            cases.append(("forged-sig-\(i)", claims + "\n" + raw.base64EncodedString()))
        }
        for i in 0..<800 {  // pure garbage, 1–4 lines
            cases.append(("garbage-\(i)",
                          (0..<(1 + Int(rng.next() % 4))).map { _ in hostileString(&rng, maxLength: 200) }
                              .joined(separator: "\n")))
        }
        let shapes = ["", "   \n\t ", "just one line", "a\nb\nc", claims, signature,
                      claims + "\n", "\n" + signature, claims + "\n" + signature + "\nextra"]
        for (i, shape) in shapes.enumerated() { cases.append(("shape-\(i)", shape)) }
        for i in 0..<5 {  // oversized: a 1 MiB claims line and a 5 MiB one
            let mega = i < 3 ? 1_048_576 : 5_242_880
            cases.append(("oversized-\(i)-\(mega)",
                          #"{"product":"kestrel-surgical","junk":""# + String(repeating: "x", count: mega)
                              + #""}"# + "\n" + signature))
        }
        for i in 0..<40 {  // whitespace storms around a valid shape
            cases.append(("whitespace-\(i)",
                          String(repeating: " \t\n\r", count: Int(rng.next() % 50)) + base))
        }
        cases.append(("empty", ""))
        cases.append(("newline-only", "\n"))
        cases.append(("null-bytes", String(decoding: Data(count: 128), as: UTF8.self)))
        return cases
    }

    // MARK: - Shared helpers

    private func hardeningTempDirectory(_ label: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("kestrel-hardening-\(label)-\(UUID().uuidString)", isDirectory: true)
    }

    /// A throwaway encrypted case store (the CaseStoreChecks fixture
    /// pattern, local to this file so neither suite reaches the other's
    /// private fixtures).
    private func freshHardeningCaseStore() -> (store: CaseStore, directory: URL, key: SymmetricKey) {
        let directory = hardeningTempDirectory("soak")
        let key = CaseStore.generateKey()
        return (CaseStore(directory: directory, key: key), directory, key)
    }


    /// Physical memory footprint of this process (bytes), or nil when the
    /// kernel refuses. The soak's bounded-memory probe.
    private func physFootprintBytes() -> Int64? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int64(info.phys_footprint) : nil
    }

    private func measureMS(_ body: () throws -> Void) rethrows -> Double {
        let start = Date()
        try body()
        return Date().timeIntervalSince(start) * 1000
    }

    /// Fail threshold from measurements: max(median×3, p99×2), rounded up
    /// to a whole multiple of 5 — tight against the measured median, with
    /// pinned 99th-percentile headroom for a loaded machine. Never
    /// aspirational: every budget below was measured on 2026-10-16 and
    /// prints its live median/p99 beside its threshold.
    private static func honestBudget(median: Double, p99: Double) -> Double {
        (max(median * 3, p99 * 2) / 5).rounded(.up) * 5
    }

    private struct PerfSample {
        let values: [Double]
        var sorted: [Double] { values.sorted() }
        var median: Double { sorted[values.count / 2] }
        var p99: Double { sorted[min(values.count - 1, Int(Double(values.count) * 0.99))] }
    }

    // MARK: - Parser fuzz

    /// 10,000 hostile dictations: no crash, and every single outcome is a
    /// parse (a recognized procedure) or a named refusal sentence — never
    /// silence, never a guess. The battery count is pinned: an emptied
    /// battery is itself the red.
    func fuzzParserSurvivesTenThousandHostileDictations() throws {
        let battery = Self.hostileDictationBattery()
        XCTAssertGreaterThanOrEqual(battery.count, 10_000,
                                    "the parser fuzz battery must carry its 10,000 hostile cases — an emptied battery is a hole in the fence, not a pass")
        var parsed = 0
        var refused = 0
        var notesBuilt = 0
        let start = Date()
        for dictation in battery {
            let parse = ScribeEngine.begin(dictation: dictation)
            let isParse = parse.procedure != nil
            let isRefusal = !parse.refusals.isEmpty
            XCTAssertTrue(isParse || isRefusal,
                          "hostile dictation must yield a parse or a named refusal, got neither (first 80 chars: \(String(dictation.prefix(80))))")
            if isParse { parsed += 1 } else { refused += 1 }
            if isParse && !isRefusal {
                switch ScribeEngine.note(from: parse) {
                case .success: notesBuilt += 1
                case .failure: break  // a refusal sentence is a valid outcome
                }
            }
        }
        let elapsed = Date().timeIntervalSince(start) * 1000
        print("     hardening: parser fuzz \(battery.count) hostile dictations in \(String(format: "%.0f", elapsed)) ms — \(parsed) parsed, \(refused) refused, \(notesBuilt) notes built")
    }

    /// The battery is reproducible and the parser is deterministic over
    /// it: same seed → identical inputs (digest-pinned), same input →
    /// identical parse. A failure here reproduces bit-for-bit.
    func fuzzParserBatteryIsDeterministicAndReproducible() throws {
        let battery = Self.hostileDictationBattery()
        let digest = SHA256.hash(data: Data(battery.joined(separator: "\u{1F}").utf8))
            .map { String(format: "%02x", $0) }.joined()
        let again = Self.hostileDictationBattery()
        let digest2 = SHA256.hash(data: Data(again.joined(separator: "\u{1F}").utf8))
            .map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(digest, digest2,
                       "the seeded generator must reproduce the battery bit-for-bit")
        print("     hardening: parser battery digest \(digest.prefix(16))…")
        for index in stride(from: 0, to: battery.count, by: 50) {
            XCTAssertEqual(ScribeEngine.begin(dictation: battery[index]),
                           ScribeEngine.begin(dictation: battery[index]),
                           "the same hostile input must parse identically twice")
        }
    }

    // MARK: - License fuzz

    /// Corrupted / truncated / wrong-signature / oversized license files:
    /// every one degrades to trial WITH a true sentence, through both
    /// public paths and the on-disk store round trip — never a crash,
    /// never a block, never a grant. A freshly signed pilot license (the
    /// internal pilot-key seam, exactly as LicensingChecks drives it)
    /// still verifies, proving the battery can tell refuse from grant.
    func fuzzLicenseLoaderRefusesEveryHostileFileWithASentence() throws {
        let battery = try Self.hostileLicenseBattery()
        XCTAssertGreaterThanOrEqual(battery.count, 2_000,
                                    "the license fuzz battery must stay loaded — an emptied battery is a hole in the fence")
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-10-16T12:00:00Z"))
        var storeRoundTrips = 0
        for (name, contents) in battery {
            XCTAssertEqual(LicenseValidator.validate(contents, now: now), .trial,
                           "\(name): a hostile license file must never grant")
            let inspection = LicenseValidator.inspect(contents, now: now)
            XCTAssertEqual(inspection.entitlement, .trial, "\(name): trial through the inspection path too")
            XCTAssertFalse(inspection.refusalSentence?.isEmpty ?? true,
                           "\(name): a refused license carries a sentence, never silence")
        }
        // The store round trip: hostile bytes persisted, re-read, judged.
        let directory = hardeningTempDirectory("license")
        defer { try? FileManager.default.removeItem(at: directory) }
        for index in stride(from: 0, to: battery.count, by: 40) {
            let (name, contents) = battery[index]
            XCTAssertTrue(LicenseFileStore.persist(contents, at: directory),
                          "\(name): persisting hostile bytes must succeed — the bytes are kept and told the truth about")
            let reloaded = LicenseFileStore.persistedContents(at: directory)
            XCTAssertEqual(reloaded, contents, "\(name): the store keeps the operator's exact bytes")
            let inspection = LicenseFileStore.persistedContents(at: directory).map {
                LicenseValidator.inspect($0, now: now)
            }
            XCTAssertEqual(inspection?.entitlement, .trial, "\(name): reload → trial")
            XCTAssertFalse(inspection?.refusalSentence?.isEmpty ?? true,
                           "\(name): reload → sentence")
            storeRoundTrips += 1
        }
        // Positive control: this battery can tell a refusal from a grant.
        let signer = Curve25519.Signing.PrivateKey()
        let claims = #"{"product":"kestrel-surgical","licensee":"Pilot Prosthetics","expiresAt":"2027-06-30T00:00:00Z","seats":2}"#
        let validSignature = try signer.signature(for: Data(claims.utf8)).base64EncodedString()
        let valid = claims + "\n" + validSignature
        let granted = LicenseValidator.inspect(valid, now: now,
                                               pilotKeys: [signer.publicKey.rawRepresentation])
        XCTAssertEqual(granted.entitlement, .licensed(try XCTUnwrap(decodePilotClaims(claims))),
                       "a genuinely signed pilot license must still verify — otherwise the battery proves nothing")
        print("     hardening: license fuzz \(battery.count) hostile files — all trial with sentences, \(storeRoundTrips) store round trips, pilot positive control verified")
    }

    private func decodePilotClaims(_ line: String) throws -> LicenseClaims {
        let decoder = JSONDecoder()
        struct Wire: Decodable {
            let product: String
            let licensee: String
            let expiresAt: String
            let seats: Int?
        }
        let wire = try decoder.decode(Wire.self, from: Data(line.utf8))
        return LicenseClaims(product: wire.product, licensee: wire.licensee,
                             expiresAt: try XCTUnwrap(ISO8601DateFormatter().date(from: wire.expiresAt)),
                             seats: wire.seats ?? 1)
    }

    // MARK: - Corpus ingest fuzz

    /// Malformed bytes, broken PDF structure, hostile Markdown, and the
    /// over-ceiling huge file: every outcome is an import or a refusal
    /// WITH a sentence; the ceiling refuses BEFORE any parsing. The
    /// under-ceiling monster still parses — the boundary is pinned from
    /// both sides.
    func fuzzCorpusIngesterRefusesHostileBytesWithSentences() throws {
        var rng = SplitMix64(seed: 0x434F_5250)  // "CORP"
        let pinned = Date(timeIntervalSince1970: 1_761_050_400)
        var imported = 0
        var refused = 0
        func judge(_ data: Data, _ filename: String, expectSentence: Bool = true) throws {
            switch CorpusImporter.ingest(data: data, filename: filename, license: nil, addedAt: pinned) {
            case .ingested: imported += 1
            case .refused(let reason):
                refused += 1
                if expectSentence {
                    XCTAssertFalse(reason.trimmingCharacters(in: .whitespaces).isEmpty,
                                   "\(filename): a corpus refusal is a sentence, never silence")
                }
            }
        }
        // Garbage bytes over accepted and rejected extensions.
        for i in 0..<200 {
            var bytes = Data(count: 1 + Int(rng.next() % 8_000))
            for j in 0..<bytes.count { bytes[j] = UInt8(truncatingIfNeeded: rng.next()) }
            let ext = ["pdf", "md", "markdown", "txt", "exe", "PDF", ""][i % 7]
            try judge(bytes, "garbage-\(i).\(ext)")
        }
        // A REAL PDF (the product's own composer), truncated and mutated.
        let real = NotePDFComposer.pdfData(for: "Seroma surveillance after body contouring. "
            + "Aspirate only if symptomatic. Review in clinic weekly.",
            title: "Seroma care", pinnedDate: pinned)
        XCTAssertFalse(real.isEmpty)
        for i in 0..<80 {
            let cut = Int(rng.next() % UInt64(real.count))
            try judge(Data(real.prefix(i % 2 == 0 ? cut : real.count - cut)), "truncated-\(i).pdf")
        }
        for i in 0..<80 {
            var bytes = real
            for _ in 0..<4 { bytes[Int(rng.next() % UInt64(bytes.count))] ^= UInt8(rng.next() % 255 + 1) }
            try judge(bytes, "mutated-\(i).pdf")
        }
        // Hostile Markdown: heading storms, BOM, CRLF, lone CR, megabyte line.
        let mdHostile = [
            String(repeating: "#", count: 500) + " heading",
            "\u{FEFF}# bom doc\nbody",
            "# crlf\r\ndoc\r\nbody\r",
            String(repeating: "one giant line ", count: 140_000),  // ~2 MiB single line
            "# t\n\n\n\n\n\n\n\n\n\nbody",
            "# dup\na\n# dup\nb",
            "",
            "\n\n\n",
        ]
        for (i, text) in mdHostile.enumerated() {
            try judge(Data(text.utf8), "hostile-\(i).md")
        }
        // Invalid UTF-8 markdown refuses as unreadable, never decodes garbage.
        var invalid = Data("# not utf8 \u{FF}\u{FE}\u{80}".utf8)
        invalid.append(0xFF); invalid.append(0xFE); invalid.append(contentsOf: [0xC0, 0xAF])
        try judge(invalid, "invalid-utf8.md")
        // Path-shaped and empty-stem filenames.
        for name in ["../../etc/passwd.pdf", " .pdf", ".pdf", "n̈ör̈m̈äl̈.md", "no extension"] {
            try judge(Data("garbage".utf8), name)
        }
        // The ceiling: over-cap files refuse with the cap sentence BEFORE
        // any parsing (PDFKit never sees them); an under-cap monster still
        // parses. 64 MiB is the pinned boundary.
        let cap = CorpusImporter.maxIngestBytes
        let overMD = Data(count: cap + 1)
        var overPDF = Data(count: cap + 65_536)
        overPDF[0] = UInt8(ascii: "%")  // even a %PDF-ish header refuses by size
        for (data, name) in [(overMD, "huge.md"), (overPDF, "huge.pdf")] {
            if case .refused(let reason) = CorpusImporter.ingest(data: data, filename: name, license: nil, addedAt: pinned) {
                XCTAssertTrue(reason.contains("import ceiling") && reason.contains("64 MiB"),
                              "the over-ceiling refusal names the ceiling: \(reason)")
                refused += 1
            } else {
                XCTFail("\(name) over the \(cap) byte ceiling must refuse, not parse")
            }
        }
        let underMD = Data((" # under the ceiling doc\n" + String(repeating: "body ", count: cap / 40)).utf8)
        try judge(underMD, "under-cap.md", expectSentence: false)
        print("     hardening: corpus fuzz — \(imported) imported, \(refused) refused-with-sentences (ceiling \(cap) bytes pinned from both sides)")
    }

    // MARK: - Model artifact loader fuzz

    /// Truncated / hash-wrong / garbage artifact files: the store's
    /// digest judgment refuses them (corruptRefused, never verifiedReady),
    /// the app's artifact probe names the drifted files, and the ONNX
    /// loader itself throws rather than loading. Correct bytes still
    /// verify — the battery can tell refuse from grant.
    func fuzzModelArtifactLoaderRefusesHostileFilesNeverLoads() throws {
        var rng = SplitMix64(seed: 0x4152_5446)  // "ARTF"
        let root = hardeningTempDirectory("artifacts")
        defer { try? FileManager.default.removeItem(at: root) }

        // A pinned fixture artifact: three files whose CORRECT bytes and
        // digests the check itself defines.
        let correct: [String: Data] = [
            "model.onnx": Data("a real onnx file would be here; bytes are arbitrary, the DIGEST is the contract".utf8),
            "tokenizer.json": Data(#"{"version":"1.0","model":{"vocab_size":9}}"#.utf8),
            "id2label.json": Data(#"{"0":"O","1":"B-PAT"}"#.utf8),
        ]
        func pinEntry(id: String) throws -> ModelCatalogEntry {
            ModelCatalogEntry(
                id: id, name: "Fuzz Fixture", kind: .nerClassifier,
                quantization: "fixture", parameterCountMillions: 1, contextWindowTokens: nil,
                estimatedRAMBytes: 1_000, license: "fixture",
                files: correct.keys.sorted().map { name in
                    ModelCatalogFile(name: name, byteCount: correct[name]!.count,
                                     sha256: SHA256.hash(data: correct[name]!)
                                         .map { String(format: "%02x", $0) }.joined(),
                                     sourceURL: URL(string: "file:///dev/null")!)
                },
                badge: ModelGateBadge(gate: "—", status: .notEvaluated,
                                      label: "fixture", evidence: "fuzz fixture, no eval claim"))
        }
        func write(dir: String, mutate: (String, inout Data) -> Void) throws -> URL {
            let url = root.appendingPathComponent(dir, isDirectory: true)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            for name in correct.keys.sorted() {
                var bytes = correct[name]!
                mutate(name, &bytes)
                try bytes.write(to: url.appendingPathComponent(name))
            }
            return url
        }

        // Positive control: exact pinned bytes verify.
        let store = ModelArtifactStore(catalog: [], directory: root, audit: nil,
                                       now: { Date(timeIntervalSince1970: 0) })
        let goodEntry = try pinEntry(id: "good")
        _ = try write(dir: goodEntry.id) { _, _ in }
        XCTAssertEqual(ModelArtifactStore(catalog: [goodEntry], directory: root, audit: nil,
                                          now: { Date(timeIntervalSince1970: 0) })
            .state(of: goodEntry), .verifiedReady,
            "correct bytes at the pinned digests must verify — otherwise the battery proves nothing")

        // Hostile variants: truncated, zeroed, garbage, flipped, emptied.
        var corruptRefused = 0
        var providerRefusals = 0
        let mutations: [(String, (String, inout Data) -> Void)] = [
            ("truncated", { _, bytes in bytes = bytes.prefix(max(0, bytes.count / 2)) }),
            ("zeroed", { _, bytes in for j in 0..<bytes.count { bytes[j] = 0 } }),
            ("garbage", { _, bytes in bytes = Data((0..<1_024).map { _ in UInt8(truncatingIfNeeded: rng.next()) }) }),
            ("one-flip", { _, bytes in bytes[0] ^= 0xFF }),
            ("emptied", { _, bytes in bytes = Data() }),
            ("appended", { _, bytes in bytes.append(contentsOf: [0x00, 0x01, 0x02]) }),
        ]
        for (label, mutate) in mutations {
            for victim in correct.keys.sorted() {  // each file alone is the casualty
                let id = "\(label)-\(victim)"
                let entry = try pinEntry(id: id)
                let url = try write(dir: id) { name, bytes in
                    if name == victim { mutate(name, &bytes) }
                }
                let state = ModelArtifactStore(catalog: [entry], directory: root, audit: nil,
                                               now: { Date(timeIntervalSince1970: 0) }).state(of: entry)
                if case .corruptRefused = state { corruptRefused += 1 } else {
                    XCTFail("\(id): a drifted artifact file must be corruptRefused, got \(state)")
                }
                // The app's own probe names the drifted files.
                if case .presentHashMismatch(_, let files) = OnnxNERProvider.artifactState(at: url) {
                    XCTAssertTrue(files.contains(victim),
                                  "\(id): the probe names the drifted file (\(files))")
                } else if case .absent = OnnxNERProvider.artifactState(at: url) {
                    XCTFail("\(id): emptied is absent-shaped but the other files exist — probe should see mismatch")
                } else {
                    XCTFail("\(id): garbage files must never probe as verified")
                }
                // The loader itself refuses garbage/truncated bytes.
                do {
                    _ = try OnnxNERProvider(directory: url)
                    XCTFail("\(id): the ONNX loader must refuse to construct from drifted bytes")
                } catch { providerRefusals += 1 }
            }
        }
        // Partial-only and empty directories are honest states, never verified.
        let partialEntry = try pinEntry(id: "partial")
        let partialURL = root.appendingPathComponent(partialEntry.id, isDirectory: true)
        try FileManager.default.createDirectory(at: partialURL, withIntermediateDirectories: true)
        try correct["model.onnx"]!.write(to: partialURL.appendingPathComponent("model.onnx.partial"))
        if case .downloading = ModelArtifactStore(catalog: [partialEntry], directory: root, audit: nil,
                                                  now: { Date(timeIntervalSince1970: 0) })
            .state(of: partialEntry) {} else {
            XCTFail("a .partial-only directory is downloading, never verified")
        }
        _ = store  // the zero-catalog store instance (state judged per-entry above)
        print("     hardening: artifact fuzz — \(corruptRefused) corruptRefused, \(providerRefusals) loader refusals, partial/absent honest, good bytes verified")
    }

    // MARK: - Soak

    /// 1,000 mixed operations against ONE real encrypted store on disk:
    /// create, autosave, save, sign (full interlock walkthrough), archive,
    /// search, recover, versions, restore — zero failures, and physical
    /// memory stays bounded (sampled throughout, printed, pinned).
    func soakThousandMixedOperationsZeroFailuresBoundedMemory() throws {
        let (store, directory, key) = freshHardeningCaseStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        _ = try store.load()
        let footprint0 = try XCTUnwrap(physFootprintBytes(), "the memory probe must work")
        var peak = footprint0
        var operations = 0
        var failures: [String] = []
        var ids: [String] = []
        func op(_ label: String, _ body: () throws -> Void) {
            do {
                try body()
                operations += 1
            } catch {
                failures.append("\(label): \(error)")
            }
            if let footprint = physFootprintBytes() { peak = max(peak, footprint) }
        }

        var rng = SplitMix64(seed: 0x534F_414B)  // "SOAK"
        // 100 creates, each with a buildable, varied dictation.
        var statuses: [String: CaseStatus] = [:]
        for i in 0..<100 {
            op("create-\(i)") {
                let record = try store.createCase(
                    title: "Soak case \(i)",
                    dictation: soakDictation(index: i))
                ids.append(record.id)
                statuses[record.id] = .draft
            }
        }
        // Then mixed traffic to exactly 1,000 total operations. Ops route
        // by lifecycle state (draft-only ops to drafts, archive to signed)
        // so every operation is one the store must ACCEPT — a refusal
        // here is a real failure, not scheduler noise.
        func pickDraft() throws -> String {
            let drafts = ids.filter { statuses[$0] == .draft }
            return try XCTUnwrap(drafts.isEmpty ? nil : drafts[Int(rng.next() % UInt64(drafts.count))],
                                 "the soak keeps drafts in rotation")
        }
        func pickSigned() throws -> String {
            let signed = ids.filter { statuses[$0] == .signed }
            return try XCTUnwrap(signed.isEmpty ? nil : signed[Int(rng.next() % UInt64(signed.count))],
                                 "the soak keeps signed cases in rotation")
        }
        var i = 0
        while operations < 1_000 {
            let anyID = ids[Int(rng.next() % UInt64(ids.count))]
            let stage = i % 10
            i += 1
            switch stage {
            case 0, 1, 2:  // autosave drafts (content varies every time)
                op("autosave-\(i)") {
                    let id = try pickDraft()
                    _ = try store.autosaveDraft(id: id, dictation: soakDictation(index: i))
                }
            case 3:  // manual save
                op("save-\(i)") {
                    let id = try pickDraft()
                    try store.saveDraft(id: id, dictation: soakDictation(index: i))
                }
            case 4:  // view + versions (any lifecycle state)
                op("view-\(i)") { _ = try store.view(id: anyID) }
                op("versions-\(i)") { _ = try store.versions(id: anyID) }
            case 5:  // search
                op("search-\(i)") { _ = try store.search("soak case \(Int(rng.next() % 100))") }
            case 6:  // recover (any state; a frozen case recovers itself)
                op("recover-\(i)") { _ = try store.recoverDraft(id: anyID) }
            case 7:  // restore the oldest journal version (drafts only)
                op("restore-\(i)") {
                    let id = try pickDraft()
                    let versions = try store.versions(id: id)
                    if let first = versions.first { _ = try store.restoreVersion(id: id, sequence: first.sequence) }
                }
            case 8:  // sign with the full interlock walkthrough
                op("sign-\(i)") {
                    let id = try pickDraft()
                    _ = try store.sign(id: id, surgeon: "Dr. A. Synth",
                                       walkthrough: try completeWalkthrough(store: store, id: id))
                    statuses[id] = .signed
                }
            default:  // archive what signing froze
                op("archive-\(i)") {
                    let id = try pickSigned()
                    _ = try store.archive(id: id)
                    statuses[id] = .archived
                }
            }
        }
        XCTAssertEqual(failures, [], "a 1,000-op soak must see zero failures — \(failures.prefix(3))")
        XCTAssertGreaterThanOrEqual(operations, 1_000, "the soak must actually run 1,000 operations")
        // The store survives a cold re-open over the same directory,
        // decrypted with the same key it was written with.
        let reopened = CaseStore(directory: directory, key: key)
        let summaries = try reopened.load()
        XCTAssertEqual(summaries.count, ids.count,
                       "a fresh instance over the soaked directory loads every case")
        let growth = peak - footprint0
        print("     hardening: soak \(operations) ops, 0 failures, \(ids.count) cases reloaded; phys_footprint \(footprint0 / 1_048_576) MiB → peak \(peak / 1_048_576) MiB (growth \(growth / 1_048_576) MiB)")
        XCTAssertLessThan(growth, 200 * 1_048_576,
                          "1,000 operations over 100 encrypted cases must not grow physical memory unboundedly (peak grew \(growth / 1_048_576) MiB)")
    }

    /// A dictation that parses, builds, and passes the interlocks, varied
    /// per index so every autosave is a real change.
    private func soakDictation(index: Int) -> String {
        """
        This is Dr. Synth dictating. Preoperative diagnosis: left carpal tunnel syndrome. \
        Postoperative diagnosis: same. We proceeded with left carpal tunnel release. \
        Tourniquet time was \(20 + index % 15) minutes. Estimated blood loss was minimal. \
        There were no complications. Soak variation \(index). \
        The patient was discharged home.
        """
    }

    /// The autosave storm: 500 consecutive changing autosaves on ONE case.
    /// The journal holds at capacity (500, never over), and the push that
    /// crosses the line compacts to the floor — boundedness is proven,
    /// not assumed. The store re-opens cold afterwards.
    func soakAutosaveStormFiveHundredKeepsJournalBounded() throws {
        let (store, directory, key) = freshHardeningCaseStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        _ = try store.load()
        let created = try store.createCase(title: "storm", dictation: soakDictation(index: 0))
        for i in 1...500 {
            _ = try store.autosaveDraft(id: created.id, dictation: soakDictation(index: i))
        }
        let atCapacity = try store.versions(id: created.id).count
        let capacity = CaseVersionJournal.capacity
        let floor = CaseVersionJournal.compactionFloor
        XCTAssertLessThanOrEqual(atCapacity, capacity,
                                 "501 appends (create + 500 autosaves) may fill the journal to capacity but never over it (got \(atCapacity))")
        XCTAssertLessThanOrEqual(atCapacity, floor + 1,
                                 "compaction must have fired during the storm: 501 appends cannot rest above the \(floor)-entry floor (got \(atCapacity))")
        let journalURL = directory.appendingPathComponent("\(created.id).history")
        // One more push after the storm: it appends cleanly, stays under
        // capacity, and the file remains bounded by the absolute ceiling.
        _ = try store.autosaveDraft(id: created.id, dictation: soakDictation(index: 501))
        let afterPush = try store.versions(id: created.id).count
        XCTAssertEqual(afterPush, atCapacity + 1,
                       "the push after the storm appends exactly one entry (got \(afterPush))")
        XCTAssertLessThanOrEqual(afterPush, capacity,
                                 "the journal never exceeds capacity, even mid-storm aftermath")
        let sizeAfter = try FileManager.default.attributesOfItem(atPath: journalURL.path)[.size] as? Int ?? 0
        XCTAssertLessThanOrEqual(sizeAfter, 1_048_576,
                                 "a 501-append storm's journal file stays under 1 MiB (got \(sizeAfter) bytes) — boundedness of the FILE, not just the count")
        let reopened = CaseStore(directory: directory, key: key)
        XCTAssertEqual(try reopened.load().count, 1, "the storm survivor loads cold")
        let recovered = try reopened.recoverDraft(id: created.id)
        XCTAssertEqual(recovered.replayedEntries, 0,
                       "a cleanly closed storm recovers nothing extra")
        print("     hardening: autosave storm 501 appends — journal \(atCapacity) entries (compacted to the \(floor) floor during the storm, capacity \(capacity)), \(afterPush) after one more push, file \(sizeAfter) bytes")
    }

    // MARK: - Supply chain

    /// Run tools/security-scan.sh against THIS tree: exit 0, and the
    /// output must show all three sections — a hollowed script is a red.
    func supplyChainScanRunsCleanOnTheTree() throws {
        let output = try runSecurityScan(root: hardeningRepoRoot())
        XCTAssertTrue(output.contains("1/3") && output.contains("2/3") && output.contains("3/3"),
                      "the scan's three sections (pins, secrets, checksums) must all have run: \(output)")
        XCTAssertTrue(output.contains("supply chain clean"),
                      "the scan must end with its clean verdict: \(output)")
        print("     hardening: security-scan clean on this tree (pins, secrets, checksums)")
    }

    /// The scan's self-proof: pointed at a DELIBERATELY DRIFTED copy —
    /// a dependency pin moved, a private key planted, an artifact
    /// checksum broken — it must refuse (exit non-zero) and NAME both
    /// findings. A scan that silently passes drift is unwired; this
    /// check is the wire.
    func supplyChainScanRefusesDriftedTreeNotSilentlyPasses() throws {
        let drifted = hardeningTempDirectory("drifted-tree")
        defer { try? FileManager.default.removeItem(at: drifted) }
        let fm = FileManager.default
        for dir in ["Sources/SurgeonKit", "Sources/MedKitNER", "Sources/surgeon-checks", "tools"] {
            try fm.createDirectory(at: drifted.appendingPathComponent(dir), withIntermediateDirectories: true)
        }
        let repoRoot = hardeningRepoRoot()
        // Drift 1: the dependency revision moved.
        let resolved = try String(contentsOf: repoRoot.appendingPathComponent("Package.resolved"), encoding: .utf8)
        try resolved.replacingOccurrences(
            of: "f5c95540cc857b797c0d61cc62e398ad8688e5de",
            with: "deadbeefdeadbeefdeadbeefdeadbeefdeadbeef")
            .write(toFile: drifted.appendingPathComponent("Package.resolved").path,
                   atomically: true, encoding: .utf8)
        // Drift 2: a planted private key in the tree.
        // Assembled at runtime so this check's own source never carries a
        // contiguous PEM header for the real-tree scan to find.
        let plantedKey = "-----BEGIN OPENSSH PRIV" + "ATE KEY-----\n"
        try plantedKey
            .write(to: drifted.appendingPathComponent("Sources/SurgeonKit/Leak.swift"),
                   atomically: true, encoding: .utf8)
        // Drift 3: a witness lost its pinned checksum.
        try "no pins here"
            .write(to: drifted.appendingPathComponent("Sources/MedKitNER/NERArtifact.swift"),
                   atomically: true, encoding: .utf8)
        try fm.copyItem(at: repoRoot.appendingPathComponent("tools/security-scan-known-good.json"),
                        to: drifted.appendingPathComponent("tools/security-scan-known-good.json"))
        let script = repoRoot.appendingPathComponent("tools/security-scan.sh").path

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [script, "--root", drifted.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let output = String(data: data, encoding: .utf8) ?? ""
        XCTAssertNotEqual(process.terminationStatus, 0,
                          "the scan must refuse a drifted tree — it exited 0 instead (unwired)")
        XCTAssertTrue(output.contains("swift-onnxruntime") && output.contains("drifted"),
                      "the refusal names the dependency drift: \(output)")
        XCTAssertTrue(output.contains("PRIVATE KEY"),
                      "the refusal names the planted secret: \(output)")
        XCTAssertTrue(output.contains("cb374d") || output.contains("checksum consensus"),
                      "the refusal names the broken checksum consensus: \(output)")
        print("     hardening: security-scan refuses the drifted tree (pin drift + planted key + broken consensus)")
    }

    /// The pin consensus, proven in-process too: Package.resolved matches
    /// the known-good snapshot byte-for-byte on identity/revision/version,
    /// and the NER artifact's three SHA-256 pins agree across ModelCatalog,
    /// NERArtifact, and the snapshot — the same consensus the script
    /// proves, through a second, independent reader.
    func supplyChainPinsAgreeAcrossIndependentWitnesses() throws {
        let repoRoot = hardeningRepoRoot()
        let resolved = try JSONSerialization.jsonObject(
            with: Data(contentsOf: repoRoot.appendingPathComponent("Package.resolved")))
        let snapshot = try JSONSerialization.jsonObject(
            with: Data(contentsOf: repoRoot.appendingPathComponent("tools/security-scan-known-good.json")))
        let resolvedPins = try XCTUnwrap((resolved as? [String: Any])?["pins"] as? [[String: Any]])
        let snapshotPackages = try XCTUnwrap((snapshot as? [String: Any])?["packages"] as? [[String: Any]])
        XCTAssertEqual(resolvedPins.count, snapshotPackages.count,
                       "the snapshot and Package.resolved carry the same number of dependencies")
        for pin in resolvedPins {
            let identity = try XCTUnwrap(pin["identity"] as? String)
            let state = try XCTUnwrap(pin["state"] as? [String: Any])
            guard let known = snapshotPackages.first(where: { ($0["identity"] as? String) == identity }) else {
                return XCTFail("dependency \(identity) resolved but absent from the known-good snapshot")
            }
            XCTAssertEqual(state["revision"] as? String, known["revision"] as? String,
                           "\(identity): revision drift between Package.resolved and the snapshot")
            XCTAssertEqual(state["version"] as? String, known["version"] as? String,
                           "\(identity): version drift between Package.resolved and the snapshot")
        }
        // The NER artifact's checksum consensus.
        let snapshotPins = try XCTUnwrap((snapshot as? [String: Any])?["nerArtifactSHA256"] as? [String: String])
        let catalogPins = try XCTUnwrap(ModelCatalog.pinned.first { $0.kind == .nerClassifier })
            .files.reduce(into: [String: String]()) { $0[$1.name] = $1.sha256 }
        // The consensus set is the app probe's REQUIRED files; the
        // catalog may pin STRICTER (extra files) — the required set must
        // be present in both, with identical digests everywhere.
        let required = Set(OnnxNERProvider.pinnedArtifactSHA256.keys)
        for file in required {
            XCTAssertTrue(catalogPins[file] != nil,
                          "ModelCatalog must pin the required artifact file \(file)")
            XCTAssertTrue(snapshotPins[file] != nil,
                          "the snapshot must pin the required artifact file \(file)")
        }
        for (file, sha) in snapshotPins {
            XCTAssertEqual(catalogPins[file], sha, "ModelCatalog's pin for \(file) matches the snapshot")
            XCTAssertEqual(OnnxNERProvider.pinnedArtifactSHA256[file], sha,
                           "NERArtifact's pin for \(file) matches the snapshot")
        }
        print("     hardening: pin consensus — \(resolvedPins.count) dependency pin(s) and \(required.count) required artifact checksum(s) agree across all witnesses")
    }

    // MARK: - Honest perf caps

    /// The tightened budgets stay tight: the pipeline cap pinned at its
    /// 2026-10-16 measured value (25 ms — median×3/p99×2 formula below),
    /// and this suite's NER and retrieval caps at theirs. A budget
    /// loosened to hide a regression is this check's red.
    func perfTightenedBudgetsStayTight() {
        XCTAssertEqual(PerfBudget.pipelineFailMS, 25,
                       "the pipeline fail budget is the measured 2026-10-16 cap (was 50 in the 5x era); re-tighten with a fresh measurement, never by editing this pin silently")
        XCTAssertLessThanOrEqual(PerfBudget.pipelineFailMS, 25,
                                 "the pipeline budget may not drift above the measured cap")
        XCTAssertLessThanOrEqual(Self.nerRulesFailMS, 10,
                                 "the NER rules budget may not drift above its measured cap (10 ms)")
        XCTAssertLessThanOrEqual(Self.corpusRetrievalFailMS, 20,
                                 "the corpus retrieval budget may not drift above its measured cap (20 ms)")
    }

    /// Measured 2026-10-16 (this machine): NER rules detection median
    /// 2.4 ms, p99 4.0 ms over the G2 corpus; cap = median×3 / p99×2,
    /// rounded up — 10 ms.
    static let nerRulesFailMS: Double = 10
    /// Measured 2026-10-16 (this machine): KnowledgeBase.ask median
    /// 4.0 ms, p99 9.9 ms over the bundled corpus; cap = median×3 /
    /// p99×2, rounded up — 20 ms.
    static let corpusRetrievalFailMS: Double = 20

    /// The deterministic NER floor (the rules pass every de-ID runs)
    /// fits a MEASURED budget with pinned p99 headroom.
    func perfNERRulesPassFitsMeasuredBudget() throws {
        let passages = DeIdEvalCorpus.passages
        XCTAssertGreaterThanOrEqual(passages.count, 100, "the NER budget corpus must stay substantial")
        for passage in passages { _ = DeIdentifier.detect(text: passage.text) }  // warm-up
        var samples: [Double] = []
        for _ in 0..<3 {
            for passage in passages {
                samples.append(measureMS { _ = DeIdentifier.detect(text: passage.text) })
            }
        }
        let sample = PerfSample(values: samples)
        print("     hardening: NER rules pass over G2 (\(passages.count) passages ×3) median \(String(format: "%.2f", sample.median)) ms, p99 \(String(format: "%.2f", sample.p99)) ms (fail threshold \(Self.nerRulesFailMS) ms, honest cap \(Self.honestBudget(median: sample.median, p99: sample.p99)) ms)")
        XCTAssertLessThan(sample.median, Self.nerRulesFailMS,
                          "the NER rules median must stay under its measured cap")
        XCTAssertLessThan(sample.p99, Self.nerRulesFailMS,
                          "the NER rules p99 must hold headroom under the cap — tight, never aspirational")
    }

    /// Corpus retrieval (KnowledgeBase.ask — the same algorithm
    /// CorpusManager.ask delegates to) fits a MEASURED budget with pinned
    /// p99 headroom.
    func perfCorpusRetrievalFitsMeasuredBudget() {
        let questions = [
            "what dressing follows carpal tunnel release",
            "when is a drain removed after augmentation",
            "antibiotic choice after clean surgery",
            "seroma surveillance",
            "what EBL is expected for mastopexy",
            "tourniquet time limits",
            "discharge criteria after body contouring",
            "silicone implant follow-up imaging",
            "who screens for DVT",
            "nothing matches this zebra question about quarks",
        ]
        for question in questions { _ = KnowledgeBase.ask(question) }  // warm-up
        var samples: [Double] = []
        for _ in 0..<6 {
            for question in questions {
                samples.append(measureMS { _ = KnowledgeBase.ask(question) })
            }
        }
        let sample = PerfSample(values: samples)
        print("     hardening: corpus retrieval (\(questions.count) questions ×6 over \(KnowledgeBase.documents.count) docs) median \(String(format: "%.2f", sample.median)) ms, p99 \(String(format: "%.2f", sample.p99)) ms (fail threshold \(Self.corpusRetrievalFailMS) ms, honest cap \(Self.honestBudget(median: sample.median, p99: sample.p99)) ms)")
        XCTAssertLessThan(sample.median, Self.corpusRetrievalFailMS,
                          "corpus retrieval median must stay under its measured cap")
        XCTAssertLessThan(sample.p99, Self.corpusRetrievalFailMS,
                          "corpus retrieval p99 must hold headroom under the cap")
    }

    /// The pipeline budget, re-measured by the same discipline the cap
    /// was pinned with: the PerfChecks check enforces the threshold;
    /// THIS check proves the threshold still has real p99 headroom on a
    /// live measurement, i.e. the cap is tight but not aspirational.
    func perfPipelineCapHolds99thPercentileHeadroom() {
        let fixtures = OpNoteEvalHarness.fixtures
        for fixture in fixtures {  // warm-up
            let parse = ScribeEngine.begin(dictation: fixture.dictation)
            _ = ScribeEngine.note(from: parse)
            _ = ScribeEngine.coding(from: parse)
            _ = ScribeEngine.teachingCopy(from: parse)
        }
        var samples: [Double] = []
        for _ in 0..<3 {
            for fixture in fixtures {
                samples.append(measureMS {
                    let parse = ScribeEngine.begin(dictation: fixture.dictation)
                    _ = ScribeEngine.note(from: parse)
                    _ = ScribeEngine.coding(from: parse)
                    _ = ScribeEngine.teachingCopy(from: parse)
                })
            }
        }
        let sample = PerfSample(values: samples)
        let honest = Self.honestBudget(median: sample.median, p99: sample.p99)
        print("     hardening: pipeline re-measured median \(String(format: "%.2f", sample.median)) ms, p99 \(String(format: "%.2f", sample.p99)) ms — honest cap \(honest) ms, pinned threshold \(PerfBudget.pipelineFailMS) ms")
        XCTAssertLessThanOrEqual(PerfBudget.pipelineFailMS, honest + 5,
                                 "the pinned pipeline cap must stay within one rounding step of the honest measured cap (pin \(PerfBudget.pipelineFailMS), honest \(honest))")
        XCTAssertLessThan(sample.p99, PerfBudget.pipelineFailMS,
                          "the pipeline p99 must hold headroom under the pinned cap")
    }

    // MARK: - Scan plumbing

    private func hardeningRepoRoot() -> URL {
        URL(fileURLWithPath: #filePath)  // …/Sources/surgeon-checks/HardeningChecks.swift
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    @discardableResult
    private func runSecurityScan(root: URL) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [hardeningRepoRoot().appendingPathComponent("tools/security-scan.sh").path,
                             "--root", root.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let output = String(data: data, encoding: .utf8) ?? ""
        guard process.terminationStatus == 0 else {
            throw CheckAssertionError(message: "tools/security-scan.sh exited \(process.terminationStatus) on \(root.path):\n\(output)")
        }
        return output
    }

    static let __hardeningCheckSet = CheckSet(
        suite: "HardeningChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "fuzzParserSurvivesTenThousandHostileDictations") { try $0.fuzzParserSurvivesTenThousandHostileDictations() },
            .init(name: "fuzzParserBatteryIsDeterministicAndReproducible") { try $0.fuzzParserBatteryIsDeterministicAndReproducible() },
            .init(name: "fuzzLicenseLoaderRefusesEveryHostileFileWithASentence") { try $0.fuzzLicenseLoaderRefusesEveryHostileFileWithASentence() },
            .init(name: "fuzzCorpusIngesterRefusesHostileBytesWithSentences") { try $0.fuzzCorpusIngesterRefusesHostileBytesWithSentences() },
            .init(name: "fuzzModelArtifactLoaderRefusesHostileFilesNeverLoads") { try $0.fuzzModelArtifactLoaderRefusesHostileFilesNeverLoads() },
            .init(name: "soakThousandMixedOperationsZeroFailuresBoundedMemory") { try $0.soakThousandMixedOperationsZeroFailuresBoundedMemory() },
            .init(name: "soakAutosaveStormFiveHundredKeepsJournalBounded") { try $0.soakAutosaveStormFiveHundredKeepsJournalBounded() },
            .init(name: "supplyChainScanRunsCleanOnTheTree") { try $0.supplyChainScanRunsCleanOnTheTree() },
            .init(name: "supplyChainScanRefusesDriftedTreeNotSilentlyPasses") { try $0.supplyChainScanRefusesDriftedTreeNotSilentlyPasses() },
            .init(name: "supplyChainPinsAgreeAcrossIndependentWitnesses") { try $0.supplyChainPinsAgreeAcrossIndependentWitnesses() },
            .init(name: "perfTightenedBudgetsStayTight") { $0.perfTightenedBudgetsStayTight() },
            .init(name: "perfNERRulesPassFitsMeasuredBudget") { try $0.perfNERRulesPassFitsMeasuredBudget() },
            .init(name: "perfCorpusRetrievalFitsMeasuredBudget") { $0.perfCorpusRetrievalFitsMeasuredBudget() },
            .init(name: "perfPipelineCapHolds99thPercentileHeadroom") { $0.perfPipelineCapHolds99thPercentileHeadroom() },
        ])
}

// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import CryptoKit
import Foundation
import MedKitNER
import SurgeonKit

/// ClinicalEntityChecks — the OpenMed 3 battery's contract, pinned the
/// way the PII seam taught us: checksums, tri-state refusal, honest
/// degradation, and a UI that never lets model output pretend to be
/// the note's truth.
extension SurgeonChecks {

    private func clinicalSource(_ relative: String) throws -> String {
        try String(contentsOf: URL(fileURLWithPath: relative), encoding: .utf8)
    }

    /// The battery carries three detectors, each with a SHA-256 pin per
    /// required file — the same discipline as the PII artifact. When
    /// the artifacts are present on THIS machine, the pinned hashes
    /// must equal the bytes on disk (drift = refusal, never a load).
    func testBatteryPinsMatchBytesOnDiskWhenPresent() throws {
        for detector in ClinicalEntityBattery.detectors {
            let modelURL = detector.directory.appendingPathComponent("model.onnx")
            guard FileManager.default.fileExists(atPath: modelURL.path) else { continue }
            let data = try Data(contentsOf: modelURL)
            let actual = SHA256.hash(data: data)
                .map { String(format: "%02x", $0) }
                .joined()
            XCTAssertEqual(actual, detector.sha256["model.onnx"],
                           "\(detector.domain): pinned model.onnx hash must equal the bytes on disk")
        }
    }

    /// Tri-state refusal: an absent artifact reports .absent naming the
    /// missing files; a tampered one reports .hashMismatch. Never a
    /// load, never a crash, never a fallback.
    func testBatteryRefusesAbsentAndDriftedArtifacts() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("clinical-entity-checks-\(UUID().uuidString)")
        let dir = tmp.appendingPathComponent("drifted-detector")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for f in ClinicalEntityBattery.requiredFiles {
            try "stale-bytes".data(using: .utf8)!.write(to: dir.appendingPathComponent(f))
        }
        defer { try? FileManager.default.removeItem(at: tmp) }

        let empty = tmp.appendingPathComponent("empty-detector")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        guard case .absent(_, _, let missing) = ClinicalEntityBattery.probe(
            directory: empty, domain: .disease, sha256: ["model.onnx": "00"]) else {
            XCTFail("empty directory must probe .absent"); return
        }
        XCTAssertEqual(missing.sorted(), ClinicalEntityBattery.requiredFiles.sorted())

        guard case .hashMismatch(_, _, let files) = ClinicalEntityBattery.probe(
            directory: dir, domain: .anatomy,
            sha256: ["model.onnx": "00", "tokenizer.json": "00", "id2label.json": "00"]) else {
            XCTFail("tampered directory must probe .hashMismatch"); return
        }
        XCTAssertEqual(files.sorted(), ClinicalEntityBattery.requiredFiles.sorted())
    }

    /// The deterministic floor is untouchable: extraction on a machine
    /// without verified artifacts returns NOTHING — capability
    /// degrades, correctness never.
    func testExtractionRefusesWithoutVerifiedArtifacts() throws {
        let battery = try clinicalSource("Sources/MedKitNER/ClinicalEntityBattery.swift")
        let guardPresent = battery.contains("guard allVerified() else { return [] }")
        XCTAssertTrue(guardPresent, "extract() must refuse outright when the battery is not verified")
    }

    /// Fresh parse, fresh candidates — wired at the one true parse
    /// point, reading the DICTATION (never the edited note), so model
    /// claims stay anchored to what the surgeon said.
    func testScribeWiresBatteryAtFreshParse() throws {
        let scribe = try clinicalSource("Sources/KestrelSurgicalApp/ScribeModel.swift")
        let wired = scribe.contains("clinicalEntities = ClinicalEntityBattery.extract(from: dictation)")
        XCTAssertTrue(wired, "beginReview refreshes candidates from the dictation")
    }

    /// The review surface states what these chips ARE: model-detected
    /// candidates for review — and says plainly when the battery is
    /// off, in both languages.
    func testReviewSurfacesCandidatesHonestly() throws {
        let review = try clinicalSource("Sources/KestrelSurgicalApp/ReviewView.swift")
        XCTAssertTrue(review.contains("clinicalEntitySection"), "the review renders the section")
        XCTAssertTrue(review.contains(".clinicalEntitiesHeading") && review.contains(".clinicalEntitiesNone"),
                      "heading and empty-state both carry chrome keys")
        let chrome = try clinicalSource("Sources/SurgeonKit/AppChrome.swift")
        for key in ["clinicalEntitiesHeading", "clinicalEntitiesNone"] {
            XCTAssertEqual(chrome.components(separatedBy: "case \(key)\n").count - 1, 1, "key declared once")
            XCTAssertEqual(chrome.components(separatedBy: ".\(key):").count - 1, 2, "EN + ES strings present")
        }
    }

    /// The battery is local-only, like every model path in the product:
    /// no network construct may appear in MedKitNER.
    func testBatteryTouchesNoNetwork() throws {
        let dir = URL(fileURLWithPath: "Sources/MedKitNER", isDirectory: true)
        for file in try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        where file.pathExtension == "swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            for symbol in ["URLSession", "dataTask", "NWConnection", "CFNetwork"] {
                XCTAssertFalse(text.contains(symbol), "\(file.lastPathComponent) is local-only: '\(symbol)' must not appear")
            }
        }
    }

    // MARK: - Suite registration (supervisor-direct, serial build)
    //
    //     SurgeonChecks.__clinicalEntityCheckSet,

    static let __clinicalEntityCheckSet = CheckSet(
        suite: "ClinicalEntityChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testBatteryPinsMatchBytesOnDiskWhenPresent") { try $0.testBatteryPinsMatchBytesOnDiskWhenPresent() },
            .init(name: "testBatteryRefusesAbsentAndDriftedArtifacts") { try $0.testBatteryRefusesAbsentAndDriftedArtifacts() },
            .init(name: "testExtractionRefusesWithoutVerifiedArtifacts") { try $0.testExtractionRefusesWithoutVerifiedArtifacts() },
            .init(name: "testScribeWiresBatteryAtFreshParse") { try $0.testScribeWiresBatteryAtFreshParse() },
            .init(name: "testReviewSurfacesCandidatesHonestly") { try $0.testReviewSurfacesCandidatesHonestly() },
            .init(name: "testBatteryTouchesNoNetwork") { try $0.testBatteryTouchesNoNetwork() },
        ])
}

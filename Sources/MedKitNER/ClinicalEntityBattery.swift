// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import CryptoKit
import Foundation
import SurgeonKit

/// The OpenMed 3 clinical-entity battery (ADR-004's seam, extended):
/// three task-specific detectors — disease, anatomy, chemical/pharma —
/// each an operator-owned ONNX artifact beside the PII model, each
/// checksum-pinned, each loaded through the SAME OnnxNERProvider.
/// Together they lift labeled clinical entities (problems, anatomy,
/// medications/materials) out of the dictation for the surgeon to
/// review — candidates only, never auto-entered; the deterministic
/// rules floor is untouched and remains correct without any artifact.
///
/// Doctrine carried over from the PII seam exactly: absent or
/// hash-mismatched artifacts REFUSE (never load, never crash, never a
/// silent fallback); the app states what is missing and the pipeline
/// runs on without model assist.
public enum ClinicalEntityDomain: String, Sendable, Codable, CaseIterable, Identifiable {
    case disease
    case anatomy
    case chemical

    public var id: String { rawValue }
}

/// One model-detected clinical entity, surfaced for review: the domain
/// that found it and its text. No confidence theater — the span's
/// presence IS the detector's claim, and the surgeon's acceptance is
/// the only act that matters.
public struct ClinicalEntityCandidate: Sendable, Hashable, Identifiable, Codable {
    public let domain: ClinicalEntityDomain
    public let text: String

    public var id: String { "\(domain.rawValue):\(text)" }

    public init(domain: ClinicalEntityDomain, text: String) {
        self.domain = domain
        self.text = text
    }
}

/// The tri-state truth per battery artifact — the same vocabulary the
/// PII seam established, per detector.
public enum BatteryArtifactState: Sendable, Equatable {
    case verified(domain: ClinicalEntityDomain, path: String)
    case absent(domain: ClinicalEntityDomain, path: String, missing: [String])
    case hashMismatch(domain: ClinicalEntityDomain, path: String, files: [String])
}

/// The battery: three detectors, one seam.
public enum ClinicalEntityBattery {

    /// One detector descriptor: where its artifact lives and the
    /// pinned SHA-256 per required file (recorded 2026-10-16 from
    /// OpenMed's onnx-android INT8 exports; the gate's
    /// ClinicalEntityChecks pins the same values independently).
    public struct Detector: Sendable {
        public let domain: ClinicalEntityDomain
        public let directoryName: String
        public let sha256: [String: String]

        public var directory: URL {
            FileManager.default
                .homeDirectoryForCurrentUser
                .appendingPathComponent("KimiK3_Nvidia/models/\(directoryName)")
        }
    }

    public static let requiredFiles = ["model.onnx", "tokenizer.json", "id2label.json"]

    public static let detectors: [Detector] = [
        Detector(
            domain: .disease,
            directoryName: "OpenMed-NER-DiseaseDetect-SuperClinical-434M-v1-onnx-android",
            sha256: [
                "model.onnx": "1136ea19ae5aaa9bfd6bfdf3c0e5c1a594935694b0abbdab2855e352f597df75",
                "tokenizer.json": "ccab0d2b1c2aec656e37e1f5a3bc8a71e64186f221717059852bfc1c99829d59",
                "id2label.json": "78ae52aff228715e1e8aa6ca2f8da7a63709486222d404a251340b0d9d756ecc",
            ]),
        Detector(
            domain: .anatomy,
            directoryName: "OpenMed-NER-AnatomyDetect-SuperClinical-141M-v1-onnx-android",
            sha256: [
                "model.onnx": "95654023d0cf6eca476b23a05a0d83cd79ea35ed7ba82bcc3527258e78b101bb",
                "tokenizer.json": "ccab0d2b1c2aec656e37e1f5a3bc8a71e64186f221717059852bfc1c99829d59",
                "id2label.json": "b9770fd9f245621aadc5ef688b959b1b493672414c0883d69f218e8f9263d483",
            ]),
        Detector(
            domain: .chemical,
            directoryName: "OpenMed-NER-ChemicalDetect-TinyMed-135M-v1-onnx-android",
            sha256: [
                "model.onnx": "2de126d7984c0b9e1cc61a6ae3bdd4f50b925ccc04899e9b8988d4a66b33c6c3",
                "tokenizer.json": "4e8d2533b6e39afe137ac1ff84390ef303f71f9c257aab2df09f4c6a62d08bf3",
                "id2label.json": "c7200b2d6f1b15d4f3600f57e65a44f9973f327ae88bfc4a7da3fc51d8af28e6",
            ]),
    ]

    /// Probe one directory against one pin set. Pure: reads the disk,
    /// hashes bytes, decides. No network, no session, no fallback.
    public static func probe(directory: URL, domain: ClinicalEntityDomain,
                             sha256: [String: String]) -> BatteryArtifactState {
        let missing = requiredFiles
            .filter { !FileManager.default.fileExists(atPath: directory.appendingPathComponent($0).path) }
        guard missing.isEmpty else {
            return .absent(domain: domain, path: directory.path, missing: missing)
        }
        var drifted: [String] = []
        for (file, pinned) in sha256.sorted(by: { $0.key < $1.key }) {
            guard let data = try? Data(contentsOf: directory.appendingPathComponent(file)) else {
                drifted.append(file)
                continue
            }
            let actual = SHA256.hash(data: data)
                .map { String(format: "%02x", $0) }
                .joined()
            if actual != pinned { drifted.append(file) }
        }
        return drifted.isEmpty
            ? .verified(domain: domain, path: directory.path)
            : .hashMismatch(domain: domain, path: directory.path, files: drifted)
    }

    /// Probe every detector's artifact.
    public static func states() -> [BatteryArtifactState] {
        detectors.map { detector in
            probe(directory: detector.directory, domain: detector.domain, sha256: detector.sha256)
        }
    }

    /// True only when EVERY detector's artifact is verified present.
    public static func allVerified() -> Bool {
        states().allSatisfy {
            if case .verified = $0 { return true }
            return false
        }
    }

    /// Run the battery over `text`. Loads each detector's session on
    /// demand. Any detector that fails to load or run yields NO
    /// candidates from that domain — capability degrades, never
    /// correctness. Output is deduplicated and sorted: deterministic
    /// for a deterministic input.
    /// Loaded sessions, cached per detector directory: the three
    /// artifacts total ~1.8 GB — constructing sessions per extraction
    /// re-mapped all of it on every fresh parse (a multi-second UI
    /// stall shipped as a feature). Cache once, reuse forever.
    @MainActor private static var sessionCache: [String: OnnxNERProvider] = [:]
    private static let cacheLock = NSLock()

    @MainActor static func cachedProvider(for directory: URL) -> OnnxNERProvider? {
        cacheLock.lock(); defer { cacheLock.unlock() }
        if let hit = sessionCache[directory.path] { return hit }
        guard let provider = try? OnnxNERProvider(directory: directory) else { return nil }
        sessionCache[directory.path] = provider
        return provider
    }

    @MainActor public static func extract(from text: String) -> [ClinicalEntityCandidate] {
        guard allVerified() else { return [] }
        var out: Set<ClinicalEntityCandidate> = []
        for detector in detectors {
            guard let provider = cachedProvider(for: detector.directory) else { continue }
            for span in provider.findPII(text) {
                out.insert(ClinicalEntityCandidate(domain: detector.domain, text: span.text))
            }
        }
        return out
            .sorted { ($0.domain.rawValue, $0.text) < ($1.domain.rawValue, $1.text) }
    }
}

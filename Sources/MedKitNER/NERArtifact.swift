// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: Apache-2.0

// Mission 2.6 — the artifact state surface. The app shows the operator
// the truth about the operator-owned NER artifact: absent, present but
// not the pinned bytes, or present AND verified against the pinned
// SHA-256 fingerprints. The probe NEVER fetches, NEVER downloads, and
// NEVER instantiates a session — verification is hash-against-disk
// (ADR-004 §3), and the app loads a provider only from `.verified`.
//
// The pins live here — next to the provider that loads the artifact —
// as the app surface's verification source. surgeon-checks keeps its
// own private copy (NERModelChecks.pinnedArtifactHashes) as the gate's
// INDEPENDENT witness: a drift between the two pins is a finding in
// itself, not a silent pass.
import CryptoKit
import Foundation

/// The tri-state truth about the operator-owned NER artifact. There is
/// deliberately no fourth state: "absent" is honest and safe (the rules
/// own everything), and a present artifact either matches the pinned
/// bytes or it does not — there is no "close enough".
/// bytes or it does not — there is no "close enough".
public enum NERArtifactState: Equatable, Sendable {
    /// The artifact directory does not carry every required file. Rules
    /// protection is complete; the UI says "not installed" and names
    /// the expected path. Never a crash, never a fallback model.
    case absent(path: String, missing: [String])
    /// Files exist but at least one does not hash to its pin. The app
    /// refuses to load the model (silent artifact drift is a security
    /// boundary, not an inconvenience); rules still own everything.
    case presentHashMismatch(path: String, files: [String])
    /// Every required file is present and hashes to its pin.
    case verified(path: String)
}

extension OnnxNERProvider {

    /// The pinned SHA-256 per required file — the fingerprints the app
    /// surface verifies against (recorded 2026-10-15 from OpenMed's
    /// onnx-android export; the gate's NERModelChecks pins the same
    /// values independently).
    public static let pinnedArtifactSHA256: [String: String] = [
        "model.onnx": "09d2eee113d30e44e8b4d8b43f53d3d93060002ea1331afd435086bf3ec81247",
        "tokenizer.json": "cb374d6bc042c22455946f4e09a89d29882a199fdaf8fb25be00dc8b8857a448",
        "id2label.json": "40f57c6fa3d84775c7d3cd58d6ef3c4736250261f08572cbbaef1290b577c898",
    ]

    /// Probe the artifact at `directory` (nil = `defaultModelDirectory`).
    /// Pure: reads the disk, hashes bytes, decides. No network, no
    /// session, no fallback — the caller decides what to SHOW, the
    /// probe decides what IS.
    public static func artifactState(at directory: URL? = nil) -> NERArtifactState {
        let dir = directory ?? defaultModelDirectory
        let paths = requiredFiles.map { dir.appendingPathComponent($0) }
        let missing = paths
            .filter { !FileManager.default.fileExists(atPath: $0.path) }
            .map(\.lastPathComponent)
        guard missing.isEmpty else {
            return .absent(path: dir.path, missing: missing)
        }
        var drifted: [String] = []
        for (file, pinned) in pinnedArtifactSHA256.sorted(by: { $0.key < $1.key }) {
            guard let data = try? Data(contentsOf: dir.appendingPathComponent(file)) else {
                drifted.append(file)
                continue
            }
            let actual = SHA256.hash(data: data)
                .map { String(format: "%02x", $0) }
                .joined()
            if actual != pinned {
                drifted.append(file)
            }
        }
        guard drifted.isEmpty else {
            return .presentHashMismatch(path: dir.path, files: drifted)
        }
        return .verified(path: dir.path)
    }
}

// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation
@testable import SurgeonKit

// Release assembly checks (1.0.0-rc1). A release here is a repository
// state, not just a tag: VERSION is the single version source that
// make-app.sh stamps into the bundle, dist/ is the BUILD OUTPUT of
// make-app.sh (untracked and gitignored since mission 5.4 — the gate
// verifies the bundle actually built on this machine; run ./make-app.sh
// before the gate on a fresh clone), and dist/INSTALL.txt is the
// distribution posture (ad-hoc signing, one quarantine-clear command).
// These checks fail the gate when any of those drift apart:
//
// - a VERSION the packaging script would refuse (exactly what happened
//   when 1.0.0-rc1 met a 0.3.0-era rule with no pre-release suffix);
// - a version bump without a repackage (dist bundle stamped with a
//   version that is no longer the repo's);
// - a bundle that lost its universal (arm64+x86_64) shape;
// - install notes that stop telling the recipient how to clear the
//   quarantine flag on an ad-hoc signed build.

extension SurgeonChecks {

    // MARK: - Release fixtures

    private var releaseRepoRoot: URL {
        URL(fileURLWithPath: #filePath)  // …/Sources/surgeon-checks/ReleaseChecks.swift
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    /// The checked-in version source, trimmed — the exact bytes make-app.sh
    /// reads with `VERSION=$(<VERSION)`.
    private func versionFileContents() throws -> String {
        let raw = try String(contentsOf: releaseRepoRoot.appendingPathComponent("VERSION"), encoding: .utf8)
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The ERE make-app.sh validates VERSION against, lifted verbatim out of
    /// the script so the rule can never drift from what ships the bundle.
    /// Dynamic by construction (a future script edit must re-prove itself),
    /// so it compiles with error handling — not `RegexLiteral.literal`.
    private func packagingVersionPattern() throws -> NSRegularExpression {
        let script = try String(contentsOf: releaseRepoRoot.appendingPathComponent("make-app.sh"), encoding: .utf8)
        guard let line = script.split(separator: "\n").first(where: { $0.contains("=~") }),
              let match = line.range(of: "=~ "),
              let end = line.range(of: " ]];", range: match.upperBound..<line.endIndex)
        else {
            throw CheckAssertionError(message: "make-app.sh no longer carries a '~=' VERSION validation rule to lift")
        }
        let pattern = String(line[match.upperBound..<end.lowerBound])
        return try NSRegularExpression(pattern: pattern)
    }

    private func distBundleURL() -> URL {
        releaseRepoRoot.appendingPathComponent("dist/Kestrel Surgical.app")
    }

    /// Runs `/usr/bin/lipo -info <binary>` and returns its stdout.
    private func lipoInfo(for binary: URL) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/lipo")
        process.arguments = ["-info", binary.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw CheckAssertionError(message: "lipo -info exited \(process.terminationStatus) for \(binary.path)")
        }
        return String(data: data, encoding: .utf8) ?? ""
    }

    // MARK: - Release checks

    /// The checked-in VERSION must satisfy make-app.sh's own validation rule
    /// — otherwise the version source and the packager disagree and the
    /// release cannot be assembled. (Regression proven live: the 0.3.0-era
    /// rule `^[0-9]+\.[0-9]+(\.[0-9]+)?$` refused `1.0.0-rc1`.)
    func testVersionFileSatisfiesThePackagingRule() throws {
        let version = try versionFileContents()
        XCTAssertFalse(version.isEmpty, "VERSION at the repo root is empty")
        let pattern = try packagingVersionPattern()
        let full = NSRange(version.startIndex..., in: version)
        let matches = pattern.matches(in: version, range: full)
        XCTAssertTrue(matches.count == 1 && matches[0].range.length == full.length,
                      "VERSION '\(version)' does not satisfy make-app.sh's validation rule — the packaging script would refuse to ship it")
    }

    /// The shipped bundle must be stamped with exactly the repo's current
    /// VERSION — a bump without a repackage ships a mislabeled artifact.
    func testDistBundleIsStampedWithTheCurrentVersion() throws {
        let version = try versionFileContents()
        let plistURL = distBundleURL().appendingPathComponent("Contents/Info.plist")
        guard FileManager.default.fileExists(atPath: plistURL.path) else {
            print("SKIP testDistBundleIsStampedWithTheCurrentVersion: no built bundle — run ./make-app.sh before a release gate (fresh-clone friendly)")
            return
        }
        let data = try Data(contentsOf: plistURL)
        let plist = try XCTUnwrap(try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
                                  "dist Info.plist is not a dictionary")
        XCTAssertEqual(plist["CFBundleShortVersionString"] as? String, version,
                       "dist bundle short version must equal the VERSION file")
        XCTAssertEqual(plist["CFBundleVersion"] as? String, version,
                       "dist bundle version must equal the VERSION file")
    }

    /// The shipped binary must stay universal (arm64 + x86_64) — make-app.sh
    /// refuses to package a thin one; this pins the artifact that actually
    /// sits in dist/ afterwards.
    func testDistBinaryIsUniversal() throws {
        let binary = distBundleURL().appendingPathComponent("Contents/MacOS/KestrelSurgicalApp")
        guard FileManager.default.fileExists(atPath: binary.path) else {
            print("SKIP testDistBinaryIsUniversal: no built bundle — run ./make-app.sh before a release gate (fresh-clone friendly)")
            return
        }
        let info = try lipoInfo(for: binary)
        XCTAssertTrue(info.contains("arm64"), "dist binary is missing the arm64 slice: \(info)")
        XCTAssertTrue(info.contains("x86_64"), "dist binary is missing the x86_64 slice: \(info)")
    }

    /// INSTALL.txt must keep telling the recipient the real distribution
    /// posture: ad-hoc signed (no Developer ID) with the one quarantine-clear
    /// command — without it, the app shows as "damaged" and the fix is a
    /// mystery.
    func testInstallNotesKeepTheAdHocDistributionPosture() throws {
        let url = releaseRepoRoot.appendingPathComponent("dist/INSTALL.txt")
        guard FileManager.default.fileExists(atPath: url.path) else {
            print("SKIP testInstallNotesKeepTheAdHocDistributionPosture: no built bundle — run ./make-app.sh before a release gate (fresh-clone friendly)")
            return
        }
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(text.contains("xattr -cr"),
                      "INSTALL.txt must carry the quarantine-clear command")
        XCTAssertTrue(text.lowercased().contains("ad-hoc"),
                      "INSTALL.txt must state the ad-hoc signing posture")
        XCTAssertTrue(text.lowercased().contains("developer id") && text.lowercased().contains("no"),
                      "INSTALL.txt must say no Developer ID account is involved")
    }

    static let __releaseCheckSet = CheckSet(
        suite: "ReleaseChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testVersionFileSatisfiesThePackagingRule") { try $0.testVersionFileSatisfiesThePackagingRule() },
            .init(name: "testDistBundleIsStampedWithTheCurrentVersion") { try $0.testDistBundleIsStampedWithTheCurrentVersion() },
            .init(name: "testDistBinaryIsUniversal") { try $0.testDistBinaryIsUniversal() },
            .init(name: "testInstallNotesKeepTheAdHocDistributionPosture") { try $0.testInstallNotesKeepTheAdHocDistributionPosture() },
        ])
}

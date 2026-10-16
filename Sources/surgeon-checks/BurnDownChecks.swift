// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation
@testable import SurgeonKit

// Mission 5.4 — open-finding burn-down + wave debt. Each check is the
// confirmer for one burn-down action; none of them re-proves what another
// suite already owns:
//
// - the wave-debt sweep: none of the three debt-marker words may live in Swift
//   source comments (the three pre-existing hits are Spanish UI
//   copy meaning "all/everything" — string literals, not comments);
// - the dist hygiene: dist/ is the BUILD OUTPUT of make-app.sh, never
//   repo content — untracked, gitignored, and no tracked file above a
//   1 MB blob ceiling (the largest legitimate tracked file is a 196 KB
//   PDF; the untracked dylib was 54 MB);
// - F11 upgraded from accepted-untested to pinned: the loopback
//   validator's strict-allow edge forms are driven through the real
//   validatedEndpoint seam;
// - F12 fixed by disclosure: SECURITY.md must name every network surface
//   and the three accepted residuals (F6/F7/F11) beside the loopback
//   claim;
// - mission 5.3's evidence held in the gate (SOURCE PIN, named as such:
//   it proves the publisher script's shape, not a notarized artifact —
//   no Developer ID exists yet).

extension SurgeonChecks {

    // MARK: - Burn-down fixtures

    private var burnRepoRoot: URL {
        URL(fileURLWithPath: #filePath)  // …/Sources/surgeon-checks/BurnDownChecks.swift
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    /// Every .swift file under Sources/, recursively.
    private func swiftSources() throws -> [URL] {
        let base = burnRepoRoot.appendingPathComponent("Sources")
        guard let walker = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil) else {
            throw CheckAssertionError(message: "cannot enumerate \(base.path)")
        }
        return walker.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
    }

    /// The comment region of one line: everything after `//` when the
    /// line carries one, or the whole line when it is a doc/`*` comment
    /// continuation. String literals (Spanish copy meaning "everything") are not
    /// comment regions, which is exactly the split the sweep wants: debt
    /// markers are a comment convention.
    private func commentRegion(of line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("//") { return trimmed }
        if trimmed.hasPrefix("*") { return trimmed }
        if let range = line.range(of: "//") { return String(line[range.lowerBound...]) }
        return nil
    }

    /// `/usr/bin/git -C <repo> <args>`; returns (stdout, exitStatus).
    private func git(_ args: [String]) throws -> (String, Int32) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-C", burnRepoRoot.path] + args
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (String(data: data, encoding: .utf8) ?? "", process.terminationStatus)
    }

    // MARK: - Burn-down checks

    /// Wave-debt sweep (criterion 2): Sources/ carries zero debt-marker
    /// markers in code comments. Anything found is debt that was neither
    /// resolved nor scheduled — the gate refuses silent accumulation.
    func testSourcesCarryNoDebtMarkers() throws {
        let marker = try NSRegularExpression(pattern: "TO" + "DO|FIX" + "ME|HA" + "CK")
        var offenders: [String] = []
        for file in try swiftSources() {
            let text = try String(contentsOf: file, encoding: .utf8)
            for (index, line) in text.split(separator: "\n").enumerated() {
                guard let comment = commentRegion(of: String(line)) else { continue }
                let range = NSRange(comment.startIndex..., in: comment)
                if marker.firstMatch(in: comment, range: range) != nil {
                    offenders.append("\(file.lastPathComponent):\(index + 1)")
                }
            }
        }
        XCTAssertTrue(offenders.isEmpty,
                      "debt markers in Swift comments — resolve or schedule them, then clear: \(offenders)")
    }

    /// Dist hygiene (criterion 3): dist/ is untracked build output, and no
    /// tracked file anywhere may exceed the 1 MB blob ceiling — the
    /// 51.6 MB ONNX dylib, the 20 MB DMG, and the 11 MB app binary were
    /// untracked by mission 5.4 (history left intact, files left on disk),
    /// and this pin refuses their return in any shape.
    func testDistStaysUntrackedAndTrackedFilesStayUnderTheBlobCeiling() throws {
        let (listing, status) = try git(["ls-files", "-z"])
        XCTAssertEqual(status, 0, "git ls-files failed in \(burnRepoRoot.path)")
        let tracked = listing.split(separator: "\0").map(String.init).filter { !$0.isEmpty }
        let distPaths = tracked.filter { $0.hasPrefix("dist/") }
        XCTAssertTrue(distPaths.isEmpty,
                      "dist/ is make-app.sh build output, never repo content — untrack with git rm --cached: \(distPaths)")
        let ceiling = 1_000_000
        var oversized: [String] = []
        for path in tracked {
            let url = burnRepoRoot.appendingPathComponent(path)
            guard let size = try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int else { continue }
            if size >= ceiling { oversized.append("\(path) (\(size) bytes)") }
        }
        XCTAssertTrue(oversized.isEmpty,
                      "tracked files at or above the \(ceiling)-byte blob ceiling — binaries/artifacts belong in dist/ (untracked): \(oversized)")
    }

    /// Dist hygiene, ignore half: .gitignore must carry `dist/` line-for-line
    /// and git must actually ignore the bundle make-app.sh builds there.
    func testDistIsIgnoredAsGeneratedBuildOutput() throws {
        let ignoreURL = burnRepoRoot.appendingPathComponent(".gitignore")
        let ignore = try String(contentsOf: ignoreURL, encoding: .utf8)
        XCTAssertTrue(ignore.split(separator: "\n", omittingEmptySubsequences: false).contains("dist/"),
                      ".gitignore must carry the exact line 'dist/'")
        let (_, checkStatus) = try git(["check-ignore", "-q", "dist/Kestrel Surgical.app"])
        XCTAssertEqual(checkStatus, 0,
                       "git check-ignore must accept 'dist/Kestrel Surgical.app' — the built bundle is generated output")
    }

    /// F11 (LOW), upgraded from accepted to pinned: the loopback
    /// validator's edge forms driven through the real seam
    /// (`InferenceProvider.validatedEndpoint`), both directions — the
    /// forms that must REFUSE and the forms that are accepted BY DESIGN
    /// because every address they can reach is loopback. The strict-allow
    /// posture is proven, not incidental.
    func testLoopbackValidatorPinsTheStrictAllowEdgeForms() throws {
        let mustRefuse = [
            "http://0.0.0.0:8080/v1",        // connects to localhost on macOS — not 127/8 syntax
            "http://127.1:8080/v1",           // short octet form
            "http://localhost.:8080/v1",      // trailing dot is not "localhost"
            "http://0x7f000001:8080/v1",      // hex integer IP
            "http://2130706433:8080/v1",      // decimal integer IP
            "http://127.000.000.999/v1",      // leading zeros do not relax the octet range
        ]
        for raw in mustRefuse {
            if case .success = InferenceProvider.validatedEndpoint(raw) {
                XCTFail("'\(raw)' must be refused at the validation seam — it is not strict-allow loopback syntax")
            }
        }
        let mustAccept = [
            "http://127.000.000.001:8080/v1",     // leading-zero octets: every reachable address is 127/8
            "http://surgeon@127.0.0.1:8080/v1",   // userinfo is ignored by URL host parsing; host is loopback
        ]
        for raw in mustAccept {
            guard case .success = InferenceProvider.validatedEndpoint(raw) else {
                XCTFail("'\(raw)' is accepted by design (strict-allow) — the battery must pin it, not lose it")
                continue
            }
        }
    }

    /// F12 (LOW), fixed by disclosure: SECURITY.md must state every network
    /// surface beside the loopback claim (the model-artifact download egress
    /// included) and carry the three accepted residuals durably — the
    /// acceptance must live in the shipped doc, not only in a mission
    /// journal. The stale "one possible network operation" sentence must
    /// stay dead.
    func testSecurityDocDisclosesEveryNetworkSurfaceAndTheAcceptedResiduals() throws {
        let url = burnRepoRoot.appendingPathComponent("docs/SECURITY.md")
        let doc = try String(contentsOf: url, encoding: .utf8)
        XCTAssertFalse(doc.contains("one possible network operation"),
                       "the stale single-network-surface claim must not return — the app has two")
        for phrase in [
            "two network surfaces",
            "huggingface.co",
            "artifact-download egress",
            "modelCall",
            "modelDownload",
            "Known accepted residuals",
            "F6",
            "F7",
            "F11",
        ] {
            XCTAssertTrue(doc.contains(phrase), "docs/SECURITY.md must carry the phrase '\(phrase)'")
        }
    }

    /// Mission 5.3 evidence, held in the gate. SOURCE PIN — named as one:
    /// this proves the publisher script's notarization branch exists and is
    /// self-guarding (identity found → sign, submit, staple; absent → the
    /// stated ad-hoc + SHA-256 channel). It does NOT prove a notarized
    /// artifact exists — no Developer ID does yet.
    func testPublishReleaseNotarizationGateIsSelfArming() throws {
        let url = burnRepoRoot.appendingPathComponent("tools/publish-release.sh")
        let script = try String(contentsOf: url, encoding: .utf8)
        for pin in [
            "security find-identity",
            "Developer ID Application",
            "notarytool submit",
            "stapler staple",
            "AD-HOC",
        ] {
            XCTAssertTrue(script.contains(pin), "tools/publish-release.sh must keep its self-arming notarization shape — missing '\(pin)'")
        }
    }

    static let __burnDownCheckSet = CheckSet(
        suite: "BurnDownChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testSourcesCarryNoDebtMarkers") { try $0.testSourcesCarryNoDebtMarkers() },
            .init(name: "testDistStaysUntrackedAndTrackedFilesStayUnderTheBlobCeiling") { try $0.testDistStaysUntrackedAndTrackedFilesStayUnderTheBlobCeiling() },
            .init(name: "testDistIsIgnoredAsGeneratedBuildOutput") { try $0.testDistIsIgnoredAsGeneratedBuildOutput() },
            .init(name: "testLoopbackValidatorPinsTheStrictAllowEdgeForms") { try $0.testLoopbackValidatorPinsTheStrictAllowEdgeForms() },
            .init(name: "testSecurityDocDisclosesEveryNetworkSurfaceAndTheAcceptedResiduals") { try $0.testSecurityDocDisclosesEveryNetworkSurfaceAndTheAcceptedResiduals() },
            .init(name: "testPublishReleaseNotarizationGateIsSelfArming") { try $0.testPublishReleaseNotarizationGateIsSelfArming() },
        ])
}

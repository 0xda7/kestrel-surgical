// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import CryptoKit
import Foundation
@testable import SurgeonKit

// Mission 4.3 checks — the licensing surface. The exit demo is one
// sentence — load a license, the entitlement shows, no server needed —
// so these checks prove the TRUTH underneath it:
//
// - dual-key validation: a pilot-format keypair generated IN-CHECK
//   signs a license verified through the validator's internal
//   PUBLIC-TEST seam (the shipped pilot key baked in parallel), and
//   the operator's REAL pilot license file, when present, verifies
//   against the SHIPPED baked pilot key (graceful skip when absent —
//   never a hard dependency); production-key licenses stay proven by
//   the pre-existing check-pinned fixture;
// - wrong-key refusal is byte-exact: a third key's signature is trial
//   with the exact sentence, and does not pass even when another pilot
//   key is active through the seam;
// - fail-open-to-trial stays constitutional: absent, empty, malformed,
//   garbage, tampered, expired — every one degrades to trial, never a
//   block, through BOTH the public verdict and the richer inspection;
// - seats decode permissively (absent → 1, carried → as signed) and
//   display honestly (enforcement is display-honest only — stated, not
//   overclaimed);
// - the entitlement display block is pinned line-by-line: licensee
//   VERBATIM (a PILOT licensee's prefix rendered, never stripped),
//   ISO-8601 UTC licensed-until, seats, and WHICH anchor vouched;
// - the EULA gates first use: no record → not accepted (never
//   assumed); acceptance is written, read back, and believed only from
//   disk; a different template version or a damaged record re-presents
//   honestly and never crashes;
// - the EULA summary the sheet renders corresponds section-by-section
//   (headings verbatim) to the SHIPPED docs/LEGAL/EULA-TEMPLATE.md,
//   carries its engineering-template disclaimer, and points at the
//   shipped LICENSE-NOTICE;
// - the license file persists verbatim and the verdict survives the
//   round trip;
// - licensing is local-only (ADR-003): no network construct anywhere
//   in the licensing sources; both public halves stay baked; the test
//   seam stays internal;
// - the surfaces tell the truth: the seventh Settings tab, the pane's
//   data lines, the EULA sheet's no-dismiss gate, and the new chrome
//   vocabulary in both languages.

extension SurgeonChecks {

    // MARK: - Fixtures & helpers

    /// Fixed clock for deterministic verdicts.
    private func licenseISO(_ s: String) -> Date? {
        ISO8601DateFormatter().date(from: s)
    }

    /// Repo-root-relative source reads (the dataLifecycleSource pattern).
    private func licenseSource(_ relative: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
    }

    /// A throwaway directory per fixture (never the operator's real
    /// Application Support stores).
    private func freshLicensingDirectory() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("kestrel-licensing-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Assemble the two-line license file exactly as the operator's
    /// recipe does: claims line, then the base64 signature over the
    /// claims line's exact UTF-8 bytes.
    private func signedLicense(privateKey: Curve25519.Signing.PrivateKey, claimsLine: String) throws -> String {
        let signature = try privateKey.signature(for: Data(claimsLine.utf8))
        return claimsLine + "\n" + signature.base64EncodedString()
    }

    /// A claims line in the canonical sorted-key shape the fixtures use.
    private var pilotVectorClaims: String {
        #"{"expiresAt":"2027-06-30T00:00:00Z","licensee":"PILOT — Generated Vector Clinic","product":"kestrel-surgical","seats":3}"#
    }

    // MARK: - Dual-key validation

    /// Pilot-key acceptance through the PUBLIC-TEST vector: the suite
    /// generates its own pilot-format keypair, signs a license, and
    /// verifies it through the validator's internal seam — proving the
    /// pilot verification path end-to-end without the operator's
    /// private key. The generated key is NOT baked (the public path
    /// refuses it), the shipped production anchor stays active inside
    /// the seam, and the seam never leaks into the public API.
    func testPilotKeyAcceptanceThroughThePublicTestVector() throws {
        let now = try XCTUnwrap(licenseISO("2026-10-20T12:00:00Z"))
        let pilot = Curve25519.Signing.PrivateKey()
        let file = try signedLicense(privateKey: pilot, claimsLine: pilotVectorClaims)

        // Through the seam, against the generated public half: licensed, pilot track.
        let inspection = LicenseValidator.inspect(file, now: now,
                                                  pilotKeys: [pilot.publicKey.rawRepresentation])
        guard case .licensed(let claims) = inspection.entitlement else {
            XCTFail("a pilot-key license inside its window must be licensed, got \(inspection.entitlement)")
            return
        }
        XCTAssertEqual(inspection.track, .pilot, "the pilot anchor's verdict names the pilot track")
        XCTAssertEqual(claims.licensee, "PILOT — Generated Vector Clinic")
        XCTAssertEqual(claims.seats, 3)
        XCTAssertEqual(claims.product, "kestrel-surgical")

        // The same file through the PUBLIC path (shipped keys only): the
        // generated key is not baked, so it is refused — the seam is not
        // a back door.
        XCTAssertEqual(LicenseValidator.validate(file, now: now), .trial,
                       "a generated key's signature must not pass the shipped keys")
        XCTAssertNil(LicenseValidator.inspect(file, now: now).track)

        // Inside the seam the PRODUCTION anchor stays baked: the existing
        // production fixture still verifies with pilot keys replaced.
        let production = LicenseValidator.inspect(Self.sampleLicense, now: now,
                                                  pilotKeys: [pilot.publicKey.rawRepresentation])
        XCTAssertEqual(production.track, .production,
                       "the seam replaces only the pilot anchor — production stays baked")
    }

    /// The REAL pilot license, when present, verifies against the
    /// SHIPPED baked pilot key — the E2E the operator directive asked
    /// for. Absent file: graceful skip, never a hard dependency.
    func testShippedPilotKeyVerifiesTheRealPilotLicenseFile() throws {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("KimiK3_Nvidia/pilot-license.txt")
        guard FileManager.default.isReadableFile(atPath: url.path),
              let contents = try? String(contentsOf: url, encoding: .utf8),
              !contents.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            print("[LicensingChecks] ~/KimiK3_Nvidia/pilot-license.txt absent — shipped-pilot-key E2E skipped by design (never a hard dependency)")
            return
        }
        let now = try XCTUnwrap(licenseISO("2026-10-20T12:00:00Z"))
        let inspection = LicenseValidator.inspect(contents, now: now)
        guard case .licensed(let claims) = inspection.entitlement else {
            XCTFail("the operator's real pilot license must verify against the baked pilot public key, got \(inspection)")
            return
        }
        XCTAssertEqual(inspection.track, .pilot)
        XCTAssertEqual(claims.licensee, "PILOT — Kestrel Surgical Design-Partner Program",
                       "licensee verbatim, PILOT prefix included")
        XCTAssertEqual(claims.expiresAt, licenseISO("2027-12-31T00:00:00Z"))
        XCTAssertEqual(claims.seats, 1, "no seats carried → the honest default of 1")
        XCTAssertTrue(inspection.displayLines()
            .contains("Licensee: PILOT — Kestrel Surgical Design-Partner Program"),
            "the PILOT prefix renders honestly in the display block")
        // The constitutional degradation, proven on the real file too:
        // past its window the same bytes are trial, never a block.
        XCTAssertEqual(LicenseValidator.validate(contents, now: licenseISO("2028-01-01T00:00:00Z")!),
                       .trial, "the real pilot license past expiry → trial")
    }

    /// Wrong-key refusal is byte-exact: a third key's signature is
    /// trial with the exact sentence, and does not pass even when a
    /// different pilot key is active through the seam.
    func testWrongKeyRefusalIsByteExact() throws {
        let now = try XCTUnwrap(licenseISO("2026-10-20T12:00:00Z"))
        let stranger = Curve25519.Signing.PrivateKey()
        let file = try signedLicense(privateKey: stranger, claimsLine: pilotVectorClaims)

        let inspection = LicenseValidator.inspect(file, now: now)
        XCTAssertEqual(inspection.entitlement, .trial)
        XCTAssertEqual(inspection.refusalSentence,
                       "The license signature does not match either baked public key (production or pilot).",
                       "the wrong-key refusal sentence is stable data the surface renders verbatim")

        let otherPilot = Curve25519.Signing.PrivateKey()
        let seam = LicenseValidator.inspect(file, now: now,
                                            pilotKeys: [otherPilot.publicKey.rawRepresentation])
        XCTAssertEqual(seam.entitlement, .trial,
                       "a third key's signature must not pass just because another pilot key is active")
        XCTAssertEqual(seam.refusalSentence,
                       "The license signature does not match either baked public key (production or pilot).")
    }

    /// Fail-open-to-trial stays constitutional: every failure shape —
    /// absent, empty, whitespace, malformed, garbage, tampered,
    /// expired — degrades to trial through BOTH public paths, with a
    /// true sentence for the loaded-and-refused shapes. Never a block,
    /// never a crash.
    func testFailOpenToTrialNeverBlocksClinicalWork() throws {
        let now = try XCTUnwrap(licenseISO("2026-10-13T12:00:00Z"))
        let expiredNow = try XCTUnwrap(licenseISO("2027-01-01T00:00:00Z"))
        let shapes: [(String, String)] = [
            ("empty", ""),
            ("whitespace", "   \n\t  "),
            ("malformed JSON", "{\"expiresAt\":\nAAAA"),
            ("garbage", "not a license at all\nAAAA"),
            ("one line only", "just one line"),
            ("three lines", "a\nb\nc"),
        ]
        for (name, shape) in shapes {
            XCTAssertEqual(LicenseValidator.validate(shape, now: now), .trial,
                           "\(name) → trial, never a block")
            let inspection = LicenseValidator.inspect(shape, now: now)
            XCTAssertEqual(inspection.entitlement, .trial, "\(name) → trial through the inspection path too")
            XCTAssertFalse(inspection.refusalSentence?.isEmpty ?? true,
                           "\(name) carries an honest sentence, not silence")
        }
        // Absent (nil) — the never-imported machine.
        let absent = LicenseValidator.inspect(nil, now: now)
        XCTAssertEqual(absent.entitlement, .trial)
        XCTAssertEqual(absent.refusalSentence, "No license file is present.")
        // Tampered: valid signature over other bytes proves nothing.
        let tampered = """
        {"expiresAt":"2026-12-31T23:59:59Z","licensee":"Someone Else","product":"kestrel-surgical"}
        dUGwjONyagc9L5t8ghPLd8ToafYPKA0nux6fyrDuBuYiU5eXh1b/6DFAQvx7hSkH3KYUsxLadtt9j9IsTbccBg==
        """
        XCTAssertEqual(LicenseValidator.validate(tampered, now: now), .trial,
                       "a signature over other bytes proves nothing")
        // Expired: the same valid signature, now past its window.
        XCTAssertEqual(LicenseValidator.validate(Self.sampleLicense, now: expiredNow), .trial,
                       "expired → trial, clinical work never blocked")
        XCTAssertEqual(LicenseValidator.inspect(Self.sampleLicense, now: expiredNow).refusalSentence,
                       "The license expired on 2026-12-31T23:59:59Z.",
                       "the expired refusal names the exact instant")
        // Wrong product: a signed license for another product grants nothing.
        let now2 = try XCTUnwrap(licenseISO("2026-10-20T12:00:00Z"))
        let signer = Curve25519.Signing.PrivateKey()
        let wrongProduct = try signedLicense(
            privateKey: signer,
            claimsLine: #"{"expiresAt":"2027-06-30T00:00:00Z","licensee":"Vector Clinic","product":"somebody-else","seats":1}"#)
        let wrong = LicenseValidator.inspect(wrongProduct, now: now2,
                                             pilotKeys: [signer.publicKey.rawRepresentation])
        XCTAssertEqual(wrong.entitlement, .trial)
        XCTAssertEqual(wrong.refusalSentence,
                       "The license is signed, but for product \"somebody-else\" — not kestrel-surgical.")
    }

    /// Seats decode permissively and display as signed: absent → 1
    /// (the honest default), carried → exactly what was signed. No
    /// invented range rules, no extra required fields.
    func testSeatsDecodeDefaultsToOneAndDisplaysAsSigned() throws {
        let now = try XCTUnwrap(licenseISO("2026-10-20T12:00:00Z"))
        // Absent → 1, on the production fixture the gate already pins.
        guard case .licensed(let sample) = LicenseValidator.validate(Self.sampleLicense, now: now) else {
            XCTFail("the production fixture must still verify")
            return
        }
        XCTAssertEqual(sample.seats, 1, "no seats in the claims → default 1")
        XCTAssertTrue(LicenseValidator.inspect(Self.sampleLicense, now: now)
            .displayLines().contains("Seats: 1"))

        // Carried → as signed, in the display block.
        let pilot = Curve25519.Signing.PrivateKey()
        let five = try signedLicense(
            privateKey: pilot,
            claimsLine: #"{"expiresAt":"2027-06-30T00:00:00Z","licensee":"PILOT — Vector Clinic","product":"kestrel-surgical","seats":5}"#)
        let inspection = LicenseValidator.inspect(five, now: now,
                                                  pilotKeys: [pilot.publicKey.rawRepresentation])
        guard case .licensed(let claims) = inspection.entitlement else {
            XCTFail("the five-seat vector must verify through the seam")
            return
        }
        XCTAssertEqual(claims.seats, 5)
        XCTAssertTrue(inspection.displayLines().contains("Seats: 5"),
                      "the seat count displays exactly as signed")
    }

    /// The entitlement display block, pinned line-by-line: licensee
    /// VERBATIM (PILOT prefix honest), ISO-8601 UTC licensed-until,
    /// seats, and which anchor vouched — and the trial block with its
    /// honest sentence.
    func testEntitlementDisplayDataTellsTheTruth() throws {
        let now = try XCTUnwrap(licenseISO("2026-10-20T12:00:00Z"))
        let pilot = Curve25519.Signing.PrivateKey()
        let file = try signedLicense(privateKey: pilot, claimsLine: pilotVectorClaims)
        let inspection = LicenseValidator.inspect(file, now: now,
                                                  pilotKeys: [pilot.publicKey.rawRepresentation])
        XCTAssertEqual(inspection.displayLines(), [
            "Licensee: PILOT — Generated Vector Clinic",
            "Licensed until: 2027-06-30T00:00:00Z",
            "Seats: 3",
            "Track: pilot license (pilot signing key)",
        ], "the licensed block is stable data — PILOT prefix verbatim, deterministic dates, track named")

        // Production track on the existing fixture.
        let production = LicenseValidator.inspect(Self.sampleLicense, now: now)
        XCTAssertEqual(production.displayLines().last, "Track: production license")
        XCTAssertEqual(production.displayLines().first, "Licensee: Northlatch Labs Evaluation")

        // Trial with a refused file: the sentence rides along verbatim.
        let stranger = Curve25519.Signing.PrivateKey()
        let refused = try signedLicense(privateKey: stranger, claimsLine: pilotVectorClaims)
        XCTAssertEqual(LicenseValidator.inspect(refused, now: now).displayLines(), [
            "Entitlement: trial-equivalent mode",
            "The license signature does not match either baked public key (production or pilot).",
        ])
        // Absent: the machine tells the plain truth.
        XCTAssertEqual(LicenseValidator.inspect(nil, now: now).displayLines(), [
            "Entitlement: trial-equivalent mode",
            "No license file is present.",
        ])
    }

    // MARK: - EULA

    /// The EULA gates first use, and acceptance is recorded, never
    /// assumed: no record → not accepted; recording writes the version,
    /// the instant, and the identity; truth is read back from disk.
    func testEULAGatesFirstUseAndAcceptanceIsRecordedNeverAssumed() throws {
        let dir = freshLicensingDirectory()
        XCTAssertFalse(EULAAcceptanceStore.isAccepted(at: dir),
                       "first use: nothing on disk → not accepted — acceptance is never assumed")
        XCTAssertNil(EULAAcceptanceStore.acceptanceRecord(at: dir))

        let instant = try XCTUnwrap(licenseISO("2026-10-16T18:00:00Z"))
        let record = try XCTUnwrap(EULAAcceptanceStore.record(acceptedBy: "Dr. A. Synth",
                                                              at: dir, now: instant))
        XCTAssertEqual(record.templateVersion, EULATerms.templateVersion,
                       "the record names the template version it accepted")
        XCTAssertEqual(record.acceptedAt, instant)
        XCTAssertEqual(record.acceptedBy, "Dr. A. Synth", "identity recorded verbatim")
        XCTAssertEqual(record.acceptedAtISO8601, "2026-10-16T18:00:00Z")
        XCTAssertTrue(EULAAcceptanceStore.isAccepted(at: dir))

        // Persistence: a fresh read of the same disk sees the same record.
        let reRead = try XCTUnwrap(EULAAcceptanceStore.acceptanceRecord(at: dir))
        XCTAssertEqual(reRead, record, "truth from disk — the record survives the instance")

        // Removal ends acceptance honestly.
        EULAAcceptanceStore.remove(at: dir)
        XCTAssertFalse(EULAAcceptanceStore.isAccepted(at: dir))
    }

    /// A record for a DIFFERENT template version is not acceptance of
    /// the current terms (either direction), and a damaged record
    /// refuses — not-accepted, never a crash — then records cleanly.
    func testEULARePresentsOnVersionChangeAndDamagedRecordsRefuse() throws {
        let dir = freshLicensingDirectory()
        let recordURL = dir.appendingPathComponent(EULAAcceptanceStore.recordFilename, isDirectory: false)

        // An older version's acceptance does not ride along…
        try #"{"acceptedAt":"2025-01-01T00:00:00Z","acceptedBy":"Dr. Old","templateVersion":"2025-01-01"}"#
            .write(to: recordURL, atomically: true, encoding: .utf8)
        XCTAssertFalse(EULAAcceptanceStore.isAccepted(at: dir),
                       "a different template version re-presents honestly")
        // …and neither does a future one.
        try #"{"acceptedAt":"2026-10-16T00:00:00Z","acceptedBy":"Dr. Future","templateVersion":"2099-01-01"}"#
            .write(to: recordURL, atomically: true, encoding: .utf8)
        XCTAssertFalse(EULAAcceptanceStore.isAccepted(at: dir))

        // A damaged record reads as not-accepted, with no crash…
        try "not json {{{".write(to: recordURL, atomically: true, encoding: .utf8)
        XCTAssertNil(EULAAcceptanceStore.acceptanceRecord(at: dir))
        XCTAssertFalse(EULAAcceptanceStore.isAccepted(at: dir))
        // …and recording over the damage recovers.
        let instant = try XCTUnwrap(licenseISO("2026-10-16T19:00:00Z"))
        XCTAssertTrue(EULAAcceptanceStore.record(acceptedBy: "Dr. A. Synth", at: dir, now: instant) != nil,
                      "recording over a damaged record recovers")
        XCTAssertTrue(EULAAcceptanceStore.isAccepted(at: dir))
    }

    /// The summary the sheet renders corresponds section-by-section to
    /// the SHIPPED template — headings verbatim, one entry per
    /// numbered section — and carries the engineering-template
    /// disclaimer, the LICENSE-NOTICE pointer, the closing line, and
    /// the binding clinical truths.
    func testEULASummaryMatchesTheShippedTemplateFaithfully() throws {
        let template = try licenseSource(EULATerms.templateDocumentPath)
        XCTAssertTrue(template.contains("Version \(EULATerms.templateVersion)."),
                      "the baked templateVersion matches the shipped template's version line")

        // Extract the template's numbered section headings.
        let pattern = try NSRegularExpression(pattern: #"^## \d+\. (.+)$"#,
                                              options: [.anchorsMatchLines])
        var headings: [String] = []
        for match in pattern.matches(in: template, range: NSRange(template.startIndex..., in: template)) {
            if let headingRange = Range(match.range(at: 1), in: template) {
                headings.append(String(template[headingRange]))
            }
        }
        XCTAssertEqual(headings, EULATerms.sections.map(\.heading),
                       "one summary entry per shipped section, headings verbatim — no invented or dropped sections")

        // The binding truths the template states survive the summary.
        XCTAssertTrue(EULATerms.sections[3].summary.contains("not a medical device"))
        XCTAssertTrue(EULATerms.sections[3].summary.contains("final clinical authority"))
        XCTAssertTrue(EULATerms.sections[3].summary.contains("decision support only"))
        XCTAssertTrue(EULATerms.sections[1].summary.contains("trial-equivalent"))
        XCTAssertTrue(EULATerms.sections[4].summary.contains("no patient data"))

        // The honesty the template carries about itself, and its pointers.
        XCTAssertTrue(EULATerms.engineeringDisclaimer.contains("ENGINEERING TEMPLATE"))
        XCTAssertTrue(EULATerms.engineeringDisclaimer.contains("counsel"),
                      "counsel review before paid production use stays stated")
        XCTAssertTrue(EULATerms.noticePointer.contains(EULATerms.noticeDocumentPath))
        XCTAssertEqual(EULATerms.closingLine,
                       "By installing or using the Software, You accept these terms.")
    }

    // MARK: - Persistence & discipline pins

    /// The license file persists verbatim and the verdict survives the
    /// round trip; removal returns the machine to the plain absent
    /// truth.
    func testLicenseFilePersistsAcrossReloads() throws {
        let dir = freshLicensingDirectory()
        XCTAssertNil(LicenseFileStore.persistedContents(at: dir))
        XCTAssertTrue(LicenseFileStore.persist(Self.sampleLicense, at: dir))
        XCTAssertEqual(LicenseFileStore.persistedContents(at: dir), Self.sampleLicense,
                       "the persisted copy is byte-exact — what was chosen is what is judged")

        let now = try XCTUnwrap(licenseISO("2026-10-13T12:00:00Z"))
        XCTAssertEqual(LicenseValidator.inspect(LicenseFileStore.persistedContents(at: dir), now: now),
                       LicenseValidator.inspect(Self.sampleLicense, now: now),
                       "the verdict survives the persist/reload round trip")

        LicenseFileStore.remove(at: dir)
        XCTAssertNil(LicenseFileStore.persistedContents(at: dir))
        XCTAssertEqual(LicenseValidator.inspect(LicenseFileStore.persistedContents(at: dir), now: now).refusalSentence,
                       "No license file is present.")
    }

    /// Licensing is local-only (ADR-003) — no network construct in any
    /// licensing source — both public halves stay baked, and the
    /// PUBLIC-TEST seam stays internal.
    func testLicensingIsLocalOnlyAndBothKeysStayBaked() throws {
        for relative in ["Sources/SurgeonKit/License.swift",
                         "Sources/SurgeonKit/LicenseFileStore.swift",
                         "Sources/SurgeonKit/EULAAcceptance.swift",
                         "Sources/KestrelSurgicalApp/LicensePaneView.swift"] {
            let source = try licenseSource(relative)
            for symbol in ["URLSession", "dataTask", "downloadTask", "NWConnection",
                           "CFNetwork", "socket(", "connect("] {
                XCTAssertFalse(source.contains(symbol),
                               "\(relative) is local-only: '\(symbol)' must not appear")
            }
        }
        let validator = try licenseSource("Sources/SurgeonKit/License.swift")
        XCTAssertTrue(validator.contains("\"BvaPiRKhy2Ol5Wda3t+lfCpVdLkVl5GZH0SMOCoc/nw=\""),
                      "the production public half stays baked")
        XCTAssertTrue(validator.contains("\"W3ptLu2NN8E2m+t0eVYYKP7B9A2Y2a45QBaO9eYH1b8=\""),
                      "the pilot public half is baked (OPERATOR-MANUAL §3)")
        // The seam must never become public API.
        let publicSeam = try NSRegularExpression(pattern: #"public[^\n]*pilotKeys"#)
        XCTAssertEqual(publicSeam.numberOfMatches(in: validator,
                                                  range: NSRange(validator.startIndex..., in: validator)), 0,
                       "the pilot PUBLIC-TEST seam stays internal — not reachable as public API")
    }

    /// The surfaces tell the truth: the seventh Settings tab, the
    /// pane's verbatim data lines and honesty notes, the EULA sheet's
    /// record-then-believe gate that cannot be dismissed, the app's
    /// sheet wiring, and the new chrome vocabulary in both languages.
    func testSurfacesTellTheTruthAndChromeCarriesBothLanguages() throws {
        let tabs = try licenseSource("Sources/KestrelSurgicalApp/ModelManagerPaneView.swift")
        XCTAssertTrue(tabs.contains("settingsLicenseTab"), "Settings carries the License tab")
        XCTAssertTrue(tabs.contains("LicensePaneView(controller: license)"),
                      "the License tab is the seventh tab of the shell")

        let pane = try licenseSource("Sources/KestrelSurgicalApp/LicensePaneView.swift")
        XCTAssertTrue(pane.contains("displayLines()"),
                      "the pane renders the entitlement data lines verbatim")
        XCTAssertTrue(pane.contains("licenseSeatsHonestyNote"),
                      "the seats display-honest note is in the UI, not overclaimed")
        XCTAssertTrue(pane.contains("licenseLocalOnlyNote"),
                      "the local-only truth is stated in the UI")
        XCTAssertTrue(pane.contains("interactiveDismissDisabled()"),
                      "the EULA sheet cannot be swiped away — the surgeon signs or the app is not used")
        XCTAssertTrue(pane.contains("EULAAcceptanceStore.record"),
                      "Accept records through the store — never assumes")
        XCTAssertTrue(pane.contains("EULATerms.sections"),
                      "the sheet renders the shipped template's terms as data, not its own paraphrase")

        let app = try licenseSource("Sources/KestrelSurgicalApp/KestrelSurgicalApp.swift")
        XCTAssertTrue(app.contains("EULASheetView(controller: eula)"),
                      "the workspace window presents the EULA sheet before first clinical use")
        XCTAssertTrue(app.contains("SettingsTabsView(ner:"),
                      "the Settings shell wiring is intact")

        for key in [AppChromeKey.settingsLicenseTab, .licenseIntro, .licenseEntitlementHeading,
                    .licenseImportButton, .licenseImportHint, .licenseLocalOnlyNote,
                    .licenseSeatsHonestyNote, .eulaSheetTitle, .eulaSheetPreamble,
                    .eulaAcceptButton, .eulaDeclineButton, .eulaDeclinedSentence,
                    .eulaRecordFailedSentence] {
            XCTAssertFalse(AppChrome.string(key, language: .en).isEmpty,
                           "appChrome.\(key.rawValue): EN carries the string")
            XCTAssertFalse(AppChrome.string(key, language: .es).isEmpty,
                           "appChrome.\(key.rawValue): ES carries the string")
        }

        // The manual tells the same truth this code proves (§3).
        let manual = try licenseSource("docs/OPERATOR-MANUAL.md")
        XCTAssertTrue(manual.contains("W3ptLu2NN8E2m+t0eVYYKP7B9A2Y2a45QBaO9eYH1b8="),
                      "OPERATOR-MANUAL §3 records the pilot public half that is baked here")
        XCTAssertTrue(manual.contains("PILOT-SIGNING-KEY"),
                      "the pilot signing recipe remains the operator's documented path")
    }
}

// MARK: - Registration (parallel-merge protocol)

extension SurgeonChecks {
    /// The registration line the supervisor applies in main.swift at
    /// merge (this suite ships UNREGISTERED on the branch):
    /// `SurgeonChecks.__licensingCheckSet,` appended after
    /// `SurgeonChecks.__dataLifecycleCheckSet,`.
    static let __licensingCheckSet = CheckSet(
        suite: "LicensingChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testPilotKeyAcceptanceThroughThePublicTestVector") { try $0.testPilotKeyAcceptanceThroughThePublicTestVector() },
            .init(name: "testShippedPilotKeyVerifiesTheRealPilotLicenseFile") { try $0.testShippedPilotKeyVerifiesTheRealPilotLicenseFile() },
            .init(name: "testWrongKeyRefusalIsByteExact") { try $0.testWrongKeyRefusalIsByteExact() },
            .init(name: "testFailOpenToTrialNeverBlocksClinicalWork") { try $0.testFailOpenToTrialNeverBlocksClinicalWork() },
            .init(name: "testSeatsDecodeDefaultsToOneAndDisplaysAsSigned") { try $0.testSeatsDecodeDefaultsToOneAndDisplaysAsSigned() },
            .init(name: "testEntitlementDisplayDataTellsTheTruth") { try $0.testEntitlementDisplayDataTellsTheTruth() },
            .init(name: "testEULAGatesFirstUseAndAcceptanceIsRecordedNeverAssumed") { try $0.testEULAGatesFirstUseAndAcceptanceIsRecordedNeverAssumed() },
            .init(name: "testEULARePresentsOnVersionChangeAndDamagedRecordsRefuse") { try $0.testEULARePresentsOnVersionChangeAndDamagedRecordsRefuse() },
            .init(name: "testEULASummaryMatchesTheShippedTemplateFaithfully") { try $0.testEULASummaryMatchesTheShippedTemplateFaithfully() },
            .init(name: "testLicenseFilePersistsAcrossReloads") { try $0.testLicenseFilePersistsAcrossReloads() },
            .init(name: "testLicensingIsLocalOnlyAndBothKeysStayBaked") { try $0.testLicensingIsLocalOnlyAndBothKeysStayBaked() },
            .init(name: "testSurfacesTellTheTruthAndChromeCarriesBothLanguages") { try $0.testSurfacesTellTheTruthAndChromeCarriesBothLanguages() },
        ])
}

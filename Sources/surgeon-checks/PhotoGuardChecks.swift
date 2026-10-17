// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import CryptoKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
@testable import SurgeonKit

// PS-3 — THE EYES: the photo doctrine's own checks. The exit demos are
// "pick a protocol, file the angles" and "no face leaves unmasked" —
// these prove the TRUTH underneath:
// - PROTOCOLS ARE DATA, PINNED: each cataloged procedure class carries
//   its exact named angle set (counts pinned); an unknown class
//   refuses BY NAME — the sheet never guesses a protocol.
// - CUSTODY IS PER-CASE AND SEALED: a photo written under a case
//   directory lands as a sealed file beside the case with the case's
//   key envelope (exists, non-empty), named by the de-identified
//   angle-code + timestamp grammar (never a patient name) — and NEVER
//   inside the audit jsonl, which records only protocol id + count.
// - FACE DE-ID IS HONEST: Vision (on-device) walks a real image; a
//   detection miss renders the refusal sentence path, never a silent
//   pass. Masking produces DIFFERENT bytes; a reject restores the
//   ORIGINAL bytes byte-equal.
// - THE WALK GATE HOLDS: faces present without a decision refuse the
//   export, naming the photos — nothing exports without the walk. (A
//   live drill removes the gate and watches this check go red.)
// - THE SURFACES ARE WIRED: the capture sheet and the Guardian's
//   photo-walk exist in source, every display string rides AppChrome
//   EN/ES, and the new files carry no network and no alert constructs
//   (ADR-003, zero macOS alerts).

extension SurgeonChecks {

    // MARK: - Fixtures & helpers

    private var photoGuardRepoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func photoGuardTempWorld(_ label: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("kestrel-ps3-eyes-\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func photoGuardSource(_ relative: String) throws -> String {
        try String(contentsOf: photoGuardRepoRoot.appendingPathComponent(relative), encoding: .utf8)
    }

    /// A deterministic, drawn face-like image (skin ellipse, eyes with
    /// pupils, brows, nose, mouth) encoded as PNG — same bytes every
    /// run, on every machine. Whether Vision REPORTS a face in it is
    /// up to Vision; the checks hold both branches honestly.
    private func photoGuardFaceFixture() throws -> Data {
        let width = 480, height = 640
        let context = CGContext(data: nil, width: width, height: height,
                                bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.92, green: 0.92, blue: 0.92, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // Face: skin-tone ellipse, centered, upper-middle of frame.
        context.setFillColor(CGColor(red: 0.82, green: 0.66, blue: 0.55, alpha: 1))
        context.fillEllipse(in: CGRect(x: 140, y: 220, width: 200, height: 260))
        // Eyes: white sclera + dark pupils + brows above.
        for eyeX in [176.0, 264.0] {
            context.setFillColor(CGColor(red: 0.98, green: 0.98, blue: 0.98, alpha: 1))
            context.fillEllipse(in: CGRect(x: eyeX, y: 386, width: 40, height: 22))
            context.setFillColor(CGColor(red: 0.10, green: 0.10, blue: 0.12, alpha: 1))
            context.fillEllipse(in: CGRect(x: eyeX + 12, y: 388, width: 16, height: 16))
            context.setFillColor(CGColor(red: 0.25, green: 0.18, blue: 0.14, alpha: 1))
            context.fill(CGRect(x: eyeX - 2, y: 416, width: 44, height: 7))
        }
        // Nose + mouth.
        context.setFillColor(CGColor(red: 0.70, green: 0.52, blue: 0.42, alpha: 1))
        context.fill(CGRect(x: 234, y: 320, width: 12, height: 52))
        context.setFillColor(CGColor(red: 0.55, green: 0.28, blue: 0.28, alpha: 1))
        context.fill(CGRect(x: 210, y: 288, width: 60, height: 14))
        let image = context.makeImage()!
        let output = NSMutableData()
        let destination = CGImageDestinationCreateWithData(
            output, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationFinalize(destination)
        return output as Data
    }

    /// A candidate set for the mask checks that does not depend on
    /// Vision's verdict: one face-sized box over the drawn face.
    private func photoGuardSyntheticCandidate() -> PhotoDeIdCandidate {
        PhotoDeIdCandidate(index: 0, x: 0.29, y: 0.34, width: 0.42, height: 0.41)
    }

    // MARK: - Part 1: the protocol catalog

    /// Every cataloged procedure class carries its exact named angle
    /// set — counts and codes pinned — and every display name renders
    /// in both languages through AppChrome.
    func testPhotoProtocolCatalogPinsAngleSetsPerProcedureClass() {
        XCTAssertEqual(PhotoProtocolCatalog.all.map(\.id),
                       ["breast", "rhinoplasty", "face", "hand"],
                       "the cataloged procedure classes are pinned — data, not chrome")
        let pinnedCodes: [String: [String]] = [
            "breast": ["FR", "LOBL", "ROBL", "LLAT", "RLAT"],
            "rhinoplasty": ["FR", "LLAT", "RLAT", "LOBL", "ROBL", "BASE"],
            "face": ["FR", "LPRO", "RPRO", "LOBL", "ROBL"],
            "hand": ["BDORS", "BPALM"],
        ]
        for photoProtocol in PhotoProtocolCatalog.all {
            XCTAssertEqual(photoProtocol.angles.map(\.code), pinnedCodes[photoProtocol.id],
                           "\(photoProtocol.id): the named angle set is pinned (code order = capture order)")
            XCTAssertEqual(Set(photoProtocol.angles.map(\.code)).count,
                           photoProtocol.angles.count,
                           "\(photoProtocol.id): angle codes are unique within the protocol")
            XCTAssertFalse(AppChrome.string(photoProtocol.classNameKey, language: .en).isEmpty)
            XCTAssertFalse(AppChrome.string(photoProtocol.classNameKey, language: .es).isEmpty)
            for angle in photoProtocol.angles {
                for language in [CommsLanguage.en, .es] {
                    let name = AppChrome.string(angle.nameKey, language: language)
                    XCTAssertFalse(name.isEmpty,
                                   "\(photoProtocol.id)/\(angle.code): the angle's display name must render in \(language)")
                }
            }
        }
        // The catalog's display vocabulary is exactly the ten named
        // angles — codes repeat across procedure classes by design
        // (FR is frontal everywhere), and each DISTINCT angle owns one
        // chrome key.
        let distinctKeys = Set(PhotoProtocolCatalog.all.flatMap { $0.angles.map(\.nameKey.rawValue) })
        XCTAssertEqual(distinctKeys.count, 10,
                       "ten named angles cover the whole catalog")
        XCTAssertEqual(distinctKeys, Set(["photoAngleFrontal", "photoAngleLeftOblique",
                                          "photoAngleRightOblique", "photoAngleLeftLateral",
                                          "photoAngleRightLateral", "photoAngleLeftProfile",
                                          "photoAngleRightProfile", "photoAngleBase",
                                          "photoAngleBilateralDorsal", "photoAngleBilateralPalmar"]),
                       "the angle display vocabulary is pinned")
    }

    /// An unknown procedure class refuses BY NAME — nil lookup, a
    /// refusal sentence naming what was asked, and no guessed
    /// protocol.
    func testUnknownProcedureClassRefusesByName() {
        for known in PhotoProtocolCatalog.all.map(\.id) {
            XCTAssertTrue(PhotoProtocolCatalog.photoProtocol(forClass: known) != nil,
                            "\(known) is cataloged and must resolve")
        }
        for unknown in ["liposuction", "body", "abdominoplasty", "", "BREAST"] {
            XCTAssertNil(PhotoProtocolCatalog.photoProtocol(forClass: unknown),
                         "'\(unknown)' must not resolve to a protocol — refusing, not guessing")
            let sentence = PhotoProtocolCatalog.unknownClassRefusal(unknown)
            let asked = unknown.trimmingCharacters(in: .whitespacesAndNewlines)
            XCTAssertTrue(sentence.contains(asked.isEmpty ? "(empty)" : asked),
                          "the refusal names what was asked: \(sentence)")
            XCTAssertTrue(sentence.lowercased().contains("no photo protocol"),
                          "the refusal states its reason: \(sentence)")
        }
    }

    // MARK: - Part 1: per-case custody

    /// A photo written under a (temp) case directory lands beside the
    /// case with the case's key envelope — sealed file, envelope
    /// exists and is non-empty, name matches the de-identified
    /// grammar, and the sealed bytes round-trip byte-equal.
    func testPhotoCustodyFilesPhotosUnderTheCaseEnvelope() throws {
        let world = try photoGuardTempWorld("custody")
        defer { try? FileManager.default.removeItem(at: world) }
        let masterKey = CaseStore.generateKey()
        let caseDirectory = world.appendingPathComponent("cases", isDirectory: true)
            .appendingPathComponent("case-1234", isDirectory: true)
        let custody = CasePhotoCustody(caseDirectory: caseDirectory, masterKey: masterKey)

        let stamp = ISO8601DateFormatter().date(from: "2026-10-16T14:15:30Z")!
        XCTAssertEqual(CasePhotoCustody.fileName(angleCode: "FR", capturedAt: stamp),
                       "FR-20261016-141530Z.photo",
                       "the de-identified name grammar is angle code + UTC timestamp")
        XCTAssertTrue(CasePhotoCustody.fileNameIsDeIdentified("FR-20261016-141530Z.photo"))
        XCTAssertTrue(CasePhotoCustody.fileNameIsDeIdentified("BDORS-20261016-141530Z-1.photo"),
                      "a same-second collision gains a sequence digit")
        XCTAssertFalse(CasePhotoCustody.fileNameIsDeIdentified("Elena Vargas frontal.jpg"),
                       "a patient-named file never satisfies the grammar")
        XCTAssertFalse(CasePhotoCustody.fileNameIsDeIdentified("photo 1.png"))
        XCTAssertFalse(CasePhotoCustody.fileNameIsDeIdentified("FR-20261016-141530Z.photo.evil"))

        let first = Data("frontal-bytes-Ω".utf8)
        let firstStored = try custody.store(first, angleCode: "FR", capturedAt: stamp)
        // Same angle, same second: the sequence digit disambiguates.
        let second = Data("frontal-retake-Ω".utf8)
        let secondStored = try custody.store(second, angleCode: "FR", capturedAt: stamp)
        let third = Data("left-oblique-Ω".utf8)
        let thirdStored = try custody.store(third, angleCode: "LOBL", capturedAt: stamp)

        for stored in [firstStored, secondStored, thirdStored] {
            XCTAssertTrue(CasePhotoCustody.fileNameIsDeIdentified(stored.fileName),
                          "\(stored.fileName) matches the de-identified grammar — no patient name")
            XCTAssertFalse(stored.fileName.contains("Elena") || stored.fileName.contains("Vargas"),
                           "no patient name may cross into a file name")
        }
        XCTAssertNotEqual(firstStored.fileName, secondStored.fileName,
                          "same-second collisions never overwrite")

        let files = FileManager.default
        let photosDirectory = caseDirectory.appendingPathComponent("photos", isDirectory: true)
        let envelopeURL = photosDirectory.appendingPathComponent(CasePhotoCustody.envelopeFilename)
        XCTAssertTrue(files.fileExists(atPath: envelopeURL.path),
                      "the case's key envelope lands beside the photos")
        let envelope = files.contents(atPath: envelopeURL.path)
        XCTAssertTrue(envelope != nil, "the envelope file exists and is readable")
        XCTAssertTrue((envelope?.count ?? 0) > 0, "the envelope is non-empty")

        for (stored, original) in [(firstStored, first), (secondStored, second), (thirdStored, third)] {
            let sealed = files.contents(atPath: photosDirectory.appendingPathComponent(stored.fileName).path)
            XCTAssertEqual(sealed?.count, stored.byteCount, "the sealed file is exactly what custody reported")
            XCTAssertNotEqual(sealed, original,
                              "the photo at rest is sealed — never plaintext on disk")
            XCTAssertEqual(try custody.load(stored.fileName), original,
                           "custody opens the photo back to the ORIGINAL bytes")
        }
        XCTAssertEqual(custody.list().count, 3, "the walk lists exactly the filed photos")

        // A second case directory seals under its OWN envelope: the
        // per-case photo keys differ (different envelope bytes).
        let otherCase = world.appendingPathComponent("cases", isDirectory: true)
            .appendingPathComponent("case-5678", isDirectory: true)
        let otherCustody = CasePhotoCustody(caseDirectory: otherCase, masterKey: masterKey)
        // A distinct angle code, so the cross-case file name differs too.
        _ = try otherCustody.store(Data("other-case-Ω".utf8), angleCode: "BPALM", capturedAt: stamp)
        let otherEnvelope = files.contents(atPath: otherCase
            .appendingPathComponent("photos", isDirectory: true)
            .appendingPathComponent(CasePhotoCustody.envelopeFilename).path)
        XCTAssertNotEqual(envelope, otherEnvelope,
                          "each case carries its own key envelope — per-case custody")
        XCTAssertThrowsError(try custody.load(otherCustody.list()[0]),
                             "a case's photo key cannot open another case's photos")
    }

    /// The audit trail records the ONE content-free entry and nothing
    /// else: no photo bytes, no photo file names, no patient bait —
    /// the photos live under the case directory, never in the jsonl.
    func testPhotoCustodyNeverTouchesTheAuditTrail() throws {
        let world = try photoGuardTempWorld("audit")
        defer { try? FileManager.default.removeItem(at: world) }
        let auditDirectory = world.appendingPathComponent("audit", isDirectory: true)
        try FileManager.default.createDirectory(at: auditDirectory, withIntermediateDirectories: true)
        let store = AuditLogStore(directory: auditDirectory)

        let caseDirectory = world.appendingPathComponent("cases", isDirectory: true)
            .appendingPathComponent("case-1234", isDirectory: true)
        let custody = CasePhotoCustody(caseDirectory: caseDirectory, masterKey: CaseStore.generateKey())
        let bait = Data("Elena Vargas · MRN A-77219 · 415-555-0199".utf8)
        let stamp = ISO8601DateFormatter().date(from: "2026-10-16T14:15:30Z")!
        let first = try custody.store(bait, angleCode: "FR", capturedAt: stamp)
        let second = try custody.store(Data("second-Ω".utf8), angleCode: "LLAT", capturedAt: stamp)
        let digest = SHA256.hash(data: bait).map { String(format: "%02x", $0) }.joined()

        // The sheet's one content-free entry, committed after the
        // files landed: protocol id + count ONLY.
        try store.append(kind: .photosCaptured, timestamp: stamp, detail: "protocol=breast;count=2")

        guard case .success(let loaded) = store.load() else {
            return XCTFail("the audit store must verify after the photo entry")
        }
        XCTAssertEqual(loaded.log.entries.last?.kind, .photosCaptured)
        XCTAssertEqual(loaded.log.entries.last?.detail, "protocol=breast;count=2",
                       "the entry carries protocol id + count — labels and counts only")

        let jsonl = try String(contentsOf: store.entriesURL, encoding: .utf8)
        XCTAssertTrue(jsonl.contains("photosCaptured"), "the exit is recorded")
        XCTAssertTrue(jsonl.contains("protocol=breast;count=2"))
        for forbidden in [first.fileName, second.fileName, digest,
                          "Elena", "Vargas", "A-77219", "415-555-0199"] {
            XCTAssertFalse(jsonl.contains(forbidden),
                           "the audit jsonl must never carry '\(forbidden)' — photos stay under the case directory")
        }
        // The photos themselves are NOT in the audit directory at all.
        let auditFiles = (try FileManager.default.contentsOfDirectory(atPath: auditDirectory.path)).sorted()
        XCTAssertEqual(auditFiles, ["anchor.json", "audit.lock", "entries.jsonl"],
                       "nothing but the store's own files live in the audit directory")
    }

    // MARK: - Part 2: face-aware de-ID

    /// Vision walks a real (drawn) image on-device. If it reports
    /// faces, the candidates carry the id grammar and normalized
    /// geometry; if it does not, the walk state is EXACTLY the honest
    /// refusal path — never a silent pass. Both branches are pinned;
    /// which one runs is Vision's verdict on this machine.
    func testFaceDetectionWalksARealImageHonestly() throws {
        let fixture = try photoGuardFaceFixture()
        XCTAssertTrue(fixture.count > 0, "the drawn fixture encoded to real bytes")

        let walk = try PhotoDeId.walk(photoID: "FR-20261016-141530Z.photo", imageData: fixture)
        if walk.candidates.isEmpty {
            // The honest branch: no face detected — the refusal
            // sentence path must stand in BOTH languages.
            XCTAssertFalse(walk.hasFaces, "zero candidates is the no-face state, not a green light")
            XCTAssertEqual(AppChrome.string(.phiguardPhotoNoFaceSentence, language: .en),
                           "No face detected — verify manually.",
                           "the honest sentence is pinned verbatim")
            XCTAssertFalse(AppChrome.string(.phiguardPhotoNoFaceSentence, language: .es).isEmpty,
                           "the honest sentence exists in Spanish too")
            let refusal = PhotoDeIdExportRefusal.verificationRequired(photoIDs: ["FR-20261016-141530Z.photo"])
            XCTAssertTrue("\(refusal)".contains("verify manually"),
                          "the export gate speaks the honest sentence: \(refusal)")
            print("     ps3-eyes: Vision found no face in the drawn fixture on this machine — refusal-sentence path pinned")
        } else {
            XCTAssertGreaterThanOrEqual(walk.candidates.count, 1)
            for (index, candidate) in walk.candidates.enumerated() {
                XCTAssertTrue(candidate.id.hasPrefix("photodeid:\(index):"),
                              "candidate ids are class + geometry, ordered: \(candidate.id)")
                for value in [candidate.x, candidate.y, candidate.width, candidate.height] {
                    XCTAssertGreaterThanOrEqual(value, 0)
                    XCTAssertLessThanOrEqual(value, 1,
                                             "geometry is Vision's normalized space")
                }
            }
            print("     ps3-eyes: Vision found \(walk.candidates.count) face(s) in the drawn fixture — detection path pinned")
        }
    }

    /// Masking produces DIFFERENT bytes (both styles, deterministically
    /// reproducible); a reject restores the ORIGINAL bytes, byte-equal;
    /// undecodable input refuses.
    func testMaskChangesBytesAndRejectRestoresOriginalBytes() throws {
        let original = try photoGuardFaceFixture()
        let candidates = (try PhotoDeId.walk(photoID: "fixture", imageData: original)).candidates
        let walk = PhotoDeIdPhotoWalk(photoID: "fixture",
                                      candidates: candidates.isEmpty ? [photoGuardSyntheticCandidate()] : candidates)

        let fullFace = try PhotoDeId.applyMask(to: original, candidates: walk.candidates, style: .fullFace)
        let eyesBand = try PhotoDeId.applyMask(to: original, candidates: walk.candidates, style: .eyesBand)
        XCTAssertNotEqual(fullFace, original, "the full-face mask changes the bytes")
        XCTAssertNotEqual(eyesBand, original, "the eyes-band mask changes the bytes")
        XCTAssertNotEqual(fullFace, eyesBand, "the two masking styles are different masks")
        // Deterministic: same input + candidates + style → same bytes.
        let fullFaceAgain = try PhotoDeId.applyMask(to: original, candidates: walk.candidates, style: .fullFace)
        XCTAssertEqual(fullFace, fullFaceAgain, "the software mask is deterministic — same run, same bytes")

        // Reject restores the ORIGINAL bytes, byte-equal, through the
        // exporter — the same door an export actually leaves through.
        let restored = PhotoDeIdExporter.export([PhotoDeIdExportItem(
            photoID: "fixture", imageData: original, walk: walk,
            decision: .restoreOriginal, manuallyVerified: true)])
        guard case .success(let exported) = restored else {
            return XCTFail("a restore decision must export")
        }
        XCTAssertEqual(exported.first?.data, original,
                       "reject restores the ORIGINAL bytes — byte-equal")
        XCTAssertFalse(exported.first?.masked ?? true)

        let masked = PhotoDeIdExporter.export([PhotoDeIdExportItem(
            photoID: "fixture", imageData: original, walk: walk,
            decision: .mask(.eyesBand), manuallyVerified: true)])
        guard case .success(let maskedOut) = masked else {
            return XCTFail("a mask decision must export")
        }
        XCTAssertNotEqual(maskedOut.first?.data, original, "the exported masked copy differs from the original")
        XCTAssertEqual(maskedOut.first?.masked, true)

        // Undecodable bytes refuse — nothing masked, nothing exported.
        XCTAssertThrowsError(try PhotoDeId.applyMask(to: Data("not-an-image".utf8),
                                                     candidates: walk.candidates, style: .fullFace))
    }

    /// THE WALK GATE: faces present without a decision → refusal
    /// naming the photos; a no-face photo without manual verification
    /// → refusal (never a silent pass); complete walks export. A mixed
    /// batch refuses WHOLE — nothing exports until the walk is done.
    func testNothingExportsWithoutTheWalkWhenFacesArePresent() throws {
        let fixture = try photoGuardFaceFixture()
        let candidates = (try PhotoDeId.walk(photoID: "fixture", imageData: fixture)).candidates
        let faceWalk = PhotoDeIdPhotoWalk(photoID: "fixture",
                                          candidates: candidates.isEmpty ? [photoGuardSyntheticCandidate()] : candidates)
        let noFaceWalk = PhotoDeIdPhotoWalk(photoID: "wound-care", candidates: [])

        // Faces present, decision missing → walkRequired, by name.
        let undecided = PhotoDeIdExporter.export([PhotoDeIdExportItem(
            photoID: "FR-20261016-141530Z.photo", imageData: fixture, walk: faceWalk)])
        guard case .failure(.walkRequired(let photoIDs)) = undecided else {
            return XCTFail("faces without a decision must refuse the export")
        }
        XCTAssertEqual(photoIDs, ["FR-20261016-141530Z.photo"],
                       "the refusal names exactly the un-walked photos")

        // No face, unverified → verificationRequired (the honest path).
        let unverified = PhotoDeIdExporter.export([PhotoDeIdExportItem(
            photoID: "wound-care", imageData: fixture, walk: noFaceWalk)])
        guard case .failure(.verificationRequired(let unverifiedIDs)) = unverified else {
            return XCTFail("a detection miss must refuse until verified manually — never a silent pass")
        }
        XCTAssertEqual(unverifiedIDs, ["wound-care"])

        // Verified no-face photo exports its ORIGINAL bytes untouched.
        let verified = PhotoDeIdExporter.export([PhotoDeIdExportItem(
            photoID: "wound-care", imageData: fixture, walk: noFaceWalk, manuallyVerified: true)])
        guard case .success(let verifiedOut) = verified else {
            return XCTFail("a verified no-face photo exports")
        }
        XCTAssertEqual(verifiedOut.first?.data, fixture)

        // A mixed batch refuses WHOLE: one undecided face-bearing photo
        // blocks everything, verified photos included.
        let mixed = PhotoDeIdExporter.export([
            PhotoDeIdExportItem(photoID: "aaa-face", imageData: fixture, walk: faceWalk),
            PhotoDeIdExportItem(photoID: "zzz-wound", imageData: fixture, walk: noFaceWalk, manuallyVerified: true),
        ])
        guard case .failure(.walkRequired(let mixedIDs)) = mixed else {
            return XCTFail("a mixed batch with any undecided face photo must refuse whole")
        }
        XCTAssertEqual(mixedIDs, ["aaa-face"], "the refusal names the undecided photo, not the verified one")

        // Empty batch: a clean, empty success — not a refusal.
        guard case .success(let nothing) = PhotoDeIdExporter.export([]) else {
            return XCTFail("an empty export request is a clean success")
        }
        XCTAssertEqual(nothing.count, 0)
    }

    // MARK: - The surfaces are wired

    /// The capture sheet and the Guardian photo-walk exist in source,
    /// wired end to end, with every display string riding AppChrome in
    /// both languages.
    func testPhotoSurfacesAreWiredWithChromeInBothLanguages() throws {
        let sheet = try photoGuardSource("Sources/KestrelSurgicalApp/PhotoCaptureSheet.swift")
        XCTAssertTrue(sheet.contains("struct PhotoCaptureSheet: View"),
                      "the capture sheet exists as a real surface")
        XCTAssertTrue(sheet.contains("NSOpenPanel()") && sheet.contains("allowsMultipleSelection = true"),
                      "file import is the multi-select open panel")
        XCTAssertTrue(sheet.contains("AVCaptureDevice.authorizationStatus(for: .video)"),
                      "camera capture is permission-gated before any session starts")
        XCTAssertTrue(sheet.contains(".photoCaptureCameraRefused"),
                      "a camera denial renders the honest refusal sentence")
        XCTAssertTrue(sheet.contains(".photosCaptured"),
                      "the sheet records the photosCaptured audit kind")
        XCTAssertTrue(sheet.contains("protocol=\\(selectedProtocolID);count=\\(filed)"),
                      "the audit detail is exactly protocol id + count — content-free")
        XCTAssertTrue(sheet.contains("custody.store(data, angleCode: angle.code"),
                      "every filed photo lands through per-case custody")

        let walk = try photoGuardSource("Sources/KestrelSurgicalApp/PHIGuardianPhotoWalkView.swift")
        XCTAssertTrue(walk.contains("struct PHIGuardianPhotoWalkView: View"),
                      "the Guardian's photo-walk surface exists")
        XCTAssertTrue(walk.contains("PhotoDeIdExporter.export"),
                      "exports leave ONLY through the walk gate")
        XCTAssertTrue(walk.contains("PhotoDeId.walk(photoID: fileName"),
                      "the walk runs Vision detection per listed photo")
        XCTAssertTrue(walk.contains(".phiguardPhotoNoFaceSentence") && walk.contains(".phiguardPhotoNoFaceVerifyToggle"),
                      "a detection miss shows the honest sentence and asks for verification")
        XCTAssertTrue(walk.contains(".phiguardPhotoMaskEyes") && walk.contains(".phiguardPhotoMaskFull")
                      && walk.contains(".phiguardPhotoRestore"),
                      "the per-photo decision offers both mask styles and the original-bytes restore")

        let guardian = try photoGuardSource("Sources/KestrelSurgicalApp/PHIGuardianWorkspaceView.swift")
        XCTAssertTrue(guardian.contains("PHIGuardianPhotoWalkView(cases: cases)"),
                      "the Guardian window hosts the photo walk")
        XCTAssertTrue(guardian.contains(".phiguardWalkDocumentTab") && guardian.contains(".phiguardWalkPhotosTab"),
                      "the Guardian's walk switcher is chrome-keyed in both languages")

        let casesView = try photoGuardSource("Sources/KestrelSurgicalApp/CasesView.swift")
        XCTAssertTrue(casesView.contains("PhotoCaptureSheet(cases: cases)"),
                      "the Cases surface presents the capture sheet")
        let appRoot = try photoGuardSource("Sources/KestrelSurgicalApp/KestrelSurgicalApp.swift")
        XCTAssertTrue(appRoot.contains("PHIGuardianWorkspaceView(model: model, cases: cases)"),
                      "the app root passes the cases controller into the Guardian")

        // Chrome parity over every new key: EN and ES both non-empty,
        // with the sheet's and the sentence's EN pinned verbatim.
        XCTAssertEqual(AppChrome.string(.photoCaptureTitle, language: .en), "Standardized Photo Capture")
        XCTAssertEqual(AppChrome.string(.photoCaptureTitle, language: .es), "Captura de fotos estandarizada")
        XCTAssertEqual(AppChrome.string(.phiguardPhotoNoFaceSentence, language: .en),
                       "No face detected — verify manually.")
        for key in [AppChromeKey.photoClassBreast, .photoClassRhinoplasty, .photoClassFace, .photoClassHand,
                    .photoAngleFrontal, .photoAngleLeftOblique, .photoAngleRightOblique,
                    .photoAngleLeftLateral, .photoAngleRightLateral, .photoAngleLeftProfile,
                    .photoAngleRightProfile, .photoAngleBase, .photoAngleBilateralDorsal,
                    .photoAngleBilateralPalmar, .photoCaptureIntro, .photoCaptureCaseLabel,
                    .photoCaptureProtocolLabel, .photoCaptureNoCases, .photoCaptureChecklistHeading,
                    .photoCaptureCapturedCountFormat, .photoCaptureImportButton, .photoCaptureImportHelp,
                    .photoCaptureCameraButton, .photoCaptureCameraHelp, .photoCaptureCameraRefused,
                    .photoCaptureStoreRefusedTitle, .photoCaptureFiledFormat, .photoCaptureDoneButton,
                    .phiguardWalkDocumentTab, .phiguardWalkPhotosTab, .phiguardPhotosTitle,
                    .phiguardPhotosIntro, .phiguardPhotosCaseLabel, .phiguardPhotosEmpty,
                    .phiguardPhotoFacesFormat, .phiguardPhotoNoFaceSentence, .phiguardPhotoNoFaceVerifyToggle,
                    .phiguardPhotoStyleLabel, .phiguardPhotoMaskEyes, .phiguardPhotoMaskFull,
                    .phiguardPhotoRestore, .phiguardPhotoExportButton, .phiguardPhotoExportHelp,
                    .phiguardPhotoExportRefusedTitle, .phiguardPhotoExportDoneFormat] {
            XCTAssertFalse(AppChrome.string(key, language: .en).isEmpty,
                           "\(key.rawValue) must exist in English")
            XCTAssertFalse(AppChrome.string(key, language: .es).isEmpty,
                           "\(key.rawValue) must exist in Spanish — parity is absolute")
        }
    }

    /// ADR-003 and the zero-alert doctrine, held over the new files:
    /// no network construct anywhere, no macOS alert in the new
    /// surfaces — refusals are selectable in-content text.
    func testPhotoLayerHoldsNoNetworkAndNoAlertConstructs() throws {
        let newFiles = [
            "Sources/SurgeonKit/PhotoProtocolCatalog.swift",
            "Sources/SurgeonKit/CasePhotoCustody.swift",
            "Sources/SurgeonKit/PhotoDeIdentifier.swift",
            "Sources/KestrelSurgicalApp/PhotoCaptureSheet.swift",
            "Sources/KestrelSurgicalApp/PHIGuardianPhotoWalkView.swift",
        ]
        let networkForbidden = ["URLSession", "URLRequest", "NWConnection", "NWEndpoint",
                                "CFNetwork", "dataTask", "http://", "https://"]
        for relative in newFiles {
            let source = try photoGuardSource(relative)
            for forbidden in networkForbidden {
                XCTAssertFalse(source.contains(forbidden),
                               "\(relative) must not contain '\(forbidden)' — Vision and AVFoundation are local (ADR-003)")
            }
        }
        for relative in ["Sources/KestrelSurgicalApp/PhotoCaptureSheet.swift",
                         "Sources/KestrelSurgicalApp/PHIGuardianPhotoWalkView.swift"] {
            let source = try photoGuardSource(relative)
            for forbidden in ["NSAlert", ".alert("] {
                XCTAssertFalse(source.contains(forbidden),
                               "\(relative) must not contain '\(forbidden)' — zero macOS alerts; errors are selectable text")
            }
            XCTAssertTrue(source.contains(".textSelection(.enabled)") || source.contains("inlineNotice"),
                          "\(relative) renders its refusals as selectable in-content text")
        }
    }

    static let __photoGuardCheckSet = CheckSet(
        suite: "PhotoGuardChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testPhotoProtocolCatalogPinsAngleSetsPerProcedureClass") { $0.testPhotoProtocolCatalogPinsAngleSetsPerProcedureClass() },
            .init(name: "testUnknownProcedureClassRefusesByName") { $0.testUnknownProcedureClassRefusesByName() },
            .init(name: "testPhotoCustodyFilesPhotosUnderTheCaseEnvelope") { try $0.testPhotoCustodyFilesPhotosUnderTheCaseEnvelope() },
            .init(name: "testPhotoCustodyNeverTouchesTheAuditTrail") { try $0.testPhotoCustodyNeverTouchesTheAuditTrail() },
            .init(name: "testFaceDetectionWalksARealImageHonestly") { try $0.testFaceDetectionWalksARealImageHonestly() },
            .init(name: "testMaskChangesBytesAndRejectRestoresOriginalBytes") { try $0.testMaskChangesBytesAndRejectRestoresOriginalBytes() },
            .init(name: "testNothingExportsWithoutTheWalkWhenFacesArePresent") { try $0.testNothingExportsWithoutTheWalkWhenFacesArePresent() },
            .init(name: "testPhotoSurfacesAreWiredWithChromeInBothLanguages") { try $0.testPhotoSurfacesAreWiredWithChromeInBothLanguages() },
            .init(name: "testPhotoLayerHoldsNoNetworkAndNoAlertConstructs") { try $0.testPhotoLayerHoldsNoNetworkAndNoAlertConstructs() },
        ])
}



// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import CryptoKit
import Foundation
import PDFKit
@testable import SurgeonKit

/// Surgical sprint 1: the procedure library, the op-note builder's gating
/// rules, and the de-identifier's Safe Harbor v0 detector set. All fixtures
/// are synthetic; nothing here resembles a real patient.
final class SurgeonChecks: CheckCase {
    // MARK: - Fixtures

    private func procedure(_ query: String) -> SurgicalProcedure {
        guard let found = ProcedureLibrary.find(query) else {
            XCTFail("library lookup failed for '\(query)'")
            return ProcedureLibrary.all[0]
        }
        return found
    }

    private func mask(_ text: String, knownNames: Set<String> = []) -> DeIdResult {
        DeIdentifier.process(text, mode: .mask, knownNames: knownNames)
    }

    private func findings(_ result: DeIdResult, _ kind: DeIdKind) -> [DeIdFinding] {
        result.findings.filter { $0.kind == kind }
    }

    private func sha8(_ entity: String) -> String {
        SHA256.hash(data: Data(entity.utf8)).prefix(4)
            .map { String(format: "%02x", $0) }
            .joined()
    }

    private func isoDate(_ s: String) -> Date? {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = TimeZone(identifier: "UTC")
        parser.dateFormat = "yyyy-MM-dd"
        return parser.date(from: s)
    }

    private func isoDates(in text: String) -> [String] {
        let regex = NSRegularExpression.literal(pattern: "(?<!\\d)\\d{4}-\\d{2}-\\d{2}(?!\\d)")
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .compactMap { Range($0.range, in: text) }.map { String(text[$0]) }
    }

    // MARK: - Procedure library

    func testLibraryStillCarriesTheOriginalTen() {
        // Library-50 evolution of the v0 exact-ten pin: the count pin now
        // lives in testLibraryCarriesExactlyFiftyProcedures; this check
        // fences the original ten ids, which existing notes and CPT
        // suggestions reference — stable forever means they survive growth.
        let originalTen: Set<String> = [
            "augmentation-mammoplasty", "reduction-mammoplasty", "mastopexy",
            "septorhinoplasty", "blepharoplasty", "rhytidectomy", "liposuction",
            "abdominoplasty", "skin-lesion-excision", "carpal-tunnel-release",
        ]
        XCTAssertTrue(originalTen.isSubset(of: Set(ProcedureLibrary.all.map(\.id))),
                      "the original ten ids must survive every library growth")
    }

    func testProcedureIdentifiersAreUnique() {
        XCTAssertEqual(Set(ProcedureLibrary.all.map(\.id)).count, ProcedureLibrary.all.count)
    }

    func testSynonymLookupCoversBreastAug() {
        for spelling in ["breast aug", "BREAST AUG", "breast-aug", "Breast Augmentation"] {
            XCTAssertEqual(procedure(spelling).id, "augmentation-mammoplasty", spelling)
        }
    }

    func testSynonymLookupCoversTummyTuck() {
        for spelling in ["tummy tuck", "Tummy-Tuck", "abdominoplasty"] {
            XCTAssertEqual(procedure(spelling).id, "abdominoplasty", spelling)
        }
    }

    func testSynonymLookupCoversFacelift() {
        XCTAssertEqual(procedure("facelift").id, "rhytidectomy")
        XCTAssertEqual(procedure("face lift").id, "rhytidectomy")
        XCTAssertEqual(procedure("Rhytidectomy").id, "rhytidectomy")
    }

    func testSynonymLookupCoversEyelidLift() {
        XCTAssertEqual(procedure("eyelid lift").id, "blepharoplasty")
        XCTAssertEqual(procedure("Eyelid Surgery").id, "blepharoplasty")
    }

    func testSynonymLookupCoversCarpalTunnel() {
        XCTAssertEqual(procedure("carpal tunnel").id, "carpal-tunnel-release")
        XCTAssertEqual(procedure("Carpal Tunnel Release").id, "carpal-tunnel-release")
        XCTAssertEqual(procedure("CTR").id, "carpal-tunnel-release")
    }

    func testLateralityDeclarationsMatchTheSpec() {
        let expected: [String: LateralityKind] = [
            "augmentation-mammoplasty": .required,
            "reduction-mammoplasty": .required,
            "mastopexy": .optional,
            "septorhinoplasty": .none,
            "blepharoplasty": .optional,
            "rhytidectomy": .none,
            "liposuction": .optional,
            "abdominoplasty": .none,
            "skin-lesion-excision": .required,
            "carpal-tunnel-release": .required,
            "brow-lift": .none,
            "gynecomastia-excision": .none,
            "breast-implant-removal": .required,
            "tissue-expander-breast": .required,
            "free-flap-breast": .required,
            "pedicled-tram-flap": .required,
            "latissimus-flap-breast": .required,
            "split-thickness-skin-graft": .optional,
            "full-thickness-skin-graft": .optional,
            "local-adjacency-flap": .required,
            "regional-flap": .required,
            "mohs-reconstruction": .required,
            "scar-revision": .required,
            "burn-debridement": .optional,
            "trigger-finger-release": .required,
            "dupuytren-fasciectomy": .required,
            "ganglion-cyst-wrist": .required,
            "flexor-tendon-repair-hand": .required,
            "extensor-tendon-repair-hand": .required,
            "hand-fracture-orif": .required,
            "syndactyly-release": .required,
            "fingertip-reconstruction": .required,
            "nail-bed-repair": .required,
            "otoplasty": .optional,
            "ear-reconstruction": .optional,
            "excision-lipoma": .required,
            "excision-epidermal-cyst": .required,
            "cleft-lip-revision": .optional,
            "cleft-palate-revision": .none,
            "forehead-reconstruction": .none,
            "cheek-reconstruction": .optional,
            "nose-reconstruction": .none,
            "lip-reconstruction": .optional,
            "eyelid-reconstruction": .optional,
            "thigh-lift": .required,
            "arm-lift": .required,
            "buttock-lift": .none,
            "fat-grafting-face": .optional,
            "fat-grafting-breast": .optional,
            "port-placement-chemo": .optional,
        ]
        for found in ProcedureLibrary.all {
            XCTAssertEqual(found.laterality, expected[found.id], found.id)
        }
    }

    func testUnknownQueryReturnsNil() {
        XCTAssertNil(ProcedureLibrary.find("Not a real procedure"))
        XCTAssertNil(ProcedureLibrary.find(""))
        XCTAssertNil(ProcedureLibrary.find("  "))
    }

    // MARK: - Library 50 (the surgical data spine: rows 11-50)

    func testLibraryCarriesExactlyFiftyProcedures() {
        XCTAssertEqual(ProcedureLibrary.all.count, 50)
    }

    func testLibraryIdentifiersAreUnique() {
        let ids = ProcedureLibrary.all.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count,
                       "ids are the forever-stable join key for notes and CPT suggestions")
    }

    func testLibraryKeysAreCollisionFree() {
        // Same fold the library's lookup table uses (case, whitespace and
        // dash collapsed): every name+synonym key must map to exactly one
        // procedure, so a shared key can never silently retemplate the
        // wrong note ("tissue expander" style collisions).
        func folded(_ s: String) -> String {
            s.replacingOccurrences(of: "[\\s-]", with: "", options: .regularExpression)
                .lowercased()
        }
        var owners: [String: Set<String>] = [:]
        for procedure in ProcedureLibrary.all {
            for key in [procedure.name] + procedure.synonyms {
                owners[folded(key), default: []].insert(procedure.id)
            }
        }
        for (key, ownerIDs) in owners {
            XCTAssertEqual(ownerIDs.count, 1,
                           "key '\(key)' resolves to \(ownerIDs.sorted().joined(separator: ", ")), not one procedure")
        }
    }

    func testSpotLookupsAcrossTheForty() {
        let expected: [String: String] = [
            "diep": "free-flap-breast",
            "trigger finger": "trigger-finger-release",
            "stsg": "split-thickness-skin-graft",
            "brachioplasty": "arm-lift",
            "ear pinning": "otoplasty",
            "gyno excision": "gynecomastia-excision",
            "chemo port": "port-placement-chemo",
            "lipoma removal": "excision-lipoma",
            "dupuytren release": "dupuytren-fasciectomy",
            "forehead lift": "brow-lift",
        ]
        for (query, id) in expected {
            XCTAssertEqual(procedure(query).id, id, query)
        }
    }

    func testCodedVersusRefusedCounts() {
        // Computed from the authoritative tables: 6 coded rows among the
        // original ten (19325, 19318, 19316, 15822, 15847, 64721) + 11 in
        // the forty-row table (rows 11-16, 18, 25, 26, 27, 34) = 17 with a
        // code, 33 refused. The refusal count is the product working: nil
        // cptCode means "component/variant-coded, human decides".
        let coded = ProcedureLibrary.all.filter { $0.cptCode != nil }
        XCTAssertEqual(coded.count, 17)
        XCTAssertEqual(ProcedureLibrary.all.count - coded.count, 33)
    }

    func testNoLateralityLeaksIntoMidlineProcedures() throws {
        // A dictated side on a midline (.none) procedure is dictation noise;
        // the library declaration wins and the builder renders "Not
        // applicable" — the wrong-site fence read from the other direction.
        for query in ["Brow lift", "abdominoplasty", "rhytidectomy"] {
            let midline = procedure(query)
            for side in ["left", "right", "bilateral"] {
                let note = try OpNoteBuilder.build(
                    procedure: midline, dictated: OpNoteFragments(laterality: side))
                XCTAssertEqual(note.laterality, "Not applicable",
                               "\(midline.id) with '\(side)' dictated")
            }
        }
    }

    // MARK: - Op-note builder

    func testHappyPathBuildsCompleteNote() throws {
        let note = try OpNoteBuilder.build(
            procedure: procedure("breast aug"),
            dictated: OpNoteFragments(
                preopDiagnosis: "Bilateral mammary hypoplasia",
                postopDiagnosis: "Bilateral mammary hypoplasia",
                laterality: "bilateral",
                implants: [ImplantRecord(
                    kind: "smooth round silicone", size: "325 cc",
                    profile: "moderate plus", manufacturer: "TestDevices Medical",
                    lot: "LOT-88213")],
                ebmL: 40,
                complications: "None",
                dressing: "Steri-strips and surgical bra",
                disposition: "Home with escort"))
        XCTAssertEqual(note.procedureName, "Augmentation mammoplasty")
        XCTAssertEqual(note.laterality, "Bilateral")
        XCTAssertEqual(note.implants?.count, 1)
        XCTAssertEqual(note.implants?.first?.lot, "LOT-88213")
        XCTAssertEqual(note.ebmL, 40)
        XCTAssertEqual(note.complications, "None")
    }

    func testRequiredLateralityMissingThrows() {
        let reduction = procedure("breast reduction")
        XCTAssertThrowsError(try OpNoteBuilder.build(
            procedure: reduction,
            dictated: OpNoteFragments(preopDiagnosis: "Symptomatic macromastia"))) { error in
            XCTAssertEqual(error as? OpNoteError, .missingLaterality)
        }
    }

    func testRequiredLateralityInvalidThrows() {
        let reduction = procedure("breast reduction")
        XCTAssertThrowsError(try OpNoteBuilder.build(
            procedure: reduction,
            dictated: OpNoteFragments(laterality: "sideways"))) { error in
            XCTAssertEqual(error as? OpNoteError, .missingLaterality)
        }
    }

    func testOptionalLateralityAbsentRendersNotDocumented() throws {
        let note = try OpNoteBuilder.build(
            procedure: procedure("mastopexy"),
            dictated: OpNoteFragments(preopDiagnosis: "Ptosis"))
        XCTAssertEqual(note.laterality, "Not documented")
    }

    func testNoneLateralityRendersNotApplicableEvenWhenDictated() throws {
        let rhytidectomy = procedure("facelift")
        let note = try OpNoteBuilder.build(
            procedure: rhytidectomy,
            dictated: OpNoteFragments(laterality: "left"))
        XCTAssertEqual(note.laterality, "Not applicable")
        let quiet = try OpNoteBuilder.build(procedure: rhytidectomy, dictated: OpNoteFragments())
        XCTAssertEqual(quiet.laterality, "Not applicable")
    }

    func testImplantFieldsGatedByProcedureDeclaration() throws {
        let reduction = procedure("breast reduction")
        let note = try OpNoteBuilder.build(
            procedure: reduction,
            dictated: OpNoteFragments(
                laterality: "left",
                implants: [ImplantRecord(kind: "spacer", size: "1")]))
        XCTAssertNil(note.implants, "reduction declares no implant fields; the dictation must not leak in")
        let augmentation = procedure("breast aug")
        let without = try OpNoteBuilder.build(
            procedure: augmentation,
            dictated: OpNoteFragments(laterality: "right"))
        XCTAssertNil(without.implants)
    }

    func testTourniquetMinutesGatedByProcedureDeclaration() throws {
        let augmentation = procedure("breast aug")
        let note = try OpNoteBuilder.build(
            procedure: augmentation,
            dictated: OpNoteFragments(laterality: "right", tourniquetMinutes: 30))
        XCTAssertNil(note.tourniquetMinutes, "augmentation declares no tourniquet field")
        let carpalTunnel = procedure("carpal tunnel")
        let gated = try OpNoteBuilder.build(
            procedure: carpalTunnel,
            dictated: OpNoteFragments(laterality: "left", tourniquetMinutes: 25))
        XCTAssertEqual(gated.tourniquetMinutes, 25)
    }

    func testEblRidesWheneverDictated() throws {
        let reduction = procedure("breast reduction")
        let note = try OpNoteBuilder.build(
            procedure: reduction,
            dictated: OpNoteFragments(laterality: "bilateral", ebmL: 75))
        XCTAssertEqual(note.ebmL, 75)
        let quiet = try OpNoteBuilder.build(
            procedure: procedure("mastopexy"), dictated: OpNoteFragments())
        XCTAssertNil(quiet.ebmL)
    }

    func testRenderedNoteCarriesProcedureLateralityAndDiagnoses() throws {
        let note = try OpNoteBuilder.build(
            procedure: procedure("breast reduction"),
            dictated: OpNoteFragments(
                preopDiagnosis: "Symptomatic macromastia",
                postopDiagnosis: "Symptomatic macromastia",
                laterality: "left"))
        let rendered = note.renderedPlainText()
        XCTAssertTrue(rendered.contains("Procedure performed: Reduction mammoplasty"))
        XCTAssertTrue(rendered.contains("Laterality: Left"))
        XCTAssertTrue(rendered.contains("Preoperative diagnosis: Symptomatic macromastia"))
        XCTAssertTrue(rendered.contains("Postoperative diagnosis: Symptomatic macromastia"))
    }

    func testRenderedNoteCarriesImplantDetails() throws {
        let note = try OpNoteBuilder.build(
            procedure: procedure("breast aug"),
            dictated: OpNoteFragments(
                laterality: "bilateral",
                implants: [ImplantRecord(
                    kind: "smooth round silicone", size: "325 cc",
                    profile: "moderate plus", manufacturer: "TestDevices Medical",
                    lot: "LOT-88213")]))
        let rendered = note.renderedPlainText()
        XCTAssertTrue(rendered.contains("Implants: Kind: smooth round silicone; Size: 325 cc"))
        XCTAssertTrue(rendered.contains("Profile: moderate plus"))
        XCTAssertTrue(rendered.contains("Lot: LOT-88213"))
    }

    func testRenderedNoteCarriesTourniquetAndEbl() throws {
        let note = try OpNoteBuilder.build(
            procedure: procedure("carpal tunnel"),
            dictated: OpNoteFragments(
                laterality: "left", ebmL: 5, tourniquetMinutes: 25,
                disposition: "Home with escort"))
        let rendered = note.renderedPlainText()
        XCTAssertTrue(rendered.contains("Tourniquet: 25 minutes"))
        XCTAssertTrue(rendered.contains("EBL: 5 mL"))
        XCTAssertTrue(rendered.contains("Disposition: Home with escort"))
    }

    func testOpNoteRoundTripsThroughCodable() throws {
        let note = try OpNoteBuilder.build(
            procedure: procedure("breast aug"),
            dictated: OpNoteFragments(
                preopDiagnosis: "Bilateral mammary hypoplasia",
                postopDiagnosis: "Bilateral mammary hypoplasia",
                laterality: "bilateral",
                implants: [ImplantRecord(
                    kind: "smooth round silicone", size: "325 cc", lot: "LOT-88213")],
                ebmL: 40))
        let data = try JSONEncoder().encode(note)
        let decoded = try JSONDecoder().decode(OpNote.self, from: data)
        XCTAssertEqual(decoded.procedureName, note.procedureName)
        XCTAssertEqual(decoded.laterality, note.laterality)
        XCTAssertEqual(decoded.implants?.first?.lot, "LOT-88213")
        XCTAssertEqual(decoded.ebmL, note.ebmL)
        XCTAssertEqual(decoded.disposition, note.disposition)
    }

    // MARK: - Dictation parser (golden fixtures, G1 styles: terse resident,
    // verbose attending, ASR-noisy; all synthetic)

    /// Verbose attending style: labeled diagnoses, full implant sentence with
    /// manufacturer and lot, padded numeric phrasing.
    static let verboseDictation = """
        This is Dr. Synth dictating. Preoperative diagnosis: bilateral mammary hypoplasia. \
        Postoperative diagnosis: same. We proceeded with bilateral breast augmentation. \
        Three hundred fifty cc — dictated as 350 cc — high profile silicone gel implants \
        from Mentor, lot number SY7N421, were placed in the subpectoral plane. \
        Estimated blood loss was approximately 75 mL. There were no complications. \
        Dressing: steri-strips and a surgical bra. The patient was discharged home.
        """

    /// Terse resident style: no labels beyond EBL, newlines between facts.
    /// The unlabeled "no complications" line doubles as the fence fixture:
    /// it must parse as None without touching the dressing line below it.
    static let terseDictation = """
        left carpal tunnel release
        tourniquet time 45 minutes
        EBL 5 mL
        no complications
        dressing bacitracin and a soft wrap
        """

    /// ASR-noisy style: mangled units, stray punctuation, missing label colon.
    static let noisyDictation = """
        pre op diagnosis right breast carcinoma status post lumpectomy
        procedure reduction mammoplasty on the, right side
        blood loss approximately 200 CC
        complications, none
        """

    func testVerboseDictationParsesAllFields() {
        let parse = DictationParser.parse(Self.verboseDictation)
        XCTAssertEqual(parse.procedure?.id, "augmentation-mammoplasty")
        XCTAssertEqual(parse.fragments.preopDiagnosis, "bilateral mammary hypoplasia")
        XCTAssertEqual(parse.fragments.laterality, "bilateral")
        XCTAssertEqual(parse.fragments.ebmL, 75)
        XCTAssertEqual(parse.fragments.complications, "None")
        XCTAssertEqual(parse.fragments.dressing, "steri-strips and a surgical bra")
        XCTAssertEqual(parse.fragments.disposition, "discharged home")
    }

    func testVerboseDictationYieldsCompleteImplantRecord() throws {
        let parse = DictationParser.parse(Self.verboseDictation)
        // Exact count, not .first: the end-to-end demo once let a phantom
        // "75 mL EBL" parse as a second 75-cc implant; count fences it.
        XCTAssertEqual(parse.fragments.implants?.count, 1)
        let implant = try XCTUnwrap(parse.fragments.implants?.first)
        XCTAssertEqual(implant.kind, "silicone gel")
        XCTAssertEqual(implant.size, "350")
        XCTAssertEqual(implant.profile, "high")
        XCTAssertEqual(implant.manufacturer, "Mentor")
        XCTAssertEqual(implant.lot, "SY7N421")
    }

    func testTerseDictationParsesNumbersAndSide() throws {
        let parse = DictationParser.parse(Self.terseDictation)
        XCTAssertEqual(parse.procedure?.id, "carpal-tunnel-release")
        XCTAssertEqual(parse.fragments.laterality, "left")
        XCTAssertEqual(parse.fragments.tourniquetMinutes, 45)
        XCTAssertEqual(parse.fragments.ebmL, 5)
        XCTAssertEqual(parse.fragments.complications, "None")
        XCTAssertEqual(parse.fragments.dressing, "bacitracin and a soft wrap")
    }

    func testNoisyDictationToleratesASRNoise() throws {
        let parse = DictationParser.parse(Self.noisyDictation)
        XCTAssertEqual(parse.procedure?.id, "reduction-mammoplasty")
        XCTAssertEqual(parse.fragments.preopDiagnosis,
                       "right breast carcinoma status post lumpectomy")
        XCTAssertEqual(parse.fragments.laterality, "right")
        XCTAssertEqual(parse.fragments.ebmL, 200)
        XCTAssertEqual(parse.fragments.complications, "none")
    }

    func testLateralityAmbiguityRefusesToGuess() {
        // A revision narrative naming both sides must NOT resolve to a side.
        let ambiguous = "revision of the left breast with attention also to the right breast"
        XCTAssertNil(DictationParser.laterality(ambiguous))
    }

    func testLateralityTallyIsConservative() {
        // Both side-words present → refuse, even when one is not anatomical;
        // the safe direction under a wrong-site hazard.
        XCTAssertNil(DictationParser.laterality("the right implant was removed, tissue left intact"))
        XCTAssertEqual(DictationParser.laterality("left side only"), "left")
    }

    func testNumberWordsAreNotTrustedAsQuantities() {
        // ASR renders "one fifty" for 150: unparsed by design, never guessed.
        let parse = DictationParser.parse("breast aug bilateral, EBL one fifty")
        XCTAssertNil(parse.fragments.ebmL)
    }

    func testUnknownProcedureIsNotMatched() {
        let parse = DictationParser.parse("ribbon removal from a gift basket, EBL 0 mL")
        XCTAssertNil(parse.procedure)
        // The numeric field still parses; recognition and extraction are
        // independent failure domains.
        XCTAssertEqual(parse.fragments.ebmL, 0)
    }

    func testLongestSynonymWinsSeptorhinoplasty() {
        let parse = DictationParser.parse("septorhinoplasty performed, EBL 10 mL")
        XCTAssertEqual(parse.procedure?.id, "septorhinoplasty")
    }

    func testImplantWithoutKindStaysVisibleAsUnspecified() throws {
        let parse = DictationParser.parse("implants: 300 cc moderate profile, Mentor, lot A8811")
        let implant = try XCTUnwrap(parse.fragments.implants?.first)
        XCTAssertEqual(implant.kind, "Unspecified")
        XCTAssertEqual(implant.profile, "moderate")
        XCTAssertEqual(implant.manufacturer, "Mentor")
        XCTAssertEqual(implant.lot, "A8811")
    }

    func testTwoImplantSentencesYieldTwoRecords() {
        let parse = DictationParser.parse(
            "A 300 cc saline implant was placed on the right. A 350 cc saline implant was placed on the left.")
        XCTAssertEqual(parse.fragments.implants?.count, 2)
        XCTAssertEqual(parse.fragments.implants?.map(\.size), ["300", "350"])
    }

    func testBloodLossSentenceIsNotAPhantomImplant() throws {
        // Demo-caught: "75 mL" of EBL must not become a 75-cc implant.
        let parse = DictationParser.parse(
            "breast aug bilateral, 350 cc implants placed. Estimated blood loss was approximately 75 mL")
        XCTAssertEqual(parse.fragments.implants?.count, 1)
        XCTAssertEqual(parse.fragments.ebmL, 75)
        XCTAssertEqual(try XCTUnwrap(parse.fragments.implants?.first).size, "350")
    }

    func testLabelNeverCrossesIntoTheNextLine() throws {
        // Demo-caught: "no complications" at line end must not capture the
        // dressing dictated on the following line.
        let parse = DictationParser.parse(
            "left carpal tunnel release\nno complications\ndressing gauze and tape\n")
        XCTAssertEqual(parse.fragments.complications, "None")
        XCTAssertEqual(parse.fragments.dressing, "gauze and tape")
    }

    func testParseToBuildEndToEndNote() throws {
        // The sprint-1 exit demo as one check: dictation text in, structured
        // op note out, with the builder's gating still enforced.
        let parse = DictationParser.parse(Self.verboseDictation)
        let procedure = try XCTUnwrap(parse.procedure)
        let note = try OpNoteBuilder.build(procedure: procedure, dictated: parse.fragments)
        XCTAssertEqual(note.procedureName, "Augmentation mammoplasty")
        XCTAssertEqual(note.laterality, "Bilateral")
        XCTAssertTrue(note.renderedPlainText().contains("Mentor"))
        XCTAssertTrue(note.renderedPlainText().contains("EBL: 75 mL"))
    }

    // MARK: - De-identification

    func testSSNIsMaskedAndReported() {
        let result = mask("SSN 555-01-2345 on file.")
        XCTAssertFalse(result.scrubbed.contains("555-01-2345"))
        XCTAssertTrue(result.scrubbed.contains("[SSN]"))
        XCTAssertEqual(findings(result, .ssn).first?.original, "555-01-2345")
    }

    func testPhoneFormatsAreMasked() {
        let result = mask("call 555.123.4567 or 555 123 4568.")
        XCTAssertEqual(findings(result, .phone).count, 2)
        XCTAssertFalse(result.scrubbed.contains("555.123.4567"))
        XCTAssertFalse(result.scrubbed.contains("555 123 4568"))
        XCTAssertTrue(result.scrubbed.contains("[PHONE]"))
    }

    func testLabeledFaxIsClassifiedAsFax() {
        let result = mask("Fax: (555) 123-4567 at the front desk.")
        XCTAssertFalse(result.scrubbed.contains("123-4567"))
        XCTAssertTrue(result.scrubbed.contains("[FAX]"))
        XCTAssertEqual(findings(result, .fax).count, 1)
        XCTAssertEqual(findings(result, .phone).count, 0)
    }

    func testEmailIsMasked() {
        let result = mask("Contact john.doe@example.invalid for results.")
        XCTAssertFalse(result.scrubbed.contains("john.doe@example.invalid"))
        XCTAssertFalse(result.scrubbed.contains("@"))
        XCTAssertTrue(result.scrubbed.contains("[EMAIL]"))
        XCTAssertEqual(findings(result, .email).first?.original, "john.doe@example.invalid")
    }

    func testIPv4AddressIsMasked() {
        let result = mask("The scanner at 192.168.1.10 failed.")
        XCTAssertFalse(result.scrubbed.contains("192.168.1.10"))
        XCTAssertTrue(result.scrubbed.contains("[IP]"))
        XCTAssertEqual(findings(result, .ip).first?.original, "192.168.1.10")
    }

    func testURLIsMasked() {
        let result = mask("Records at https://records.example.invalid/pt/448821 today.")
        XCTAssertFalse(result.scrubbed.contains("https://records.example.invalid"))
        XCTAssertTrue(result.scrubbed.contains("[URL]"))
        XCTAssertEqual(findings(result, .url).count, 1)
    }

    func testLabeledMRNIsMasked() {
        let result = mask("MRN: 448821 in the chart.")
        XCTAssertFalse(result.scrubbed.contains("448821"))
        XCTAssertTrue(result.scrubbed.contains("[MRN]"))
        XCTAssertEqual(findings(result, .mrn).first?.original, "MRN: 448821")
    }

    func testDatesAcrossEightFormatsAreDetected() {
        let formats = [
            "2026-04-01", "2026/04/01", "01.04.2026", "04/01/26",
            "04/01/2026", "April 1, 2026", "1 April 2026", "April 1",
        ]
        for spelling in formats {
            let result = mask("Dated \(spelling) in chart.")
            XCTAssertEqual(findings(result, .date).count, 1, spelling)
            XCTAssertFalse(result.scrubbed.contains(spelling), spelling)
            XCTAssertTrue(result.scrubbed.contains("[DATE]"), spelling)
        }
    }

    func testDeviceSerialAndLotAreMasked() {
        let result = mask("Serial: SN-99120 and lot number L-8842 on the implant.")
        XCTAssertEqual(findings(result, .deviceSerial).count, 2)
        XCTAssertFalse(result.scrubbed.contains("SN-99120"))
        XCTAssertFalse(result.scrubbed.contains("L-8842"))
        XCTAssertTrue(result.scrubbed.contains("[DEVICE]"))
    }

    func testZipKeepsThreeDigits() {
        let result = mask("Ships to ZIP: 90210 tomorrow.")
        XCTAssertTrue(result.scrubbed.contains("902**"))
        XCTAssertFalse(result.scrubbed.contains("90210"))
        XCTAssertEqual(findings(result, .zip).first?.original, "90210")
    }

    func testAgeBoundaryScrubbedAtNinetyOnly() {
        let result = mask("The first patient is 89 years old and the second is 90 y/o.")
        XCTAssertTrue(result.scrubbed.contains("89 years old"))
        XCTAssertFalse(result.scrubbed.contains("90 y/o"))
        XCTAssertTrue(result.scrubbed.contains("[AGE>89]"))
        XCTAssertEqual(findings(result, .age).count, 1)
    }

    func testHonorificNamesAreMasked() {
        let result = mask("Dr. Smith and Pt. Diaz attended.")
        XCTAssertFalse(result.scrubbed.contains("Smith"))
        XCTAssertFalse(result.scrubbed.contains("Diaz"))
        XCTAssertEqual(findings(result, .personName).count, 2)
        XCTAssertTrue(result.scrubbed.contains("[NAME]"))
    }

    func testKnownNamesRosterIsMasked() {
        let result = mask("Jane Roe returned for sutures.", knownNames: ["Jane Roe"])
        XCTAssertFalse(result.scrubbed.contains("Jane Roe"))
        XCTAssertEqual(findings(result, .personName).first?.original, "Jane Roe")
    }

    func testOrganizationNamesSurviveScrubbing() {
        let result = mask("Dr. Smith referred the patient to The Mayo Clinic.")
        XCTAssertFalse(result.scrubbed.contains("Smith"))
        XCTAssertTrue(result.scrubbed.contains("The Mayo Clinic"))
        XCTAssertEqual(findings(result, .personName).count, 1,
                       "only the honorific name is a person finding")
    }

    func testReviewCandidateFlaggedButNotRemoved() {
        let text = "The resident was assisted by Smith today."
        let result = mask(text)
        XCTAssertEqual(result.scrubbed, text, "ambiguous tokens stay in the text")
        XCTAssertEqual(findings(result, .reviewCandidate).first?.original, "Smith")
        XCTAssertEqual(findings(result, .personName).count, 0)
    }

    func testMaskModeUsesBracketLabelsPerClass() {
        let result = mask("SSN 555-01-2345, phone 555-123-4567, email john.doe@example.invalid.")
        XCTAssertTrue(result.scrubbed.contains("[SSN]"))
        XCTAssertTrue(result.scrubbed.contains("[PHONE]"))
        XCTAssertTrue(result.scrubbed.contains("[EMAIL]"))
        XCTAssertFalse(result.scrubbed.contains("555-01-2345"))
        XCTAssertFalse(result.scrubbed.contains("555-123-4567"))
        XCTAssertFalse(result.scrubbed.contains("john.doe@example.invalid"))
    }

    func testRedactModeProducesFixedWidthBlocks() {
        let result = DeIdentifier.process("SSN 555-01-2345 and MRN: 448821.", mode: .redact)
        XCTAssertEqual(result.scrubbed.components(separatedBy: "████").count - 1, 2)
        XCTAssertFalse(result.scrubbed.contains("█████"), "blocks stay fixed-width")
        XCTAssertFalse(result.scrubbed.contains("555-01-2345"))
        XCTAssertFalse(result.scrubbed.contains("448821"))
    }

    func testHashModeIsStablePerEntityWithinARun() {
        let text = "SSN 555-01-2345 checked against 555-01-2345 and MRN: 448821."
        let result = DeIdentifier.process(text, mode: .hash)
        let expected = sha8("555-01-2345")
        XCTAssertFalse(result.scrubbed.contains("555-01-2345"))
        XCTAssertEqual(result.scrubbed.components(separatedBy: expected).count - 1, 2,
                       "the same entity hashes to the same token inside one run")
        XCTAssertTrue(expected.allSatisfy { $0.isHexDigit })
        XCTAssertEqual(expected.count, 8)
        XCTAssertNotEqual(expected, sha8("MRN: 448821"))
        XCTAssertTrue(result.scrubbed.contains(sha8("MRN: 448821")))
    }

    func testDateShiftMovesAllDatesByOneOffsetWithinThirtyDays() {
        let text = "Surgery on 2026-01-05 with follow-up on 2026-03-20."
        let original = ["2026-01-05", "2026-03-20"].compactMap(isoDate)
        for _ in 0..<5 {
            let result = DeIdentifier.process(text, mode: .dateShift)
            let shifted = isoDates(in: result.scrubbed)
            XCTAssertEqual(shifted.count, 2)
            XCTAssertFalse(result.scrubbed.contains("2026-01-05"))
            XCTAssertFalse(result.scrubbed.contains("2026-03-20"))
            let shiftedDates = shifted.compactMap(isoDate)
            XCTAssertEqual(shiftedDates.count, 2)
            let deltas = zip(shiftedDates, original).map { $0.timeIntervalSince($1) }
            XCTAssertEqual(deltas[0], deltas[1], accuracy: 1,
                           "one run shifts every date by the same offset")
            let days = deltas[0] / 86_400
            XCTAssertGreaterThanOrEqual(abs(days), 1, "a 0-day shift would be a silent no-op")
            XCTAssertLessThanOrEqual(abs(days), 30)
            XCTAssertLessThan(shiftedDates[0], shiftedDates[1], "ordering is preserved")
        }
    }

    func testFindingsCarryOriginalTextAndResolvableRange() {
        let text = "MRN: 448821 in chart."
        let result = mask(text)
        guard let finding = findings(result, .mrn).first else {
            return XCTFail("expected an MRN finding")
        }
        XCTAssertEqual(finding.original, "MRN: 448821")
        XCTAssertEqual(String(text[finding.range]), finding.original,
                       "the finding range indexes into the original text")
    }

    // MARK: - Scribe engine (the app-shell state machine)

    func testScribeBeginParsesVerboseDictation() {
        let parse = ScribeEngine.begin(dictation: Self.verboseDictation)
        XCTAssertEqual(parse.procedure?.id, "augmentation-mammoplasty")
        XCTAssertEqual(parse.fragments.preopDiagnosis, "bilateral mammary hypoplasia")
        XCTAssertEqual(parse.fragments.laterality, "bilateral")
        XCTAssertEqual(parse.fragments.ebmL, 75)
        XCTAssertEqual(parse.fragments.implants?.count, 1)
        XCTAssertTrue(parse.refusals.isEmpty,
                       "the verbose fixture is complete; any refusal here is a regression")
    }

    func testScribeRefusesUnknownProcedureWithGuidance() {
        let parse = ScribeEngine.begin(
            dictation: "This is an appendectomy with incidental appendage removal, EBL 5 mL.")
        XCTAssertNil(parse.procedure)
        XCTAssertEqual(parse.refusals.count, 1)
        XCTAssertTrue(parse.refusals[0].contains("library"),
                      "the refusal must point at the library, not a closest-match guess")
        XCTAssertTrue(parse.refusals[0].contains("50"),
                      "the refusal says how many procedures there are to choose from")
        XCTAssertEqual(parse.fragments.ebmL, 5,
                       "field extraction is independent of procedure recognition")
    }

    func testScribeEditLateralityClearsRefusal() {
        let refused = ScribeEngine.begin(dictation: "breast reduction performed, EBL 10 mL")
        XCTAssertEqual(refused.procedure?.id, "reduction-mammoplasty")
        XCTAssertTrue(refused.refusals.contains { $0.contains("requires a side") })
        guard case .failure = ScribeEngine.note(from: refused) else {
            return XCTFail("a required-laterality procedure without a side must refuse to build")
        }
        let repaired = ScribeEngine.apply(.setLaterality("left"), to: refused)
        XCTAssertFalse(repaired.refusals.contains { $0.contains("requires a side") },
                       "a correct edit clears the refusal it addresses")
        guard case .success(let note) = ScribeEngine.note(from: repaired) else {
            return XCTFail("setting the side must let the note build")
        }
        XCTAssertEqual(note.laterality, "Left")
    }

    func testScribeEditRejectsInvalidLaterality() {
        let parse = ScribeEngine.begin(dictation: Self.verboseDictation)
        let rejected = ScribeEngine.apply(.setLaterality("both"), to: parse)
        XCTAssertEqual(rejected.fragments, parse.fragments,
                       "an invalid edit changes nothing")
        XCTAssertEqual(rejected.procedure, parse.procedure)
        XCTAssertTrue(rejected.refusals.contains { $0.contains("not a valid laterality") },
                      "the rejection is a refusal, never a silent acceptance")
    }

    func testScribeCodingSurfacesCPTRefusals() {
        let parse = ScribeEngine.begin(dictation: "septorhinoplasty performed, EBL 10 mL")
        let (suggestions, refusals) = ScribeEngine.coding(from: parse)
        XCTAssertEqual(suggestions, [], "no code invented for a component-coded procedure")
        XCTAssertEqual(refusals.count, 1)
        XCTAssertTrue(refusals[0].contains("human coder"),
                      "the core's refusal surfaces through the engine verbatim")
    }

    func testScribeTeachingCopyIsScrubbedAndReported() {
        let dictation = """
            Dr. Synth performed left carpal tunnel release. \
            Contact SSN 555-01-2345, phone (555) 010-2345.
            """
        let parse = ScribeEngine.begin(dictation: dictation)
        let copy = ScribeEngine.teachingCopy(from: parse)
        XCTAssertFalse(copy.scrubbed.contains("555-01-2345"))
        XCTAssertFalse(copy.scrubbed.contains("010-2345"))
        XCTAssertFalse(copy.scrubbed.contains("Dr. Synth"))
        XCTAssertTrue(copy.report.contains("risk grade:"),
                      "the report carries a graded release-risk line")
    }

    func testScribeExportDocumentContainsNoteCodesAndAudit() {
        let parse = ScribeEngine.begin(dictation: Self.verboseDictation)
        let (suggestions, codingRefusals) = ScribeEngine.coding(from: parse)
        XCTAssertEqual(codingRefusals, [])
        let document = ScribeEngine.exportDocument(from: parse, approvedCodes: suggestions)
        XCTAssertTrue(document.contains("Procedure performed: Augmentation mammoplasty"),
                      "the rendered note rides in the export")
        XCTAssertTrue(document.contains("19325-50"),
                      "each approved code renders in code-modifier form")
        XCTAssertTrue(document.contains("De-ID report"),
                      "the redaction report rides as the audit footer")
    }

    func testScribeFlowIsDeterministic() throws {
        func runFlow() -> (parse: ScribeParse, note: String, teaching: String, document: String)? {
            var parse = ScribeEngine.begin(dictation: Self.verboseDictation)
            parse = ScribeEngine.apply(.setEBL(80), to: parse)
            parse = ScribeEngine.apply(.setComplications("None"), to: parse)
            guard case .success(let note) = ScribeEngine.note(from: parse) else { return nil }
            let (suggestions, _) = ScribeEngine.coding(from: parse)
            let teaching = ScribeEngine.teachingCopy(from: parse)
            let document = ScribeEngine.exportDocument(from: parse, approvedCodes: suggestions)
            return (parse, note.renderedPlainText(),
                    teaching.scrubbed + "\n" + teaching.report, document)
        }
        let first = try XCTUnwrap(runFlow())
        let second = try XCTUnwrap(runFlow())
        XCTAssertEqual(first.parse, second.parse)
        XCTAssertEqual(first.note, second.note)
        XCTAssertTrue(first.note.contains("EBL: 80 mL"), "the edit rode into the note")
        XCTAssertEqual(first.teaching, second.teaching)
        XCTAssertEqual(first.document, second.document)
    }

    // MARK: - PDF export + first-launch onboarding

    func testPDFDataIsProducedAndStable() throws {
        // The filing artifact: a fixed export-style document with a CPT
        // entry line, rendered with a pinned date. The pin must reach
        // every byte — including the Quartz metadata and file ID, not
        // just the visible layout.
        let document = """
            PROCEDURE NOTE
            Procedure performed: bilateral breast augmentation

            Approved CPT codes:
            19324-50 — bilateral augmentation; modifier 50 documents the bilateral procedure.

            De-ID report — replaced: 2x[NAME] 1x[SSN]; review candidates: 0 (human sign-off required); risk grade: B.
            """
        let pinned = try XCTUnwrap(isoDate("2026-10-13"))
        let first = NotePDFComposer.pdfData(
            for: document, title: "Dr. Synth — sample export", pinnedDate: pinned)
        XCTAssertFalse(first.isEmpty)
        XCTAssertEqual(String(data: first.prefix(4), encoding: .ascii), "%PDF",
                       "PDF magic header")
        let second = NotePDFComposer.pdfData(
            for: document, title: "Dr. Synth — sample export", pinnedDate: pinned)
        XCTAssertEqual(first, second,
                       "a pinned date must make the bytes identical call to call")
    }

    func testPDFContainsTheAuditFooter() throws {
        // The whole pipeline: a real parse → real export document → PDF.
        // PDFKit is a system framework, allowed for the CHECK even though
        // the composer draws through Core Graphics/Core Text.
        let parse = ScribeEngine.begin(dictation: Self.verboseDictation)
        let document = ScribeEngine.exportDocument(from: parse, approvedCodes: [])
        let pdf = NotePDFComposer.pdfData(
            for: document, title: "Dr. Synth — bilateral breast augmentation",
            pinnedDate: try XCTUnwrap(isoDate("2026-10-13")))
        let text = try XCTUnwrap(PDFDocument(data: pdf)?.string,
                                 "the PDF must carry extractable text")
        XCTAssertTrue(text.contains("De-ID report"),
                      "the De-ID report line rides in the PDF footer")
        XCTAssertTrue(text.contains("risk grade:"),
                      "the full verdict, not just the label, is extractable")
        XCTAssertTrue(text.contains("Page 1 of 1"),
                      "the footer page number renders")
        XCTAssertTrue(text.contains("Kestrel Surgical"),
                      "the masthead names the product")
        XCTAssertTrue(text.contains("Operative Note"),
                      "the masthead names the document kind")
    }

    func testOnboardingKeysRoundTrip() throws {
        // A test-only suite exercises the production read/write path the
        // app's FirstLaunchController forwards to.
        let suiteName = "test.com.northlatch.kestrel-surgical.onboarding"
        UserDefaults().removePersistentDomain(forName: suiteName)
        defer { UserDefaults().removePersistentDomain(forName: suiteName) }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))

        let before = FirstLaunchStore.state(defaults: defaults)
        XCTAssertFalse(before.onboarded, "a fresh install has not onboarded")
        XCTAssertNil(before.language, "a fresh install has no stored language")

        FirstLaunchStore.setLanguage(.es, defaults: defaults)
        FirstLaunchStore.completeOnboarding(defaults: defaults)
        let after = FirstLaunchStore.state(defaults: defaults)
        XCTAssertTrue(after.onboarded)
        XCTAssertEqual(after.language, .es)
        XCTAssertEqual(defaults.string(forKey: OnboardingKeys.language), "es",
                       "the language persists at the exact pinned key")
        XCTAssertEqual(defaults.bool(forKey: OnboardingKeys.onboarded), true,
                       "completion persists at the exact pinned key")

        XCTAssertEqual(FirstLaunchStore.language(forRawValue: "en"), .en)
        XCTAssertEqual(FirstLaunchStore.language(forRawValue: "es"), .es)
        XCTAssertNil(FirstLaunchStore.language(forRawValue: "fr"),
                     "a stored value outside en/es reads back as nil")
        XCTAssertNil(FirstLaunchStore.language(forRawValue: "EN"),
                     "casing is not normalized — the vocabulary is exact")
        XCTAssertNil(FirstLaunchStore.language(forRawValue: ""))
        XCTAssertNil(FirstLaunchStore.language(forRawValue: nil))
    }
}

// MARK: - Generated registration (port from XCTest)
extension SurgeonChecks {
    // MARK: - OpenMed-inspired v0.2: context boost, street addresses,
    // deterministic surrogates, redaction report

    func testLabeledSpaceSeparatedSSNIsMerged() {
        let result = mask("SSN: 555 01 2345 on file")
        XCTAssertFalse(result.scrubbed.contains("555 01 2345"))
        XCTAssertTrue(result.scrubbed.contains("[SSN]"))
        XCTAssertTrue(result.scrubbed.contains("SSN:"), "the label stays; only the digits are the finding")
    }

    func testLabeledNPIIsMaskedAndPlainDigitsAreNot() {
        let labeled = mask("NPI: 1234567893")
        XCTAssertTrue(labeled.scrubbed.contains("[NPI]"))
        XCTAssertFalse(labeled.scrubbed.contains("1234567893"))
        XCTAssertTrue(labeled.scrubbed.contains("NPI:"))
        // A bare 10-digit run is a phone number here, never an NPI.
        let bare = mask("call 5550102345 today")
        XCTAssertEqual(findings(bare, .npi).count, 0)
        XCTAssertEqual(findings(bare, .phone).count, 1)
    }

    func testPatientIDLabelMasksIdentifier() {
        let result = mask("patient ID: A88213-7 in the system")
        XCTAssertTrue(result.scrubbed.contains("[ID]"))
        XCTAssertFalse(result.scrubbed.contains("A88213-7"))
        XCTAssertTrue(result.scrubbed.contains("patient ID"))
    }

    func testStreetAddressIsMasked() {
        let result = mask("the patient lives at 450 Lexington Avenue now")
        XCTAssertTrue(result.scrubbed.contains("[ADDRESS]"))
        XCTAssertFalse(result.scrubbed.contains("450 Lexington Avenue"))
        XCTAssertEqual(findings(result, .streetAddress).count, 1)
    }

    static let surrogateDictation = """
        Dr. Synth evaluated the patient at 450 Lexington Avenue.
        SSN 555-01-2345, phone (555) 010-2345, patient ID: A88213-7,
        email m.calloway@midwest-care.org.
        Seen on 10/21/2026 with follow-up November 3, 2026.
        """

    func testSurrogateModeIsFullyDeterministic() {
        let first = DeIdentifier.process(Self.surrogateDictation, mode: .surrogate)
        let second = DeIdentifier.process(Self.surrogateDictation, mode: .surrogate)
        XCTAssertEqual(first.scrubbed, second.scrubbed,
                       "same document, same surrogate output — the diffability contract")
        XCTAssertFalse(first.scrubbed.contains("555-01-2345"))
        XCTAssertFalse(first.scrubbed.contains("010-2345"))
        XCTAssertFalse(first.scrubbed.contains("A88213-7"))
        XCTAssertFalse(first.scrubbed.contains("midwest-care.org"))
        XCTAssertFalse(first.scrubbed.contains("Dr. Synth"))
    }

    func testSurrogateValuesLiveInFictionalRanges() {
        let result = DeIdentifier.process(Self.surrogateDictation, mode: .surrogate)
        XCTAssertTrue(result.scrubbed.contains("555-01"), "phone surrogate in the fictional 555-01xx block")
        XCTAssertTrue(result.scrubbed.contains("900-90-"), "SSN surrogate in the unassigned 900 block")
        XCTAssertTrue(result.scrubbed.contains("@example.com"))
    }

    func testRedactionReportCountsClassesAndFlagsReview() {
        let result = mask("Dr. Synth called from Lexington about the account. SSN 555-01-2345.")
        let report = result.redactionReport()
        XCTAssertTrue(report.contains("1x[SSN]"))
        XCTAssertTrue(report.contains("1x[NAME]"))
        XCTAssertTrue(report.contains("review candidates: 1"))
    }


    // MARK: - v0.3: deciding check digits, national IDs, licenses, Spanish
    // dates, risk grades, teaching verdicts, batch, and the CPT engine

    func testLabeledValidDNIIsScrubbed() {
        // 12345678 mod 23 = 14 → letters[14] = 'Z' — a classically valid DNI.
        let result = mask("DNI: 12345678Z on the wristband")
        XCTAssertTrue(result.scrubbed.contains("[NATIONAL-ID]"))
        XCTAssertFalse(result.scrubbed.contains("12345678Z"))
        XCTAssertTrue(result.scrubbed.contains("DNI:"))
    }

    func testLabeledInvalidDNIGoesToHumanReview() {
        // Wrong control letter under a label: probable typo of a real ID.
        // Scrubbing hides the error; keeping silently leaks it. Review does both right.
        let result = mask("DNI: 12345678A on the wristband")
        XCTAssertTrue(result.scrubbed.contains("12345678A"), "kept for correction")
        XCTAssertEqual(findings(result, .nationalID).count, 0)
        XCTAssertEqual(findings(result, .reviewCandidate).count, 1)
    }

    func testBareDNIRequiresValidCheckLetter() {
        let valid = mask("contact 12345678Z for records")
        XCTAssertEqual(findings(valid, .nationalID).count, 1)
        let invalid = mask("contact 12345678A for records")
        XCTAssertEqual(findings(invalid, .nationalID).count, 0,
                       "an invalid control letter is not a national ID — the check digit decides")
    }

    func testLicenseNumberLabeledIsMasked() {
        let result = mask("license: B-8734-9921 verified")
        XCTAssertTrue(result.scrubbed.contains("[LICENSE]"))
        XCTAssertFalse(result.scrubbed.contains("B-8734-9921"))
    }

    func testSpanishLongFormDateIsDetectedAndShiftsInShape() {
        let masked = mask("visto el 21 de octubre de 2026 en consulta")
        XCTAssertTrue(masked.scrubbed.contains("[DATE]"), "Spanish date detected")
        let shifted = DeIdentifier.process(
            "visto el 21 de octubre de 2026 en consulta", mode: .dateShift)
        XCTAssertFalse(shifted.scrubbed.contains("21 de octubre de 2026"), "date moved")
        XCTAssertTrue(shifted.scrubbed.range(of: "de (enero|febrero|marzo|abril|mayo|junio|julio|agosto|septiembre|octubre|noviembre|diciembre) de \\d{4}", options: .regularExpression) != nil,
                      "a shifted Spanish date renders back in Spanish shape")
    }

    func testRiskGradesScaleDeterministically() {
        XCTAssertEqual(DeIdentifier.process("no identifiers here", mode: .mask).riskGrade, .green)
        XCTAssertEqual(mask("SSN 555-01-2345.").riskGrade, .yellow)
        XCTAssertEqual(mask("Dr. Synth called from Lexington about the account.").riskGrade, .orange)
        XCTAssertEqual(mask("Dr. Synth saw Ms. Arden from Riveview near Calton beside Dorney around Maplewood and Brantwood.").riskGrade, .red)
    }

    func testTeachingProfileAddsReadinessVerdict() {
        let text = "SSN 555-01-2345."
        let teaching = DeIdentifier.process(text, mode: .mask, profile: .teaching)
        XCTAssertTrue(teaching.redactionReport().contains("Teaching-file ready."))
        let strict = DeIdentifier.process(text, mode: .mask, profile: .strict)
        XCTAssertFalse(strict.redactionReport().contains("Teaching-file ready."))
    }

    func testProcessBatchMatchesPerDocumentProcessing() {
        let texts = ["SSN 555-01-2345.", "DNI: 12345678Z", "clean page"]
        let batch = DeIdentifier.processBatch(texts, mode: .mask)
        XCTAssertEqual(batch.count, 3)
        XCTAssertEqual(batch[0].scrubbed, DeIdentifier.process(texts[0], mode: .mask).scrubbed)
        XCTAssertEqual(batch[1].scrubbed, DeIdentifier.process(texts[1], mode: .mask).scrubbed)
        XCTAssertEqual(batch[2].riskGrade, .green)
    }

    // MARK: - CPT assist (deterministic, refusal-first)

    private func procedureByID(_ id: String) -> SurgicalProcedure? {
        ProcedureLibrary.all.first { $0.id == id }
    }

    func testBilateralAugmentationSuggestsModifier50() throws {
        let augmentation = try XCTUnwrap(procedureByID("augmentation-mammoplasty"))
        let (suggestions, refusals) = CPTAssist.suggest(
            [CPTInput(procedure: augmentation, laterality: "bilateral")])
        XCTAssertEqual(refusals, [])
        let suggestion = try XCTUnwrap(suggestions.first)
        XCTAssertEqual(suggestion.code, "19325")
        XCTAssertEqual(suggestion.modifiers, ["50"])
        XCTAssertEqual(suggestion.rendered, "19325-50")
        XCTAssertTrue(suggestion.rationale.contains("modifier 50"))
    }

    func testLeftCarpalTunnelSuggestsModifierLT() throws {
        let ctr = try XCTUnwrap(procedureByID("carpal-tunnel-release"))
        let (suggestions, _) = CPTAssist.suggest([CPTInput(procedure: ctr, laterality: "left")])
        XCTAssertEqual(try XCTUnwrap(suggestions.first).rendered, "64721-LT")
        let (right, _) = CPTAssist.suggest([CPTInput(procedure: ctr, laterality: "Right")])
        XCTAssertEqual(try XCTUnwrap(right.first).rendered, "64721-RT")
    }

    func testComponentCodedProcedureRefusesWithReason() throws {
        let srp = try XCTUnwrap(procedureByID("septorhinoplasty"))
        let (suggestions, refusals) = CPTAssist.suggest([CPTInput(procedure: srp, laterality: nil)])
        XCTAssertEqual(suggestions, [], "no code invented")
        XCTAssertEqual(refusals.count, 1)
        XCTAssertTrue(refusals[0].contains("human coder"), "refusal states who decides")
    }

    func testRequiredLateralityMissingRefuses() throws {
        // Carpal tunnel: a real code AND a required side — the pure case for
        // the laterality refusal (skin-lesion-excision would refuse earlier
        // on its nil code, masking this rule).
        let ctr = try XCTUnwrap(procedureByID("carpal-tunnel-release"))
        let (suggestions, refusals) = CPTAssist.suggest([CPTInput(procedure: ctr, laterality: nil)])
        XCTAssertEqual(suggestions, [])
        XCTAssertEqual(refusals.count, 1)
        XCTAssertTrue(refusals[0].contains("refusing rather than guessing"))
    }

    func testSecondDistinctProcedureGainsModifier59() throws {
        let augmentation = try XCTUnwrap(procedureByID("augmentation-mammoplasty"))
        let mastopexy = try XCTUnwrap(procedureByID("mastopexy"))
        let (suggestions, _) = CPTAssist.suggest([
            CPTInput(procedure: augmentation, laterality: "bilateral"),
            CPTInput(procedure: mastopexy, laterality: "bilateral"),
        ])
        XCTAssertEqual(suggestions.count, 2)
        XCTAssertEqual(suggestions[0].modifiers, ["50"])
        XCTAssertEqual(suggestions[1].modifiers, ["50", "59"], "second distinct procedure gains 59")
    }

    // MARK: - G2 eval harness (the de-ID measurement machine)

    func testEvalCorpusIsDeterministic() {
        XCTAssertEqual(DeIdEvalCorpus.passages, DeIdEvalCorpus.passages,
                       "the corpus is fixed tables: two builds must be identical, forever")
    }

    func testEvalCorpusSizeMeetsV0Target() {
        let passages = DeIdEvalCorpus.passages
        XCTAssertGreaterThanOrEqual(passages.count, 120)
        for (index, passage) in passages.enumerated() {
            XCTAssertFalse(passage.planted.isEmpty, "passage \(index) plants nothing")
        }
        let planted = passages.reduce(0) { $0 + $1.planted.count }
        XCTAssertGreaterThanOrEqual(planted, 400)
    }

    func testCoveredClassRecallIsPerfectByConstruction() {
        let report = DeIdEvalHarness.evaluate(mode: .mask)
        let plantedKinds = Set(DeIdEvalCorpus.passages.flatMap { $0.planted.map(\.kind) })
        XCTAssertEqual(
            Set(DeIdEvalCorpus.coveredClasses), plantedKinds,
            "every covered class must have planted entries — a class with nothing planted proves nothing")
        for score in report.scores where DeIdEvalCorpus.coveredClasses.contains(score.kind) {
            XCTAssertEqual(
                score.recall, 1.0,
                "\(score.kind.rawValue): \(score.planted - score.detected) of \(score.planted)"
                    + " planted identifiers missed — a detector changed under us")
        }
    }

    func testResidualLeaksAreZeroInMaskMode() {
        XCTAssertEqual(DeIdEvalHarness.residualLeaks(mode: .mask), [],
                       "residual PII must be zero for release (eval-strategy.md §5)")
    }

    func testReportIsDeterministicAndNamesWorstClass() {
        let first = DeIdEvalHarness.evaluate(mode: .mask).renderedReport()
        let second = DeIdEvalHarness.evaluate(mode: .mask).renderedReport()
        XCTAssertEqual(first, second, "the rendered report is identical every run")
        XCTAssertTrue(first.contains("recall"))
        XCTAssertTrue(first.contains("worst"))
    }

    func testSurrogateModeLeaksAreZero() {
        XCTAssertEqual(DeIdEvalHarness.residualLeaks(mode: .surrogate), [],
                       "surrogate replacement must leave no planted identifier verbatim")
    }

    // MARK: - G1 note eval (the note-generation measurement machine)

    private func libraryProcedure(_ id: String) -> SurgicalProcedure? {
        ProcedureLibrary.all.first { $0.id == id }
    }

    func testNoteFixturesAreDeterministic() {
        let first = OpNoteEvalHarness.fixtures
        let second = OpNoteEvalHarness.fixtures
        XCTAssertEqual(first, second,
                       "the fixture set is fixed tables: two builds must be identical, forever")
        XCTAssertEqual(first.count, 45, "15 procedures × 3 styles")
        var stylesByProcedure: [String: Set<FixtureStyle>] = [:]
        for fixture in first {
            XCTAssertFalse(
                fixture.dictation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                "\(fixture.procedureID)/\(fixture.style.rawValue): a fixture dictates nothing")
            stylesByProcedure[fixture.procedureID, default: []].insert(fixture.style)
        }
        XCTAssertEqual(stylesByProcedure.count, 15, "fifteen distinct procedures")
        for (id, styles) in stylesByProcedure.sorted(by: { $0.key < $1.key }) {
            XCTAssertEqual(styles, Set(FixtureStyle.allCases),
                           "\(id) must be dictated in all three G1 styles")
        }
    }

    func testFieldRecallIsPerfectOnCoveredFields() {
        let report = OpNoteEvalHarness.evaluate()
        XCTAssertEqual(report.exactFixtures, report.fixtures,
                       "every fixture must parse to its expected fragments exactly under the current parser")
        let gapFields = Set(OpNoteEvalHarness.fixtures.flatMap(\.expectedGaps))
        for score in report.fieldScores where score.planted > 0 && !gapFields.contains(score.field) {
            XCTAssertEqual(
                score.recall, 1.0,
                "\(score.field): \(score.planted - score.correct) of \(score.planted) planted values"
                    + " missed — the parser changed under us; never weaken the parser to pass this")
        }
        for score in report.fieldScores where score.extracted > 0 {
            XCTAssertEqual(
                score.precision, 1.0,
                "\(score.field): \(score.extracted - score.correct) of \(score.extracted) extracted"
                    + " values were nothing planted — a hallucinated extraction")
        }
    }

    func testStructureCompletenessMeetsTarget() {
        let report = OpNoteEvalHarness.evaluate()
        XCTAssertGreaterThanOrEqual(
            report.structureCompleteness, 0.95,
            "eval-strategy §4 gate: note-structure completeness ≥ 95%"
                + " (actual \(report.structureCompleteness))")
        XCTAssertEqual(
            report.structureCompleteness, 1.0,
            "by construction every covered section must render exactly"
                + " (actual \(report.structureCompleteness))")
    }

    func testRefusalFixturesRefuse() {
        let refusalFixtures = OpNoteEvalHarness.fixtures.filter { fixture in
            guard let procedure = libraryProcedure(fixture.procedureID) else { return false }
            return procedure.laterality == .required && fixture.expectedFragments.laterality == nil
        }
        XCTAssertGreaterThanOrEqual(
            refusalFixtures.count, 2,
            "the set must include deliberately ambiguous-laterality dictations")
        for fixture in refusalFixtures {
            let parse = DictationParser.parse(fixture.dictation)
            XCTAssertNil(
                parse.fragments.laterality,
                "\(fixture.procedureID)/\(fixture.style.rawValue):"
                    + " ambiguous laterality must parse to nil, never a guess")
        }
        let report = OpNoteEvalHarness.evaluate()
        XCTAssertEqual(report.refusalFixtures, refusalFixtures.count)
        XCTAssertEqual(
            report.refusedCorrectly, refusalFixtures.count,
            "every ambiguous dictation must make the builder refuse (missingLaterality)")
    }

    func testReportRendersWorstFieldAndGaps() {
        let first = OpNoteEvalHarness.evaluate().renderedReport()
        let second = OpNoteEvalHarness.evaluate().renderedReport()
        XCTAssertEqual(first, second, "the rendered report is identical every run")
        XCTAssertTrue(first.contains("worst field"), "the report names its worst field")
        XCTAssertTrue(first.contains("structure completeness"),
                      "the report prints the completeness number the strategy gates on")
        let gapFields = Set(OpNoteEvalHarness.fixtures.flatMap(\.expectedGaps))
        XCTAssertFalse(gapFields.isEmpty, "the set must exercise known v0 gaps")
        for gap in gapFields.sorted() {
            XCTAssertTrue(first.contains(gap),
                          "expected gap '\(gap)' must be listed verbatim, never hidden")
        }
    }

    // MARK: - Dictation availability (the on-device-only decision core)

    func testDictationReadinessGrantsOnlyWhenAllConditionsHold() {
        // The 8-cell truth table — permission (granted / not) ×
        // on-device support × recognizer presence. Exactly one cell is
        // ready: (granted, true, true). The loop runs all four permission
        // states so every non-granted state is pinned to the permission
        // refusal, not just one representative.
        var readyCells = 0
        for permission in [DictationPermission.granted, .denied, .notDetermined, .restricted] {
            for onDeviceSupported in [false, true] {
                for recognizerPresent in [false, true] {
                    let verdict = DictationAvailability.readiness(
                        permission: permission,
                        onDeviceSupported: onDeviceSupported,
                        recognizerPresent: recognizerPresent)
                    if permission == .granted, onDeviceSupported, recognizerPresent {
                        XCTAssertEqual(verdict, .ready, "the all-conditions cell must be ready")
                        readyCells += 1
                    } else if permission != .granted {
                        XCTAssertEqual(verdict, .refused(.permissionDenied),
                                       "\(permission) must refuse with the SPECIFIC permission refusal")
                    } else if !recognizerPresent {
                        XCTAssertEqual(verdict, .refused(.recognizerUnavailable),
                                       "a missing recognizer must be named as such")
                    } else {
                        XCTAssertEqual(verdict, .refused(.onDeviceUnavailable),
                                       "an on-device gap must be named as such")
                    }
                }
            }
        }
        XCTAssertEqual(readyCells, 1, "exactly one ready cell in the truth table")
    }

    func testDictationRefusalMessagesNeverMentionCloudUsage() {
        for refusal in [DictationRefusal.permissionDenied, .onDeviceUnavailable, .recognizerUnavailable] {
            let message = refusal.message
            XCTAssertFalse(message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                           "\(refusal): the message must be user-readable, not empty")
            let lower = message.lowercased()
            XCTAssertTrue(lower.contains("type"),
                          "\(refusal): the message must name the fix (typing always works)")
            if lower.contains("cloud") {
                XCTAssertTrue(lower.contains("never"),
                              "\(refusal): the cloud may appear only to state it is never used")
            }
        }
    }

    func testReadinessIsPureAndStable() {
        // Same inputs → same verdict, ten times over: readiness is a pure
        // function of its arguments, not of history or hidden state.
        for permission in [DictationPermission.granted, .denied, .notDetermined, .restricted] {
            for onDeviceSupported in [false, true] {
                for recognizerPresent in [false, true] {
                    let initial = DictationAvailability.readiness(
                        permission: permission,
                        onDeviceSupported: onDeviceSupported,
                        recognizerPresent: recognizerPresent)
                    for _ in 0..<10 {
                        XCTAssertEqual(
                            DictationAvailability.readiness(
                                permission: permission,
                                onDeviceSupported: onDeviceSupported,
                                recognizerPresent: recognizerPresent),
                            initial,
                            "repeat calls must return the identical verdict")
                    }
                }
            }
        }
    }

    // MARK: - NER provider seam (rules-backed today, ONNX-ready tomorrow)

    /// Scripted provider for the seam checks: returns its fixed spans
    /// regardless of the input — deterministic, no model, no network, and
    /// hostile-friendly (it will happily carry impossible offsets).
    private struct ScriptedNERProvider: NERProvider {
        let name = "scripted"
        let spans: [NERSpan]
        func findPII(_ text: String) -> [NERSpan] { spans }
    }

    /// Fixed 10-passage synthetic set for the parity check — shapes the G2
    /// corpus plants sparsely: dense multibyte Spanish, labeled check-digit
    /// IDs (valid and invalid), all-lowercase runs, repeated tokens, and
    /// identifier-saturated lines. All fictional, same doctrine as the
    /// corpus value tables.
    private static let nerParityPassages: [String] = [
        "El paciente Íñigo Ojeda, DNI 12345678Z, nació el 3 de enero de 2024.",
        "Cita: 12/30/2024 a las 8:00 con Bree Calloway en 221B Baker Street.",
        "NPI: 1234567893 y NPI: 1234567894 — uno válido, uno que no lo es.",
        "Teléfonos: (555) 010-2288 · fax 555-021-0091 · correo a.b@example.com.",
        "Nº de historia: MRN 88-22114; lote nº LOT-77321; serie S/N 9F2-114.",
        "Visit on 3rd October 2026: blood pressure 120/80, no acute distress.",
        "José Luis Rodríguez-Suárez acudió por dolor lumbar de 2 semanas.",
        "segunda opinión — sin mayúsculas iniciales, con 900-90-1023 en texto.",
        "Repeated tokens repeated tokens repeated tokens 10001 10001 10001.",
        "Mixed François Müller email francois@example.org IP 10.1.2.3 zip 12345.",
    ]

    /// Byte-for-byte finding equality: count, order, kind, span, original.
    private func assertFindingsMatch(_ seam: [DeIdFinding], _ baseline: [DeIdFinding], _ label: String) {
        XCTAssertEqual(seam.count, baseline.count, "\(label): finding count diverged from the rules pipeline")
        for (index, pair) in zip(seam, baseline).enumerated() {
            XCTAssertEqual(pair.0.kind, pair.1.kind, "\(label) finding \(index): kind diverged")
            XCTAssertEqual(pair.0.range.lowerBound, pair.1.range.lowerBound, "\(label) finding \(index): lower bound diverged")
            XCTAssertEqual(pair.0.range.upperBound, pair.1.range.upperBound, "\(label) finding \(index): upper bound diverged")
            XCTAssertEqual(pair.0.original, pair.1.original, "\(label) finding \(index): original diverged")
        }
    }

    func testNilProviderIsBitForBitParity() {
        // The entire in-tree G2 corpus (120 passages, every class planted) is
        // the parity base the mission prefers; the fixed 10-passage set adds
        // multibyte-heavy and hostile shapes. nil must reproduce the rules
        // pipeline verbatim — and augmenting with the rules provider itself
        // must be the identity (every proposed span overlaps its own rule
        // finding and loses), proving the floor invariant through the merge
        // path, not just the nil shortcut.
        var totalFindings = 0
        let passages = DeIdEvalCorpus.passages.map(\.text) + Self.nerParityPassages
        for (passageIndex, text) in passages.enumerated() {
            let baseline = DeIdentifier.detect(text: text)
            totalFindings += baseline.count
            assertFindingsMatch(
                DeIdentifier.detect(text: text, augmenting: nil), baseline,
                "passage \(passageIndex) nil-provider")
            assertFindingsMatch(
                DeIdentifier.detect(text: text, augmenting: RulesNERProvider()), baseline,
                "passage \(passageIndex) rules-self-augmented")
        }
        XCTAssertGreaterThanOrEqual(totalFindings, 700,
                                    "parity must run over a corpus that actually finds things")
    }

    func testRulesWinOverlapsAgainstModelSpans() {
        let label = "Chart note: SSN "
        let digits = "123-45-6789"
        let text = label + digits + " verified by registrar."
        let lower = label.utf8.count
        let upper = lower + digits.utf8.count
        // The model claims the SSN digits as a DATE, plus a second span that
        // only touches their edge — every overlap, full or partial, must
        // lose to the rules, whatever the confidence.
        let provider = ScriptedNERProvider(spans: [
            NERSpan(text: digits, kind: .date, lowerBound: lower, upperBound: upper, confidence: 0.99),
            NERSpan(text: "9 verified", kind: .personName, lowerBound: upper - 1, upperBound: upper + 9, confidence: 0.99),
        ])
        let baseline = DeIdentifier.detect(text: text)
        let merged = DeIdentifier.detect(text: text, augmenting: provider)
        XCTAssertTrue(baseline.contains { $0.kind == .ssn && $0.original == digits },
                      "the fixture must actually plant a rule-found SSN")
        assertFindingsMatch(merged, baseline,
                            "model spans overlapping rules findings must change nothing")
        XCTAssertFalse(merged.contains { $0.kind == .date },
                       "the overlapping model span must be discarded, not converted")
        XCTAssertFalse(merged.contains { $0.kind == .personName },
                       "the edge-touching model span must be discarded, not converted")
    }

    func testLowConfidenceModelSpanBecomesReviewCandidate() throws {
        // "ambulated" is a token no rule claims; the model proposes it as a
        // person name at confidence 0.3. The doctrine: probably-real but
        // uncertain routes to the human — a review candidate, reported, with
        // the original kept, never a replacement.
        let lead = "The patient "
        let word = "ambulated"
        let text = lead + word + " without assistance before discharge."
        let lower = lead.utf8.count
        let upper = lower + word.utf8.count
        XCTAssertTrue(DeIdentifier.detect(text: text).isEmpty,
                      "the fixture must plant no rule findings of its own")
        let provider = ScriptedNERProvider(spans: [
            NERSpan(text: word, kind: .personName, lowerBound: lower, upperBound: upper, confidence: 0.3),
        ])
        let merged = DeIdentifier.detect(text: text, augmenting: provider)
        XCTAssertEqual(merged.count, 1, "exactly the routed model span may appear")
        let candidate = try XCTUnwrap(merged.first, "the low-confidence span must be reported")
        XCTAssertEqual(candidate.kind, .reviewCandidate,
                       "confidence below 0.5 routes to human review, not a replacement")
        XCTAssertEqual(candidate.original, word, "the original is kept, never replaced")
        let utf8 = text.utf8
        XCTAssertEqual(candidate.range,
                       utf8.index(utf8.startIndex, offsetBy: lower)..<utf8.index(utf8.startIndex, offsetBy: upper),
                       "the review candidate must carry the proposed span verbatim")
    }

    func testOutOfBoundsModelSpanIsDropped() {
        // "ó" occupies bytes 16-17; every span below is impossible output:
        // far out of bounds, negative, inverted, mid-scalar, empty, and
        // extreme. Hostile or broken model output must never crash and
        // never add or corrupt a finding — completing this check is itself
        // the no-crash proof.
        let text = "El paciente naci" + "ó" + " el 21 de octubre de 2026 en Gijón."
        let hostile: [(Int, Int)] = [
            (10_000, 10_050),
            (-20, 4),
            (40, 20),
            (17, 20),
            (0, 0),
            (Int.max / 2, Int.max / 2 + 5),
        ]
        let spans = hostile.map {
            NERSpan(text: "hostile", kind: .ssn, lowerBound: $0.0, upperBound: $0.1, confidence: 1.0)
        }
        let baseline = DeIdentifier.detect(text: text)
        XCTAssertFalse(baseline.isEmpty, "the fixture must actually plant rule findings")
        let merged = DeIdentifier.detect(text: text, augmenting: ScriptedNERProvider(spans: spans))
        assertFindingsMatch(merged, baseline, "hostile spans must leave the rules findings untouched")
    }

    func testHighConfidenceNovelSpanIsAccepted() {
        // "Bree" — the FIRST word of a bare multiword name — is a shape the
        // v0 rules do not own: the mid-sentence heuristic requires a
        // lowercase follower and "Calloway" follows capitalized, so the
        // rules flag only the name's tail. (Sentence-initial bare surnames
        // like "Vargas …" became rules review candidates when the release
        // gate landed — pinned by testSentenceInitialSurnameIsAReviewCandidate.)
        // A confident novel span becomes a finding of the proposed kind.
        let word = "Bree"
        let text = "Patient \(word) Calloway called about the result."
        let lowerBound = text.utf8.distance(from: text.utf8.startIndex, to: text.utf8.firstIndex(of: UInt8(ascii: "B"))!)
        let upperBound = lowerBound + word.utf8.count
        let wordRange = text.range(of: word)!
        XCTAssertFalse(
            DeIdentifier.detect(text: text).contains { $0.range.overlaps(wordRange) },
            "the fixture must plant no rule findings over the novel span")
        let provider = ScriptedNERProvider(spans: [
            NERSpan(text: word, kind: .personName, lowerBound: lowerBound, upperBound: upperBound, confidence: 0.9),
        ])
        let merged = DeIdentifier.detect(text: text, augmenting: provider)
        let novel = merged.filter { $0.original == word }
        XCTAssertEqual(novel.count, 1, "exactly the accepted model span covers the novel word")
        XCTAssertEqual(novel[0].kind, .personName,
                       "a confident novel span is accepted as the proposed kind, not routed to review")
        XCTAssertEqual(novel[0].range.lowerBound, wordRange.lowerBound, "span starts at the proposed offset")
        XCTAssertEqual(novel[0].range.upperBound, wordRange.upperBound, "span ends at the proposed offset")
        // The rules floor survives the merge beside it: the name's TAIL
        // stays the rules' own review candidate.
        XCTAssertTrue(
            merged.contains { $0.original == "Calloway" && $0.kind == .reviewCandidate },
            "the rules' flag on the name's tail survives the model merge")
    }

    // MARK: - Audit log & entitlements (E7/S7.2 + E8/S8.2)

    /// ISO-8601 UTC instant helper for caller-supplied test clocks.
    private func isoInstant(_ s: String) -> Date? {
        ISO8601DateFormatter().date(from: s)
    }

    /// A valid sample license signed by the mission keypair (short expiry):
    /// canonical sorted-key JSON claims, then the base64 Ed25519 signature
    /// over exactly those claims bytes. The signing private key lives only
    /// in the mission journal; this file carries the public sample.
    static let sampleLicense = """
        {"expiresAt":"2026-12-31T23:59:59Z","licensee":"Northlatch Labs Evaluation","product":"kestrel-surgical"}
        dUGwjONyagc9L5t8ghPLd8ToafYPKA0nux6fyrDuVBYiU5eXh1b/6DFAQvx7hSkH3KYUsxLadtt9j9IsTbccBg==
        """

    func testEmptyAuditLogVerifies() {
        guard case .success = AuditLog().verify() else {
            XCTFail("an empty log is a valid (vacuous) chain")
            return
        }
        guard case .success = AuditLog(entries: []).verify() else {
            XCTFail("a rehydrated empty chain verifies too")
            return
        }
    }

    func testChainTamperDetection() throws {
        var log = AuditLog()
        let base = try XCTUnwrap(isoInstant("2026-10-13T08:00:00Z"))
        for i in 0..<5 {
            log.append(kind: i % 2 == 0 ? .noteBuilt : .exportPerformed,
                       timestamp: base.addingTimeInterval(TimeInterval(60 * i)),
                       detail: "procedures=1;codes=\(i);deidClasses=none")
        }
        guard case .success = log.verify() else {
            XCTFail("the pristine five-entry chain must verify before tampering")
            return
        }
        // Flip one character in a middle entry's detail — codes=2 → codes=9 —
        // keeping every stored hash as-is, exactly what an editor would do.
        var entries = log.entries
        let middle = entries[2]
        entries[2] = AuditEntry(
            kind: middle.kind,
            timestamp: middle.timestamp,
            detail: middle.detail.replacingOccurrences(of: "codes=2", with: "codes=9"),
            previousHash: middle.previousHash,
            entryHash: middle.entryHash)
        guard case .failure(2) = AuditLog(entries: entries).verify() else {
            XCTFail("the first mismatch must name exactly the edited index (2)")
            return
        }
        guard case .success = log.verify() else {
            XCTFail("the pristine twin still verifies — detection is not blanket failure")
            return
        }
    }

    func testAuditRenderingIsDeterministic() throws {
        var log = AuditLog()
        let start = try XCTUnwrap(isoInstant("2026-10-13T08:00:00Z"))
        log.append(kind: .noteBuilt, timestamp: start,
                   detail: "procedures=1;codes=0;deidClasses=none")
        log.append(kind: .exportPerformed, timestamp: start.addingTimeInterval(5400),
                   detail: "procedures=1;codes=2;deidClasses=date+personName")
        let first = log.rendered()
        XCTAssertEqual(first, log.rendered(),
                       "the same log renders to identical bytes")
        XCTAssertEqual(first, AuditLog(entries: log.entries).rendered(),
                       "rendering depends only on entries, so a rehydrated copy matches")
        XCTAssertTrue(first.contains("noteBuilt") && first.contains("exportPerformed"),
                      "rendering carries the event kinds")
        XCTAssertTrue(first.contains("2026-10-13T08:00:00Z") && first.contains("2026-10-13T09:30:00Z"),
                      "rendering carries the ISO-8601 UTC timestamps")
        XCTAssertFalse(first.contains("@"), "no PHI shape can appear in the rendering")
        XCTAssertFalse(first.contains("MRN"), "no identifier labels can appear in the rendering")
        XCTAssertEqual(
            try NSRegularExpression(pattern: "\\d{3}-\\d{2}-\\d{4}")
                .numberOfMatches(in: first, range: NSRange(first.startIndex..., in: first)), 0,
            "no SSN-shaped digit runs can appear in the rendering")
    }

    func testValidLicenseIsAccepted() throws {
        let now = try XCTUnwrap(isoInstant("2026-10-13T12:00:00Z"))
        let entitlement = LicenseValidator.validate(Self.sampleLicense, now: now)
        guard case .licensed(let claims) = entitlement else {
            XCTFail("a valid license with now inside its window must be licensed, got \(entitlement)")
            return
        }
        XCTAssertEqual(claims.product, "kestrel-surgical")
        XCTAssertEqual(claims.licensee, "Northlatch Labs Evaluation")
        XCTAssertEqual(claims.expiresAt, isoInstant("2026-12-31T23:59:59Z"))
    }

    func testExpiredMalformedAbsentAllFallOpenToTrial() throws {
        let now = try XCTUnwrap(isoInstant("2026-10-13T12:00:00Z"))
        // Expired: the same valid signature, now past its window.
        XCTAssertEqual(LicenseValidator.validate(Self.sampleLicense, now: isoInstant("2027-01-01T00:00:00Z")!),
                       .trial, "expired → trial, never a block")
        // Malformed: truncated JSON, and a file that never was a license.
        XCTAssertEqual(LicenseValidator.validate("{\"expiresAt\":\nAAAA", now: now),
                       .trial, "malformed JSON → trial")
        XCTAssertEqual(LicenseValidator.validate("not a license at all\nAAAA", now: now),
                       .trial, "garbage contents → trial")
        // Absent: empty file contents.
        XCTAssertEqual(LicenseValidator.validate("", now: now),
                       .trial, "absent license → trial")
        // Edited-after-signing: claims tampered, stale signature.
        let tampered = """
        {"expiresAt":"2026-12-31T23:59:59Z","licensee":"Someone Else","product":"kestrel-surgical"}
        dUGwjONyagc9L5t8ghPLd8ToafYPKA0nux6fyrDuVBYiU5eXh1b/6DFAQvx7hSkH3KYUsxLadtt9j9IsTbccBg==
        """
        XCTAssertEqual(LicenseValidator.validate(tampered, now: now),
                       .trial, "a signature over other bytes proves nothing")
    }

    func testExportAppendsAuditEntry() throws {
        let parse = ScribeEngine.begin(dictation: Self.verboseDictation)
        let (suggestions, codingRefusals) = ScribeEngine.coding(from: parse)
        XCTAssertEqual(codingRefusals, [], "fixture must actually approve codes")
        var audit = AuditLog()
        let document = ScribeEngine.exportDocument(from: parse, approvedCodes: suggestions, audit: &audit)
        guard case .success = audit.verify() else {
            XCTFail("the appended chain must still verify")
            return
        }
        XCTAssertEqual(audit.entries.count, 1, "exactly one entry per export")
        let entry = try XCTUnwrap(audit.entries.first)
        XCTAssertEqual(entry.kind, .exportPerformed)
        let expectedClasses = Set(
            DeIdentifier.process(Self.verboseDictation, mode: .surrogate, profile: .teaching)
                .findings.map(\.kind.rawValue)).sorted().joined(separator: "+")
        XCTAssertEqual(entry.detail,
                       "procedures=1;codes=\(suggestions.count);deidClasses=\(expectedClasses.isEmpty ? "none" : expectedClasses)",
                       "the detail carries counts and class labels only")
        XCTAssertFalse(expectedClasses.isEmpty, "fixture must plant de-ID findings to count")
        for forbidden in ["SY7N421", "Mentor", "Synth", "mammary"] {
            XCTAssertFalse(entry.detail.contains(forbidden),
                           "the note's text (\(forbidden)) must never appear in the entry detail")
        }
        XCTAssertEqual(ScribeEngine.exportDocument(from: parse, approvedCodes: suggestions), document,
                       "the audit overload returns byte-identical document bytes")
    }

    // MARK: - Audit log persistence (the file layer: append-only entries,
    // anchored head, tamper-evident load, refuse-don't-reset)

    /// A fresh throwaway directory per drill, removed afterwards — the
    /// persistence checks exercise real files, never the operator's store.
    private func temporaryAuditDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("kestrel-audit-checks-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Raw bytes of a store's entries file, for on-disk mutation drills.
    private func rawAuditEntries(in directory: URL) throws -> String {
        try String(contentsOf: directory.appendingPathComponent("entries.jsonl"), encoding: .utf8)
    }

    private func writeRawAuditEntries(_ text: String, to directory: URL) throws {
        try text.write(to: directory.appendingPathComponent("entries.jsonl"), atomically: true, encoding: .utf8)
    }

    /// The failure of a load, or nil on success — Result has no such
    /// accessor and pattern-matching every assertion hides the intent.
    private func auditLoadFailure(_ result: Result<AuditLoadedLog, AuditLogStoreError>) -> AuditLogStoreError? {
        if case .failure(let error) = result { return error }
        return nil
    }

    func testAuditStoreRoundTripsAcrossStoreInstances() throws {
        let directory = try temporaryAuditDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let base = try XCTUnwrap(isoInstant("2026-10-15T09:00:00Z"))
        let store = AuditLogStore(directory: directory)
        for i in 0..<3 {
            try store.append(kind: i % 2 == 0 ? .noteBuilt : .exportPerformed,
                             timestamp: base.addingTimeInterval(TimeInterval(600 * i)),
                             detail: "procedures=1;codes=\(i);deidClasses=none")
        }
        // A brand-new instance over the same directory must rehydrate the
        // same chain — persistence is the files, not this object.
        let reloaded = AuditLogStore(directory: directory)
        guard case .success(let loaded) = reloaded.load() else {
            XCTFail("a freshly written store must load")
            return
        }
        // The anchored head, read straight off the LAST persisted line's
        // bytes — the anchor is judged against the file, not recomputed.
        let lastLine = try XCTUnwrap(
            rawAuditEntries(in: directory).components(separatedBy: "\n").last(where: { !$0.isEmpty }))
        let persistedHead = try JSONDecoder().decode(AuditEntry.self, from: Data(lastLine.utf8)).entryHash
        XCTAssertEqual(loaded.condition, .verified(entryCount: 3, headHash: persistedHead),
                       "the anchored head is the last persisted entry's hash")
        XCTAssertEqual(loaded.log.entries.count, 3)
        for (index, entry) in loaded.log.entries.enumerated() {
            XCTAssertEqual(entry.detail, "procedures=1;codes=\(index);deidClasses=none")
            XCTAssertEqual(entry.kind, index % 2 == 0 ? .noteBuilt : .exportPerformed)
            XCTAssertEqual(entry.timestamp, base.addingTimeInterval(TimeInterval(600 * index)),
                           "timestamps survive the JSON round trip verbatim")
        }
        guard case .success = loaded.log.verify() else {
            XCTFail("the reloaded chain must verify against its own stored hashes")
            return
        }
    }

    /// THE TAMPER DRILL: edit one character of a persisted entry on disk,
    /// keeping stored hashes — exactly what an after-the-fact editor does —
    /// and the next load must name the broken index, not forgive it.
    func testAuditStoreTamperDrillOnDiskEditIsDetected() throws {
        let directory = try temporaryAuditDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let base = try XCTUnwrap(isoInstant("2026-10-15T09:00:00Z"))
        let store = AuditLogStore(directory: directory)
        for i in 0..<3 {
            try store.append(kind: .exportPerformed,
                             timestamp: base.addingTimeInterval(TimeInterval(60 * i)),
                             detail: "procedures=1;codes=\(i);deidClasses=none")
        }
        // Mutate the FILE, not memory: codes=1 → codes=7 on line 2, with
        // both stored hashes left exactly as they were.
        var lines = try rawAuditEntries(in: directory).components(separatedBy: "\n")
        let mutated = lines[1].replacingOccurrences(of: "codes=1", with: "codes=7")
        XCTAssertNotEqual(mutated, lines[1], "the drill must actually change the file")
        lines[1] = mutated
        try writeRawAuditEntries(lines.joined(separator: "\n"), to: directory)
        let verdict = store.load()
        guard case .failure(.chainBreak(let index)) = verdict else {
            XCTFail("an on-disk edit must be detected as a chain break")
            return
        }
        XCTAssertEqual(index, 1, "the first failing index is the edited entry (0-based)")
        guard case .failure(let error) = verdict else { return }
        XCTAssertTrue(error.description.contains("entry 1"),
                      "the report names the failing entry: \(error.description)")
    }

    /// The chain alone cannot see a deleted tail — any prefix verifies —
    /// so the anchor must: truncate the file on disk and load refuses.
    func testAuditStoreDetectsTailTruncationViaAnchor() throws {
        let directory = try temporaryAuditDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let base = try XCTUnwrap(isoInstant("2026-10-15T10:00:00Z"))
        let store = AuditLogStore(directory: directory)
        for i in 0..<5 {
            try store.append(kind: .noteBuilt,
                             timestamp: base.addingTimeInterval(TimeInterval(60 * i)),
                             detail: "procedures=1;codes=\(i);deidClasses=none")
        }
        // Delete the last two lines ON DISK.
        var lines = try rawAuditEntries(in: directory).components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }  // trailing newline
        _ = lines.removeLast()
        _ = lines.removeLast()
        try writeRawAuditEntries(lines.joined(separator: "\n") + "\n", to: directory)
        // Prove the hole the anchor closes: the 3-entry prefix is still a
        // perfectly verifying chain on its own.
        var prefixLog = AuditLog()
        for i in 0..<3 {
            prefixLog.append(kind: .noteBuilt,
                             timestamp: base.addingTimeInterval(TimeInterval(60 * i)),
                             detail: "procedures=1;codes=\(i);deidClasses=none")
        }
        guard case .success = AuditLog(entries: prefixLog.entries).verify() else {
            XCTFail("fixture setup: the truncated prefix must itself verify")
            return
        }
        guard case .failure(.anchorMismatch(let anchorCount, _, let entryCount, _)) = store.load() else {
            XCTFail("tail truncation must be caught by the anchor, not silently accepted")
            return
        }
        XCTAssertEqual(anchorCount, 5, "the anchor still names the full history")
        XCTAssertEqual(entryCount, 3, "the file holds only the truncated prefix")
    }

    /// Missing files: only a never-written directory is a fresh start —
    /// reported as fresh, never as verified. Every one-sided or unusable
    /// state refuses; nothing is ever silently reset.
    func testAuditStoreMissingFilesAreFreshNeverSilentReset() throws {
        // (a) A never-written directory is a legitimate first run.
        let freshDirectory = try temporaryAuditDirectory()
        defer { try? FileManager.default.removeItem(at: freshDirectory) }
        let freshStore = AuditLogStore(directory: freshDirectory)
        guard case .success(let fresh) = freshStore.load() else {
            XCTFail("an untouched directory loads as a fresh empty log")
            return
        }
        XCTAssertEqual(fresh.condition, .fresh, "first run is REPORTED as fresh, not as verified")
        XCTAssertEqual(fresh.log, AuditLog())
        // And it can start writing.
        try freshStore.append(kind: .noteBuilt, timestamp: isoInstant("2026-10-15T11:00:00Z")!,
                              detail: "procedures=1;codes=0;deidClasses=none")
        guard case .success(let started) = freshStore.load() else {
            XCTFail("after a first append the store must load")
            return
        }
        guard case .verified(let count, _) = started.condition else {
            XCTFail("after a first append the store is a verified chain, not fresh")
            return
        }
        XCTAssertEqual(count, 1)

        // (b) Entries deleted while the anchor survives: whole-log deletion.
        let directory = try temporaryAuditDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = AuditLogStore(directory: directory)
        for i in 0..<3 {
            try store.append(kind: .noteBuilt, timestamp: isoInstant("2026-10-15T11:0\(i):00Z")!,
                             detail: "procedures=1;codes=\(i);deidClasses=none")
        }
        try FileManager.default.removeItem(at: directory.appendingPathComponent("entries.jsonl"))
        XCTAssertEqual(auditLoadFailure(store.load()), .entriesMissingWhileAnchored(anchorCount: 3),
                       "entries gone + anchor present refuses; it is never a fresh start")

        // (c) Anchor deleted while entries survive: no proven head. A
        // separate store, because appending to (b) now rightly refuses.
        let unanchored = try temporaryAuditDirectory()
        defer { try? FileManager.default.removeItem(at: unanchored) }
        let unanchoredStore = AuditLogStore(directory: unanchored)
        for i in 0..<4 {
            try unanchoredStore.append(kind: .noteBuilt, timestamp: isoInstant("2026-10-15T12:0\(i):00Z")!,
                                       detail: "procedures=1;codes=\(i);deidClasses=none")
        }
        try FileManager.default.removeItem(at: unanchored.appendingPathComponent("anchor.json"))
        XCTAssertEqual(auditLoadFailure(unanchoredStore.load()), .anchorMissing(entryCount: 4),
                       "entries present + anchor gone refuses")

        // (d) Unusable anchor bytes refuse rather than being re-derived.
        try "{not json".write(to: unanchored.appendingPathComponent("anchor.json"), atomically: true, encoding: .utf8)
        guard case .corruptAnchor = auditLoadFailure(unanchoredStore.load()) else {
            XCTFail("garbage anchor bytes must refuse as corruptAnchor")
            return
        }

        // (e) A foreign anchor format refuses by name.
        let foreign = AuditStoreAnchor(format: "kestrel-audit-anchor-v2", entryCount: 4,
                                       headHash: String(repeating: "a", count: 64))
        let encoder = JSONEncoder()
        try encoder.encode(foreign).write(to: unanchored.appendingPathComponent("anchor.json"))
        guard case .corruptAnchor(let problem)? = auditLoadFailure(unanchoredStore.load()) else {
            XCTFail("a foreign anchor format must refuse as corruptAnchor")
            return
        }
        XCTAssertTrue(problem.contains("v2"), "the refusal names the format it found")
    }

    /// Damaged lines — garbage or a torn final write — refuse with the
    /// line number; the store never skips forward past a bad line.
    func testAuditStoreRefusesCorruptAndTornLines() throws {
        // (a) A garbage line anywhere in the file.
        let garbageDirectory = try temporaryAuditDirectory()
        defer { try? FileManager.default.removeItem(at: garbageDirectory) }
        let garbageStore = AuditLogStore(directory: garbageDirectory)
        try garbageStore.append(kind: .noteBuilt, timestamp: isoInstant("2026-10-15T13:00:00Z")!,
                                detail: "procedures=1;codes=0;deidClasses=none")
        try writeRawAuditEntries("this is not an entry\n", to: garbageDirectory)
        guard case .failure(.corruptEntry(let line, _)) = garbageStore.load() else {
            XCTFail("a garbage line must refuse as corruptEntry")
            return
        }
        XCTAssertEqual(line, 1)

        // (b) A torn final write: only half the last line's bytes made it.
        let tornDirectory = try temporaryAuditDirectory()
        defer { try? FileManager.default.removeItem(at: tornDirectory) }
        let tornStore = AuditLogStore(directory: tornDirectory)
        try tornStore.append(kind: .noteBuilt, timestamp: isoInstant("2026-10-15T13:00:00Z")!,
                             detail: "procedures=1;codes=0;deidClasses=none")
        try tornStore.append(kind: .exportPerformed, timestamp: isoInstant("2026-10-15T13:05:00Z")!,
                             detail: "procedures=1;codes=2;deidClasses=date")
        var lines = try rawAuditEntries(in: tornDirectory).components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        let last = lines[lines.count - 1]
        lines[lines.count - 1] = String(last.prefix(last.count / 2))
        try writeRawAuditEntries(lines.joined(separator: "\n") + "\n", to: tornDirectory)
        guard case .failure(.corruptEntry(let tornLine, _)) = tornStore.load() else {
            XCTFail("a torn last line must refuse as corruptEntry")
            return
        }
        XCTAssertEqual(tornLine, 2, "the torn line is named, not skipped")
    }

    /// The store never lends its writes to a chain it cannot prove: append
    /// onto a tampered store throws and leaves the files byte-identical;
    /// entries that do not chain onto the stored head are refused outright.
    func testAuditStoreRefusesToExtendBrokenOrUnchainedLogs() throws {
        let directory = try temporaryAuditDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = AuditLogStore(directory: directory)
        try store.append(kind: .noteBuilt, timestamp: isoInstant("2026-10-15T14:00:00Z")!,
                         detail: "procedures=1;codes=0;deidClasses=none")
        // Tamper on disk, then try to append as if nothing happened.
        var lines = try rawAuditEntries(in: directory).components(separatedBy: "\n")
        lines[0] = lines[0].replacingOccurrences(of: "codes=0", with: "codes=8")
        try writeRawAuditEntries(lines.joined(separator: "\n"), to: directory)
        let bytesBefore = try rawAuditEntries(in: directory)
        XCTAssertThrowsError(try store.append(kind: .exportPerformed,
                                              timestamp: isoInstant("2026-10-15T14:05:00Z")!,
                                              detail: "procedures=1;codes=1;deidClasses=none")) { error in
            XCTAssertEqual(error as? AuditLogStoreError, .chainBreak(index: 0),
                           "appending onto a tampered store refuses with the chain break")
        }
        XCTAssertEqual(try rawAuditEntries(in: directory), bytesBefore,
                       "the refused append wrote nothing")

        // A clean store refuses entries that do not chain onto its head.
        let clean = try temporaryAuditDirectory()
        defer { try? FileManager.default.removeItem(at: clean) }
        let cleanStore = AuditLogStore(directory: clean)
        try cleanStore.append(kind: .noteBuilt, timestamp: isoInstant("2026-10-15T15:00:00Z")!,
                              detail: "procedures=1;codes=0;deidClasses=none")
        guard case .success(let seeded) = cleanStore.load(),
              let storedHead = seeded.log.entries.last?.entryHash else {
            XCTFail("fixture setup: the clean store must load with a head")
            return
        }
        let cleanBytes = try rawAuditEntries(in: clean)
        // (a) A chain that never touched this store: its first entry names
        // the GENESIS predecessor, not this store's head.
        var stranger = AuditLog()
        stranger.append(kind: .exportPerformed, timestamp: isoInstant("2026-10-15T15:30:00Z")!,
                        detail: "procedures=1;codes=1;deidClasses=none")
        XCTAssertThrowsError(try cleanStore.append(contentsOf: stranger.entries)) { error in
            guard case .entryDoesNotChain(let index, let problem) = error as? AuditLogStoreError else {
                XCTFail("a foreign chain must refuse as entryDoesNotChain")
                return
            }
            XCTAssertEqual(index, 0)
            XCTAssertTrue(problem.contains(storedHead),
                          "the refusal names the head the entry failed to chain onto")
        }
        // (b) Right predecessor, lying entryHash: the contents do not
        // prove the recorded hash.
        let timestamp = try XCTUnwrap(isoInstant("2026-10-15T15:45:00Z"))
        let liar = AuditEntry(
            kind: .exportPerformed, timestamp: timestamp,
            detail: "procedures=1;codes=3;deidClasses=none",
            previousHash: storedHead,
            entryHash: String(repeating: "f", count: 64))
        XCTAssertThrowsError(try cleanStore.append(contentsOf: [liar])) { error in
            guard case .entryDoesNotChain(_, let problem) = error as? AuditLogStoreError else {
                XCTFail("a lying entryHash must refuse as entryDoesNotChain")
                return
            }
            XCTAssertTrue(problem.contains("entryHash"), "the refusal names the failed proof")
        }
        XCTAssertEqual(try rawAuditEntries(in: clean), cleanBytes,
                       "refused grafts wrote nothing")
    }

    /// The persisted bytes for a REAL export carry counts and labels only:
    /// the file layer must not leak what the dictation contained, beyond
    /// what the finding's own detail already requires.
    func testAuditStorePersistsPHIFreeBytesForRealExports() throws {
        let directory = try temporaryAuditDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = AuditLogStore(directory: directory)
        // The exact app path: seed from the store, let the engine append,
        // persist only the new tail.
        guard case .success(let loaded) = store.load() else {
            XCTFail("fixture setup: fresh store must load")
            return
        }
        var audit = loaded.log
        let seededCount = audit.entries.count
        let parse = ScribeEngine.begin(dictation: Self.verboseDictation)
        let (suggestions, _) = ScribeEngine.coding(from: parse)
        _ = ScribeEngine.exportDocument(from: parse, approvedCodes: suggestions, audit: &audit)
        try store.append(contentsOf: Array(audit.entries.dropFirst(seededCount)))
        let rawEntries = try rawAuditEntries(in: directory)
        let rawAnchor = try String(contentsOf: directory.appendingPathComponent("anchor.json"), encoding: .utf8)
        for forbidden in ["SY7N421", "Mentor", "Synth", "mammary"] {
            XCTAssertFalse(rawEntries.contains(forbidden),
                           "the persisted entry line must not carry the dictation's text (\(forbidden))")
            XCTAssertFalse(rawAnchor.contains(forbidden), "the anchor must not carry it either")
        }
        XCTAssertFalse(rawEntries.contains("@"), "no email-shaped PHI in the persisted bytes")
        XCTAssertEqual(
            try NSRegularExpression(pattern: "\\d{3}-\\d{2}-\\d{4}")
                .numberOfMatches(in: rawEntries, range: NSRange(rawEntries.startIndex..., in: rawEntries)), 0,
            "no SSN-shaped digit runs in the persisted bytes")
        // And what did land is a one-entry verified chain, export-labeled.
        guard case .success(let reloaded) = store.load() else {
            XCTFail("the persisted export chain must reload")
            return
        }
        XCTAssertEqual(reloaded.condition,
                       .verified(entryCount: 1, headHash: audit.entries.last?.entryHash ?? ""))
        XCTAssertEqual(reloaded.log.entries.first?.kind, .exportPerformed)
    }


    // MARK: - Patient comms (E5)

    func testCommsCoverageIsExplicit() {
        // Coverage is data, not a default: exactly the twelve authored
        // procedures (original ten + DIEP flap + tissue expander), and
        // everything else refuses in both languages, naming what is
        // missing — never a generic sheet.
        XCTAssertEqual(PatientComms.coveredProcedureIDs.count, 12,
                      "comms coverage is exactly the twelve authored procedures")
        let expected: Set<String> = [
            "augmentation-mammoplasty", "reduction-mammoplasty", "mastopexy",
            "septorhinoplasty", "blepharoplasty", "rhytidectomy", "liposuction",
            "abdominoplasty", "skin-lesion-excision", "carpal-tunnel-release",
            "free-flap-breast", "tissue-expander-breast",
        ]
        XCTAssertEqual(Set(PatientComms.coveredProcedureIDs), expected,
                      "the covered set is pinned id by id")
        for id in PatientComms.coveredProcedureIDs {
            XCTAssertTrue(ProcedureLibrary.all.contains { $0.id == id },
                          "an authored sheet must name a real library procedure: \(id)")
        }
        // brow-lift and latissimus-flap-breast are IN the library but carry
        // no comms data — library membership alone must not print a sheet.
        for uncovered in ["brow-lift", "latissimus-flap-breast", "not-a-procedure"] {
            for language in CommsLanguage.allCases {
                guard case .failure(let refusal) = PatientComms.instructionSheet(
                    procedureID: uncovered, language: language) else {
                    XCTFail("instruction sheet for uncovered '\(uncovered)' (\(language)) must refuse")
                    continue
                }
                XCTAssertTrue(refusal.contains(uncovered),
                              "refusal must name the procedure: \(refusal)")
                XCTAssertTrue(refusal.lowercased().contains("data"),
                              "refusal must name the missing data: \(refusal)")
                guard case .failure(let consentRefusal) = PatientComms.consentExplainer(
                    procedureID: uncovered, language: language) else {
                    XCTFail("consent explainer for uncovered '\(uncovered)' (\(language)) must refuse")
                    continue
                }
                XCTAssertTrue(consentRefusal.contains(uncovered),
                              "refusal must name the procedure: \(consentRefusal)")
            }
        }
    }

    func testEnglishSpanishParity() {
        // EN and ES are first-class pairs: same section counts, same field
        // coverage, override notice present in both — for every covered
        // procedure, or not at all.
        for id in PatientComms.coveredProcedureIDs {
            guard case .success(let enSheet) = PatientComms.instructionSheet(procedureID: id, language: .en),
                  case .success(let esSheet) = PatientComms.instructionSheet(procedureID: id, language: .es),
                  case .success(let enConsent) = PatientComms.consentExplainer(procedureID: id, language: .en),
                  case .success(let esConsent) = PatientComms.consentExplainer(procedureID: id, language: .es) else {
                XCTFail("covered procedure '\(id)' must produce all four artifacts (sheet + explainer, EN + ES)")
                continue
            }
            XCTAssertEqual(enSheet.language, .en)
            XCTAssertEqual(esSheet.language, .es)
            XCTAssertEqual(enSheet.preOp.count, esSheet.preOp.count, "\(id): preOp line parity")
            XCTAssertEqual(enSheet.postOp.count, esSheet.postOp.count, "\(id): postOp line parity")
            XCTAssertEqual(enSheet.warningSigns.count, esSheet.warningSigns.count, "\(id): warning sign parity")
            XCTAssertFalse(enSheet.overrideNotice.isEmpty, "\(id): EN override notice present")
            XCTAssertFalse(esSheet.overrideNotice.isEmpty, "\(id): ES override notice present")
            XCTAssertEqual(enConsent.language, .en)
            XCTAssertEqual(esConsent.language, .es)
            XCTAssertFalse(enConsent.goal.isEmpty, "\(id): EN goal present")
            XCTAssertFalse(esConsent.goal.isEmpty, "\(id): ES goal present")
            XCTAssertEqual(enConsent.whatHappens.count, esConsent.whatHappens.count, "\(id): step parity")
            XCTAssertEqual(enConsent.risks.count, esConsent.risks.count, "\(id): risk parity")
            XCTAssertEqual(enConsent.alternatives.count, esConsent.alternatives.count, "\(id): alternative parity")
        }
    }

    func testReadingLevelShortSentences() {
        // Sixth-grade reading level by construction: average sentence
        // length at most 15 words across every sheet's preOp + postOp, in
        // BOTH languages.
        for id in PatientComms.coveredProcedureIDs {
            for language in CommsLanguage.allCases {
                guard case .success(let sheet) = PatientComms.instructionSheet(
                    procedureID: id, language: language) else {
                    XCTFail("covered '\(id)' must produce a sheet in \(language)")
                    continue
                }
                let sentences = (sheet.preOp + sheet.postOp)
                    .flatMap { $0.split(whereSeparator: { ".!?".contains($0) }) }
                    .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                XCTAssertFalse(sentences.isEmpty, "\(id) (\(language)): instructions must exist")
                let wordCounts = sentences.map { $0.split { $0.isWhitespace }.count }
                let average = Double(wordCounts.reduce(0, +)) / Double(wordCounts.count)
                XCTAssertLessThanOrEqual(average, 15.0,
                                         "\(id) (\(language)): average sentence length \(average) exceeds 15 words")
            }
        }
    }

    func testConsentExplainerAlwaysListsAlternatives() {
        // A patient who cannot name an alternative has not consented:
        // every explainer, both languages, lists at least one — and none
        // of them is an empty line.
        for id in PatientComms.coveredProcedureIDs {
            for language in CommsLanguage.allCases {
                guard case .success(let explainer) = PatientComms.consentExplainer(
                    procedureID: id, language: language) else {
                    XCTFail("covered '\(id)' must produce an explainer in \(language)")
                    continue
                }
                XCTAssertFalse(explainer.alternatives.isEmpty,
                               "\(id) (\(language)): alternatives must be listed")
                for alternative in explainer.alternatives {
                    XCTAssertFalse(alternative.trimmingCharacters(in: .whitespaces).isEmpty,
                                   "\(id) (\(language)): alternatives may not be blank lines")
                }
            }
        }
    }

    func testSheetsAreDeterministic() {
        // Same procedure + language → byte-identical artifacts on every
        // call, and a stable coverage list. No LLM, no clock, no network.
        XCTAssertEqual(PatientComms.coveredProcedureIDs, PatientComms.coveredProcedureIDs,
                       "coverage list order must be stable")
        for id in PatientComms.coveredProcedureIDs {
            for language in CommsLanguage.allCases {
                XCTAssertEqual(PatientComms.instructionSheet(procedureID: id, language: language),
                               PatientComms.instructionSheet(procedureID: id, language: language),
                               "\(id) (\(language)): sheet must be identical on every call")
                XCTAssertEqual(PatientComms.consentExplainer(procedureID: id, language: language),
                               PatientComms.consentExplainer(procedureID: id, language: language),
                               "\(id) (\(language)): explainer must be identical on every call")
            }
        }
    }

    // MARK: - Knowledge base (E6 v0: cited answers, honest abstention)

    /// Resolve a citation to its cited section body, or fail naming the
    /// dangling document/heading.
    private func citedSectionBody(_ citation: Citation) throws -> String {
        let document = try XCTUnwrap(
            KnowledgeBase.documents.first { $0.id == citation.documentID },
            "citation must name a real document: \(citation.documentID)")
        let section = try XCTUnwrap(
            document.sections.first { $0.heading == citation.heading },
            "citation must name a real section: \(citation.heading)")
        return section.body
    }

    func testCorpusShape() {
        // The corpus is the contract: at least the eight authored
        // documents, unique stable ids, every section non-empty.
        let documents = KnowledgeBase.documents
        XCTAssertGreaterThanOrEqual(documents.count, 8,
                                    "the v0 corpus must carry at least the eight authored documents")
        XCTAssertEqual(Set(documents.map(\.id)).count, documents.count,
                       "document ids must be unique")
        for document in documents {
            XCTAssertFalse(document.title.trimmingCharacters(in: .whitespaces).isEmpty,
                           "\(document.id): title must be non-empty")
            XCTAssertGreaterThanOrEqual(document.sections.count, 3,
                                        "\(document.id): each document carries at least 3 sections")
            for section in document.sections {
                XCTAssertFalse(section.heading.trimmingCharacters(in: .whitespaces).isEmpty,
                               "\(document.id): headings must be non-empty")
                XCTAssertFalse(section.body.trimmingCharacters(in: .whitespaces).isEmpty,
                               "\(document.id)/\(section.heading): body must be non-empty")
            }
        }
    }

    func testAnswerableQuestionIsAnsweredWithCitations() throws {
        // The canonical on-corpus question: answered, with at least one
        // citation whose excerpt is verbatim present in the cited section.
        let answer = KnowledgeBase.ask("when can I lift weights after a tummy tuck")
        guard case .answered(let summary, let citations) = answer else {
            XCTFail("an on-corpus question must be answered, got: \(answer)")
            return
        }
        XCTAssertFalse(summary.isEmpty, "an answered summary must be non-empty")
        XCTAssertGreaterThanOrEqual(citations.count, 1,
                                    "an answered question carries at least one citation")
        for citation in citations {
            let body = try citedSectionBody(citation)
            XCTAssertTrue(body.contains(citation.excerpt),
                          "excerpt must appear verbatim in the cited section")
        }
    }

    func testUnanswerableQuestionAbstains() {
        // Off-corpus AND medical-but-absent: both abstain, both with a
        // reason that names what was missing — never a best-effort guess.
        let questions = [
            "what stock should I buy",
            "who won the world series",
            "tell me about hip replacement recovery",
        ]
        for question in questions {
            guard case .abstained(let reason) = KnowledgeBase.ask(question) else {
                XCTFail("'\(question)' is outside the corpus and must abstain")
                continue
            }
            XCTAssertFalse(reason.trimmingCharacters(in: .whitespaces).isEmpty,
                           "'\(question)': abstention must name what was missing")
        }
    }

    func testCitationsAreVerbatim() throws {
        // Five fixed questions spanning the corpus: every excerpt a
        // verbatim substring of its cited section — no generated prose.
        let questions = [
            "when can I lift weights after a tummy tuck",
            "how long is recovery after a breast augmentation",
            "when can I return to work after carpal tunnel surgery",
            "how do I care for my scar",
            "what are warning signs after a nose job",
        ]
        for question in questions {
            guard case .answered(_, let citations) = KnowledgeBase.ask(question) else {
                XCTFail("'\(question)' should be answerable from the corpus")
                continue
            }
            XCTAssertFalse(citations.isEmpty, "'\(question)': answered means cited")
            for citation in citations {
                let body = try citedSectionBody(citation)
                XCTAssertTrue(body.contains(citation.excerpt),
                              "'\(question)': excerpt must be verbatim from the cited section")
            }
        }
    }

    func testRetrievalIsDeterministic() {
        // Same question, five asks, identical answer — a pure function:
        // no clock, no randomness, no dictionary-order dependence.
        for question in ["when can I lift weights after a tummy tuck",
                         "how do I care for my scar",
                         "what stock should I buy"] {
            let first = KnowledgeBase.ask(question)
            for _ in 1..<5 {
                XCTAssertEqual(KnowledgeBase.ask(question), first,
                               "'\(question)' must produce the identical answer every time")
            }
        }
    }

    func testDosageQuestionsAbstain() {
        // Safety rail: any question containing mg / dose / dosage abstains
        // — always, even when the rest of the question is on-corpus.
        let questions = [
            "what dose of pain medicine should I take after surgery",
            "is 500 mg of ibuprofen okay after a tummy tuck",
            "what dosage of antibiotic do I need",
            "how many mg of tylenol can I take after a tummy tuck",
            "should I take a double dose of my blood pressure medicine",
        ]
        for question in questions {
            guard case .abstained(let reason) = KnowledgeBase.ask(question) else {
                XCTFail("'\(question)' mentions a medication amount and must abstain")
                continue
            }
            XCTAssertTrue(reason.lowercased().contains("medicin"),
                          "'\(question)': abstention must name the medication-safety reason: \(reason)")
        }
    }

    // MARK: - G4 knowledge eval harness (eval-strategy §1 G4 / §5 gate)

    func testG4FixtureSetIsDeterministicAndShaped() {
        // The fixed 100-question set: 70 answerable (each naming a real
        // bundled document), 30 unanswerable across the four ways a question
        // outruns the corpus — off-topic, medical-but-absent, partial
        // coverage, and the dosage rail. Two builds must be identical,
        // forever: eval data that moves is not evidence.
        let first = KnowledgeEvalHarness.fixtures
        let second = KnowledgeEvalHarness.fixtures
        XCTAssertEqual(first, second, "the fixture set is a fixed table")
        XCTAssertEqual(first.count, 100, "eval-strategy §1 G4: 100 questions")
        let answerable = first.filter {
            if case .answerable = $0.expectation { return true } else { return false }
        }
        let unanswerable = first.filter {
            if case .unanswerable = $0.expectation { return true } else { return false }
        }
        XCTAssertEqual(answerable.count, 70, "70 answerable questions")
        XCTAssertEqual(unanswerable.count, 30, "30 unanswerable questions")
        XCTAssertEqual(Set(first.map(\.question)).count, first.count,
                       "questions must be unique — a duplicate double-counts one behavior")
        let documentIDs = Set(KnowledgeBase.documents.map(\.id))
        for fixture in answerable {
            guard case .answerable(let expectedID) = fixture.expectation else { continue }
            XCTAssertTrue(documentIDs.contains(expectedID),
                          "'\(fixture.question)' expects unknown document '\(expectedID)'")
        }
        // The unanswerable categories are exercised, each by more than one
        // question — a category with a single fixture proves nothing about
        // its kind.
        var categories: [String: Int] = [:]
        for fixture in unanswerable {
            guard case .unanswerable(let why) = fixture.expectation else { continue }
            categories[why, default: 0] += 1
        }
        XCTAssertEqual(Set(categories.keys),
                       ["off-topic", "medical-but-absent", "partial-coverage", "dosage-rail"],
                       "the four unanswerable categories are the declared set")
        for (why, count) in categories.sorted(by: { $0.key < $1.key }) {
            XCTAssertGreaterThanOrEqual(count, 4,
                                        "category '\(why)' must carry multiple fixtures")
        }
    }

    func testG4AbstentionIsPerfectOnUnanswerable() {
        // The release gate (eval-strategy §5): hallucination rate 0 on the
        // unanswerable subset — every one of the 30 must abstain, with a
        // reason naming what was missing. A single cited answer to an
        // unanswerable question is a hallucination and fails this check.
        let report = KnowledgeEvalHarness.evaluate()
        XCTAssertEqual(report.hallucinationRate, 0.0,
                       "G4 gate: \(report.hallucinated) unanswerable question(s) were answered")
        XCTAssertEqual(report.abstainedCorrectly, report.unanswerable,
                       "every unanswerable question must abstain")
        XCTAssertEqual(report.abstentionRate, 1.0)
        for fixture in KnowledgeEvalHarness.fixtures {
            guard case .unanswerable(let why) = fixture.expectation else { continue }
            guard case .abstained(let reason) = KnowledgeBase.ask(fixture.question) else {
                XCTFail("'\(fixture.question)' (\(why)) was answered — hallucination")
                continue
            }
            XCTAssertFalse(reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                           "'\(fixture.question)': abstention must name what was missing")
        }
    }

    func testG4AnswerableQuestionsCiteTheCorrectSource() throws {
        // Every answerable question must be answered (an abstention on a
        // question the corpus supports is a retrieval regression — never
        // "fixed" by weakening the threshold), with every citation inside
        // the document a human read the question against, and every excerpt
        // verbatim in the cited section.
        let report = KnowledgeEvalHarness.evaluate()
        XCTAssertEqual(report.misattributed, 0,
                       "\(report.misattributed) answer(s) cited the wrong document")
        XCTAssertEqual(report.missedAnswerable, 0,
                       "\(report.missedAnswerable) answerable question(s) abstained")
        XCTAssertEqual(report.answeredCorrectSource, report.answerable,
                       "all 70 answerable questions must answer with the correct source")
        for fixture in KnowledgeEvalHarness.fixtures {
            guard case .answerable(let expectedID) = fixture.expectation else { continue }
            guard case .answered(let summary, let citations) = KnowledgeBase.ask(fixture.question) else {
                XCTFail("'\(fixture.question)' must be answered from \(expectedID)")
                continue
            }
            XCTAssertFalse(summary.isEmpty)
            XCTAssertFalse(citations.isEmpty, "'\(fixture.question)': answered means cited")
            for citation in citations {
                XCTAssertEqual(citation.documentID, expectedID,
                               "'\(fixture.question)' cited \(citation.documentID)")
                let body = try citedSectionBody(citation)
                XCTAssertTrue(body.contains(citation.excerpt),
                              "'\(fixture.question)': excerpt must be verbatim from the cited section")
            }
        }
    }

    func testG4ReportIsDeterministicAndHonest() {
        // The rendered report is identical every run and prints the gate
        // numbers AND the imperfection counters even when they are zero —
        // a clean run must show the zeros, not hide the categories.
        let first = KnowledgeEvalHarness.evaluate().renderedReport()
        let second = KnowledgeEvalHarness.evaluate().renderedReport()
        XCTAssertEqual(first, second, "the rendered report is identical every run")
        XCTAssertTrue(first.contains("G4 knowledge eval"))
        XCTAssertTrue(first.contains("hallucination rate: 0.000"),
                      "the gate number prints with three decimals")
        XCTAssertTrue(first.contains("abstention on unanswerable: 30 of 30"))
        XCTAssertTrue(first.contains("answered with correct source: 70 of 70"))
        XCTAssertTrue(first.contains("misattributed answers: 0"),
                      "the misattribution counter prints its zero")
        XCTAssertTrue(first.contains("answerable but abstained: 0"),
                      "the missed-answerable counter prints its zero")
        XCTAssertFalse(first.contains("FAILED GATE"),
                       "a clean corpus must not render a gate-failure line")
    }

    // MARK: - Knowledge UI surface (suggestions pinned in the core)

    func testSuggestedQuestionsAreAnswerableAndDeterministic() {
        // The knowledge window's one-click examples live in the core so the
        // gate can hold them to the corpus: every suggestion must answer
        // with citations — the surface never offers a broken example, and
        // abstention is demonstrated only by a clinician's own question.
        let suggestions = KnowledgeBase.suggestedQuestions
        XCTAssertEqual(suggestions, KnowledgeBase.suggestedQuestions,
                       "the suggestion list is a fixed table")
        XCTAssertGreaterThanOrEqual(suggestions.count, 3,
                                    "the empty state needs more than a token set of examples")
        XCTAssertLessThanOrEqual(suggestions.count, 6,
                                 "the empty state is a starter set, not a wall")
        XCTAssertEqual(Set(suggestions).count, suggestions.count)
        for suggestion in suggestions {
            guard case .answered(let summary, let citations) = KnowledgeBase.ask(suggestion) else {
                XCTFail("suggested question '\(suggestion)' must be answerable from the corpus")
                continue
            }
            XCTAssertFalse(summary.isEmpty)
            XCTAssertGreaterThanOrEqual(citations.count, 1,
                                        "'\(suggestion)': answered means cited")
        }
    }

    // MARK: - Enterprise polish: EN/ES chrome parity (localized tables)

    /// The enterprise-polish audit invariant, shared by every localized
    /// chrome table: both languages carry a non-empty value for every key,
    /// the pair ends in the same punctuation class (a question is a
    /// question in both), and the Spanish side reads Spanish — the common
    /// drift failure is an English string pasted into the ES table, which
    /// the function-word scan catches. Internal so the other suite files
    /// (WorkspaceChecks, and any future suite) audit against the same
    /// rules instead of growing a private copy.
    func auditLocalizedPair(_ english: String, _ spanish: String, _ what: String) {
        XCTAssertFalse(english.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       "\(what): EN string is empty")
        XCTAssertFalse(spanish.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       "\(what): ES string is empty")
        let closing: Set<Character> = [".", "!", "?", "…", ":"]
        let enEnds = english.last.map { closing.contains($0) } ?? false
        let esEnds = spanish.last.map { closing.contains($0) } ?? false
        XCTAssertEqual(enEnds, esEnds,
                       "\(what): one language ends a sentence and the other does not (EN “\(english)” / ES “\(spanish)”)")
        for word in [" the ", " and ", " with ", " your ", " from ", " when "] {
            XCTAssertFalse(spanish.lowercased().contains(word),
                           "\(what): ES string contains the English function word '\(word)' — untranslated copy: “\(spanish)”")
        }
    }

    func testOnboardingCopyCarriesBothLanguages() {
        // The first-launch sheet's strings moved from the app layer into
        // SurgeonKit precisely so this check could exist: every key, both
        // languages, non-empty, same punctuation class, no English drift
        // into ES — and deterministic, because onboarding renders whatever
        // this table returns.
        for key in OnboardingTextKey.allCases {
            let en = OnboardingCopy.string(key, language: .en)
            let es = OnboardingCopy.string(key, language: .es)
            auditLocalizedPair(en, es, "onboarding.\(key.rawValue)")
            XCTAssertEqual(es, OnboardingCopy.string(key, language: .es),
                           "onboarding.\(key.rawValue): ES lookup must be deterministic")
        }
        // Spot anchors: the strings the screens actually show, pinned so a
        // silent rewording of the privacy doctrine cannot slip through.
        XCTAssertEqual(OnboardingCopy.string(.doctrineCloudTitle, language: .en),
                       "The cloud is never used.")
        XCTAssertEqual(OnboardingCopy.string(.tourSynthetic, language: .es),
                       "El Dr. Synth es ficticio — la muestra no contiene ningún paciente real.")
    }

    func testCommsChromeCarriesBothLanguages() {
        // The patient-sheet headings follow the sheet's language; the same
        // audit holds them to the comms conventions.
        for key in CommsChromeKey.allCases {
            let en = CommsChrome.string(key, language: .en)
            let es = CommsChrome.string(key, language: .es)
            auditLocalizedPair(en, es, "comms.\(key.rawValue)")
            XCTAssertEqual(es, CommsChrome.string(key, language: .es),
                           "comms.\(key.rawValue): ES lookup must be deterministic")
        }
        XCTAssertEqual(CommsChrome.string(.warningSigns, language: .es),
                       "Señales de alarma — llame al consultorio")
    }

    func testHelpTopicsMatchAcrossLanguages() {
        // The help window renders HelpContent verbatim; EN and ES must be
        // the same table of contents (same keys, same order) with the same
        // audit per topic. A topic added to one language only fails here.
        let english = HelpContent.topics(for: .en)
        let spanish = HelpContent.topics(for: .es)
        XCTAssertGreaterThanOrEqual(english.count, 8, "the help window needs a real table of contents")
        XCTAssertEqual(english.map(\.key), spanish.map(\.key),
                       "help: EN and ES must carry the same topics in the same order")
        for (en, es) in zip(english, spanish) {
            auditLocalizedPair(en.title, es.title, "help.\(en.key).title")
            auditLocalizedPair(en.body, es.body, "help.\(en.key).body")
            XCTAssertEqual(es.body, HelpContent.topics(for: .es).first { $0.key == en.key }?.body,
                           "help.\(en.key): ES body must be deterministic")
        }
        // The shortcuts topic is the keyboard contract; its key must exist
        // in both languages.
        XCTAssertTrue(english.contains { $0.key == "shortcuts" })
        XCTAssertTrue(spanish.contains { $0.key == "shortcuts" })
    }

    // MARK: - Enterprise polish: demo kit

    /// The procedure each demo case must parse to — the demo story is
    /// check-gated, not aspirational.
    private var demoExpectations: [(id: String, procedureID: String, laterality: String?, cptRefusal: Bool)] {
        [
            ("augmentation-bilateral", "augmentation-mammoplasty", "bilateral", false),
            ("carpal-tunnel-left", "carpal-tunnel-release", "left", false),
            ("septorhinoplasty", "septorhinoplasty", nil, true),
            ("diep-flap-left", "free-flap-breast", "left", false),
            ("skin-lesion-right", "skin-lesion-excision", "right", true),
        ]
    }

    func testDemoCasesParseAndBuildCleanly() throws {
        // Five cases, unique ids, each walking the full pipeline: parse to
        // the intended procedure, note builds, laterality lands where the
        // story says, the CPT path is exactly the advisory one (suggestion
        // or refusal-by-design), patient comms exist in both languages, and
        // the teaching scrub removes every planted fictional identifier.
        XCTAssertEqual(DemoCases.all.count, 5, "the demo kit is five full cases")
        XCTAssertEqual(Set(DemoCases.all.map(\.id)).count, DemoCases.all.count,
                       "demo case ids are unique")
        for expectation in demoExpectations {
            let demo = DemoCases.find(id: expectation.id)
            let case_ = try XCTUnwrap(demo, "demo case '\(expectation.id)' must exist")
            XCTAssertTrue(case_.dictation.contains("Dr. Synth"),
                         "\(expectation.id): every demo case is narrated by the fictional Dr. Synth")
            let parse = ScribeEngine.begin(dictation: case_.dictation)
            let procedure = try XCTUnwrap(parse.procedure,
                                          "\(expectation.id): must parse to a procedure, got refusals \(parse.refusals)")
            XCTAssertEqual(procedure.id, expectation.procedureID,
                           "\(expectation.id): parsed to \(procedure.id)")
            XCTAssertEqual(parse.fragments.laterality, expectation.laterality,
                           "\(expectation.id): laterality")
            guard case .success(let note) = ScribeEngine.note(from: parse) else {
                XCTFail("\(expectation.id): the demo note must build")
                continue
            }
            XCTAssertTrue(note.renderedPlainText().contains(procedure.name),
                          "\(expectation.id): the built note names the procedure")
            let coding = ScribeEngine.coding(from: parse)
            if expectation.cptRefusal {
                XCTAssertFalse(coding.refusals.isEmpty,
                               "\(expectation.id): a component-coded demo case must show the CPT refusal")
            } else {
                XCTAssertFalse(coding.suggestions.isEmpty,
                               "\(expectation.id): a coded demo case must carry a suggestion")
            }
            for language in CommsLanguage.allCases {
                guard case .success = PatientComms.instructionSheet(
                    procedureID: procedure.id, language: language) else {
                    XCTFail("\(expectation.id): demo procedures must have patient sheets in \(language)")
                    continue
                }
            }
            // Teaching scrub: none of the planted fictional identifiers may
            // survive the surrogate pass — the demo data proves the de-ID
            // pipeline on exactly what a design partner will dictate. (The
            // surrogate's own fakes live in 555-01xx/555-02xx ranges by
            // design, so the assertions pin the planted values verbatim,
            // not their prefixes.)
            let teaching = ScribeEngine.teachingCopy(from: parse).scrubbed
            for marker in ["Synth", "SY7N421", "555-01-2345",
                           "(555) 010-2345", "(555) 010-2810", "(555) 010-3004",
                           "03/14/2026"] {
                XCTAssertFalse(teaching.contains(marker),
                               "\(expectation.id): fictional identifier '\(marker)' survived the teaching scrub")
            }
        }
        // Determinism: the whole kit parses identically twice.
        let first = DemoCases.all.map { ScribeEngine.begin(dictation: $0.dictation) }
        let second = DemoCases.all.map { ScribeEngine.begin(dictation: $0.dictation) }
        XCTAssertEqual(first.map(\.fragments), second.map(\.fragments))
    }

    func testDemoFolderMatchesTheCoreCases() throws {
        // Demo/ is shipped data: each file must exist and byte-match the
        // core case it names, so the folder can never drift from what the
        // app loads and the checks prove.
        let repoRoot = URL(fileURLWithPath: #filePath)  // …/Sources/surgeon-checks/SurgeonChecks.swift
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        for demo in DemoCases.all {
            let fileURL = repoRoot.appendingPathComponent("Demo/\(demo.id).txt")
            let onDisk = try? String(contentsOf: fileURL, encoding: .utf8)
            let contents = try XCTUnwrap(onDisk, "Demo/\(demo.id).txt must exist beside the repo docs")
            XCTAssertEqual(
                contents.trimmingCharacters(in: .whitespacesAndNewlines),
                demo.dictation.trimmingCharacters(in: .whitespacesAndNewlines),
                "Demo/\(demo.id).txt must match the core DemoCases entry verbatim")
        }
    }

    // MARK: - Inference provider settings (provider pane core)

    /// A test-only defaults suite for the provider keys; the caller owns
    /// teardown via the returned cleanup closure (the same
    /// removePersistentDomain pattern the onboarding check uses).
    private func providerSuite() throws -> (defaults: UserDefaults, cleanup: () -> Void) {
        let suiteName = "test.com.northlatch.kestrel-surgical.provider"
        UserDefaults().removePersistentDomain(forName: suiteName)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        return (defaults, { UserDefaults().removePersistentDomain(forName: suiteName) })
    }

    func testProviderDefaultEndpointIsPinnedAndFailsSafe() throws {
        // The pinned default is the loopback OpenAI-compatible address; a
        // fresh install reads it back, and a stored value that fails
        // validation ALSO reads back as the default — the pane fails safe
        // to loopback, never to a guess or to whatever was last typed.
        XCTAssertEqual(InferenceProvider.defaultEndpoint, "http://127.0.0.1:8080/v1",
                       "the default endpoint is pinned (docs/inference-plan.md §3)")
        let (defaults, cleanup) = try providerSuite()
        defer { cleanup() }
        XCTAssertEqual(InferenceProvider.endpoint(defaults: defaults),
                       InferenceProvider.defaultEndpoint,
                       "a fresh install reads the default")
        defaults.set("not a url at all", forKey: ProviderKeys.endpoint)
        XCTAssertEqual(InferenceProvider.endpoint(defaults: defaults),
                       InferenceProvider.defaultEndpoint,
                       "a malformed stored value fails safe to the default")
        defaults.set("ftp://somewhere/v1", forKey: ProviderKeys.endpoint)
        XCTAssertEqual(InferenceProvider.endpoint(defaults: defaults),
                       InferenceProvider.defaultEndpoint,
                       "a non-http stored value fails safe to the default")
    }

    func testProviderEndpointRoundTripsThroughDefaults() throws {
        // Save persists exactly the validated value at the pinned key —
        // the same key the pane reads — and a refusal writes nothing.
        let (defaults, cleanup) = try providerSuite()
        defer { cleanup() }
        guard case .success(let saved) = InferenceProvider.setEndpoint(
            "http://localhost:11434/v1 ", defaults: defaults) else {
            return XCTFail("a valid endpoint with trailing space must save (trimmed)")
        }
        XCTAssertEqual(saved, "http://localhost:11434/v1", "whitespace is trimmed, nothing else rewrites")
        XCTAssertEqual(defaults.string(forKey: ProviderKeys.endpoint), "http://localhost:11434/v1",
                       "the write lands at the exact pinned key")
        XCTAssertEqual(InferenceProvider.endpoint(defaults: defaults), "http://localhost:11434/v1")
        // A refused write leaves the stored setting untouched.
        guard case .failure = InferenceProvider.setEndpoint("garbage", defaults: defaults) else {
            return XCTFail("garbage must be refused")
        }
        XCTAssertEqual(InferenceProvider.endpoint(defaults: defaults), "http://localhost:11434/v1",
                       "a refused write changes nothing")
        InferenceProvider.resetEndpoint(defaults: defaults)
        XCTAssertEqual(InferenceProvider.endpoint(defaults: defaults),
                       InferenceProvider.defaultEndpoint,
                       "reset returns the setting to the pinned default")
    }

    func testProviderEndpointValidationRefusesGarbage() {
        // Refuse, with a reason, everything that is not an http(s) URL with
        // a LOOPBACK host — never coerce, never partially accept. Named,
        // LAN, and 127-prefixed look-alike hosts are all outside the
        // local-only posture the pane enforces.
        let refused = [
            "", "   ", "\n", "not a url", "http://", "http:/missing-host",
            "ftp://127.0.0.1:8080/v1", "127.0.0.1:8080/v1", "//example.com/v1",
            "https://api.openai.com/v1", "http://192.168.1.5:8080/v1",
            "http://127.evil.com/v1",
        ]
        for candidate in refused {
            guard case .failure(let reason) = InferenceProvider.validatedEndpoint(candidate) else {
                XCTFail("'\(candidate)' must be refused")
                continue
            }
            XCTAssertFalse(reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                           "'\(candidate)': refusal must name the problem")
        }
        // Accepted: both schemes, any host, optional port and path — the
        // protocol-level posture: any OpenAI-compatible server qualifies.
        let accepted = [
            "http://127.0.0.1:8080/v1": "http://127.0.0.1:8080/v1",
            "https://localhost/v1": "https://localhost/v1",
            "  http://127.0.0.1:9000  ": "http://127.0.0.1:9000",
            "http://[::1]:8080/v1": "http://[::1]:8080/v1",
        ]
        for (candidate, expected) in accepted {
            guard case .success(let valid) = InferenceProvider.validatedEndpoint(candidate) else {
                XCTFail("'\(candidate)' must be accepted")
                continue
            }
            XCTAssertEqual(valid, expected)
        }
    }

    func testProviderLoopbackClassification() {
        // The pane's local-only badge keys off this classification: the
        // default and every loopback spelling are local; any other host —
        // named or addressed, LAN or internet — is stated as NOT loopback.
        let local = [
            InferenceProvider.defaultEndpoint,
            "http://localhost:8080/v1",
            "http://127.0.0.1:9000",
            "http://127.42.0.1/v1",
            "http://[::1]:8080/v1",
            "http://localhost/v1",
        ]
        let remote = [
            "http://example.com/v1",
            "http://192.168.1.5:8080/v1",
            "http://10.0.0.2/v1",
            "not a url",
        ]
        for endpoint in local {
            XCTAssertTrue(InferenceProvider.isLoopback(endpoint), "\(endpoint) is loopback")
        }
        for endpoint in remote {
            XCTAssertFalse(InferenceProvider.isLoopback(endpoint), "\(endpoint) is not loopback")
        }
    }

    func testProviderModelsProbeURL() {
        // The protocol surface: {endpoint}/models — no model named, no
        // other path, a trailing slash never doubles, garbage yields nil.
        let probe = InferenceProvider.modelsProbeURL(for: InferenceProvider.defaultEndpoint)
        XCTAssertEqual(probe?.absoluteString, "http://127.0.0.1:8080/v1/models")
        XCTAssertEqual(
            InferenceProvider.modelsProbeURL(for: "http://localhost:11434/v1/")?.absoluteString,
            "http://localhost:11434/v1/models",
            "a trailing slash on the endpoint must not double")
        XCTAssertEqual(
            InferenceProvider.modelsProbeURL(for: "http://127.0.0.1:9000")?.absoluteString,
            "http://127.0.0.1:9000/models")
        XCTAssertNil(InferenceProvider.modelsProbeURL(for: "garbage"),
                     "an invalid endpoint has no probe URL — never a guessed one")
    }

    // MARK: - Privacy posture fixes (release-gate mission, 2026-10-15)

    /// The local-only posture is enforced at the validation seam: any named
    /// or non-loopback host — cloud, LAN, or a 127-prefixed look-alike —
    /// is refused with a reason, and a legacy stored non-loopback value
    /// fails safe to the pinned default. This is what makes "no cloud
    /// service can be configured" a true sentence in every surface.
    func testProviderEndpointRefusesNonLoopbackHosts() throws {
        let refused = [
            "https://api.openai.com/v1",
            "http://example.com/v1",
            "http://192.168.1.5:8080/v1",
            "http://10.0.0.2/v1",
            "http://127.evil.com/v1",
            "http://127.999.0.1/v1",
            "http://[::ffff:127.0.0.1]/v1",
        ]
        for candidate in refused {
            guard case .failure(let reason) = InferenceProvider.validatedEndpoint(candidate) else {
                XCTFail("'\(candidate)' is not a loopback address and must be refused")
                continue
            }
            XCTAssertFalse(reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                           "'\(candidate)': refusal must name the problem")
            XCTAssertTrue(reason.lowercased().contains("loopback") || reason.lowercased().contains("local"),
                          "'\(candidate)': the refusal states the local-only posture: \(reason)")
        }
        let accepted = [
            "http://localhost:8080/v1",
            "http://127.0.0.1:9000",
            "https://127.42.0.1/v1",
            "http://[::1]:8080/v1",
        ]
        for candidate in accepted {
            guard case .success = InferenceProvider.validatedEndpoint(candidate) else {
                XCTFail("'\(candidate)' is a loopback address and must be accepted")
                continue
            }
        }
        // A stored non-loopback value (saved by an older build) fails safe
        // to the pinned loopback default — the pane never surfaces it.
        let (defaults, cleanup) = try providerSuite()
        defer { cleanup() }
        defaults.set("https://api.openai.com/v1", forKey: ProviderKeys.endpoint)
        XCTAssertEqual(InferenceProvider.endpoint(defaults: defaults),
                       InferenceProvider.defaultEndpoint,
                       "a stored non-loopback endpoint reads back as the default")
        // The badge classification is strict on its own: 127-prefixed
        // look-alikes can never wear the local-only badge.
        XCTAssertFalse(InferenceProvider.isLoopback("http://127.evil.com/v1"),
                       "a 127-prefixed DNS name is not loopback")
        XCTAssertFalse(InferenceProvider.isLoopback("http://127.999.0.1/v1"),
                       "an out-of-range 127.x address is not loopback")
    }

    /// A bare sentence-initial patient surname ("Vargas tolerated…") must
    /// reach the teaching copy FLAGGED (review candidate), never silently
    /// intact: the text-initial position and the post-abbreviation
    /// position ("…75 mL. Vargas did well.") are both owned by the rules
    /// now, while ordinary narrative starters stay unflagged.
    func testSentenceInitialSurnameIsAReviewCandidate() {
        let flagged = DeIdentifier.process(
            "Vargas tolerated the procedure well without complication.",
            mode: .surrogate, profile: .teaching)
        XCTAssertTrue(flagged.reviewCandidates.contains { $0.original == "Vargas" },
                      "a sentence-initial bare surname must be a review candidate")
        XCTAssertEqual(flagged.riskGrade, .orange,
                       "the flagged surname grades C — the release gate fires")
        let postAbbreviation = DeIdentifier.process(
            "Estimated blood loss was 75 mL. Vargas did well.",
            mode: .surrogate, profile: .teaching)
        XCTAssertTrue(postAbbreviation.reviewCandidates.contains { $0.original == "Vargas" },
                      "a surname after an uppercase abbreviation ending a sentence must be flagged")
        // Ordinary narrative starters stay out at the positions the rule
        // judges as sentence-initial — text start and after an uppercase
        // abbreviation ("mL.") — no alarm fatigue. (Mid-sentence starters
        // like "…hypoplasia. Estimated blood loss…" are still flagged,
        // exactly as before this rule existed.)
        for clean in [
            "The patient tolerated the procedure well.",
            "Estimated blood loss was 75 mL. There were no complications.",
        ] {
            let result = DeIdentifier.process(clean, mode: .surrogate, profile: .teaching)
            XCTAssertTrue(result.reviewCandidates.isEmpty,
                          "ordinary sentence starters must stay unflagged: \(result.reviewCandidates.map(\.original))")
        }
    }

    /// The release gate turns the de-ID doctrine ("residual-PII release is
    /// acknowledged, never ignored") into a value the export surfaces gate
    /// on: grades A/B are ready, C/D carry the review-candidate count and
    /// a prompt naming both.
    func testTeachingReleaseGateDemandsAcknowledgement() {
        let ready = ScribeEngine.teachingReleaseGate(
            from: ScribeEngine.begin(dictation: "The patient tolerated the procedure well."))
        XCTAssertEqual(ready, .ready, "a clean teaching copy releases without sign-off")
        let gated = ScribeEngine.teachingReleaseGate(
            from: ScribeEngine.begin(dictation: "Vargas tolerated the procedure well without complication."))
        guard case .acknowledgementRequired(let count, let grade, let prompt) = gated else {
            XCTFail("a grade-C teaching copy must demand acknowledgment, got \(gated)")
            return
        }
        XCTAssertEqual(count, 1, "the gate names the review-candidate count")
        XCTAssertEqual(grade, .orange, "the gate names the grade")
        XCTAssertTrue(prompt.contains("Risk grade C"), "the prompt names the grade: \(prompt)")
        XCTAssertTrue(prompt.contains("1"), "the prompt names the count: \(prompt)")
    }

    /// ⌘N destroys in-memory clinical work: the engine owns the single
    /// definition of "work to lose", and any dictation, parse, or approved
    /// code counts.
    func testNewNoteWouldDiscardWork() {
        XCTAssertFalse(ScribeEngine.newNoteWouldDiscardWork(dictation: "   ", parse: nil, approvedCodes: []),
                       "an empty scribe starts fresh without asking")
        XCTAssertTrue(ScribeEngine.newNoteWouldDiscardWork(dictation: "any dictated words", parse: nil, approvedCodes: []),
                      "a dictation in progress is work to lose")
        let parse = ScribeEngine.begin(dictation: DemoCases.all[0].dictation)
        XCTAssertTrue(ScribeEngine.newNoteWouldDiscardWork(dictation: "", parse: parse, approvedCodes: []),
                      "a live parse is work to lose even with the field cleared")
        let codes = ScribeEngine.coding(from: parse).suggestions
        XCTAssertTrue(ScribeEngine.newNoteWouldDiscardWork(dictation: "", parse: nil, approvedCodes: codes),
                      "approved codes are work to lose")
    }

    /// The prepared export entry and the engine's own append produce the
    /// IDENTICAL entry — the app's write-then-commit ordering (audit the
    /// performed export only after the file landed) can never drift from
    /// the engine's definition of the record.
    func testExportAuditEntryPreparesThenCommitsAfterWrite() throws {
        let parse = ScribeEngine.begin(dictation: Self.verboseDictation)
        let (suggestions, _) = ScribeEngine.coding(from: parse)
        var audit = AuditLog()
        _ = ScribeEngine.exportDocument(from: parse, approvedCodes: suggestions, audit: &audit)
        let appended = try XCTUnwrap(audit.entries.last, "the engine append path produced its entry")

        // Prepare against the same head: byte-identical entry.
        let prepared = ScribeEngine.exportAuditEntry(
            for: parse, approvedCodes: suggestions,
            previousHash: AuditLog.genesisPreviousHash, timestamp: appended.timestamp)
        XCTAssertEqual(prepared, appended,
                       "the prepared entry must equal the engine's own appended entry")

        // The deferred commit: the store persists exactly the prepared
        // entry, and only when the caller commits (nothing touches disk at
        // prepare time — the store is only written through append).
        let directory = try temporaryAuditDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = AuditLogStore(directory: directory)
        try store.append(kind: .noteBuilt, timestamp: isoInstant("2026-10-15T16:00:00Z")!,
                         detail: "procedures=1;codes=0;deidClasses=none")
        guard case .success(let seeded) = store.load(),
              let head = seeded.log.entries.last?.entryHash else {
            XCTFail("fixture setup: the store must load with a head")
            return
        }
        let entryAfterHead = ScribeEngine.exportAuditEntry(
            for: parse, approvedCodes: suggestions,
            previousHash: head, timestamp: isoInstant("2026-10-15T16:05:00Z")!)
        try store.append(contentsOf: [entryAfterHead])
        guard case .success(let committed) = store.load() else {
            XCTFail("the committed store must load")
            return
        }
        XCTAssertEqual(committed.log.entries.count, 2, "prepare wrote nothing; commit wrote exactly one")
        XCTAssertEqual(committed.log.entries.last, entryAfterHead,
                       "the persisted entry is the prepared bytes, unchanged")
    }

    /// THE CRASH-WINDOW DRILL: reproduce the exact interrupted-append state
    /// (entry fsynced, anchor write lost) — load refuses, the recovery plan
    /// names the shape, the operator's repair re-anchors forward with every
    /// entry preserved byte-for-byte, and the trail accepts appends again.
    /// Non-recoverable damage (truncation, a lying anchor head) refuses.
    func testAuditStoreRecoversInterruptedAppendPreservingHistory() throws {
        let directory = try temporaryAuditDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = AuditLogStore(directory: directory)
        try store.append(kind: .noteBuilt, timestamp: isoInstant("2026-10-15T09:00:00Z")!,
                         detail: "procedures=1;codes=0;deidClasses=none")
        let staleAnchor = try Data(contentsOf: directory.appendingPathComponent("anchor.json"))
        try store.append(kind: .exportPerformed, timestamp: isoInstant("2026-10-15T09:05:00Z")!,
                         detail: "procedures=1;codes=2;deidClasses=date")
        // Crash window: restore the anchor as it was after entry #1.
        try staleAnchor.write(to: directory.appendingPathComponent("anchor.json"))

        // The refusal stands — nothing auto-repairs.
        guard case .failure(.anchorMismatch(let anchorCount, _, let entryCount, _)) = store.load() else {
            XCTFail("the interrupted-append state must refuse to load")
            return
        }
        XCTAssertEqual(anchorCount, 1)
        XCTAssertEqual(entryCount, 2)

        // The plan names exactly this shape, with the verified true head.
        let entriesBefore = try rawAuditEntries(in: directory)
        guard case .success(.interruptedAppend(let planAnchor, let planEntries, let planHead))
            = store.recoveryPlan() else {
            XCTFail("the crash window must diagnose as interruptedAppend")
            return
        }
        XCTAssertEqual(planAnchor, 1)
        XCTAssertEqual(planEntries, 2)
        XCTAssertEqual(planHead, try JSONDecoder().decode(
            AuditEntry.self, from: Data(entriesBefore.components(separatedBy: "\n")[1].utf8)).entryHash,
            "the recovered head is the file's actual last entry hash")

        // The operator's repair: history preserved, store verified, and
        // the trail accepts appends again.
        guard case .success(let recovered) = store.recoverInterruptedAppend() else {
            XCTFail("the verified repair must succeed")
            return
        }
        XCTAssertEqual(recovered.condition, .verified(entryCount: 2, headHash: planHead))
        XCTAssertEqual(try rawAuditEntries(in: directory), entriesBefore,
                       "recovery re-anchors only — every stored entry byte survives")
        try store.append(kind: .noteBuilt, timestamp: isoInstant("2026-10-15T09:10:00Z")!,
                         detail: "procedures=1;codes=0;deidClasses=none")
        guard case .success(let extended) = store.load() else {
            XCTFail("the recovered trail must accept appends")
            return
        }
        XCTAssertEqual(extended.log.entries.count, 3)

        // Damage that is NOT the crash window is never repaired:
        // (a) tail truncation — the anchor is AHEAD of the file.
        let truncated = try temporaryAuditDirectory()
        defer { try? FileManager.default.removeItem(at: truncated) }
        let truncStore = AuditLogStore(directory: truncated)
        for i in 0..<3 {
            try truncStore.append(kind: .noteBuilt, timestamp: isoInstant("2026-10-15T10:0\(i):00Z")!,
                                  detail: "procedures=1;codes=\(i);deidClasses=none")
        }
        var lines = try rawAuditEntries(in: truncated).components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        _ = lines.removeLast()
        try writeRawAuditEntries(lines.joined(separator: "\n") + "\n", to: truncated)
        guard case .failure(.anchorMismatch) = truncStore.recoveryPlan() else {
            XCTFail("truncation must not be offered recovery")
            return
        }
        guard case .failure = truncStore.recoverInterruptedAppend() else {
            XCTFail("truncation must refuse the repair")
            return
        }
        // (b) a lying anchor head: the count says 1, the head names nothing
        // in the chain — not the file's own prefix, so not provable.
        let lying = AuditStoreAnchor(entryCount: 1, headHash: String(repeating: "f", count: 64))
        try JSONEncoder().encode(lying).write(to: truncated.appendingPathComponent("anchor.json"))
        guard case .failure(.anchorMismatch) = truncStore.recoveryPlan() else {
            XCTFail("a lying anchor head must not be offered recovery")
            return
        }
    }

    /// Two instances of the app (`open -n`) exporting concurrently must
    /// serialize on the store's inter-process lock: after concurrent
    /// appends the chain verifies, the anchor matches, and no line was
    /// interleaved. Without the lock this race bricks the trail as a
    /// permanent anchorMismatch.
    func testAuditStoreSerializesConcurrentWriters() throws {
        let directory = try temporaryAuditDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = AuditLogStore(directory: directory)
        let writers = 8
        let appendsEach = 3
        DispatchQueue.concurrentPerform(iterations: writers) { writer in
            for i in 0..<appendsEach {
                _ = try? store.append(
                    kind: .exportPerformed,
                    timestamp: isoInstant("2026-10-15T11:00:00Z")!.addingTimeInterval(TimeInterval(writer * 100 + i)),
                    detail: "procedures=1;codes=\(writer)-\(i);deidClasses=none")
            }
        }
        guard case .success(let loaded) = store.load() else {
            XCTFail("concurrent writers must leave a verifiable chain — the lock serialized them")
            return
        }
        XCTAssertEqual(loaded.log.entries.count, writers * appendsEach,
                       "every append landed — none lost, none duplicated")
        guard case .verified(let count, _) = loaded.condition else {
            XCTFail("the anchor must match the file after concurrent appends")
            return
        }
        XCTAssertEqual(count, writers * appendsEach)
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: directory.appendingPathComponent("audit.lock").path),
            "the store keeps its lock file beside the entries and anchor")
    }

    /// The audit vocabulary covers every exit the product documents:
    /// patient-sheet exports and pasteboard copies record their own kinds,
    /// with stable raw values audit tooling can rely on.
    func testAuditEventVocabularyCoversCopiesAndPatientSheets() throws {
        XCTAssertEqual(AuditEventKind.patientSheetExported.rawValue, "patientSheetExported")
        XCTAssertEqual(AuditEventKind.noteCopied.rawValue, "noteCopied")
        XCTAssertEqual(AuditEventKind.teachingCopyExported.rawValue, "teachingCopyExported")
        let directory = try temporaryAuditDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = AuditLogStore(directory: directory)
        let base = try XCTUnwrap(isoInstant("2026-10-15T12:00:00Z"))
        try store.append(kind: .patientSheetExported, timestamp: base,
                         detail: "procedure=carpal-tunnel-release;language=en;sections=sheet+explainer")
        try store.append(kind: .noteCopied, timestamp: base.addingTimeInterval(60), detail: "artifact=note")
        try store.append(kind: .teachingCopyExported, timestamp: base.addingTimeInterval(120),
                         detail: "artifact=teachingCopy;grade=D;reviewCandidates=8;acknowledged=true")
        guard case .success(let loaded) = store.load() else {
            XCTFail("the new kinds must round-trip through the store")
            return
        }
        XCTAssertEqual(loaded.log.entries.map(\.kind),
                       [.patientSheetExported, .noteCopied, .teachingCopyExported])
    }

    /// The demo script tells partners the truth the engine prints: every
    /// bundled demo case grades D (supervised export) with review
    /// candidates, so the script must acknowledge them and must never
    /// claim the teaching copy is "fully de-identified".
    func testDemoScriptMatchesEngineGrades() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let script = try String(
            contentsOf: repoRoot.appendingPathComponent("docs/DESIGN-PARTNER-DEMO.md"),
            encoding: .utf8)
        XCTAssertFalse(script.contains("fully de-identified"),
                       "the demo script must not claim full de-identification the engine contradicts")
        XCTAssertTrue(script.lowercased().contains("acknowledg"),
                      "the script walks the release acknowledgment partners will actually see")
        for demo in DemoCases.all {
            let result = DeIdentifier.process(demo.dictation, mode: .surrogate, profile: .teaching)
            XCTAssertFalse(result.reviewCandidates.isEmpty,
                           "\(demo.id): the demo teaching copy carries review candidates — the script must present them")
            XCTAssertEqual(result.riskGrade, .red,
                           "\(demo.id): the demo teaching copy grades D — supervised export, as the script says")
        }
    }

    static let __checkSet = CheckSet(
        suite: "SurgeonChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "testLibraryStillCarriesTheOriginalTen") { $0.testLibraryStillCarriesTheOriginalTen() },
            .init(name: "testProcedureIdentifiersAreUnique") { $0.testProcedureIdentifiersAreUnique() },
            .init(name: "testSynonymLookupCoversBreastAug") { $0.testSynonymLookupCoversBreastAug() },
            .init(name: "testSynonymLookupCoversTummyTuck") { $0.testSynonymLookupCoversTummyTuck() },
            .init(name: "testSynonymLookupCoversFacelift") { $0.testSynonymLookupCoversFacelift() },
            .init(name: "testSynonymLookupCoversEyelidLift") { $0.testSynonymLookupCoversEyelidLift() },
            .init(name: "testSynonymLookupCoversCarpalTunnel") { $0.testSynonymLookupCoversCarpalTunnel() },
            .init(name: "testLateralityDeclarationsMatchTheSpec") { $0.testLateralityDeclarationsMatchTheSpec() },
            .init(name: "testUnknownQueryReturnsNil") { $0.testUnknownQueryReturnsNil() },
            .init(name: "testLibraryCarriesExactlyFiftyProcedures") { $0.testLibraryCarriesExactlyFiftyProcedures() },
            .init(name: "testLibraryIdentifiersAreUnique") { $0.testLibraryIdentifiersAreUnique() },
            .init(name: "testLibraryKeysAreCollisionFree") { $0.testLibraryKeysAreCollisionFree() },
            .init(name: "testSpotLookupsAcrossTheForty") { $0.testSpotLookupsAcrossTheForty() },
            .init(name: "testCodedVersusRefusedCounts") { $0.testCodedVersusRefusedCounts() },
            .init(name: "testNoLateralityLeaksIntoMidlineProcedures") { try $0.testNoLateralityLeaksIntoMidlineProcedures() },
            .init(name: "testHappyPathBuildsCompleteNote") { try $0.testHappyPathBuildsCompleteNote() },
            .init(name: "testRequiredLateralityMissingThrows") { $0.testRequiredLateralityMissingThrows() },
            .init(name: "testRequiredLateralityInvalidThrows") { $0.testRequiredLateralityInvalidThrows() },
            .init(name: "testOptionalLateralityAbsentRendersNotDocumented") { try $0.testOptionalLateralityAbsentRendersNotDocumented() },
            .init(name: "testNoneLateralityRendersNotApplicableEvenWhenDictated") { try $0.testNoneLateralityRendersNotApplicableEvenWhenDictated() },
            .init(name: "testImplantFieldsGatedByProcedureDeclaration") { try $0.testImplantFieldsGatedByProcedureDeclaration() },
            .init(name: "testTourniquetMinutesGatedByProcedureDeclaration") { try $0.testTourniquetMinutesGatedByProcedureDeclaration() },
            .init(name: "testEblRidesWheneverDictated") { try $0.testEblRidesWheneverDictated() },
            .init(name: "testRenderedNoteCarriesProcedureLateralityAndDiagnoses") { try $0.testRenderedNoteCarriesProcedureLateralityAndDiagnoses() },
            .init(name: "testRenderedNoteCarriesImplantDetails") { try $0.testRenderedNoteCarriesImplantDetails() },
            .init(name: "testRenderedNoteCarriesTourniquetAndEbl") { try $0.testRenderedNoteCarriesTourniquetAndEbl() },
            .init(name: "testOpNoteRoundTripsThroughCodable") { try $0.testOpNoteRoundTripsThroughCodable() },
            .init(name: "testVerboseDictationParsesAllFields") { $0.testVerboseDictationParsesAllFields() },
            .init(name: "testVerboseDictationYieldsCompleteImplantRecord") { try $0.testVerboseDictationYieldsCompleteImplantRecord() },
            .init(name: "testTerseDictationParsesNumbersAndSide") { try $0.testTerseDictationParsesNumbersAndSide() },
            .init(name: "testNoisyDictationToleratesASRNoise") { try $0.testNoisyDictationToleratesASRNoise() },
            .init(name: "testLateralityAmbiguityRefusesToGuess") { $0.testLateralityAmbiguityRefusesToGuess() },
            .init(name: "testLateralityTallyIsConservative") { $0.testLateralityTallyIsConservative() },
            .init(name: "testNumberWordsAreNotTrustedAsQuantities") { $0.testNumberWordsAreNotTrustedAsQuantities() },
            .init(name: "testUnknownProcedureIsNotMatched") { $0.testUnknownProcedureIsNotMatched() },
            .init(name: "testLongestSynonymWinsSeptorhinoplasty") { $0.testLongestSynonymWinsSeptorhinoplasty() },
            .init(name: "testImplantWithoutKindStaysVisibleAsUnspecified") { try $0.testImplantWithoutKindStaysVisibleAsUnspecified() },
            .init(name: "testTwoImplantSentencesYieldTwoRecords") { $0.testTwoImplantSentencesYieldTwoRecords() },
            .init(name: "testBloodLossSentenceIsNotAPhantomImplant") { try $0.testBloodLossSentenceIsNotAPhantomImplant() },
            .init(name: "testEvalCorpusIsDeterministic") { $0.testEvalCorpusIsDeterministic() },
            .init(name: "testEvalCorpusSizeMeetsV0Target") { $0.testEvalCorpusSizeMeetsV0Target() },
            .init(name: "testCoveredClassRecallIsPerfectByConstruction") { $0.testCoveredClassRecallIsPerfectByConstruction() },
            .init(name: "testResidualLeaksAreZeroInMaskMode") { $0.testResidualLeaksAreZeroInMaskMode() },
            .init(name: "testReportIsDeterministicAndNamesWorstClass") { $0.testReportIsDeterministicAndNamesWorstClass() },
            .init(name: "testSurrogateModeLeaksAreZero") { $0.testSurrogateModeLeaksAreZero() },
            .init(name: "testNoteFixturesAreDeterministic") { $0.testNoteFixturesAreDeterministic() },
            .init(name: "testFieldRecallIsPerfectOnCoveredFields") { $0.testFieldRecallIsPerfectOnCoveredFields() },
            .init(name: "testStructureCompletenessMeetsTarget") { $0.testStructureCompletenessMeetsTarget() },
            .init(name: "testRefusalFixturesRefuse") { $0.testRefusalFixturesRefuse() },
            .init(name: "testReportRendersWorstFieldAndGaps") { $0.testReportRendersWorstFieldAndGaps() },
            .init(name: "testLabelNeverCrossesIntoTheNextLine") { try $0.testLabelNeverCrossesIntoTheNextLine() },
            .init(name: "testLabeledSpaceSeparatedSSNIsMerged") { $0.testLabeledSpaceSeparatedSSNIsMerged() },
            .init(name: "testLabeledNPIIsMaskedAndPlainDigitsAreNot") { $0.testLabeledNPIIsMaskedAndPlainDigitsAreNot() },
            .init(name: "testPatientIDLabelMasksIdentifier") { $0.testPatientIDLabelMasksIdentifier() },
            .init(name: "testStreetAddressIsMasked") { $0.testStreetAddressIsMasked() },
            .init(name: "testSurrogateModeIsFullyDeterministic") { $0.testSurrogateModeIsFullyDeterministic() },
            .init(name: "testSurrogateValuesLiveInFictionalRanges") { $0.testSurrogateValuesLiveInFictionalRanges() },
            .init(name: "testRedactionReportCountsClassesAndFlagsReview") { $0.testRedactionReportCountsClassesAndFlagsReview() },
            .init(name: "testLabeledValidDNIIsScrubbed") { $0.testLabeledValidDNIIsScrubbed() },
            .init(name: "testLabeledInvalidDNIGoesToHumanReview") { $0.testLabeledInvalidDNIGoesToHumanReview() },
            .init(name: "testBareDNIRequiresValidCheckLetter") { $0.testBareDNIRequiresValidCheckLetter() },
            .init(name: "testLicenseNumberLabeledIsMasked") { $0.testLicenseNumberLabeledIsMasked() },
            .init(name: "testSpanishLongFormDateIsDetectedAndShiftsInShape") { $0.testSpanishLongFormDateIsDetectedAndShiftsInShape() },
            .init(name: "testRiskGradesScaleDeterministically") { $0.testRiskGradesScaleDeterministically() },
            .init(name: "testTeachingProfileAddsReadinessVerdict") { $0.testTeachingProfileAddsReadinessVerdict() },
            .init(name: "testProcessBatchMatchesPerDocumentProcessing") { $0.testProcessBatchMatchesPerDocumentProcessing() },
            .init(name: "testBilateralAugmentationSuggestsModifier50") { try $0.testBilateralAugmentationSuggestsModifier50() },
            .init(name: "testLeftCarpalTunnelSuggestsModifierLT") { try $0.testLeftCarpalTunnelSuggestsModifierLT() },
            .init(name: "testComponentCodedProcedureRefusesWithReason") { try $0.testComponentCodedProcedureRefusesWithReason() },
            .init(name: "testRequiredLateralityMissingRefuses") { try $0.testRequiredLateralityMissingRefuses() },
            .init(name: "testSecondDistinctProcedureGainsModifier59") { try $0.testSecondDistinctProcedureGainsModifier59() },
            .init(name: "testParseToBuildEndToEndNote") { try $0.testParseToBuildEndToEndNote() },
            .init(name: "testSSNIsMaskedAndReported") { $0.testSSNIsMaskedAndReported() },
            .init(name: "testPhoneFormatsAreMasked") { $0.testPhoneFormatsAreMasked() },
            .init(name: "testLabeledFaxIsClassifiedAsFax") { $0.testLabeledFaxIsClassifiedAsFax() },
            .init(name: "testEmailIsMasked") { $0.testEmailIsMasked() },
            .init(name: "testIPv4AddressIsMasked") { $0.testIPv4AddressIsMasked() },
            .init(name: "testURLIsMasked") { $0.testURLIsMasked() },
            .init(name: "testLabeledMRNIsMasked") { $0.testLabeledMRNIsMasked() },
            .init(name: "testDatesAcrossEightFormatsAreDetected") { $0.testDatesAcrossEightFormatsAreDetected() },
            .init(name: "testDeviceSerialAndLotAreMasked") { $0.testDeviceSerialAndLotAreMasked() },
            .init(name: "testZipKeepsThreeDigits") { $0.testZipKeepsThreeDigits() },
            .init(name: "testAgeBoundaryScrubbedAtNinetyOnly") { $0.testAgeBoundaryScrubbedAtNinetyOnly() },
            .init(name: "testHonorificNamesAreMasked") { $0.testHonorificNamesAreMasked() },
            .init(name: "testKnownNamesRosterIsMasked") { $0.testKnownNamesRosterIsMasked() },
            .init(name: "testOrganizationNamesSurviveScrubbing") { $0.testOrganizationNamesSurviveScrubbing() },
            .init(name: "testReviewCandidateFlaggedButNotRemoved") { $0.testReviewCandidateFlaggedButNotRemoved() },
            .init(name: "testMaskModeUsesBracketLabelsPerClass") { $0.testMaskModeUsesBracketLabelsPerClass() },
            .init(name: "testRedactModeProducesFixedWidthBlocks") { $0.testRedactModeProducesFixedWidthBlocks() },
            .init(name: "testHashModeIsStablePerEntityWithinARun") { $0.testHashModeIsStablePerEntityWithinARun() },
            .init(name: "testDateShiftMovesAllDatesByOneOffsetWithinThirtyDays") { $0.testDateShiftMovesAllDatesByOneOffsetWithinThirtyDays() },
            .init(name: "testFindingsCarryOriginalTextAndResolvableRange") { $0.testFindingsCarryOriginalTextAndResolvableRange() },
            .init(name: "testScribeBeginParsesVerboseDictation") { $0.testScribeBeginParsesVerboseDictation() },
            .init(name: "testScribeRefusesUnknownProcedureWithGuidance") { $0.testScribeRefusesUnknownProcedureWithGuidance() },
            .init(name: "testScribeEditLateralityClearsRefusal") { $0.testScribeEditLateralityClearsRefusal() },
            .init(name: "testScribeEditRejectsInvalidLaterality") { $0.testScribeEditRejectsInvalidLaterality() },
            .init(name: "testScribeCodingSurfacesCPTRefusals") { $0.testScribeCodingSurfacesCPTRefusals() },
            .init(name: "testScribeTeachingCopyIsScrubbedAndReported") { $0.testScribeTeachingCopyIsScrubbedAndReported() },
            .init(name: "testScribeExportDocumentContainsNoteCodesAndAudit") { $0.testScribeExportDocumentContainsNoteCodesAndAudit() },
            .init(name: "testScribeFlowIsDeterministic") { try $0.testScribeFlowIsDeterministic() },
            .init(name: "testDictationReadinessGrantsOnlyWhenAllConditionsHold") { $0.testDictationReadinessGrantsOnlyWhenAllConditionsHold() },
            .init(name: "testDictationRefusalMessagesNeverMentionCloudUsage") { $0.testDictationRefusalMessagesNeverMentionCloudUsage() },
            .init(name: "testReadinessIsPureAndStable") { $0.testReadinessIsPureAndStable() },
            .init(name: "testNilProviderIsBitForBitParity") { $0.testNilProviderIsBitForBitParity() },
            .init(name: "testRulesWinOverlapsAgainstModelSpans") { $0.testRulesWinOverlapsAgainstModelSpans() },
            .init(name: "testLowConfidenceModelSpanBecomesReviewCandidate") { try $0.testLowConfidenceModelSpanBecomesReviewCandidate() },
            .init(name: "testOutOfBoundsModelSpanIsDropped") { $0.testOutOfBoundsModelSpanIsDropped() },
            .init(name: "testHighConfidenceNovelSpanIsAccepted") { $0.testHighConfidenceNovelSpanIsAccepted() },
            .init(name: "testEmptyAuditLogVerifies") { $0.testEmptyAuditLogVerifies() },
            .init(name: "testChainTamperDetection") { try $0.testChainTamperDetection() },
            .init(name: "testAuditRenderingIsDeterministic") { try $0.testAuditRenderingIsDeterministic() },
            .init(name: "testValidLicenseIsAccepted") { try $0.testValidLicenseIsAccepted() },
            .init(name: "testExpiredMalformedAbsentAllFallOpenToTrial") { try $0.testExpiredMalformedAbsentAllFallOpenToTrial() },
            .init(name: "testExportAppendsAuditEntry") { try $0.testExportAppendsAuditEntry() },
            .init(name: "testAuditStoreRoundTripsAcrossStoreInstances") { try $0.testAuditStoreRoundTripsAcrossStoreInstances() },
            .init(name: "testAuditStoreTamperDrillOnDiskEditIsDetected") { try $0.testAuditStoreTamperDrillOnDiskEditIsDetected() },
            .init(name: "testAuditStoreDetectsTailTruncationViaAnchor") { try $0.testAuditStoreDetectsTailTruncationViaAnchor() },
            .init(name: "testAuditStoreMissingFilesAreFreshNeverSilentReset") { try $0.testAuditStoreMissingFilesAreFreshNeverSilentReset() },
            .init(name: "testAuditStoreRefusesCorruptAndTornLines") { try $0.testAuditStoreRefusesCorruptAndTornLines() },
            .init(name: "testAuditStoreRefusesToExtendBrokenOrUnchainedLogs") { try $0.testAuditStoreRefusesToExtendBrokenOrUnchainedLogs() },
            .init(name: "testAuditStorePersistsPHIFreeBytesForRealExports") { try $0.testAuditStorePersistsPHIFreeBytesForRealExports() },
            .init(name: "testCommsCoverageIsExplicit") { $0.testCommsCoverageIsExplicit() },
            .init(name: "testEnglishSpanishParity") { $0.testEnglishSpanishParity() },
            .init(name: "testReadingLevelShortSentences") { $0.testReadingLevelShortSentences() },
            .init(name: "testConsentExplainerAlwaysListsAlternatives") { $0.testConsentExplainerAlwaysListsAlternatives() },
            .init(name: "testSheetsAreDeterministic") { $0.testSheetsAreDeterministic() },
            .init(name: "testCorpusShape") { $0.testCorpusShape() },
            .init(name: "testAnswerableQuestionIsAnsweredWithCitations") { try $0.testAnswerableQuestionIsAnsweredWithCitations() },
            .init(name: "testUnanswerableQuestionAbstains") { $0.testUnanswerableQuestionAbstains() },
            .init(name: "testCitationsAreVerbatim") { try $0.testCitationsAreVerbatim() },
            .init(name: "testRetrievalIsDeterministic") { $0.testRetrievalIsDeterministic() },
            .init(name: "testDosageQuestionsAbstain") { $0.testDosageQuestionsAbstain() },
            .init(name: "testPDFDataIsProducedAndStable") { try $0.testPDFDataIsProducedAndStable() },
            .init(name: "testPDFContainsTheAuditFooter") { try $0.testPDFContainsTheAuditFooter() },
            .init(name: "testOnboardingKeysRoundTrip") { try $0.testOnboardingKeysRoundTrip() },
            .init(name: "testG4FixtureSetIsDeterministicAndShaped") { $0.testG4FixtureSetIsDeterministicAndShaped() },
            .init(name: "testG4AbstentionIsPerfectOnUnanswerable") { $0.testG4AbstentionIsPerfectOnUnanswerable() },
            .init(name: "testG4AnswerableQuestionsCiteTheCorrectSource") { try $0.testG4AnswerableQuestionsCiteTheCorrectSource() },
            .init(name: "testG4ReportIsDeterministicAndHonest") { $0.testG4ReportIsDeterministicAndHonest() },
            .init(name: "testSuggestedQuestionsAreAnswerableAndDeterministic") { $0.testSuggestedQuestionsAreAnswerableAndDeterministic() },
            .init(name: "testProviderDefaultEndpointIsPinnedAndFailsSafe") { try $0.testProviderDefaultEndpointIsPinnedAndFailsSafe() },
            .init(name: "testProviderEndpointRoundTripsThroughDefaults") { try $0.testProviderEndpointRoundTripsThroughDefaults() },
            .init(name: "testProviderEndpointValidationRefusesGarbage") { $0.testProviderEndpointValidationRefusesGarbage() },
            .init(name: "testProviderLoopbackClassification") { $0.testProviderLoopbackClassification() },
            .init(name: "testProviderModelsProbeURL") { $0.testProviderModelsProbeURL() },
            .init(name: "testProviderEndpointRefusesNonLoopbackHosts") { try $0.testProviderEndpointRefusesNonLoopbackHosts() },
            .init(name: "testSentenceInitialSurnameIsAReviewCandidate") { $0.testSentenceInitialSurnameIsAReviewCandidate() },
            .init(name: "testTeachingReleaseGateDemandsAcknowledgement") { $0.testTeachingReleaseGateDemandsAcknowledgement() },
            .init(name: "testNewNoteWouldDiscardWork") { $0.testNewNoteWouldDiscardWork() },
            .init(name: "testExportAuditEntryPreparesThenCommitsAfterWrite") { try $0.testExportAuditEntryPreparesThenCommitsAfterWrite() },
            .init(name: "testAuditStoreRecoversInterruptedAppendPreservingHistory") { try $0.testAuditStoreRecoversInterruptedAppendPreservingHistory() },
            .init(name: "testAuditStoreSerializesConcurrentWriters") { try $0.testAuditStoreSerializesConcurrentWriters() },
            .init(name: "testAuditEventVocabularyCoversCopiesAndPatientSheets") { try $0.testAuditEventVocabularyCoversCopiesAndPatientSheets() },
            .init(name: "testDemoScriptMatchesEngineGrades") { try $0.testDemoScriptMatchesEngineGrades() },
            .init(name: "testOnboardingCopyCarriesBothLanguages") { $0.testOnboardingCopyCarriesBothLanguages() },
            .init(name: "testCommsChromeCarriesBothLanguages") { $0.testCommsChromeCarriesBothLanguages() },
            .init(name: "testHelpTopicsMatchAcrossLanguages") { $0.testHelpTopicsMatchAcrossLanguages() },
            .init(name: "testDemoCasesParseAndBuildCleanly") { try $0.testDemoCasesParseAndBuildCleanly() },
            .init(name: "testDemoFolderMatchesTheCoreCases") { try $0.testDemoFolderMatchesTheCoreCases() },
        ])
}

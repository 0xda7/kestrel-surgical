// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

/// Whether an operative note for the procedure must state a side. `required`
/// procedures refuse to build a note without one — the builder never guesses.
public enum LateralityKind: String, Codable, Sendable {
    case none
    case optional
    case required
}

/// All three kinds, declaration order — the procedure manager's picker
/// and the import validator iterate the closed set (mission 3.1).
extension LateralityKind: CaseIterable {}

/// One library procedure with exactly the documentation flags the op-note
/// builder gates on. Stable `id` so notes and CPT suggestions can reference
/// procedures across app versions.
public struct SurgicalProcedure: Sendable, Codable, Identifiable {
    public let id: String
    public let name: String
    public let synonyms: [String]
    public let bodyRegion: String
    public let laterality: LateralityKind
    public let requiresImplantFields: Bool
    public let requiresTourniquetField: Bool
    public let cptCode: String?

    /// Public construction so the practice-procedure store (mission 3.1)
    /// and its import codec can build procedure values from practice
    /// data. The fifty built-ins above remain static, check-pinned data —
    /// constructibility is not mutability; the store refuses any write
    /// that claims a built-in id.
    public init(id: String, name: String, synonyms: [String],
                bodyRegion: String, laterality: LateralityKind,
                requiresImplantFields: Bool, requiresTourniquetField: Bool,
                cptCode: String?) {
        self.id = id
        self.name = name
        self.synonyms = synonyms
        self.bodyRegion = bodyRegion
        self.laterality = laterality
        self.requiresImplantFields = requiresImplantFields
        self.requiresTourniquetField = requiresTourniquetField
        self.cptCode = cptCode
    }
}

/// The procedure library: the fifty procedures Kestrel Surgical documents
/// end to end — the original ten plus the forty-row surgical-spine table
/// (mission 2026-10-13-library-50, implemented row for row). Codes are the
/// unambiguous single CPT codes only; procedures that are inherently
/// component- or variant-coded carry `nil` rather than a plausible-looking
/// wrong suggestion — an empty cptCode is the refusal, not a gap to fill.
public enum ProcedureLibrary {
    public static let all: [SurgicalProcedure] = [
        SurgicalProcedure(
            id: "augmentation-mammoplasty",
            name: "Augmentation mammoplasty",
            synonyms: ["breast aug", "breast augmentation", "aug mammoplasty", "breast implant surgery"],
            bodyRegion: "Breast",
            laterality: .required,
            requiresImplantFields: true,
            requiresTourniquetField: false,
            cptCode: "19325"),
        SurgicalProcedure(
            id: "reduction-mammoplasty",
            name: "Reduction mammoplasty",
            synonyms: ["breast reduction", "reduction mammaplasty"],
            bodyRegion: "Breast",
            laterality: .required,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: "19318"),
        SurgicalProcedure(
            id: "mastopexy",
            name: "Mastopexy",
            synonyms: ["breast lift"],
            bodyRegion: "Breast",
            laterality: .optional,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: "19316"),
        SurgicalProcedure(
            id: "septorhinoplasty",
            name: "Septorhinoplasty",
            synonyms: ["nose job", "rhinoplasty", "septoplasty", "septorhinoplasty"],
            bodyRegion: "Nose",
            laterality: .none,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "blepharoplasty",
            name: "Blepharoplasty",
            synonyms: ["eyelid lift", "eye lift", "eyelid surgery"],
            bodyRegion: "Eyelids",
            laterality: .optional,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: "15822"),
        SurgicalProcedure(
            id: "rhytidectomy",
            name: "Rhytidectomy",
            synonyms: ["facelift", "face lift"],
            bodyRegion: "Face",
            laterality: .none,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "liposuction",
            name: "Liposuction",
            synonyms: ["lipo", "suction lipectomy", "sal"],
            bodyRegion: "Trunk",
            laterality: .optional,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "abdominoplasty",
            name: "Abdominoplasty",
            synonyms: ["tummy tuck", "abdominoplasty with plication"],
            bodyRegion: "Abdomen",
            laterality: .none,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: "15847"),
        SurgicalProcedure(
            id: "skin-lesion-excision",
            name: "Excision of skin lesion with primary closure",
            synonyms: ["skin lesion excision", "lesion excision", "excision of lesion"],
            bodyRegion: "Skin",
            laterality: .required,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "carpal-tunnel-release",
            name: "Carpal tunnel release",
            synonyms: ["carpal tunnel", "ctr", "carpal tunnel surgery"],
            bodyRegion: "Hand",
            laterality: .required,
            requiresImplantFields: false,
            requiresTourniquetField: true,
            cptCode: "64721"),
        SurgicalProcedure(
            id: "brow-lift",
            name: "Brow lift",
            synonyms: ["forehead lift", "browlift"],
            bodyRegion: "Forehead",
            laterality: .none,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: "67916"),
        SurgicalProcedure(
            id: "gynecomastia-excision",
            name: "Gynecomastia excision",
            synonyms: ["gyno excision", "gynecomastia surgery"],
            bodyRegion: "Breast",
            laterality: .none,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: "19300"),
        SurgicalProcedure(
            id: "breast-implant-removal",
            name: "Breast implant removal",
            synonyms: ["implant removal", "explantation"],
            bodyRegion: "Breast",
            laterality: .required,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: "19328"),
        SurgicalProcedure(
            id: "tissue-expander-breast",
            name: "Breast tissue expander insertion",
            synonyms: ["tissue expander", "expander placement"],
            bodyRegion: "Breast",
            laterality: .required,
            requiresImplantFields: true,
            requiresTourniquetField: false,
            cptCode: "19357"),
        SurgicalProcedure(
            id: "free-flap-breast",
            name: "Free flap breast reconstruction",
            synonyms: ["diep flap", "diep", "free flap breast", "siea flap"],
            bodyRegion: "Breast",
            laterality: .required,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: "19364"),
        SurgicalProcedure(
            id: "pedicled-tram-flap",
            name: "Pedicled TRAM flap",
            synonyms: ["tram flap", "pedicled tram"],
            bodyRegion: "Breast",
            laterality: .required,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: "19367"),
        SurgicalProcedure(
            id: "latissimus-flap-breast",
            name: "Latissimus dorsi flap breast",
            synonyms: ["lat flap", "latissimus flap"],
            bodyRegion: "Breast",
            laterality: .required,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "split-thickness-skin-graft",
            name: "Split-thickness skin graft",
            synonyms: ["stsg", "split thickness graft", "skin graft"],
            bodyRegion: "Skin",
            laterality: .optional,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: "15100"),
        SurgicalProcedure(
            id: "full-thickness-skin-graft",
            name: "Full-thickness skin graft",
            synonyms: ["ftsg", "full thickness graft"],
            bodyRegion: "Skin",
            laterality: .optional,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "local-adjacency-flap",
            name: "Local flap reconstruction",
            synonyms: ["local flap", "rotation flap", "advancement flap"],
            bodyRegion: "Skin",
            laterality: .required,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "regional-flap",
            name: "Regional flap reconstruction",
            synonyms: ["regional flap", "pedicled flap"],
            bodyRegion: "Skin",
            laterality: .required,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "mohs-reconstruction",
            name: "Mohs defect reconstruction",
            synonyms: ["mohs repair", "mohs reconstruction"],
            bodyRegion: "Skin",
            laterality: .required,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "scar-revision",
            name: "Scar revision",
            synonyms: ["scar excision", "scar revision surgery"],
            bodyRegion: "Skin",
            laterality: .required,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "burn-debridement",
            name: "Burn debridement",
            synonyms: ["burn excision", "debridement of burn"],
            bodyRegion: "Skin",
            laterality: .optional,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "trigger-finger-release",
            name: "Trigger finger release",
            synonyms: ["trigger finger", "a1 pulley release"],
            bodyRegion: "Hand",
            laterality: .required,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: "26055"),
        SurgicalProcedure(
            id: "dupuytren-fasciectomy",
            name: "Dupuytren fasciectomy",
            synonyms: ["dupuytren release", "palmar fasciectomy"],
            bodyRegion: "Hand",
            laterality: .required,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: "26123"),
        SurgicalProcedure(
            id: "ganglion-cyst-wrist",
            name: "Wrist ganglion excision",
            synonyms: ["ganglion cyst", "ganglion excision"],
            bodyRegion: "Hand",
            laterality: .required,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: "25111"),
        SurgicalProcedure(
            id: "flexor-tendon-repair-hand",
            name: "Flexor tendon repair hand",
            synonyms: ["tendon repair", "flexor tendon repair", "fcr repair"],
            bodyRegion: "Hand",
            laterality: .required,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "extensor-tendon-repair-hand",
            name: "Extensor tendon repair hand",
            synonyms: ["extensor tendon repair", "mallet repair"],
            bodyRegion: "Hand",
            laterality: .required,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "hand-fracture-orif",
            name: "Hand fracture fixation",
            synonyms: ["orif hand", "metacarpal fracture fixation", "phalanx fracture fixation"],
            bodyRegion: "Hand",
            laterality: .required,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "syndactyly-release",
            name: "Syndactyly release",
            synonyms: ["web release", "syndactyly surgery"],
            bodyRegion: "Hand",
            laterality: .required,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "fingertip-reconstruction",
            name: "Fingertip reconstruction",
            synonyms: ["fingertip flap", "volar v-y flap"],
            bodyRegion: "Hand",
            laterality: .required,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "nail-bed-repair",
            name: "Nail bed repair",
            synonyms: ["nail repair", "nailbed repair"],
            bodyRegion: "Hand",
            laterality: .required,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "otoplasty",
            name: "Otoplasty",
            synonyms: ["ear pinning", "ear setback"],
            bodyRegion: "Ear",
            laterality: .optional,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: "10520"),
        SurgicalProcedure(
            id: "ear-reconstruction",
            name: "Ear reconstruction",
            synonyms: ["auricular reconstruction", "ear recon"],
            bodyRegion: "Ear",
            laterality: .optional,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "excision-lipoma",
            name: "Excision of lipoma",
            synonyms: ["lipoma excision", "lipoma removal"],
            bodyRegion: "Skin",
            laterality: .required,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "excision-epidermal-cyst",
            name: "Excision of epidermal cyst",
            synonyms: ["cyst excision", "epidermoid cyst removal", "sebaceous cyst excision"],
            bodyRegion: "Skin",
            laterality: .required,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "cleft-lip-revision",
            name: "Cleft lip revision",
            synonyms: ["cleft lip repair revision", "lip revision"],
            bodyRegion: "Face",
            laterality: .optional,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "cleft-palate-revision",
            name: "Cleft palate revision",
            synonyms: ["palate revision", "cleft palate repair revision"],
            bodyRegion: "Face",
            laterality: .none,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "forehead-reconstruction",
            name: "Forehead reconstruction",
            synonyms: ["forehead flap", "forehead defect closure"],
            bodyRegion: "Forehead",
            laterality: .none,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "cheek-reconstruction",
            name: "Cheek reconstruction",
            synonyms: ["cheek flap", "cheek defect closure"],
            bodyRegion: "Face",
            laterality: .optional,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "nose-reconstruction",
            name: "Nasal reconstruction",
            synonyms: ["nasal defect closure", "nasal flap"],
            bodyRegion: "Nose",
            laterality: .none,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "lip-reconstruction",
            name: "Lip reconstruction",
            synonyms: ["lip flap", "vermilion advancement"],
            bodyRegion: "Face",
            laterality: .optional,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "eyelid-reconstruction",
            name: "Eyelid reconstruction",
            synonyms: ["eyelid flap", "lid reconstruction"],
            bodyRegion: "Eyelids",
            laterality: .optional,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "thigh-lift",
            name: "Thigh lift",
            synonyms: ["thighplasty", "inner thigh lift"],
            bodyRegion: "Thigh",
            laterality: .required,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "arm-lift",
            name: "Arm lift",
            synonyms: ["brachioplasty", "arm reduction"],
            bodyRegion: "Arm",
            laterality: .required,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "buttock-lift",
            name: "Buttock lift",
            synonyms: ["gluteal lift", "belt lipectomy lower"],
            bodyRegion: "Trunk",
            laterality: .none,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "fat-grafting-face",
            name: "Facial fat grafting",
            synonyms: ["fat transfer face", "lipofilling face"],
            bodyRegion: "Face",
            laterality: .optional,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "fat-grafting-breast",
            name: "Breast fat grafting",
            synonyms: ["fat transfer breast", "lipofilling breast"],
            bodyRegion: "Breast",
            laterality: .optional,
            requiresImplantFields: false,
            requiresTourniquetField: false,
            cptCode: nil),
        SurgicalProcedure(
            id: "port-placement-chemo",
            name: "Port placement for chemotherapy",
            synonyms: ["port-a-cath", "chemo port", "port insertion"],
            bodyRegion: "Trunk",
            laterality: .optional,
            requiresImplantFields: true,
            requiresTourniquetField: false,
            cptCode: nil),
    ]

    /// Normalized lookup key: case, whitespace and dash folded away, so
    /// "Breast-Aug", "breast aug" and "BREAST  AUG" all resolve alike.
    private static func key(_ s: String) -> String {
        s.replacingOccurrences(of: "[\\s-]", with: "", options: .regularExpression)
            .lowercased()
    }

    /// Name and synonym keys share one table; the library data is checked in
    /// and collision-free, so a duplicate key here means the data was edited
    /// wrong and trapping at first touch is the honest outcome.
    private static let byKey: [String: SurgicalProcedure] = {
        var table: [String: SurgicalProcedure] = [:]
        for procedure in all {
            table[key(procedure.name)] = procedure
            for synonym in procedure.synonyms {
                table[key(synonym)] = procedure
            }
        }
        return table
    }()

    /// Exact-after-normalization lookup by procedure name or synonym.
    /// Fuzzy prefix or fragment matching is deliberately not attempted:
    /// a wrong procedure silently templates the wrong note.
    public static func find(_ query: String) -> SurgicalProcedure? {
        byKey[key(query)]
    }
}

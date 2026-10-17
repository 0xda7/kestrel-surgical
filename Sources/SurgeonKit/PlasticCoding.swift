// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

// PS-4 — plastic coding depth. Plastic-surgery CPT is the denial
// machine: adjacent-tissue-transfer stacking (the 14000-series ladder
// tiers by defect surface area and site family), Mohs-repair stacking
// (ONE reconstruction — layered repair, graft, or flap — codes per
// defect), and the modifier web (-50 bilateral, -58 staged, -76
// repeat). This file is the deterministic engine behind the
// workbench's plastic section. Every rule ships as DATA — catalog
// rows carrying their rule sentences — and every ambiguity is a NAMED
// REFUSAL, never a guess: a missing defect measurement, a site that
// could tier two ways, a conflicting laterality statement, two
// reconstructions documented on one defect — each refuses with the
// sentence that says exactly what the coder must resolve.
//
// Boundaries, stated honestly: the tables below are the subset of the
// plastic code sets this catalog carries (the 50-row library doctrine
// — codes the product owns, a named not-carried refusal otherwise).
// Site classification reads documentation text and refuses on
// ambiguity rather than picking the likelier family. Modifiers derive
// only from documented facts, with the same sentence shapes CPTAssist
// emits — the -50 sentence is byte-identical across both engines, one
// vocabulary, never two.

// MARK: - Inputs

/// The plastic shapes the engine codes.
public enum PlasticShapeKind: String, Sendable, Equatable, CaseIterable {
    /// Adjacent tissue transfer / rearrangement — the 14000-series
    /// defect-size ladder.
    case adjacentTissueTransfer
    /// Reconstruction of a Mohs defect — layered repair vs graft vs
    /// flap on the SAME defect: one codes, the others never stack.
    case mohsDefectRepair

    /// The shape's name as refusal sentences carry it.
    public var label: String {
        switch self {
        case .adjacentTissueTransfer: return "Adjacent tissue transfer"
        case .mohsDefectRepair: return "Mohs defect reconstruction"
        }
    }
}

/// The reconstruction method documented for a Mohs defect. The fourth
/// case exists because notes DO document two: "graft and flap" on one
/// defect is a real ambiguity the engine refuses by name, never a
/// suggestion it splits.
public enum PlasticRepairMethod: String, Sendable, Equatable, CaseIterable {
    /// Layered (intermediate) repair — the carried 13100-series subset.
    case layeredRepair
    /// Autograft — the carried 15100/15260 families.
    case graft
    /// Flap — the adjacent-tissue-transfer ladder itself.
    case flap
    /// Documentation names graft AND flap on the same defect — the
    /// stacking ambiguity; the engine refuses it.
    case graftAndFlapDocumented
}

/// The session a plastic input was performed in — the -58/-76 web.
public enum PlasticSessionKind: String, Sendable, Equatable, CaseIterable {
    /// The first session — no session modifier applies.
    case initial
    /// A planned staged procedure (e.g. sequential excision) in the
    /// postoperative period → modifier 58.
    case staged
    /// The same procedure repeated by the same physician in the same
    /// session → modifier 76.
    case repeatSameSession
}

/// The site families the 14000-series ladder tiers by — the CPT
/// descriptor families. Classification reads documentation text; a
/// site that names TWO families is the two-way tier overlap the
/// engine refuses with both candidates stated.
public enum PlasticSiteFamily: String, Sendable, Equatable, CaseIterable {
    case headNeck
    case eyelidsNoseEarsLips
    case otherSites
    case handsFeet

    /// The descriptor phrase carried into every rule sentence.
    public var phrase: String {
        switch self {
        case .headNeck: return "head or neck"
        case .eyelidsNoseEarsLips: return "eyelids, nose, ears, or lips"
        case .otherSites: return "trunk, arms, or legs"
        case .handsFeet: return "hands or feet"
        }
    }

    /// Documentation tokens that name this family (folded, whole-word).
    var tokens: [String] {
        switch self {
        case .headNeck:
            return ["head", "neck", "scalp", "forehead", "cheek", "cheeks", "chin", "face", "facial"]
        case .eyelidsNoseEarsLips:
            return ["eyelid", "eyelids", "nose", "ear", "ears", "lip", "lips"]
        case .otherSites:
            return ["trunk", "back", "abdomen", "flank", "chest", "arm", "arms",
                    "forearm", "forearms", "leg", "legs", "thigh", "shoulder"]
        case .handsFeet:
            return ["hand", "hands", "finger", "fingers", "foot", "feet", "toe", "toes"]
        }
    }
}

/// One plastic coding input: the documented facts the engine codes
/// from — the measured defect size (cm² surface area), the site as
/// documented (free text the classifier names families from), the
/// documented laterality, the session kind, and — for Mohs shapes —
/// the documented reconstruction method. `repairMethod` is ignored
/// for `.adjacentTissueTransfer` (the flap IS the shape there).
public struct PlasticCodingInput: Sendable, Equatable {
    public let shape: PlasticShapeKind
    public let defectSizeCM2: Double?
    public let siteText: String?
    public let laterality: String?
    public let session: PlasticSessionKind
    public let repairMethod: PlasticRepairMethod?

    public init(shape: PlasticShapeKind,
                defectSizeCM2: Double?,
                siteText: String?,
                laterality: String?,
                session: PlasticSessionKind,
                repairMethod: PlasticRepairMethod?) {
        self.shape = shape
        self.defectSizeCM2 = defectSizeCM2
        self.siteText = siteText
        self.laterality = laterality
        self.session = session
        self.repairMethod = repairMethod
    }
}

/// The engine's answer: suggestions — each carrying its rule sentence
/// as the rationale — and named refusals. Advisory by design, the same
/// contract as `CPTSuggestion`.
public struct PlasticCodingOutcome: Sendable, Equatable {
    public let suggestions: [CPTSuggestion]
    public let refusals: [String]
}

// MARK: - Clinical constants (the tier math never re-derives these)

/// The defect-size tier boundaries, in square centimeters of defect
/// surface area. These are clinical constants of the CPT descriptors
/// themselves — pinned here as named constants so the ladder math and
/// every rule sentence quote the same numbers (a flipped boundary is
/// a drill-red, not a refactor).
public enum PlasticTierConstants {
    /// 14000-series: the low tier tops at 10.0 cm² per site family.
    public static let attLowTierCeilingCM2 = 10.0
    /// 14000-series: the high tier runs 10.1–30.0 cm² per site family.
    public static let attHighTierFloorCM2 = 10.1
    public static let attHighTierCeilingCM2 = 30.0
    /// 14300 codes any site over the high-tier ceiling.
    /// Layered repair (the carried subset): ≤7.5 / 7.6–12.5 / 12.6–25.0 cm².
    public static let layeredRepairTier1CeilingCM2 = 7.5
    public static let layeredRepairTier2FloorCM2 = 7.6
    public static let layeredRepairTier2CeilingCM2 = 12.5
    public static let layeredRepairTier3FloorCM2 = 12.6
    public static let layeredRepairTier3CeilingCM2 = 25.0
    /// Split-thickness autograft (trunk, arms, or legs): the first
    /// 100.0 cm² codes 15100; each additional 100.0 cm² or part
    /// thereof codes 15101.
    public static let stsgFirstUnitCM2 = 100.0
    public static let stsgAdditionalUnitCM2 = 100.0
    /// Full-thickness graft of an eyelid, nose, ear, or lip: the first
    /// 2.5 cm² codes 15260; each additional 2.5 cm² or part thereof
    /// codes 15261.
    public static let ftsgFaceFirstUnitCM2 = 2.5
    public static let ftsgFaceAdditionalUnitCM2 = 2.5
}

// MARK: - The plastic catalog (rules as data)

/// One adjacent-tissue-transfer ladder row: the code, the site family
/// it tiers (`nil` = any site, the over-30 row), the size class it
/// covers, and the rule sentence — the "why this code" — that rides
/// every suggestion quoting it, verbatim.
public struct PlasticCatalogRow: Sendable, Equatable {
    public enum SizeClass: String, Sendable, Equatable {
        case upTo10
        case from101To30
        case over30
    }

    public let code: String
    public let family: PlasticSiteFamily?
    public let sizeClass: SizeClass

    /// The row's rule sentence, quoted verbatim inside every
    /// suggestion it tiers — visible reasoning as data.
    public var ruleSentence: String {
        let site = family?.phrase ?? "any site"
        switch sizeClass {
        case .upTo10:
            return "adjacent tissue transfer, \(site) — defect up to \(PlasticCoding.fmt(PlasticTierConstants.attLowTierCeilingCM2)) cm²"
        case .from101To30:
            return "adjacent tissue transfer, \(site) — defect \(PlasticCoding.fmt(PlasticTierConstants.attHighTierFloorCM2)) to \(PlasticCoding.fmt(PlasticTierConstants.attHighTierCeilingCM2)) cm²"
        case .over30:
            return "adjacent tissue transfer, \(site) — defect over \(PlasticCoding.fmt(PlasticTierConstants.attHighTierCeilingCM2)) cm²"
        }
    }

    /// The tier phrase refusal sentences carry beside a candidate code.
    public var tierPhrase: String {
        switch sizeClass {
        case .upTo10:
            return "up to \(PlasticCoding.fmt(PlasticTierConstants.attLowTierCeilingCM2)) cm²"
        case .from101To30:
            return "\(PlasticCoding.fmt(PlasticTierConstants.attHighTierFloorCM2)) to \(PlasticCoding.fmt(PlasticTierConstants.attHighTierCeilingCM2)) cm²"
        case .over30:
            return "over \(PlasticCoding.fmt(PlasticTierConstants.attHighTierCeilingCM2)) cm²"
        }
    }
}

// MARK: - The engine

/// Deterministic plastic coding engine. Selection is pure function of
/// the documented facts; ambiguity REFUSES by name — the missing
/// measurement, the two-way tier overlap (both candidates stated),
/// the conflicting laterality, the stacked reconstructions — never a
/// guess. The surface renders these sentences; it never re-derives
/// them.
public enum PlasticCoding {

    /// The adjacent-tissue-transfer ladder — the 14000-series, defect
    /// surface area × site family, plus 14300 (any site over 30.0 cm²).
    /// Table completeness is check-pinned: every (family, tier) pair
    /// resolves to exactly one row.
    public static let attLadder: [PlasticCatalogRow] = [
        PlasticCatalogRow(code: "14000", family: .headNeck, sizeClass: .upTo10),
        PlasticCatalogRow(code: "14001", family: .headNeck, sizeClass: .from101To30),
        PlasticCatalogRow(code: "14020", family: .eyelidsNoseEarsLips, sizeClass: .upTo10),
        PlasticCatalogRow(code: "14021", family: .eyelidsNoseEarsLips, sizeClass: .from101To30),
        PlasticCatalogRow(code: "14040", family: .otherSites, sizeClass: .upTo10),
        PlasticCatalogRow(code: "14041", family: .otherSites, sizeClass: .from101To30),
        PlasticCatalogRow(code: "14060", family: .handsFeet, sizeClass: .upTo10),
        PlasticCatalogRow(code: "14061", family: .handsFeet, sizeClass: .from101To30),
        PlasticCatalogRow(code: "14300", family: nil, sizeClass: .over30),
    ]

    /// The Mohs stacking marker — the rule that makes the denial
    /// machine visible on every Mohs suggestion it rides.
    static let mohsStackingBit = "Mohs defect reconstruction — one reconstruction codes per defect"

    public static func suggest(_ inputs: [PlasticCodingInput]) -> PlasticCodingOutcome {
        var suggestions: [CPTSuggestion] = []
        var refusals: [String] = []
        for input in inputs {
            code(input, into: &suggestions, refusals: &refusals)
        }
        return PlasticCodingOutcome(suggestions: suggestions, refusals: refusals)
    }

    // MARK: Per-input coding (the gates run in refusal-doctrine order)

    private static func code(_ input: PlasticCodingInput,
                             into suggestions: inout [CPTSuggestion],
                             refusals: inout [String]) {
        // 1. Conflicting laterality — the wrong-side hazard one layer
        //    downstream; refuse before anything else could decorate it.
        if hasConflictingLaterality(input.laterality) {
            refusals.append(
                "Conflicting laterality: the documentation names more than one side without a single bilateral statement"
                    + " — refusing rather than guessing the side; state the side, or state bilateral explicitly.")
            return
        }
        // 2. The measurement gate — no size, no tier. The named
        //    refusal asks for the measurement itself.
        guard let size = input.defectSizeCM2 else {
            refusals.append(
                "\(input.shape.label): defect size in cm² is required to tier the \(input.shape == .adjacentTissueTransfer ? "14000-series ladder" : "reconstruction")"
                    + " — refusing rather than guessing a tier; measure the defect surface area and re-enter.")
            return
        }
        // 3. Site families from the documentation text. One family
        //    tiers; none refuses for the site; two or more is the
        //    two-way overlap — both candidates stated, never picked.
        let families = siteFamilies(in: input.siteText)
        guard let family = families.first, families.count == 1 else {
            if families.isEmpty {
                refusals.append(
                    "\(input.shape.label): the documented site names no plastic-catalog site family"
                        + " — refusing rather than guessing the site; document the defect site (e.g. nose, cheek, forearm, hand).")
            } else {
                refusals.append(overlapRefusal(shape: input.shape, size: size, families: families))
            }
            return
        }
        // 4. The shape's own table.
        switch input.shape {
        case .adjacentTissueTransfer:
            appendATT(family: family, size: size, input: input, into: &suggestions)
        case .mohsDefectRepair:
            codeMohs(family: family, size: size, input: input, into: &suggestions, refusals: &refusals)
        }
    }

    // MARK: The 14000-series ladder

    /// The ladder row a (family, size) pair tiers to. The table is
    /// check-pinned complete; an unmatched pair is a table bug, not a
    /// runtime guess — it fails loudly.
    static func attRow(family: PlasticSiteFamily, size: Double) -> PlasticCatalogRow {
        let sizeClass = sizeClass(for: size)
        if sizeClass == .over30 {
            guard let row = attLadder.first(where: { $0.family == nil }) else {
                fatalError("the ATT ladder lost its over-30 row — the table is wrong, not the measurement")
            }
            return row
        }
        guard let row = attLadder.first(where: { $0.family == family && $0.sizeClass == sizeClass }) else {
            fatalError("the ATT ladder has no row for \(family.rawValue) at \(fmt(size)) cm² — the table is wrong, not the measurement")
        }
        return row
    }

    static func sizeClass(for size: Double) -> PlasticCatalogRow.SizeClass {
        if size <= PlasticTierConstants.attLowTierCeilingCM2 { return .upTo10 }
        if size <= PlasticTierConstants.attHighTierCeilingCM2 { return .from101To30 }
        return .over30
    }

    private static func appendATT(family: PlasticSiteFamily,
                                  size: Double,
                                  input: PlasticCodingInput,
                                  into suggestions: inout [CPTSuggestion]) {
        let row = attRow(family: family, size: size)
        suggestions.append(suggestion(
            code: row.code,
            leadBits: [
                "code \(row.code) — \(row.ruleSentence)",
                "measured defect \(fmt(size)) cm²",
            ],
            mohs: input.shape == .mohsDefectRepair,
            laterality: input.laterality,
            session: input.session))
    }

    // MARK: Mohs repair stacking (one reconstruction per defect)

    private static func codeMohs(family: PlasticSiteFamily,
                                 size: Double,
                                 input: PlasticCodingInput,
                                 into suggestions: inout [CPTSuggestion],
                                 refusals: inout [String]) {
        guard let method = input.repairMethod else {
            refusals.append(
                "Mohs defect reconstruction: the repair method (layered repair, graft, or flap) is required"
                    + " — refusing rather than guessing the reconstruction.")
            return
        }
        switch method {
        case .graftAndFlapDocumented:
            refusals.append(
                "Mohs defect reconstruction: graft and flap are both documented on the same defect"
                    + " — only one reconstruction codes per defect; refusing rather than stacking.")
        case .flap:
            appendATT(family: family, size: size, input: input, into: &suggestions)
        case .graft:
            appendGraft(family: family, size: size, input: input,
                        into: &suggestions, refusals: &refusals)
        case .layeredRepair:
            appendLayeredRepair(family: family, size: size, input: input,
                                 into: &suggestions, refusals: &refusals)
        }
    }

    private static func appendGraft(family: PlasticSiteFamily,
                                    size: Double,
                                    input: PlasticCodingInput,
                                    into suggestions: inout [CPTSuggestion],
                                    refusals: inout [String]) {
        switch family {
        case .otherSites:
            suggestions.append(suggestion(
                code: "15100",
                leadBits: [
                    "code 15100 — split-thickness autograft of the \(PlasticSiteFamily.otherSites.phrase): the first \(fmt(PlasticTierConstants.stsgFirstUnitCM2)) cm² or part thereof",
                    "measured defect \(fmt(size)) cm²",
                ],
                mohs: true, laterality: input.laterality, session: input.session))
            let units = additionalUnits(size: size,
                                        firstUnit: PlasticTierConstants.stsgFirstUnitCM2,
                                        unit: PlasticTierConstants.stsgAdditionalUnitCM2)
            appendUnits(code: "15101",
                        sentence: "split-thickness autograft, each additional \(fmt(PlasticTierConstants.stsgAdditionalUnitCM2)) cm² or part thereof",
                        units: units, input: input, into: &suggestions)
        case .eyelidsNoseEarsLips:
            suggestions.append(suggestion(
                code: "15260",
                leadBits: [
                    "code 15260 — full-thickness graft of an eyelid, nose, ear, or lip: the first \(fmt(PlasticTierConstants.ftsgFaceFirstUnitCM2)) cm² or part thereof",
                    "measured defect \(fmt(size)) cm²",
                ],
                mohs: true, laterality: input.laterality, session: input.session))
            let units = additionalUnits(size: size,
                                        firstUnit: PlasticTierConstants.ftsgFaceFirstUnitCM2,
                                        unit: PlasticTierConstants.ftsgFaceAdditionalUnitCM2)
            appendUnits(code: "15261",
                        sentence: "full-thickness graft, each additional \(fmt(PlasticTierConstants.ftsgFaceAdditionalUnitCM2)) cm² or part thereof",
                        units: units, input: input, into: &suggestions)
        case .headNeck, .handsFeet:
            refusals.append(
                "Mohs defect reconstruction by graft, \(family.phrase): the graft table for this site family is not carried by the plastic catalog"
                    + " — a human coder assigns the graft code set; no suggestion invented.")
        }
    }

    private static func appendLayeredRepair(family: PlasticSiteFamily,
                                            size: Double,
                                            input: PlasticCodingInput,
                                            into suggestions: inout [CPTSuggestion],
                                            refusals: inout [String]) {
        guard family == .otherSites else {
            refusals.append(
                "Mohs defect reconstruction by layered repair, \(family.phrase): the layered-repair table for this site family is not carried by the plastic catalog"
                    + " — a human coder assigns the repair code set; no suggestion invented.")
            return
        }
        // The carried tier table: ≤7.5 / 7.6–12.5 / 12.6–25.0 cm².
        let code: String
        let tierPhrase: String
        if size <= PlasticTierConstants.layeredRepairTier1CeilingCM2 {
            code = "13100"
            tierPhrase = "up to \(fmt(PlasticTierConstants.layeredRepairTier1CeilingCM2)) cm²"
        } else if size <= PlasticTierConstants.layeredRepairTier2CeilingCM2 {
            code = "13101"
            tierPhrase = "\(fmt(PlasticTierConstants.layeredRepairTier2FloorCM2)) to \(fmt(PlasticTierConstants.layeredRepairTier2CeilingCM2)) cm²"
        } else if size <= PlasticTierConstants.layeredRepairTier3CeilingCM2 {
            code = "13102"
            tierPhrase = "\(fmt(PlasticTierConstants.layeredRepairTier3FloorCM2)) to \(fmt(PlasticTierConstants.layeredRepairTier3CeilingCM2)) cm²"
        } else {
            refusals.append(
                "Mohs defect reconstruction by layered repair: defect \(fmt(size)) cm² exceeds the carried layered-repair table (up to \(fmt(PlasticTierConstants.layeredRepairTier3CeilingCM2)) cm²)"
                    + " — a human coder assigns the repair code set; no suggestion invented.")
            return
        }
        suggestions.append(suggestion(
            code: code,
            leadBits: [
                "code \(code) — layered (intermediate) repair of the \(PlasticSiteFamily.otherSites.phrase): defect \(tierPhrase)",
                "measured defect \(fmt(size)) cm²",
            ],
            mohs: true, laterality: input.laterality, session: input.session))
    }

    /// Each-additional-unit suggestions, one per unit, labeled
    /// "(unit i of n)" — the graft arithmetic stays visible.
    private static func appendUnits(code: String,
                                    sentence: String,
                                    units: Int,
                                    input: PlasticCodingInput,
                                    into suggestions: inout [CPTSuggestion]) {
        guard units > 0 else { return }
        for unit in 1...units {
            suggestions.append(suggestion(
                code: code,
                leadBits: ["code \(code) — \(sentence) (unit \(unit) of \(units))"],
                mohs: true, laterality: input.laterality, session: input.session))
        }
    }

    /// Additional graft units beyond the first: each `unit` cm² or
    /// PART THEREOF — 100.1 cm² already owes the second unit.
    static func additionalUnits(size: Double, firstUnit: Double, unit: Double) -> Int {
        guard size > firstUnit else { return 0 }
        return Int(ceil((size - firstUnit) / unit))
    }

    // MARK: Refusal sentences that must state their candidates

    /// The two-way (or more) tier overlap: every size-resolved
    /// candidate is stated with its tier phrase — the coder resolves
    /// the site, the engine never picks the likelier family.
    static func overlapRefusal(shape: PlasticShapeKind,
                               size: Double,
                               families: Set<PlasticSiteFamily>) -> String {
        let ordered = PlasticSiteFamily.allCases.filter { families.contains($0) }
        let candidates = ordered.map { family in
            let row = attRow(family: family, size: size)
            return "\(row.code) (\(family.phrase), \(row.tierPhrase))"
        }
        let claim: String
        if candidates.count == 2 {
            claim = "both \(candidates[0]) and \(candidates[1]) claim this defect"
        } else {
            claim = "\(candidates.joined(separator: ", ")) all claim this defect"
        }
        return "\(shape.label): the documented site spans more than one tier family — with defect \(fmt(size)) cm², \(claim); refusing rather than tiering it two ways."
    }

    // MARK: Modifiers + suggestion assembly

    /// Modifiers derive only from documented facts, with CPTAssist's
    /// own sentence shapes — the -50 sentence is byte-identical across
    /// both engines.
    static func modifierBits(laterality: String?, session: PlasticSessionKind)
        -> (modifiers: [String], bits: [String]) {
        var modifiers: [String] = []
        var bits: [String] = []
        switch normalizedSide(laterality) {
        case "bilateral":
            modifiers.append("50")
            bits.append("bilateral procedure → modifier 50")
        case "left":
            modifiers.append("LT")
            bits.append("left side documented → modifier LT")
        case "right":
            modifiers.append("RT")
            bits.append("right side documented → modifier RT")
        default:
            break
        }
        switch session {
        case .initial:
            break
        case .staged:
            modifiers.append("58")
            bits.append("planned staged procedure — sequential excision in the postoperative period → modifier 58")
        case .repeatSameSession:
            modifiers.append("76")
            bits.append("same procedure repeated by the same physician in the same session → modifier 76")
        }
        return (modifiers, bits)
    }

    private static func suggestion(code: String,
                                   leadBits: [String],
                                   mohs: Bool,
                                   laterality: String?,
                                   session: PlasticSessionKind) -> CPTSuggestion {
        var bits = leadBits
        let modifierPair = modifierBits(laterality: laterality, session: session)
        bits.append(contentsOf: modifierPair.bits)
        if mohs {
            bits.append(mohsStackingBit)
        }
        return CPTSuggestion(
            code: code,
            modifiers: modifierPair.modifiers,
            rationale: bits.joined(separator: "; ") + ".")
    }

    // MARK: Text classification (deterministic, locale-free)

    /// Whole-word, case- and diacritic-insensitive site
    /// classification. Returns every family the documentation names.
    static func siteFamilies(in documentation: String?) -> Set<PlasticSiteFamily> {
        guard let text = documentation else { return [] }
        let words = Set(
            text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty })
        guard !words.isEmpty else { return [] }
        return Set(PlasticSiteFamily.allCases.filter { family in
            family.tokens.contains { words.contains($0) }
        })
    }

    /// A laterality statement conflicts when it names more than one
    /// distinct side (left/right/bilateral as whole words) — "left and
    /// right" without a single bilateral statement refuses.
    static func hasConflictingLaterality(_ laterality: String?) -> Bool {
        guard let text = laterality else { return false }
        let words = Set(
            text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty })
        let sides = ["left", "right", "bilateral"].filter { words.contains($0) }
        return sides.count > 1
    }

    static func normalizedSide(_ s: String?) -> String? {
        guard let trimmed = s?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else { return nil }
        return ["left", "right", "bilateral"].contains(trimmed) ? trimmed : nil
    }

    /// One decimal place, locale-free — the pinned report format.
    static func fmt(_ value: Double) -> String {
        String(format: "%.1f", value)
    }
}

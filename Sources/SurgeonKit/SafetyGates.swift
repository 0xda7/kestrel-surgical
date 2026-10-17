// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

/// PS-1 — the local-anesthetic toxicity interlock: deterministic dose
/// math with a HARD refusal at the ceiling. The engine computes the
/// maximum safe dose from published, conservative ceilings (each pinned
/// by SafetyChecks with its number); when a planned dose reaches 85% of
/// the ceiling it warns with the margin, and at 100% it REFUSES with
/// the exact numbers in the sentence — the wrong-side interlock's
/// discipline applied to pharmacology.
///
/// This is decision support with a hard floor, not an anesthesiologist:
/// the ceilings are the widely published, conservative teaching values
/// (ASA/anesthesia pharmacology references; tumescent per Klein's
/// published 35 mg/kg). The surgeon of record owns every clinical
/// decision; the engine guarantees the arithmetic and the ceiling can
/// never be silently crossed.
public enum LocalAnestheticDosing {

    /// The agent, its concentrations, and its ceiling discipline.
    public enum Agent: String, Sendable, CaseIterable, Identifiable, Codable {
        case lidocainePlain = "Lidocaine (plain)"
        case lidocaineWithEpinephrine = "Lidocaine + epinephrine"
        case lidocaineTumescent = "Lidocaine, tumescent (+ epi)"
        case bupivacainePlain = "Bupivacaine (plain)"
        case bupivacaineWithEpinephrine = "Bupivacaine + epinephrine"

        public var id: String { rawValue }

        /// mg per kg — the published, conservative ceiling. Sources are
        /// the standard anesthesia pharmacology teaching values; the
        /// tumescent figure is Klein's published 35 mg/kg (the most
        /// conservative of the commonly cited range).
        public var ceilingMgPerKg: Double {
            switch self {
            case .lidocainePlain: return 4.5
            case .lidocaineWithEpinephrine: return 7.0
            case .lidocaineTumescent: return 35.0
            case .bupivacainePlain: return 2.5
            case .bupivacaineWithEpinephrine: return 3.0
            }
        }

        /// Absolute published cap (mg) regardless of weight — the
        /// small-patient guard that keeps mg/kg arithmetic honest.
        public var absoluteCapMg: Double {
            switch self {
            case .lidocainePlain: return 300
            case .lidocaineWithEpinephrine: return 500
            case .lidocaineTumescent: return 5_000
            case .bupivacainePlain: return 175
            case .bupivacaineWithEpinephrine: return 225
            }
        }
    }

    /// The verdict: ok with margin, approaching (≥85% of the effective
    /// ceiling), or exceeded — a refusal, never a warning that can be
    /// clicked past in the math.
    public enum Verdict: Sendable, Equatable {
        case ok(mg: Double, ceilingMg: Double, marginMg: Double)
        case approaching(mg: Double, ceilingMg: Double, marginMg: Double)
        case exceeded(mg: Double, ceilingMg: Double, overByMg: Double)
    }

    /// The effective ceiling for this patient: the SMALLER of the
    /// weight-scaled ceiling and the absolute cap — both guards always
    /// apply.
    public static func effectiveCeilingMg(agent: Agent, weightKg: Double) -> Double {
        min(agent.ceilingMgPerKg * weightKg, agent.absoluteCapMg)
    }

    /// Compute the verdict for a planned dose. Pure: same inputs, same
    /// verdict, forever. Refuses non-physical inputs (weight ≤ 0,
    /// volume < 0) as exceeded with a zero ceiling — refuse, don't
    /// guess — the caller renders the sentence.
    public static func verdict(agent: Agent, concentrationMgPerMl: Double,
                               volumeMl: Double, weightKg: Double) -> Verdict {
        guard weightKg > 0, concentrationMgPerMl > 0, volumeMl >= 0 else {
            return .exceeded(mg: volumeMl * max(concentrationMgPerMl, 0),
                             ceilingMg: 0,
                             overByMg: max(volumeMl * max(concentrationMgPerMl, 0), 0))
        }
        let mg = concentrationMgPerMl * volumeMl
        let ceiling = effectiveCeilingMg(agent: agent, weightKg: weightKg)
        if mg > ceiling {
            return .exceeded(mg: mg, ceilingMg: ceiling, overByMg: mg - ceiling)
        }
        if mg >= 0.85 * ceiling {
            return .approaching(mg: mg, ceilingMg: ceiling, marginMg: ceiling - mg)
        }
        return .ok(mg: mg, ceilingMg: ceiling, marginMg: ceiling - mg)
    }

    /// The sentence, EN, with the numbers — rendered verbatim wherever
    /// the verdict appears (the app never paraphrases a safety number).
    public static func sentence(for verdict: Verdict, agent: Agent,
                                weightKg: Double) -> String {
        switch verdict {
        case .ok(let mg, let ceiling, let margin):
            return "OK: \(Int(mg.rounded())) mg of \(mgText(agent)) for \(Int(weightKg.rounded())) kg — ceiling \(Int(ceiling.rounded())) mg, margin \(Int(margin.rounded())) mg."
        case .approaching(let mg, let ceiling, let margin):
            return "APPROACHING CEILING: \(Int(mg.rounded())) mg of \(mgText(agent)) for \(Int(weightKg.rounded())) kg is at \(Int((mg / ceiling * 100).rounded()))% of the \(Int(ceiling.rounded())) mg ceiling — margin \(Int(margin.rounded())) mg. The surgeon of record confirms before proceeding."
        case .exceeded(let mg, let ceiling, let over):
            return "REFUSED: \(Int(mg.rounded())) mg of \(mgText(agent)) for \(Int(weightKg.rounded())) kg EXCEEDS the \(Int(ceiling.rounded())) mg ceiling by \(Int(over.rounded())) mg. Reduce volume or concentration — this engine will not record an over-ceiling dose."
        }
    }

    static func mgText(_ agent: Agent) -> String { agent.rawValue.lowercased() }
}

/// PS-1 — the VTE risk gate: Caprini-class scoring for plastic surgery.
/// Deterministic arithmetic over surgeon-attested factors; the OUTPUT is
/// a risk class and a recorded conversation, never a prophylaxis order —
/// the surgeon of record decides, and this gate guarantees the question
/// was asked and the arithmetic is right.
public enum VTERiskGate {

    /// The surgeon-attested factors, with their Caprini weights. Each
    /// factor is a statement the surgeon confirms — never inferred from
    /// free text (refuse-don't-guess).
    public enum Factor: String, Sendable, CaseIterable, Identifiable, Codable {
        case age41to60 = "Age 41–60"
        case age61to74 = "Age 61–74"
        case age75plus = "Age 75+"
        case bmiOver25 = "BMI > 25"
        case minorSurgery = "Minor surgery (< 45 min)"
        case majorSurgery = "Major surgery (> 45 min)"
        case varicoseVeins = "Varicose veins"
        case hormoneTherapyOrOCP = "Hormone therapy / OCP"
        case malignancyPresent = "Malignancy (present or prior)"
        case reducedMobility = "Reduced mobility (bed rest > 72 h)"
        case priorVTE = "Prior VTE"
        case knownThrombophilia = "Known thrombophilia"

        public var id: String { rawValue }

        /// Caprini 2005 point values for the factors this surface
        /// attests; pinned by SafetyChecks.
        public var points: Int {
            switch self {
            case .age41to60, .bmiOver25, .minorSurgery, .varicoseVeins,
                 .hormoneTherapyOrOCP: return 1
            case .age61to74, .majorSurgery, .malignancyPresent, .reducedMobility: return 2
            case .age75plus, .priorVTE, .knownThrombophilia: return 3
            }
        }
    }

    public enum RiskClass: String, Sendable, Equatable, Codable {
        case low = "Low"
        case moderate = "Moderate"
        case high = "High"
        case highest = "Highest"

        /// Caprini class bands (2005): 0 / 1–2 / 3–4 / ≥5.
        public static func from(score: Int) -> RiskClass {
            switch score {
            case ...0: return .low
            case 1...2: return .moderate
            case 3...4: return .high
            default: return .highest
            }
        }
    }

    /// The score: the plain sum of attested factors. Age factors are
    /// mutually exclusive by construction of the UI (one selected), but
    /// the engine tolerates any set — the arithmetic is the surgeon's
    /// attestation, faithfully totaled.
    public static func score(_ factors: Set<Factor>) -> Int {
        factors.reduce(0) { $0 + $1.points }
    }

    /// The recorded-conversation sentence: class + score + the explicit
    /// statement that prophylaxis is the surgeon's call.
    public static func sentence(score: Int) -> String {
        let band = RiskClass.from(score: score)
        return "VTE risk: \(band.rawValue) (Caprini-class score \(score)). Prophylaxis is the surgeon of record's decision — this record attests the assessment happened."
    }
}

/// PS-1 — the nicotine/healing gate: elective flap, graft, and implant
/// procedures in a patient with attested nicotine use surface the honest
/// healing-risk conversation and RECORD it — the surgery remains the
/// surgeon's call; the record guarantees the conversation is in the note.
public enum NicotineGate {

    /// The procedure classes the gate watches — the ones where
    /// nicotine-compromised perfusion risks the transferred tissue.
    public enum ProcedureClass: String, Sendable, Equatable, Codable {
        case flapOrGraft = "flap/graft"
        case implant = "implant"
        case other = "other"
    }

    /// Nicotine status as attested by the surgeon.
    public enum Status: String, Sendable, Equatable, Codable {
        case current = "current nicotine use"
        case recentCessation = "cessation < 4 weeks"
        case none = "none"
    }

    /// True when the combination warrants the recorded conversation.
    public static func conversationRequired(procedure: ProcedureClass, status: Status) -> Bool {
        guard status != .none else { return false }
        return procedure == .flapOrGraft || procedure == .implant
    }

    /// The sentence, recorded in the note when required — a recorded
    /// conversation, never a refusal to operate.
    public static func sentence(procedure: ProcedureClass, status: Status) -> String {
        guard conversationRequired(procedure: procedure, status: status) else { return "" }
        return "Healing risk conversation recorded: \(status.rawValue) with an elective \(procedure.rawValue) procedure — nicotine-compromised perfusion risks the transferred tissue. Proceeding is the surgeon of record's decision; this note attests the conversation happened."
    }
}

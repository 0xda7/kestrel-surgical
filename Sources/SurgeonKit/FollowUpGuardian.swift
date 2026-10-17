// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

// PS-5 — THE POST-OP GUARDIAN. A FollowUpSchedule per procedure class:
// day-1 / 1-week / 6-week touchpoints, drain-removal triggers by
// procedure, photo-diary prompts aligned to the PS-3 photo protocols,
// and red-flag ESCALATION PROMPTS the surgeon records discussing.
//
// Doctrine, made literal:
// - ESCALATION, NEVER DIAGNOSIS. The red-flag sentences are data the
//   schedule hands the SURGEON as discussion prompts — they name what
//   to talk about ("call the office at once if…"), never what the
//   patient has. No sentence claims a diagnosis; the vocabulary pin
//   in AgentPacketChecks proves it.
// - NEVER AUTO-SENT. The prompts live in surgeon-facing schedule data
//   only. No patient document carries one, and this file has no
//   delivery mechanism at all — no timer, no notification, no send.
// - NOTHING SCHEDULES ITSELF. Every computation is PURE over
//   caller-supplied dates: the surgery date is the surgeon-attested
//   fact (case signing), every completed touchpoint is attested by
//   the surgeon, and `now` is injected. Overdue is a STATE the case
//   list may display — never an alarm that fires.

import Foundation

// MARK: - Procedure care classes

/// The post-op care vocabulary: the class a procedure's follow-up,
/// consent risk language, and photo-diary prompts key off. Seven
/// classes cover the twelve procedures whose patient comms are
/// authored (the packet's closed set); an unmapped procedure refuses
/// by name rather than borrowing a class.
public enum ProcedureCareClass: String, Codable, Sendable, Equatable, CaseIterable {
    case breastAesthetic
    case breastReconstruction
    case nasalAesthetic
    case facialAesthetic
    case bodyContour
    case skinReconstruction
    case hand

    /// Whether this class's consent draft carries the
    /// aesthetic-expectation sentence — the expectation-setting
    /// language aesthetic classes owe the patient.
    public var isAesthetic: Bool {
        switch self {
        case .breastAesthetic, .nasalAesthetic, .facialAesthetic, .bodyContour:
            return true
        case .breastReconstruction, .skinReconstruction, .hand:
            return false
        }
    }

    /// The PS-3 photo-protocol id this class's photo-diary prompts
    /// align to, or nil when PS-3 carries no protocol for the class
    /// (the prompt is then absent — never a guessed protocol). The
    /// ids mirror PS-3's PhotoProtocolCatalog vocabulary by constant.
    public var photoProtocolID: String? {
        switch self {
        case .breastAesthetic, .breastReconstruction: return "breast"
        case .nasalAesthetic: return "rhinoplasty"
        case .facialAesthetic: return "face"
        case .hand: return "hand"
        case .bodyContour, .skinReconstruction: return nil
        }
    }
}

/// The closed procedure→class table: exactly the twelve procedures
/// with authored patient comms (PatientComms.coveredProcedureIDs) —
/// the pre-op packet's coverage set. Anything else refuses by name.
public enum ProcedureCareMapping {
    private static let table: [String: ProcedureCareClass] = [
        "augmentation-mammoplasty": .breastAesthetic,
        "reduction-mammoplasty": .breastAesthetic,
        "mastopexy": .breastAesthetic,
        "septorhinoplasty": .nasalAesthetic,
        "blepharoplasty": .facialAesthetic,
        "rhytidectomy": .facialAesthetic,
        "liposuction": .bodyContour,
        "abdominoplasty": .bodyContour,
        "skin-lesion-excision": .skinReconstruction,
        "carpal-tunnel-release": .hand,
        "free-flap-breast": .breastReconstruction,
        "tissue-expander-breast": .breastReconstruction,
    ]

    /// Every procedure id the guardian and the packet serve, sorted —
    /// exactly the comms-covered set, check-pinned equal to it.
    public static var coveredProcedureIDs: [String] {
        table.keys.sorted()
    }

    /// The class for a procedure id, or a refusal naming the gap.
    public static func careClass(procedureID: String) -> Result<ProcedureCareClass, String> {
        if let mapped = table[procedureID] {
            return .success(mapped)
        }
        return .failure(
            "No post-op care class exists for '\(procedureID)'. The guardian serves the procedures with authored comms data; '\(procedureID)' is not among them. Kestrel refuses rather than borrow a class.")
    }
}

// MARK: - The schedule data

/// The three touchpoint kinds, in follow-up order.
public enum TouchpointKind: String, Codable, Sendable, Equatable, CaseIterable {
    case day1
    case week1
    case week6
}

/// One scheduled touchpoint: the day offset from the surgery date,
/// the grace window during which the touchpoint is due-but-not-yet-
/// overdue, and (when the class carries one) the photo-diary prompt
/// aligned to the PS-3 protocol.
public struct Touchpoint: Codable, Sendable, Equatable {
    public let kind: TouchpointKind
    /// Days after surgery the touchpoint is due.
    public let dayOffset: Int
    /// Days past the due date the touchpoint stays `due` before it
    /// becomes `overdue`.
    public let graceDays: Int
    public let photoPrompt: PhotoDiaryPrompt?

    public init(kind: TouchpointKind, dayOffset: Int, graceDays: Int, photoPrompt: PhotoDiaryPrompt? = nil) {
        self.kind = kind
        self.dayOffset = dayOffset
        self.graceDays = graceDays
        self.photoPrompt = photoPrompt
    }
}

/// A photo-diary prompt aligned to one PS-3 photo protocol: the
/// protocol id (PS-3's own vocabulary), the angle count the protocol
/// pins, and the prompt sentence the surgeon brings to the visit.
public struct PhotoDiaryPrompt: Codable, Sendable, Equatable {
    public let protocolID: String
    public let angleCount: Int
    public let prompt: String

    public init(protocolID: String, angleCount: Int, prompt: String) {
        self.protocolID = protocolID
        self.angleCount = angleCount
        self.prompt = prompt
    }
}

/// The follow-up schedule for one procedure class: touchpoints,
/// drain-removal trigger (procedures that place drains), and the
/// red-flag escalation prompts the surgeon records discussing.
public struct FollowUpSchedule: Codable, Sendable, Equatable {
    public let procedureID: String
    public let careClass: ProcedureCareClass
    public let touchpoints: [Touchpoint]
    /// The drain-removal trigger sentence for procedures that place
    /// drains; nil when the procedure places none.
    public let drainRemovalTrigger: String?
    public let escalationPrompts: [EscalationPrompt]

    public init(procedureID: String, careClass: ProcedureCareClass,
                touchpoints: [Touchpoint], drainRemovalTrigger: String?,
                escalationPrompts: [EscalationPrompt]) {
        self.procedureID = procedureID
        self.careClass = careClass
        self.touchpoints = touchpoints
        self.drainRemovalTrigger = drainRemovalTrigger
        self.escalationPrompts = escalationPrompts
    }
}

/// One red-flag escalation prompt: SURGEON-FACING data — the signs to
/// discuss with the patient and the one-line prompt framing the
/// conversation the surgeon records. It names what to watch for;
/// it never states what the patient has.
public struct EscalationPrompt: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let redFlagLines: [String]
    /// The recording prompt: what the surgeon attests discussing.
    public let discussionPrompt: String

    public init(id: String, title: String, redFlagLines: [String], discussionPrompt: String) {
        self.id = id
        self.title = title
        self.redFlagLines = redFlagLines
        self.discussionPrompt = discussionPrompt
    }
}

// MARK: - The guardian

/// Deterministic follow-up computation. Pure over caller-supplied
/// dates — the engine takes `now`; the app reads a clock, checks pin
/// fixed instants, and nothing here schedules, notifies, or sends.
public enum FollowUpGuardian {

    /// Base touchpoints every class carries: day-1 (no grace), 1-week
    /// (two-day grace), 6-week (one-week grace) — offsets in days,
    /// pinned by check.
    public static func baseTouchpoints(careClass: ProcedureCareClass) -> [Touchpoint] {
        [
            Touchpoint(kind: .day1, dayOffset: 1, graceDays: 0, photoPrompt: photoPrompt(for: careClass)),
            Touchpoint(kind: .week1, dayOffset: 7, graceDays: 2, photoPrompt: photoPrompt(for: careClass)),
            Touchpoint(kind: .week6, dayOffset: 42, graceDays: 7, photoPrompt: photoPrompt(for: careClass)),
        ]
    }

    /// The photo-diary prompt for a class, aligned to the PS-3
    /// protocol by id and angle count (breast 5, rhinoplasty 6,
    /// face 5, hand 2 — PS-3's own pinned counts).
    public static func photoPrompt(for careClass: ProcedureCareClass) -> PhotoDiaryPrompt? {
        guard let protocolID = careClass.photoProtocolID else { return nil }
        let angleCounts = ["breast": 5, "rhinoplasty": 6, "face": 5, "hand": 2]
        let count = angleCounts[protocolID] ?? 0
        return PhotoDiaryPrompt(
            protocolID: protocolID,
            angleCount: count,
            prompt: "Photo diary: repeat the '\(protocolID)' protocol views (\(count) angles) and file them to the case at this touchpoint.")
    }

    /// Procedures that place drains, with their removal trigger —
    /// procedure-typed data, not a class default.
    static let drainProcedures: [String: String] = [
        "abdominoplasty":
            "Drain removal trigger (abdominoplasty): remove when output is below 30 mL in 24 hours for two consecutive days, or at the 1-week touchpoint, whichever comes first — the surgeon's judgment always governs.",
        "reduction-mammoplasty":
            "Drain removal trigger (reduction mammoplasty): remove when output is below 30 mL in 24 hours for two consecutive days — the surgeon's judgment always governs.",
        "free-flap-breast":
            "Drain removal trigger (free flap breast reconstruction): remove when output is below 30 mL in 24 hours for two consecutive days, donor and recipient sites independently — the surgeon's judgment always governs.",
        "tissue-expander-breast":
            "Drain removal trigger (tissue expander insertion): remove when output is below 30 mL in 24 hours for two consecutive days — the surgeon's judgment always governs.",
    ]

    /// The infection-signs escalation prompt every class carries.
    public static let infectionPrompt = EscalationPrompt(
        id: "infection-signs",
        title: "Infection signs — discuss and record",
        redFlagLines: [
            "Fever above 101°F (38.3°C).",
            "A wound area that turns red, warm, swollen, or leaks pus.",
            "Wound edges that open, or pain that worsens instead of improving after the first few days.",
        ],
        discussionPrompt: "Record: the surgeon discussed these infection signs with the patient, and what the patient was told to do if one appears (call the office; emergency services for chest pain or trouble breathing).")

    /// The flap-compromise escalation prompt classes with flap
    /// tissue carry. Signs only — the recording prompt never states
    /// what the patient has.
    public static let flapCompromisePrompt = EscalationPrompt(
        id: "flap-compromise-signs",
        title: "Flap compromise signs — discuss and record",
        redFlagLines: [
            "Flap skin turning pale, blue, or dusky.",
            "Capillary refill slower than two seconds, or absent.",
            "Sudden loss of flap warmth, or a flap that feels cool to touch.",
            "New one-sided swelling or firmness with growing pain.",
        ],
        discussionPrompt: "Record: the surgeon discussed these flap-compromise signs with the patient, and that any one of them means calling the office at once — day or night.")

    /// The full schedule for a procedure id, or a refusal naming the
    /// unmapped procedure.
    public static func schedule(procedureID: String) -> Result<FollowUpSchedule, String> {
        switch ProcedureCareMapping.careClass(procedureID: procedureID) {
        case .failure(let refusal):
            return .failure(refusal)
        case .success(let careClass):
            var prompts = [infectionPrompt]
            if careClass == .breastReconstruction || careClass == .skinReconstruction {
                prompts.append(flapCompromisePrompt)
            }
            return .success(FollowUpSchedule(
                procedureID: procedureID,
                careClass: careClass,
                touchpoints: baseTouchpoints(careClass: careClass),
                drainRemovalTrigger: drainProcedures[procedureID],
                escalationPrompts: prompts))
        }
    }

    // MARK: Touchpoint state (pure, injected clock)

    /// The state of one touchpoint for one case: `attested` the
    /// moment the surgeon confirms it; otherwise computed from the
    /// attested surgery date and the injected `now` — upcoming, due
    /// (within the grace window), or overdue (past it). A state, not
    /// an alarm: nothing here acts on the answer.
    public static func state(of touchpoint: Touchpoint,
                             surgeryDate: Date,
                             attestedAt: Date?,
                             now: Date) -> TouchpointState {
        if attestedAt != nil {
            return .attested
        }
        let day: TimeInterval = 86_400
        let dueDate = surgeryDate.addingTimeInterval(day * Double(touchpoint.dayOffset))
        let overdueAfter = dueDate.addingTimeInterval(day * Double(touchpoint.graceDays))
        if now < dueDate {
            return .upcoming
        }
        if now <= overdueAfter {
            return .due
        }
        return .overdue
    }

    /// The case-level summary the case list shows (show-only): every
    /// touchpoint's state plus the headline — the first non-attested
    /// state in follow-up order that is due or overdue, if any.
    public static func caseStatus(procedureID: String,
                                  surgeryDate: Date,
                                  attestations: [TouchpointKind: Date],
                                  now: Date) -> Result<CaseFollowUpStatus, String> {
        switch schedule(procedureID: procedureID) {
        case .failure(let refusal):
            return .failure(refusal)
        case .success(let schedule):
            let states = schedule.touchpoints.map { touchpoint -> (TouchpointKind, TouchpointState) in
                (touchpoint.kind,
                 state(of: touchpoint, surgeryDate: surgeryDate,
                       attestedAt: attestations[touchpoint.kind], now: now))
            }
            return .success(CaseFollowUpStatus(procedureID: procedureID, touchpointStates: states))
        }
    }
}

/// The state vocabulary: overdue is a computed display state, never
/// a fired alarm.
public enum TouchpointState: String, Codable, Sendable, Equatable {
    case upcoming
    case due
    case overdue
    case attested
}

/// One case's follow-up status for display: the touchpoint states in
/// follow-up order and the show-only headline the case list surfaces.
public struct CaseFollowUpStatus: Sendable {
    public let procedureID: String
    /// One entry per touchpoint, in TouchpointKind.allCases order.
    public let touchpointStates: [(TouchpointKind, TouchpointState)]

    public init(procedureID: String, touchpointStates: [(TouchpointKind, TouchpointState)]) {
        self.procedureID = procedureID
        self.touchpointStates = touchpointStates
    }

    /// The headline state: the first due-or-overdue touchpoint in
    /// follow-up order (overdue wins over due when both exist), nil
    /// when every touchpoint is upcoming or attested.
    public var headline: TouchpointState? {
        let open = touchpointStates.map(\.1)
        if open.contains(.overdue) { return .overdue }
        if open.contains(.due) { return .due }
        return nil
    }
}

// MARK: - Attestation + audit


/// The surgeon's confirmation that one touchpoint happened: the only
/// completed state there is — the guardian never assumes a visit.
public struct TouchpointAttestation: Codable, Sendable, Equatable {
    public let procedureID: String
    public let kind: TouchpointKind
    /// Caller-supplied (the app passes now; checks pass fixed
    /// instants) — the no-clock-in-the-core doctrine.
    public let recordedAt: Date

    public init(procedureID: String, kind: TouchpointKind, recordedAt: Date) {
        self.procedureID = procedureID
        self.kind = kind
        self.recordedAt = recordedAt
    }

    /// The content-free audit entry for one attestation: stable
    /// procedure id, touchpoint kind, and the schedule day it pins —
    /// labels and counts only, never visit prose, never patient data.
    public func auditEntry(previousHash: String, timestamp: Date) -> AuditEntry {
        AuditEntry(
            kind: .touchpointAttested,
            timestamp: timestamp,
            detail: "procedure=\(procedureID);touchpoint=\(kind.rawValue)",
            previousHash: previousHash,
            entryHash: AuditLog.hash(kind: .touchpointAttested, timestamp: timestamp,
                                     detail: "procedure=\(procedureID);touchpoint=\(kind.rawValue)",
                                     previousHash: previousHash))
    }
}

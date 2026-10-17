// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

// PS-5 — THE CONSENT TEMPLATE ENGINE. The consent draft is assembled
// from fixed template rows ONLY: the practice library's procedure
// data, per-class risk language, and — for aesthetic classes — the
// aesthetic-expectation sentence. Deterministic templates, no model
// call required.
//
// ARCHITECTURAL BAR: what-if renderings are barred from consent
// documents. No hypothetical-scenario, variant-rendering, or
// model-written prose path exists in this file, and
// AgentPacketChecks pins that by source: a symbol carrying any of
// those shapes appearing here is a red gate. The composer places
// pinned sentences from the catalog below; it invents nothing.

import Foundation

/// The aesthetic-expectation sentence every aesthetic class's
/// consent draft carries, verbatim — expectation-setting language the
/// surgeon signs under. Named constant so the pin is exact.
public enum ConsentExpectationConstants {
    public static let aestheticExpectation =
        "Aesthetic expectations: surgery can improve, never perfect — symmetry, scar quality, and final shape vary with healing, and no specific aesthetic outcome is promised or guaranteed."
}

/// One consent risk line as data: the sentence, verbatim in the
/// draft, plus the source label the practice reads beside it.
public struct ConsentRiskLine: Codable, Sendable, Equatable {
    public let sentence: String
    public let source: String

    public init(sentence: String, source: String) {
        self.sentence = sentence
        self.source = source
    }
}

/// The per-class risk-language catalog: the procedure-specific risk
/// lines (each with its source label), the goal sentence, and the
/// alternatives block. English clinical vocabulary, check-pinned —
/// the same boundary the engine refusals follow.
public enum ConsentRiskCatalog {
    private static let sharedRisks = [
        ConsentRiskLine(sentence: "Bleeding or infection in the wound.", source: "Kestrel consent catalog — shared surgical risks"),
        ConsentRiskLine(sentence: "Pain, swelling, and bruising for the first few weeks.", source: "Kestrel consent catalog — shared surgical risks"),
        ConsentRiskLine(sentence: "Scars are permanent; they fade but never disappear completely.", source: "Kestrel consent catalog — shared surgical risks"),
        ConsentRiskLine(sentence: "You may need more surgery in the future.", source: "Kestrel consent catalog — shared surgical risks"),
    ]

    private static let classRisks: [ProcedureCareClass: [ConsentRiskLine]] = [
        .breastAesthetic: [
            ConsentRiskLine(sentence: "The breasts may look or feel uneven, and nipples may change sensitivity, sometimes permanently.", source: "Kestrel consent catalog — breast aesthetic risks"),
            ConsentRiskLine(sentence: "Scar tissue can harden around an implant and change the breast shape.", source: "Kestrel consent catalog — breast aesthetic risks"),
        ],
        .breastReconstruction: [
            ConsentRiskLine(sentence: "Reconstructed breast shape and size differ from the natural breast; further revision surgery is common.", source: "Kestrel consent catalog — reconstruction risks"),
            ConsentRiskLine(sentence: "Flap or implant loss can occur and may require return to the operating room.", source: "Kestrel consent catalog — reconstruction risks"),
        ],
        .nasalAesthetic: [
            ConsentRiskLine(sentence: "Breathing may change, the nose may need revision surgery, and final results take up to a year to settle.", source: "Kestrel consent catalog — nasal risks"),
        ],
        .facialAesthetic: [
            ConsentRiskLine(sentence: "Facial nerve injury can cause temporary or, rarely, permanent weakness; numbness of skin areas may last months.", source: "Kestrel consent catalog — facial risks"),
        ],
        .bodyContour: [
            ConsentRiskLine(sentence: "Skin irregularities, contour unevenness, and fluid collections (seroma) may need drainage or revision.", source: "Kestrel consent catalog — body contour risks"),
        ],
        .skinReconstruction: [
            ConsentRiskLine(sentence: "The repair may not take; skin graft or flap loss may require repeat procedures.", source: "Kestrel consent catalog — skin reconstruction risks"),
        ],
        .hand: [
            ConsentRiskLine(sentence: "Stiffness, scar tenderness, and persistent numbness or tingling can occur; recovery of full function is gradual.", source: "Kestrel consent catalog — hand risks"),
        ],
    ]

    /// The risk lines for a class: shared rows plus the class's own
    /// rows, catalog order.
    public static func risks(for careClass: ProcedureCareClass) -> [ConsentRiskLine] {
        sharedRisks + (classRisks[careClass] ?? [])
    }

    /// The alternatives block, shared by every class: honest options
    /// ending in the surgeon conversation.
    public static let alternatives = [
        "Do nothing and keep the current state.",
        "Ask the surgeon about non-surgical options for this problem.",
        "Talk through the expected benefits and limits again before deciding.",
    ]

    /// The goal sentence for a procedure, stated by name.
    public static func goalSentence(procedureName: String) -> String {
        "This document records the discussion and agreement for: \(procedureName)."
    }
}

/// The consent draft for one procedure: assembled sentences with a
/// provenance marker per block, a DRAFT banner until the surgeon
/// signs the packet, and a deterministic byte-for-byte rendering.
public struct ConsentDraft: Codable, Sendable, Equatable {
    public let procedureID: String
    public let procedureName: String
    public let careClass: ProcedureCareClass
    public let goal: String
    public let riskLines: [ConsentRiskLine]
    /// Present exactly when the care class is aesthetic.
    public let aestheticExpectation: String?
    public let alternatives: [String]
    /// True until the packet is signed; the banner rides the render.
    public let isDraft: Bool
    public let provenanceMarkers: [PacketProvenanceMarker]
    /// The accepted polish proposal, verbatim — set ONLY by an
    /// explicitly applied suggestion (`.modelAssisted` provenance),
    /// and then the render is exactly these bytes.
    public let polishedText: String?

    public init(procedureID: String, procedureName: String, careClass: ProcedureCareClass,
                goal: String, riskLines: [ConsentRiskLine], aestheticExpectation: String?,
                alternatives: [String], isDraft: Bool, provenanceMarkers: [PacketProvenanceMarker],
                polishedText: String? = nil) {
        self.procedureID = procedureID
        self.procedureName = procedureName
        self.careClass = careClass
        self.goal = goal
        self.riskLines = riskLines
        self.aestheticExpectation = aestheticExpectation
        self.alternatives = alternatives
        self.isDraft = isDraft
        self.provenanceMarkers = provenanceMarkers
        self.polishedText = polishedText
    }

    /// The signed shape: the same draft with the draft state off —
    /// the packet's signature block speaks instead of the banner.
    public func asSigned() -> ConsentDraft {
        ConsentDraft(procedureID: procedureID, procedureName: procedureName, careClass: careClass,
                     goal: goal, riskLines: riskLines, aestheticExpectation: aestheticExpectation,
                     alternatives: alternatives, isDraft: false,
                     provenanceMarkers: provenanceMarkers, polishedText: polishedText)
    }

    /// The polished shape: an explicitly applied suggestion's bytes
    /// plus its `.modelAssisted` marker.
    public func withPolishedText(_ text: String, marker: PacketProvenanceMarker) -> ConsentDraft {
        ConsentDraft(procedureID: procedureID, procedureName: procedureName, careClass: careClass,
                     goal: goal, riskLines: riskLines, aestheticExpectation: aestheticExpectation,
                     alternatives: alternatives, isDraft: isDraft,
                     provenanceMarkers: provenanceMarkers + [marker], polishedText: text)
    }
}

/// THE CONSENT TEMPLATE ENGINE. One pure function: catalog rows in,
/// fixed template out. It reads no clock, no model, no patient
/// record — and it invents nothing: every sentence in its render
/// exists verbatim in the catalog above.
public enum ConsentDocumentComposer {

    public static let draftBanner =
        "DRAFT — FOR SURGEON REVIEW AND SIGNATURE. Not valid until signed."

    /// Compose the consent draft for a procedure. Pure assembly of
    /// catalog data; deterministic byte-for-byte.
    public static func compose(procedure: SurgicalProcedure,
                               careClass: ProcedureCareClass) -> ConsentDraft {
        ConsentDraft(
            procedureID: procedure.id,
            procedureName: procedure.name,
            careClass: careClass,
            goal: ConsentRiskCatalog.goalSentence(procedureName: procedure.name),
            riskLines: ConsentRiskCatalog.risks(for: careClass),
            aestheticExpectation: careClass.isAesthetic
                ? ConsentExpectationConstants.aestheticExpectation : nil,
            alternatives: ConsentRiskCatalog.alternatives,
            isDraft: true,
            provenanceMarkers: [
                PacketProvenanceMarker(block: "goal", origin: .libraryTemplate),
                PacketProvenanceMarker(block: "risks", origin: .libraryTemplate),
                PacketProvenanceMarker(block: "aestheticExpectation", origin: .libraryTemplate),
                PacketProvenanceMarker(block: "alternatives", origin: .libraryTemplate),
            ])
    }

    /// The deterministic rendering: same draft, same bytes, always.
    /// An applied polish's bytes render verbatim (with their
    /// `.modelAssisted` marker visible); the draft banner shows only
    /// while the packet is unsigned.
    public static func rendered(_ draft: ConsentDraft) -> String {
        let originList = draft.provenanceMarkers.map(\.origin.rawValue).joined(separator: ", ")
        if let polishedText = draft.polishedText {
            return polishedText + "\nProvenance: " + originList
        }
        var lines: [String] = [
            "CONSENT TO SURGERY — \(draft.procedureName)",
        ]
        if draft.isDraft {
            lines.append(draftBanner)
        }
        lines.append("")
        lines.append(draft.goal)
        lines.append("")
        lines.append("Risks we discussed:")
        for line in draft.riskLines {
            lines.append("- \(line.sentence)")
        }
        if let expectation = draft.aestheticExpectation {
            lines.append("")
            lines.append("Expectations:")
            lines.append("- \(expectation)")
        }
        lines.append("")
        lines.append("Alternatives:")
        for alternative in draft.alternatives {
            lines.append("- \(alternative)")
        }
        lines.append("")
        lines.append("Provenance: \(originList)")
        if draft.isDraft {
            lines.append("Surgeon signature: ______________  Date: ____________")
        }
        return lines.joined(separator: "\n")
    }
}

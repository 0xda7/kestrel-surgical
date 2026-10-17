// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

// PS-5 — THE PRE-OP PACKET. One command assembles the three
// documents a case needs before surgery: pre-op orders (procedure-
// typed checklist data with sources, practice-editable), the consent
// draft (the consent template engine's output — per-class risk
// language plus the aesthetic-expectation sentence for aesthetic
// classes), and the patient instruction sheet IN THE PATIENT'S
// LANGUAGE (the existing comms machinery, reused).
//
// Doctrine, made literal:
// - DETERMINISTIC TEMPLATES ONLY. Assembly reads the practice
//   library and procedure data — no model call exists in this path,
//   and none is required. The optional polish pass is a provider-
//   injected SUGGESTION seam: a nil provider changes nothing, and
//   only the caller's explicit application stamps `.modelAssisted`
//   provenance (the augmentation discipline — suggestion-only,
//   acceptance-only marking). ADR-003: this file has no network
//   construct; a live polish provider rides the loopback client in
//   the app layer, never here.
// - DRAFTS UNTIL SIGNED. Every document carries a draft banner and
//   provenance markers until the surgeon signs; an unsigned packet
//   REFUSES export by name.
// - ZERO UNAUDITED WRITES. Assembly, signature, and export each
//   prepare one content-free audit entry (labels and counts only)
//   for the app to commit after the fact lands — write-then-commit.

import Foundation

// MARK: - Provenance

/// Where a packet block's bytes came from. `.modelAssisted` appears
/// ONLY through an explicitly applied polish suggestion — the same
/// discipline the note's field provenance follows.
public enum PacketProvenance: String, Codable, Sendable, Equatable {
    case libraryTemplate
    case practiceData
    case commsData
    case modelAssisted
}

/// One block's provenance marker.
public struct PacketProvenanceMarker: Codable, Sendable, Equatable {
    public let block: String
    public let origin: PacketProvenance

    public init(block: String, origin: PacketProvenance) {
        self.block = block
        self.origin = origin
    }
}

// MARK: - Pre-op orders (procedure-typed checklist data)

/// What kind of pre-op item a checklist row is.
public enum PreOpOrdersKind: String, Codable, Sendable, Equatable, CaseIterable {
    case lab
    case imaging
    case clearance
}

/// One checklist row: the item, its kind, and the source label the
/// practice reads — defaults carry their origin honestly and the
/// practice may edit every row.
public struct PreOpOrdersItem: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let kind: PreOpOrdersKind
    public let label: String
    public let source: String

    public init(id: String, kind: PreOpOrdersKind, label: String, source: String) {
        self.id = id
        self.kind = kind
        self.label = label
        self.source = source
    }
}

/// The pre-op orders draft for one procedure: the class's default
/// panel plus any practice edits, every row carrying a source.
public struct PreOpOrdersDocument: Codable, Sendable, Equatable {
    public let procedureID: String
    public let careClass: ProcedureCareClass
    public let items: [PreOpOrdersItem]
    public let isDraft: Bool
    public let provenanceMarkers: [PacketProvenanceMarker]
    /// The accepted polish proposal, verbatim — set ONLY by an
    /// explicitly applied suggestion (`.modelAssisted` provenance).
    public let polishedText: String?

    public init(procedureID: String, careClass: ProcedureCareClass,
                items: [PreOpOrdersItem], isDraft: Bool,
                provenanceMarkers: [PacketProvenanceMarker],
                polishedText: String? = nil) {
        self.procedureID = procedureID
        self.careClass = careClass
        self.items = items
        self.isDraft = isDraft
        self.provenanceMarkers = provenanceMarkers
        self.polishedText = polishedText
    }

    /// The practice's edit of the default panel: rows added and
    /// removed by id, provenance stamped `.practiceData`. The
    /// defaults themselves never change — the edit is the practice's
    /// own layer, visible as such.
    public func withPracticeEdits(added: [PreOpOrdersItem], removedIDs: [String]) -> PreOpOrdersDocument {
        let removed = Set(removedIDs)
        let kept = items.filter { !removed.contains($0.id) }
        let markers = provenanceMarkers + added.map {
            PacketProvenanceMarker(block: "orders:\($0.id)", origin: .practiceData)
        }
        return PreOpOrdersDocument(
            procedureID: procedureID, careClass: careClass,
            items: kept + added, isDraft: isDraft,
            provenanceMarkers: markers, polishedText: polishedText)
    }

    /// The signed shape: the draft state off.
    public func asSigned() -> PreOpOrdersDocument {
        PreOpOrdersDocument(procedureID: procedureID, careClass: careClass, items: items,
                            isDraft: false, provenanceMarkers: provenanceMarkers,
                            polishedText: polishedText)
    }

    /// The polished shape: an explicitly applied suggestion's bytes
    /// plus its `.modelAssisted` marker.
    public func withPolishedText(_ text: String, marker: PacketProvenanceMarker) -> PreOpOrdersDocument {
        PreOpOrdersDocument(procedureID: procedureID, careClass: careClass, items: items,
                            isDraft: isDraft, provenanceMarkers: provenanceMarkers + [marker],
                            polishedText: text)
    }
}

/// The default pre-op panel per care class: data with sources. The
/// source label names each row's origin; the practice edits on top,
/// never in place.
public enum PreOpOrdersCatalog {
    private static let sharedItems = [
        PreOpOrdersItem(id: "cbc", kind: .lab,
                        label: "CBC (complete blood count) within 30 days of surgery.",
                        source: "Kestrel default panel — practice editable"),
        PreOpOrdersItem(id: "clearance", kind: .clearance,
                        label: "Medical clearance from the primary physician when age, history, or anesthesia plan indicates.",
                        source: "Kestrel default panel — practice editable"),
    ]

    private static let classItems: [ProcedureCareClass: [PreOpOrdersItem]] = [
        .breastAesthetic: [
            PreOpOrdersItem(id: "breast-imaging", kind: .imaging,
                            label: "Breast imaging (mammogram or ultrasound) current within guidelines before breast surgery.",
                            source: "Kestrel default panel — breast class"),
        ],
        .breastReconstruction: [
            PreOpOrdersItem(id: "breast-imaging", kind: .imaging,
                            label: "Breast imaging current within guidelines before reconstruction.",
                            source: "Kestrel default panel — reconstruction class"),
            PreOpOrdersItem(id: "type-screen", kind: .lab,
                            label: "Type and screen within 30 days for flap reconstruction.",
                            source: "Kestrel default panel — reconstruction class"),
        ],
        .nasalAesthetic: [],
        .facialAesthetic: [],
        .bodyContour: [
            PreOpOrdersItem(id: "hgb", kind: .lab,
                            label: "Hemoglobin within 30 days for contour procedures with anticipated fluid shifts.",
                            source: "Kestrel default panel — body contour class"),
        ],
        .skinReconstruction: [
            PreOpOrdersItem(id: "antibiotic-plan", kind: .clearance,
                            label: "Confirm antibiotic plan for the reconstructed site with the operating surgeon.",
                            source: "Kestrel default panel — skin reconstruction class"),
        ],
        .hand: [
            PreOpOrdersItem(id: "xray", kind: .imaging,
                            label: "Hand imaging current for the operative side when fracture or hardware is in play.",
                            source: "Kestrel default panel — hand class"),
        ],
    ]

    /// The default panel for a class: shared rows plus the class's
    /// own rows, catalog order.
    public static func items(for careClass: ProcedureCareClass) -> [PreOpOrdersItem] {
        sharedItems + (classItems[careClass] ?? [])
    }
}

// MARK: - Signature + export

/// The surgeon's signature on a packet: who (roster id and name) and
/// when (caller-supplied instant). Signing flips the packet's draft
/// state and its export refusal.
public struct PacketSignature: Codable, Sendable, Equatable {
    public let surgeonID: String
    public let surgeonName: String
    public let signedAt: Date

    public init(surgeonID: String, surgeonName: String, signedAt: Date) {
        self.surgeonID = surgeonID
        self.surgeonName = surgeonName
        self.signedAt = signedAt
    }
}

/// The named refusal an unsigned packet answers export with — the
/// sentence the sheet shows verbatim.
public enum PreOpPacketExportRefusal: Error, Equatable, CustomStringConvertible, Sendable {
    case unsignedPacket(procedureName: String)

    public var description: String {
        switch self {
        case .unsignedPacket(let name):
            return "The pre-op packet for '\(name)' is UNSIGNED — a draft packet never leaves the app. The surgeon reviews, edits, and signs the packet before export; nothing was written."
        }
    }
}

// MARK: - The packet

/// The assembled pre-op packet: three draft documents plus provenance
/// markers throughout. Value semantics: signing and polish return
/// copies; nothing mutates in place.
public struct PreOpPacket: Sendable, Equatable {
    public let procedure: SurgicalProcedure
    public let profile: PracticeProfile
    public let rosterSurgeon: SurgeonEntry
    public let patientLanguage: CommsLanguage
    public let orders: PreOpOrdersDocument
    public let consent: ConsentDraft
    public let instructions: InstructionSheet
    /// An explicitly applied polish's bytes for the instruction
    /// sheet (`.modelAssisted` provenance), or nil.
    public let polishedInstructions: String?
    /// Caller-supplied (the app passes now; checks pass fixed
    /// instants) — the no-clock-in-the-core doctrine.
    public let assembledAt: Date
    public let signature: PacketSignature?

    public init(procedure: SurgicalProcedure, profile: PracticeProfile,
                rosterSurgeon: SurgeonEntry, patientLanguage: CommsLanguage,
                orders: PreOpOrdersDocument, consent: ConsentDraft,
                instructions: InstructionSheet, assembledAt: Date,
                signature: PacketSignature? = nil, polishedInstructions: String? = nil) {
        self.procedure = procedure
        self.profile = profile
        self.rosterSurgeon = rosterSurgeon
        self.patientLanguage = patientLanguage
        self.orders = orders
        self.consent = consent
        self.instructions = instructions
        self.assembledAt = assembledAt
        self.signature = signature
        self.polishedInstructions = polishedInstructions
    }

    public var isSigned: Bool { signature != nil }

    /// Assemble a packet from the practice library and procedure data
    /// ONLY — deterministic templates, no model call. Refuses by name
    /// when the procedure carries no care class or no authored
    /// patient comms.
    public static func assemble(procedure: SurgicalProcedure,
                                profile: PracticeProfile,
                                rosterSurgeon: SurgeonEntry,
                                patientLanguage: CommsLanguage,
                                assembledAt: Date) -> Result<PreOpPacket, String> {
        switch ProcedureCareMapping.careClass(procedureID: procedure.id) {
        case .failure(let refusal):
            return .failure(refusal)
        case .success(let careClass):
            switch PatientComms.instructionSheet(procedureID: procedure.id, language: patientLanguage) {
            case .failure(let refusal):
                return .failure(refusal)
            case .success(let sheet):
                return .success(PreOpPacket(
                    procedure: procedure,
                    profile: profile,
                    rosterSurgeon: rosterSurgeon,
                    patientLanguage: patientLanguage,
                    orders: PreOpOrdersDocument(
                        procedureID: procedure.id,
                        careClass: careClass,
                        items: PreOpOrdersCatalog.items(for: careClass),
                        isDraft: true,
                        provenanceMarkers: [
                            PacketProvenanceMarker(block: "orders", origin: .libraryTemplate),
                        ]),
                    consent: ConsentDocumentComposer.compose(procedure: procedure, careClass: careClass),
                    instructions: sheet,
                    assembledAt: assembledAt))
            }
        }
    }

    /// Sign the packet as the rostered surgeon. Only a roster entry
    /// with the surgeon role signs; the refusal names the role.
    /// Signing flips every document's draft state off.
    public func signing(as surgeon: SurgeonEntry, at date: Date) -> Result<PreOpPacket, String> {
        guard surgeon.role == .surgeon else {
            return .failure("'\(surgeon.name)' is recorded on the roster as an admin, not a surgeon — an admin does not sign a pre-op packet. The packet stays a draft; nothing was changed.")
        }
        return .success(PreOpPacket(
            procedure: procedure, profile: profile, rosterSurgeon: surgeon,
            patientLanguage: patientLanguage, orders: orders.asSigned(),
            consent: consent.asSigned(), instructions: instructions,
            assembledAt: assembledAt,
            signature: PacketSignature(surgeonID: surgeon.id, surgeonName: surgeon.name, signedAt: date),
            polishedInstructions: polishedInstructions))
    }

    /// Export the packet as one plain-text document — REFUSED by
    /// name while unsigned.
    public func exportPlainText() -> Result<String, PreOpPacketExportRefusal> {
        guard let signature else {
            return .failure(.unsignedPacket(procedureName: procedure.name))
        }
        var lines: [String] = [
            "PRE-OP PACKET — \(procedure.name)",
            "Practice: \(profile.name) — \(profile.contact)",
            "Patient instruction language: \(patientLanguage.rawValue.uppercased())",
            "Signed by: \(signature.surgeonName) at \(ISO8601DateFormatter().string(from: signature.signedAt))",
            "",
            "=== PRE-OP ORDERS ===",
        ]
        if let polished = orders.polishedText {
            lines.append(polished)
        } else {
            for item in orders.items {
                lines.append("- [\(item.kind.rawValue)] \(item.label) (source: \(item.source))")
            }
        }
        lines.append("")
        lines.append("=== CONSENT ===")
        lines.append(ConsentDocumentComposer.rendered(consent))
        lines.append("")
        lines.append("=== PATIENT INSTRUCTION SHEET (\(instructions.language.rawValue.uppercased())) ===")
        lines.append(polishedInstructions ?? InstructionsRenderer.plainText(instructions))
        return .success(lines.joined(separator: "\n"))
    }

    /// Content-free audit entry for assembly: stable procedure id,
    /// document count, and language — labels and counts only.
    public func auditEntryAssembled(previousHash: String, timestamp: Date) -> AuditEntry {
        let detail = "procedure=\(procedure.id);documents=3;language=\(patientLanguage.rawValue)"
        return AuditEntry(kind: .packetAssembled, timestamp: timestamp, detail: detail,
                          previousHash: previousHash,
                          entryHash: AuditLog.hash(kind: .packetAssembled, timestamp: timestamp,
                                                   detail: detail, previousHash: previousHash))
    }

    /// Content-free audit entry for signature: stable procedure id
    /// and the roster entry's id — never a name.
    public func auditEntrySigned(previousHash: String, timestamp: Date) -> AuditEntry {
        let detail = signature.map { "procedure=\(procedure.id);surgeonID=\($0.surgeonID)" }
            ?? "procedure=\(procedure.id);surgeonID=none"
        return AuditEntry(kind: .packetSigned, timestamp: timestamp, detail: detail,
                          previousHash: previousHash,
                          entryHash: AuditLog.hash(kind: .packetSigned, timestamp: timestamp,
                                                   detail: detail, previousHash: previousHash))
    }

    /// Content-free audit entry for export (commit after the bytes
    /// land): rides the product's export kind with the artifact
    /// label — labels and counts only.
    public func auditEntryExported(previousHash: String, timestamp: Date) -> AuditEntry {
        let detail = "artifact=preOpPacket;procedure=\(procedure.id);documents=3;language=\(patientLanguage.rawValue)"
        return AuditEntry(kind: .exportPerformed, timestamp: timestamp, detail: detail,
                          previousHash: previousHash,
                          entryHash: AuditLog.hash(kind: .exportPerformed, timestamp: timestamp,
                                                   detail: detail, previousHash: previousHash))
    }
}

// MARK: - The optional model-assist polish seam

/// One document of the packet — what a polish suggestion addresses.
public enum PacketDocumentID: String, Codable, Sendable, Equatable, CaseIterable {
    case orders
    case consent
    case instructions
}

/// A polish SUGGESTION: the document, its current text, and a
/// proposed rewrite. Nothing anywhere applies it but the caller's
/// explicit `applying` — the augmentation discipline, packet edition.
public struct PacketPolishSuggestion: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let document: PacketDocumentID
    public let currentValue: String
    public let proposedValue: String
    public let rationale: String

    public init(document: PacketDocumentID, currentValue: String,
                proposedValue: String, rationale: String) {
        self.id = document.rawValue
        self.document = document
        self.currentValue = currentValue
        self.proposedValue = proposedValue
        self.rationale = rationale
    }
}

/// The optional polish pass. NEVER REQUIRED: a nil polish provider
/// yields zero suggestions and the packet stands byte-identical. A
/// live provider rides the app layer's consent-gated loopback client
/// (ADR-003); this seam is transport-free on purpose.
public enum PacketPolishPass {

    /// Suggestions for the packet's documents through the injected
    /// polish provider — data only, applied by no one but the caller.
    public static func suggestions(for packet: PreOpPacket,
                                   polish: ((String, String) -> String)?) -> [PacketPolishSuggestion] {
        guard let polish else { return [] }
        return PacketDocumentID.allCases.compactMap { document in
            let current = packet.plainText(of: document)
            let proposed = polish(current, document.rawValue)
            guard proposed != current else { return nil }
            return PacketPolishSuggestion(
                document: document, currentValue: current, proposedValue: proposed,
                rationale: "Optional model-assist polish — offered for surgeon review; never required, applied only by explicit acceptance.")
        }
    }

    /// Apply one suggestion: returns the packet with the document's
    /// text replaced and `.modelAssisted` provenance stamped on that
    /// document — the marker appears nowhere else.
    public static func applying(_ suggestion: PacketPolishSuggestion,
                                to packet: PreOpPacket) -> PreOpPacket {
        let marker = PacketProvenanceMarker(block: suggestion.document.rawValue, origin: .modelAssisted)
        return PreOpPacket(
            procedure: packet.procedure, profile: packet.profile,
            rosterSurgeon: packet.rosterSurgeon, patientLanguage: packet.patientLanguage,
            orders: suggestion.document == .orders
                ? packet.orders.withPolishedText(suggestion.proposedValue, marker: marker) : packet.orders,
            consent: suggestion.document == .consent
                ? packet.consent.withPolishedText(suggestion.proposedValue, marker: marker) : packet.consent,
            instructions: packet.instructions,
            assembledAt: packet.assembledAt, signature: packet.signature,
            polishedInstructions: suggestion.document == .instructions
                ? suggestion.proposedValue : packet.polishedInstructions)
    }
}

extension PreOpPacket {
    /// One document's current plain text — what a suggestion quotes.
    public func plainText(of document: PacketDocumentID) -> String {
        switch document {
        case .orders:
            if let polished = orders.polishedText { return polished }
            return "PRE-OP ORDERS\n" + orders.items.map {
                "- [\($0.kind.rawValue)] \($0.label) (source: \($0.source))"
            }.joined(separator: "\n")
        case .consent:
            return ConsentDocumentComposer.rendered(consent)
        case .instructions:
            return polishedInstructions ?? InstructionsRenderer.plainText(instructions)
        }
    }
}

/// Renders an InstructionSheet as plain text (the packet's embedded
/// patient sheet) — sections in sheet order, one line per row.
public enum InstructionsRenderer {
    public static func plainText(_ sheet: InstructionSheet) -> String {
        var lines = [
            sheet.procedureName,
            "",
            "Before surgery:",
        ]
        lines.append(contentsOf: sheet.preOp.map { "- \($0)" })
        lines.append("")
        lines.append("After surgery:")
        lines.append(contentsOf: sheet.postOp.map { "- \($0)" })
        lines.append("")
        lines.append("Call the office right away if:")
        lines.append(contentsOf: sheet.warningSigns.map { "- \($0)" })
        lines.append("")
        lines.append(sheet.overrideNotice)
        return lines.joined(separator: "\n")
    }
}

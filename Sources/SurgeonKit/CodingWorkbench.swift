// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

// Mission 3.2 — the coding workbench CORE. The workbench is the coding
// step's SURFACE; this file is the deterministic logic behind it, in
// SurgeonKit so the check gate owns every rule. What lives here and
// what does not:
//
// - OWNS: catalog search (favorites first, stable order), the favorites
//   store (catalog identifiers only — no PHI ever), the named-warning
//   DERIVATION (labels + byte-slices of the core's own sentences), the
//   claim-bundle document bytes, and the claim-export audit entry.
// - RENDERS, never re-derives: every modifier sentence shown is a
//   verbatim slice of CPTAssist's own rationale; every refusal is the
//   engine's own string. There is no second rule engine here — the
//   matcher locates the core's sentence by the modifier it names, it
//   never decides what a modifier should be.
// - COORDINATES with SafetyInterlocks (mission 3.3): the claim export
//   refuses while the interlock derivation carries a live confirmation
//   refusal, surfacing THAT sentence — the workbench adds no rule text
//   of its own.

// MARK: - Search

/// One catalog row the workbench search surfaces. `cptCode == nil` is
/// the library's own refusal (component- or variant-coded) and renders
/// as the core's no-code sentence, never a plausible fake code.
public struct CodingSearchResult: Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let cptCode: String?
    public let laterality: LateralityKind
    /// The core's own refusal sentence for a component-coded row (nil
    /// when the row carries a CPT code). Byte-exact from CPTAssist.
    public let noCodeRefusal: String?
    public let isFavorite: Bool
}

/// Deterministic search over the derivation's catalog: built-ins plus
/// the practice's active customs, one list — mission 3.1's no-parallel-
/// path rule. The library carries CPT codes only (no ICD data exists in
/// the catalog); search covers the codes the catalog actually owns and
/// never invents a diagnosis-code mapping beside them.
public enum CodingWorkbench {
    /// Containment match over name, synonyms, and CPT code
    /// (case- and diacritic-insensitive, canonical folding — no locale
    /// input, so results reproduce on every machine). Favorites first,
    /// then stable catalog order; an empty query lists the whole
    /// catalog the same way. No PHI: the index is the catalog itself.
    public static func search(query: String,
                              favorites: Set<String>,
                              catalog: ProcedureCatalog = .standard) -> [CodingSearchResult] {
        let needle = folded(query.trimmingCharacters(in: .whitespacesAndNewlines))
        // (favoriteRank, catalogIndex) — favorites first, ties keep the
        // searched catalog's order. The index rides the enumerated row
        // itself because sorted(by:) is not documented stable; determinism
        // cannot depend on it.
        return catalog.available.enumerated()
            .compactMap { index, procedure -> (CodingSearchResult, Int, Int)? in
                if !needle.isEmpty {
                    let hayName = folded(procedure.name)
                    let haySynonyms = procedure.synonyms.map(folded)
                    let hayCode = procedure.cptCode.map(folded) ?? ""
                    guard hayName.contains(needle)
                        || haySynonyms.contains(where: { $0.contains(needle) })
                        || hayCode.contains(needle) else { return nil }
                }
                let favorite = favorites.contains(procedure.id)
                return (row(for: procedure, favorite: favorite),
                        favorite ? 0 : 1, index)
            }
            .sorted { lhs, rhs in (lhs.1, lhs.2) < (rhs.1, rhs.2) }
            .map(\.0)
    }

    /// The row for one catalog procedure. The no-code sentence is asked
    /// of the core itself — CPTAssist's own refusal, so it can never
    /// drift from what the coding pass would refuse with here.
    private static func row(for procedure: SurgicalProcedure, favorite: Bool) -> CodingSearchResult {
        let noCodeSentence: String? = procedure.cptCode == nil
            ? CPTAssist.suggest([CPTInput(procedure: procedure, laterality: nil)]).refusals.first
            : nil
        return CodingSearchResult(
            id: procedure.id,
            name: procedure.name,
            cptCode: procedure.cptCode,
            laterality: procedure.laterality,
            noCodeRefusal: noCodeSentence,
            isFavorite: favorite)
    }

    /// Canonical case/diacritic fold — locale-independent on purpose.
    private static func folded(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}

// MARK: - Favorites

/// The one persistence key the coding favorites own — pinned here the
/// way OnboardingKeys pins its two, so a key string never lives in two
/// places. The stored value is catalog identifiers ONLY: procedure ids,
/// never case data, never patient data. The local Mac is the only
/// storage (local-first; nothing leaves the machine).
public enum CodingFavoritesKeys {
    public static let favorites = "com.northlatch.kestrel-surgical.coding-favorites"
}

/// Deterministic favorites store over an injected UserDefaults instance
/// (the app passes .standard; checks pass a test suite) — the
/// FirstLaunchStore pattern. Stored verbatim: whatever the defaults
/// hold reads back as-is; `toggle` adds/removes exactly the identifier
/// it is given and writes back a sorted array, so the persisted bytes
/// are stable no matter the toggle order.
public enum CodingFavoritesStore {
    /// The stored identifiers, verbatim.
    public static func favorites(defaults: UserDefaults) -> Set<String> {
        Set(defaults.stringArray(forKey: CodingFavoritesKeys.favorites) ?? [])
    }

    /// Toggle one catalog identifier. Returns the state after the
    /// toggle (true = now a favorite) and persists immediately.
    public static func toggle(_ identifier: String, defaults: UserDefaults) -> Bool {
        var current = favorites(defaults: defaults)
        if current.contains(identifier) {
            current.remove(identifier)
        } else {
            current.insert(identifier)
        }
        defaults.set(current.sorted(), forKey: CodingFavoritesKeys.favorites)
        return current.contains(identifier)
    }
}

// MARK: - Named warnings (the visible logic)

/// A named warning at the coding step. The `sentence` is ALWAYS a
/// byte-slice of the deterministic core's own output — the label names
/// what the core derived; it never re-derives it.
public struct CodingWarning: Sendable, Equatable {
    public enum Kind: String, Sendable, Equatable, CaseIterable {
        /// The core documented a bilateral procedure (modifier 50).
        case bilateral
        /// The core documented a second distinct procedure in one
        /// session (modifier 59) — the bundling rule, visible.
        case bundling
        /// A laterality-required procedure with no documented side —
        /// the core's pinned refusal sentence.
        case lateralityRequiredRefusal
        /// A component-/variant-coded procedure — the core's pinned
        /// refusal sentence, never a plausible code.
        case componentCodedRefusal
        /// Any other refusal the core surfaces. Rendered verbatim,
        /// never dropped, never re-classified by guessing.
        case engineRefusal
    }

    public let kind: Kind
    public let sentence: String
}

/// Derive the named warnings from the core's own suggestions and
/// refusals — the exit demo's "warnings fire" is exactly this function
/// over the live coding outcome. Each suggestion's rationale is the
/// core's own sentence list (joined "; "); the bits that name modifier
/// 50 and modifier 59 ARE the bilateral and bundling warnings, sliced
/// verbatim. Refusals map to their pinned kinds by the sentence the
/// core produced; anything unrecognized still surfaces as
/// `.engineRefusal` — a warning is never silently dropped, and one is
/// never invented where the core wrote nothing.
public enum CodingWorkbenchWarnings {
    public static func warnings(suggestions: [CPTSuggestion],
                                refusals: [String]) -> [CodingWarning] {
        var warnings: [CodingWarning] = []
        for suggestion in suggestions {
            for bit in suggestion.rationale.components(separatedBy: "; ") {
                if bit.contains("modifier 50") {
                    warnings.append(CodingWarning(kind: .bilateral, sentence: bit))
                }
                if bit.contains("modifier 59") {
                    warnings.append(CodingWarning(kind: .bundling, sentence: bit))
                }
            }
        }
        for refusal in refusals {
            if refusal.contains("laterality is required but not documented") {
                warnings.append(CodingWarning(kind: .lateralityRequiredRefusal, sentence: refusal))
            } else if refusal.contains("component- or variant-coded") {
                warnings.append(CodingWarning(kind: .componentCodedRefusal, sentence: refusal))
            } else {
                warnings.append(CodingWarning(kind: .engineRefusal, sentence: refusal))
            }
        }
        return warnings
    }
}

// MARK: - Claim bundle

/// The claim-ready export: one deterministic .txt of the codes the
/// surgeon approved — codes, modifiers, and the core's rationale lines.
/// Nothing else: no patient data, no note prose. The document bytes are
/// a pure function of (approved codes, procedure, instant), so the same
/// approval always exports to the same bundle.
public enum ClaimBundleComposer {
    /// The bundle document. `instant` is caller-supplied (the audit
    /// timestamp doctrine: operational time lives in the side channel,
    /// never in engine output — checks pass a fixed instant).
    public static func compose(approvedCodes: [CPTSuggestion],
                               procedureID: String?,
                               at instant: Date) -> String {
        var lines = [
            "Kestrel Surgical — claim bundle",
            "generated: \(Self.iso.string(from: instant))",
            "codes:",
        ]
        if approvedCodes.isEmpty {
            lines.append("none — no codes approved")
        } else {
            for code in approvedCodes {
                lines.append("\(code.rendered) — \(code.rationale)")
            }
        }
        lines.append("total: \(approvedCodes.count) approved code\(approvedCodes.count == 1 ? "" : "s")")
        return lines.joined(separator: "\n") + "\n"
    }

    /// Build — WITHOUT appending — the single `claimBundleExported`
    /// entry a claim export will commit to the store. The same
    /// write-then-commit contract as `ScribeEngine.exportAuditEntry`:
    /// the app prepares, writes the file, and commits only after the
    /// write succeeded. Detail is counts and labels only — codes count
    /// plus the stable procedure id, never patient data.
    public static func auditEntry(approvedCodes: [CPTSuggestion],
                                  procedureID: String?,
                                  previousHash: String,
                                  timestamp: Date) -> AuditEntry {
        let detail = "codes=\(approvedCodes.count);procedure=\(procedureID ?? "none")"
        return AuditEntry(
            kind: .claimBundleExported,
            timestamp: timestamp,
            detail: detail,
            previousHash: previousHash,
            entryHash: AuditLog.hash(kind: .claimBundleExported, timestamp: timestamp,
                                     detail: detail, previousHash: previousHash))
    }

    /// The export gate's coordination with SafetyInterlocks (3.3): a
    /// claim export refuses while the coding step's interlock
    /// derivation carries a live confirmation refusal — bilateral
    /// implied but unconfirmed, or the wrong-side stop. The sentence
    /// returned is SafetyInterlocks' own, verbatim; this function adds
    /// no rule text of its own. A clean preview (nil) exports.
    public static func exportBlocker(interlockPreview: SigningPreview?) -> String? {
        interlockPreview?.confirmationRefusal
    }

    /// ISO-8601 UTC, second precision — the log's canonical form.
    private static let iso = ISO8601DateFormatter()
}

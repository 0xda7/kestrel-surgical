// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

/// One procedure entering the coding pass: the library procedure plus the
/// documented laterality (nil when not documented).
struct CPTInput: Sendable {
    let procedure: SurgicalProcedure
    let laterality: String?
}

/// One coding suggestion: the CPT code, applied modifiers, and the
/// deterministic rationale the reviewing coder reads before approving.
/// Advisory by design — the surgeon or coder approves every code; the
/// product never bills and never transmits.
public struct CPTSuggestion: Sendable, Equatable, Codable {
    public let code: String
    public let modifiers: [String]
    public let rationale: String

    /// Rendered form for the review UI and the audit log: `19325-50`.
    public var rendered: String { code + modifiers.map { "-" + $0 }.joined() }
}

/// Deterministic CPT suggestion engine over the procedure library.
///
/// The engine extends the product's refusal doctrine into coding: a
/// component- or variant-coded procedure (the library deliberately carries
/// no single CPT for it) is REFUSED with a reason instead of decorated with
/// a plausible wrong code — the documented failure mode of generic coders
/// and LLM coding assistants. A laterality-required procedure without a
/// documented side refuses the same way the note builder does, because a
/// coded wrong side is the same wrong-site hazard one layer downstream.
/// Modifiers are derived only from facts the note already carries:
/// bilateral → 50, single side → RT/LT, second-and-later distinct
/// procedures in one session → 59.
enum CPTAssist {
    static func suggest(_ inputs: [CPTInput]) -> (suggestions: [CPTSuggestion],
                                                  refusals: [String]) {
        var suggestions: [CPTSuggestion] = []
        var refusals: [String] = []
        var codedSoFar = 0
        for input in inputs {
            guard let code = input.procedure.cptCode else {
                refusals.append(
                    "\(input.procedure.name): component- or variant-coded — a human coder assigns the code set; no suggestion invented.")
                continue
            }
            let side = normalizedSide(input.laterality)
            if input.procedure.laterality == .required && side == nil {
                refusals.append(
                    "\(input.procedure.name): laterality is required but not documented — refusing rather than guessing the side.")
                continue
            }
            var modifiers: [String] = []
            var rationaleBits: [String] = []
            switch side {
            case "bilateral":
                modifiers.append("50")
                rationaleBits.append("bilateral procedure → modifier 50")
            case "left":
                modifiers.append("LT")
                rationaleBits.append("left side documented → modifier LT")
            case "right":
                modifiers.append("RT")
                rationaleBits.append("right side documented → modifier RT")
            default:
                rationaleBits.append("no laterality modifier applies")
            }
            if input.procedure.laterality == .none {
                rationaleBits.removeAll { $0.contains("laterality modifier") }
            }
            if codedSoFar > 0 {
                modifiers.append("59")
                rationaleBits.append("distinct procedural service in the same session → modifier 59")
            }
            rationaleBits.insert("code \(code) from the procedure library", at: 0)
            suggestions.append(CPTSuggestion(
                code: code, modifiers: modifiers,
                rationale: rationaleBits.joined(separator: "; ") + "."))
            codedSoFar += 1
        }
        return (suggestions, refusals)
    }

    private static func normalizedSide(_ s: String?) -> String? {
        guard let trimmed = s?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else { return nil }
        return ["left", "right", "bilateral"].contains(trimmed) ? trimmed : nil
    }
}

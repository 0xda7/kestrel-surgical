// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

// PS-2 — the discrepancy re-reader: the highest-value safety AI in the
// product, and it is 100% deterministic rules — no model, no network,
// no guessing. It re-reads the SAME case through three independent
// sources (the dictation text, the signed note's device fields, the
// registry rows), extracts device-mention tokens with pinned rules,
// and reports mismatches as named sentences carrying BOTH values and
// BOTH sources. It NEVER auto-corrects: it surfaces, the surgeon
// decides. A model-assist pass may annotate these sentences later; it
// can never replace them.
//
// Refuse, don't guess: a missing source produces the named refusal for
// THAT source — never a silently skipped comparison, never a two-source
// verdict sold as three.

/// The device-mention tokens one source yields under the pinned
/// extraction rules. Everything is derived deterministically from the
/// source text (or the registry rows); identical sources always yield
/// identical tokens.
public struct DeviceMentionTokens: Sendable, Equatable {
    /// Volumes per side, normalized "<value> <unit>" with a lowercase
    /// unit — e.g. "300 cc". Sides are "left" / "right"; volumes with
    /// no side mentioned ride "none".
    public var volumesBySide: [String: [String]]
    /// Which sides the source mentions at all ("left", "right").
    public var sides: Set<String>
    /// Catalog tokens, uppercase-normalized — e.g. "SS-1250".
    public var catalogTokens: Set<String>

    public init(volumesBySide: [String: [String]] = [:],
                sides: Set<String> = [],
                catalogTokens: Set<String> = []) {
        self.volumesBySide = volumesBySide
        self.sides = sides
        self.catalogTokens = catalogTokens
    }
}

/// The deterministic discrepancy re-reader. Pure: no clock, no disk,
/// no randomness — the same three sources always produce the same
/// report, which is exactly what a check can pin and a surgeon can
/// trust.
public enum DiscrepancyReReader {

    /// What the reader says about one three-source comparison.
    public struct Report: Sendable, Equatable {
        /// Mismatch sentences, each naming both values and both
        /// sources, ending in the confirm-which-is-true charge.
        public let sentences: [String]
        /// The named refusal when a source was missing — non-nil means
        /// NO comparison was attempted or reported.
        public let refusal: String?
        /// True when all three sources agreed — the clean sentence
        /// rides `sentences` in that case.
        public let clean: Bool

        public init(sentences: [String], refusal: String?, clean: Bool) {
            self.sentences = sentences
            self.refusal = refusal
            self.clean = clean
        }
    }

    // The three sources, named exactly as the sentences spell them
    // (capitalized at sentence start, lowercase mid-sentence).
    private static let dictationName = "Dictation"
    private static let noteName = "Note"
    private static let registryName = "Registry"

    /// The pinned clean sentence: three-way agreement, said plainly.
    public static let cleanSentence =
        "All three sources agree on device sizes, sides, and catalog identifiers — no discrepancies surfaced."

    /// The pinned refusal sentences, one per missing source. A missing
    /// source refuses the WHOLE read — two sources cannot stand in for
    /// three.
    public static func missingSourceRefusal(_ source: String) -> String {
        "Refused: the \(source.lowercased()) source is missing — the discrepancy re-reader compares all three sources and will not guess from two."
    }

    // MARK: - The read

    /// Compare the three sources. Each parameter is nil (or, for the
    /// registry, empty) when that source is missing — the named
    /// refusal; otherwise the pinned rules extract tokens and every
    /// disagreement becomes a sentence.
    public static func read(dictation: String?,
                            signedNote: String?,
                            registry: [DeviceRecord]?) -> Report {
        guard let dictation, !dictation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return Report(sentences: [], refusal: missingSourceRefusal(dictationName), clean: false)
        }
        guard let signedNote, !signedNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return Report(sentences: [], refusal: missingSourceRefusal(noteName), clean: false)
        }
        guard let registry, !registry.isEmpty else {
            return Report(sentences: [], refusal: missingSourceRefusal(registryName), clean: false)
        }

        let dictationTokens = tokens(fromText: dictation)
        let noteTokens = tokens(fromText: signedNote)
        let registryTokens = tokens(fromRegistry: registry)

        var sentences: [String] = []
        sentences.append(contentsOf: volumeMismatchSentences(
            dictation: dictationTokens, note: noteTokens, registry: registryTokens))
        sentences.append(contentsOf: sideMismatchSentences(
            dictation: dictationTokens, note: noteTokens, registry: registryTokens))
        sentences.append(contentsOf: catalogMismatchSentences(
            dictation: dictationTokens, note: noteTokens, registry: registryTokens))
        return Report(sentences: sentences, refusal: nil, clean: sentences.isEmpty)
    }

    // MARK: - Extraction rules (deterministic, pinned by checks)

    /// Volumes: a 1–4 digit number with one optional decimal place —
    /// the interlock gate's plausible implant range tops out at 2000
    /// cc (SafetyInterlocks.plausibleImplantVolumeCC), so four digits
    /// covers every legal value — followed by cc or mL,
    /// case-insensitive, any spacing. Unit normalized lowercase, a
    /// trailing ".0" dropped ("300.0" is "300").
    private static let volumePattern = try! NSRegularExpression(
        pattern: #"(?i)\b(\d{1,4}(?:\.\d)?)\s*(cc|ml)\b"#)

    /// The plausible implant-volume floor, sourced from the interlock
    /// gate's own pinned range (SafetyInterlocks
    /// .plausibleImplantVolumeCC = 50…2000 cc): smaller cc/mL mentions
    /// (an EBL of "5 mL", irrigation volumes) are not implant sizes,
    /// and treating them as such would report phantom device
    /// discrepancies on every case that documents blood loss.
    private static let minimumImplantVolumeCC = 50

    /// Sides: the whole words left / right, case-insensitive.
    private static let sidePattern = try! NSRegularExpression(
        pattern: #"(?i)\b(left|right)\b"#)

    /// Catalog-shaped tokens: an uppercase token of 3+ characters made
    /// of letters and digits with single internal dashes, carrying at
    /// least one digit AND at least one letter — "SS-1250" is one;
    /// "300" is a volume, "NOTE" is a word.
    private static let catalogPattern = try! NSRegularExpression(
        pattern: #"\b[A-Z0-9]+(?:-[A-Z0-9]+)*\b"#)

    /// The catalog label: the word "catalog" (case-insensitive)
    /// immediately before a token, optionally through a colon or
    /// comma. Only labeled tokens count as catalog claims — a lot
    /// under "lot …", a serial under "serial …", a timestamp, or a
    /// bare uppercase word is not a catalog claim, and flagging those
    /// would report a phantom discrepancy on every case that carries
    /// them.
    private static let catalogLabelPattern = try! NSRegularExpression(
        pattern: #"(?i)catalog[,:]?\s*$"#)

    /// The label window: how far back before a token the word
    /// "catalog" may sit and still label it ("catalog: " + the longest
    /// token the shape rule admits leaves headroom).
    private static let catalogLabelWindow = 16

    /// Clause delimiters as UTF-16 code units: period (46), semicolon
    /// (59), bang (33), question mark (63), newline (10). Commas and
    /// colons are NOT delimiters: dictation attributes ride comma
    /// lists ("300 cc implants, lot 88, right breast") and the note
    /// renders "size 300 cc right" between semicolons — in both shapes
    /// the volume and its side share one clause.
    private static let clauseDelimiters: Set<unichar> = [46, 59, 33, 63, 10]

    private static let sideOrder = ["left", "right", "none"]

    /// Extract the mention tokens from free text (the dictation, the
    /// rendered signed note).
    public static func tokens(fromText text: String) -> DeviceMentionTokens {
        var volumes: [String: [String]] = [:]
        var sides: Set<String> = []
        let nsText = text as NSString
        let textRange = NSRange(location: 0, length: nsText.length)

        for match in volumePattern.matches(in: text, range: textRange) {
            guard match.numberOfRanges == 3,
                  let valueRange = Range(match.range(at: 1), in: text),
                  let unitRange = Range(match.range(at: 2), in: text),
                  isImplantVolume(valueRange, in: text) else { continue }
            let value = normalizedVolume(valueRange, in: text)
            let unit = text[unitRange].lowercased()
            // The side this volume belongs to: the nearest left/right
            // word within the surrounding sentence clause — the same
            // attribute-window scoping the dictation parser uses.
            let clause = clauseAround(match.range, in: nsText)
            let side = sideWithin(clause) ?? "none"
            volumes[side, default: []].append("\(value) \(unit)")
        }
        for match in sidePattern.matches(in: text, range: textRange) {
            guard let range = Range(match.range(at: 1), in: text) else { continue }
            sides.insert(text[range].lowercased())
        }
        return DeviceMentionTokens(
            volumesBySide: volumes,
            sides: sides,
            catalogTokens: catalogTokens(in: text))
    }

    /// Extract the mention tokens from the registry rows: sides and
    /// volumes come from the structured fields (side, sizeOrProfile);
    /// the catalog NUMBER is the registry's identifier token. Lot and
    /// serial stay out of the comparison: the text sources print them
    /// under their own labels ("lot …", "serial …"), never as catalog
    /// claims, so comparing them would report phantom discrepancies.
    public static func tokens(fromRegistry records: [DeviceRecord]) -> DeviceMentionTokens {
        var volumes: [String: [String]] = [:]
        var sides: Set<String> = []
        var catalogs: Set<String> = []
        for record in records {
            let sideKey: String
            switch record.side {
            case .left: sideKey = "left"
            case .right: sideKey = "right"
            case .none: sideKey = "none"
            }
            if record.side != .none { sides.insert(sideKey) }
            for volume in volumesInText(record.sizeOrProfile) {
                volumes[sideKey, default: []].append(volume)
            }
            let catalog = record.catalogNumber.trimmingCharacters(in: .whitespacesAndNewlines)
            if !catalog.isEmpty { catalogs.insert(catalog.uppercased()) }
        }
        return DeviceMentionTokens(volumesBySide: volumes, sides: sides, catalogTokens: catalogs)
    }

    private static func volumesInText(_ text: String) -> [String] {
        let nsText = text as NSString
        var found: [String] = []
        for match in volumePattern.matches(in: text, range: NSRange(location: 0, length: nsText.length)) {
            guard match.numberOfRanges == 3,
                  let valueRange = Range(match.range(at: 1), in: text),
                  let unitRange = Range(match.range(at: 2), in: text),
                  isImplantVolume(valueRange, in: text) else { continue }
            found.append("\(normalizedVolume(valueRange, in: text)) \(text[unitRange].lowercased())")
        }
        return found
    }

    /// A volume inside the interlock gate's plausible implant range —
    /// see `minimumImplantVolumeCC`.
    private static func isImplantVolume(_ range: Range<String.Index>, in text: String) -> Bool {
        guard let value = Double(text[range]) else { return false }
        return value >= Double(minimumImplantVolumeCC)
    }

    /// "300.0" and "300" are the same spoken volume: strip a trailing
    /// ".0" so dictation phrasing cannot fake a discrepancy.
    private static func normalizedVolume(_ range: Range<String.Index>, in text: String) -> String {
        let raw = text[range]
        if raw.hasSuffix(".0") { return String(raw.dropLast(2)) }
        return String(raw)
    }

    /// The clause (delimiter-bounded window) around a match — the
    /// attribute window an implant's lot or side belongs to.
    private static func clauseAround(_ range: NSRange, in text: NSString) -> String {
        var start = range.location
        var end = range.location + range.length
        while start > 0, !clauseDelimiters.contains(text.character(at: start - 1)) {
            start -= 1
        }
        while end < text.length, !clauseDelimiters.contains(text.character(at: end)) {
            end += 1
        }
        return text.substring(with: NSRange(location: start, length: end - start))
    }

    private static func sideWithin(_ clause: String) -> String? {
        let nsClause = clause as NSString
        for match in sidePattern.matches(in: clause, range: NSRange(location: 0, length: nsClause.length)) {
            guard let range = Range(match.range(at: 1), in: clause) else { continue }
            return clause[range].lowercased()
        }
        return nil
    }

    private static func catalogTokens(in text: String) -> Set<String> {
        let nsText = text as NSString
        var tokens = Set<String>()
        for match in catalogPattern.matches(in: text, range: NSRange(location: 0, length: nsText.length)) {
            guard let range = Range(match.range, in: text) else { continue }
            let token = String(text[range])
            guard token.count >= 3 else { continue }
            guard token.contains(where: \.isNumber) else { continue }
            guard token.contains(where: \.isLetter) else { continue }
            guard isCatalogLabeled(range.lowerBound, in: text) else { continue }
            tokens.insert(token.uppercased())
        }
        return tokens
    }

    /// True when the text immediately before `index` ends with the
    /// catalog label (the word, an optional colon or comma, any
    /// spacing) — the label is what makes a catalog-shaped token a
    /// catalog CLAIM.
    private static func isCatalogLabeled(_ index: String.Index, in text: String) -> Bool {
        let distance = text.distance(from: text.startIndex, to: index)
        // Step back from the token itself, clamped at the string's
        // start: the window is the up-to-16 characters before it.
        let windowStart = text.index(index, offsetBy: distance < catalogLabelWindow ? -distance : -catalogLabelWindow)
        let window = String(text[windowStart..<index])
        let nsWindow = window as NSString
        guard let found = catalogLabelPattern.matches(
            in: window, range: NSRange(location: 0, length: nsWindow.length)).last,
            found.range.location + found.range.length == nsWindow.length else { return false }
        return true
    }

    // MARK: - The comparisons (each names both values and both sources)

    private static func volumeMismatchSentences(dictation: DeviceMentionTokens,
                                                note: DeviceMentionTokens,
                                                registry: DeviceMentionTokens) -> [String] {
        var sentences: [String] = []
        for side in sideOrder {
            let d = sortedVolumes(dictation, side)
            let n = sortedVolumes(note, side)
            let r = sortedVolumes(registry, side)
            if d != n {
                sentences.append(valueSentence(side: side, lhs: d, lhsSource: dictationName,
                                               rhs: n, rhsSource: noteName))
            }
            if d != r {
                sentences.append(valueSentence(side: side, lhs: d, lhsSource: dictationName,
                                               rhs: r, rhsSource: registryName))
            }
            if n != r {
                sentences.append(valueSentence(side: side, lhs: n, lhsSource: noteName,
                                               rhs: r, rhsSource: registryName))
            }
        }
        return sentences
    }

    private static func sortedVolumes(_ tokens: DeviceMentionTokens, _ side: String) -> [String] {
        (tokens.volumesBySide[side] ?? [])
            .map { (sortKey: normalizedSortKey($0), display: $0) }
            .sorted { $0.sortKey < $1.sortKey }
            .map { $0.display }
    }

    /// "300 cc" → "0300 cc": a zero-padded numeric prefix so volume
    /// lists sort numerically, not lexically ("1000 cc" sorting
    /// before "300 cc" would be a lie inside a sentence). The prefix
    /// orders; the sentence always prints the spoken form.
    private static func normalizedSortKey(_ volume: String) -> String {
        let parts = volume.split(separator: " ")
        guard parts.count == 2, let value = Int(parts[0]) else { return volume }
        return String(format: "%04d", value) + " " + parts[1]
    }

    /// The pinned mismatch shape, the contract's own example sentence:
    /// "Dictation says 300 cc right; note says 250 cc right — confirm
    /// which is true."
    private static func valueSentence(side: String, lhs: [String], lhsSource: String,
                                      rhs: [String], rhsSource: String) -> String {
        let sidePhrase = side == "none" ? "" : " \(side)"
        let lhsPhrase = lhs.isEmpty ? "no device size" : lhs.joined(separator: " and ")
        let rhsPhrase = rhs.isEmpty ? "no device size" : rhs.joined(separator: " and ")
        return "\(lhsSource) says \(lhsPhrase)\(sidePhrase); \(rhsSource.lowercased()) says \(rhsPhrase)\(sidePhrase) — confirm which is true."
    }

    private static func sideMismatchSentences(dictation: DeviceMentionTokens,
                                              note: DeviceMentionTokens,
                                              registry: DeviceMentionTokens) -> [String] {
        let d = dictation.sides.sorted()
        let n = note.sides.sorted()
        let r = registry.sides.sorted()
        var sentences: [String] = []
        if d != n { sentences.append(sideSentence(lhs: d, lhsSource: dictationName,
                                                  rhs: n, rhsSource: noteName)) }
        if d != r { sentences.append(sideSentence(lhs: d, lhsSource: dictationName,
                                                  rhs: r, rhsSource: registryName)) }
        if n != r { sentences.append(sideSentence(lhs: n, lhsSource: noteName,
                                                  rhs: r, rhsSource: registryName)) }
        return sentences
    }

    private static func sideSentence(lhs: [String], lhsSource: String,
                                     rhs: [String], rhsSource: String) -> String {
        let lhsPhrase = lhs.isEmpty ? "no side" : lhs.joined(separator: " and ")
        let rhsPhrase = rhs.isEmpty ? "no side" : rhs.joined(separator: " and ")
        return "\(lhsSource) says \(lhsPhrase); \(rhsSource.lowercased()) says \(rhsPhrase) — confirm which is true."
    }

    private static func catalogMismatchSentences(dictation: DeviceMentionTokens,
                                                 note: DeviceMentionTokens,
                                                 registry: DeviceMentionTokens) -> [String] {
        var sentences: [String] = []
        let sources: [(String, DeviceMentionTokens)] = [
            (dictationName, dictation),
            (noteName, note),
            (registryName, registry),
        ]
        for (name, tokens) in sources {
            let others = sources.filter { $0.0 != name }
            for token in tokens.catalogTokens.sorted() {
                for (otherName, otherTokens) in others where !otherTokens.catalogTokens.contains(token) {
                    sentences.append("\(name) names catalog \(token) that \(otherName.lowercased()) does not — confirm which is true.")
                }
            }
        }
        return sentences
    }
}

// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: Apache-2.0

// MedKit-bound de-identification (Safe Harbor v0, deterministic rules only).
// Staged for extraction as the standalone `kestrel-medkit` package: keep it
// Foundation-only, UI-free, and free of Kestrel app types. CryptoKit supplies
// SHA-256 for the hash mode (first-party system framework, no package
// dependency).
//
// v0.2 technique ports credited to OpenMed (openmed.life, Apache-2.0), whose
// Presidio-inspired pipeline demonstrated these at scale in Python:
// context-boosted labeled identifiers (NPI, patient/account/insurance IDs),
// smart entity merging (space-split SSNs after a label), a fifth redaction
// mode — deterministic surrogates in reserved fictional ranges — and a
// per-document redaction report for release gating. The deciding check digit
// arrived in two steps: the DNI mod-23 letter (v0.3) and the NPI Luhn digit
// over the 80840 prefix (v0.4, with the G2 eval harness). Luhn gates only
// the LABELED NPI: a bare 10-digit run stays claimed by the phone detector,
// so a bare-run Luhn gate would still gate nothing (that arrives with the
// v1 NER pass).

import CryptoKit
import Foundation

enum DeIdMode: Sendable {
    /// `[NAME]`-style bracket labels.
    case mask
    /// Fixed-width `████` block.
    case redact
    /// First 8 hex of SHA-256 of the entity string; stable per entity string.
    case hash
    /// Dates shifted by one consistent random offset per run, within ±30 days.
    case dateShift
    /// OpenMed-inspired surrogates: fictional values in reserved ranges
    /// (555-01xx phones, 900-90-xxxx SSNs, example.com mail) that keep
    /// teaching-file realism. Deterministic per entity string — the same
    /// entity always maps to the same surrogate — so documents stay
    /// internally consistent across re-runs. Unreal by construction.
    case surrogate
}

/// Safe Harbor identifier classes handled by the v0 detector set.
///
/// Public since the v1 NER mission (ADR-004): the seam types
/// (`NERProvider`, `NERSpan`) cross the SurgeonKit→MedKitNER module
/// boundary and carry a `DeIdKind`; the vocabulary travels with them
/// (this is the surface `kestrel-medkit` will export on extraction).
public enum DeIdKind: String, Sendable {
    case ssn
    case phone
    case fax
    case email
    case ip
    case url
    case mrn
    case date
    case deviceSerial
    case zip
    case age
    case personName
    /// National Provider Identifier, labeled context only ("NPI: …").
    case npi
    /// Street address (house number + named street + suffix word).
    case streetAddress
    /// Patient/account/insurance/member identifier after an explicit label.
    case patientID
    /// National identifier (DNI/NIE/NSS or bare DNI-shaped with a valid
    /// check letter). The DNI mod-23 letter is VALIDATED: a labeled but
    /// letter-invalid value is not auto-scrubbed — it becomes a review
    /// candidate, because it is likely a typo of a real ID and the human
    /// should correct it, not lose it.
    case nationalID
    /// Professional/driver license number after an explicit label.
    case licenseNumber
    /// Flagged for human review but deliberately NOT scrubbed: v0 trades
    /// recall for precision on ambiguous capitalized tokens.
    case reviewCandidate
}

/// Which profile a scrub runs under. Detections are identical — Safe Harbor
/// is Safe Harbor — the profile changes the report verdict: `teaching`
/// states explicitly when the output is safe to use as a teaching vignette.
enum DeIdProfile: Sendable {
    case strict
    case teaching
}

/// Deterministic release-risk grade for one document. Green: nothing to
/// leak. Yellow: every finding replaced, no open review candidates. Orange:
/// a handful of candidates need human sign-off. Red: candidate overload or
/// unusually dense identifiers — supervised export only.
public enum DeIdRiskGrade: String, Sendable {
    case green = "A"
    case yellow = "B"
    case orange = "C"
    case red = "D"
}

/// One detected span. `range` indexes into the ORIGINAL text passed to
/// `process`, so findings stay auditable against the source document.
struct DeIdFinding: Sendable {
    let kind: DeIdKind
    let range: Range<String.Index>
    let original: String
}

struct DeIdResult: Sendable {
    let scrubbed: String
    let findings: [DeIdFinding]
    /// The rendering each finding produced, aligned by index with
    /// `findings` (document order). Mission 5.1's PHI Guardian walk
    /// renders its BEFORE/AFTER from this alignment — the surface reads
    /// the core's own output bytes instead of re-deriving replacements.
    let renderings: [DeIdRendering]
    var profile: DeIdProfile = .strict
}

/// What one finding's scrub produced: the exact text that now stands in
/// for it (`rendered`, verbatim bytes of `scrubbed`) and where those
/// bytes sit — Character offsets into `scrubbed`. Review candidates
/// render their own original text (they are deliberately not replaced).
struct DeIdRendering: Sendable {
    let finding: DeIdFinding
    let rendered: String
    let lowerBound: Int
    let renderedLength: Int

    var upperBound: Int { lowerBound + renderedLength }
}

struct DeIdentifier {
    /// Scrubs with an optional neural provider augmenting detection (the
    /// v1 NER seam, ADR-004). `augmenting: nil` — every existing caller —
    /// produces byte-for-byte today's output: the merge is a strict
    /// superset in which rules findings (the known-names roster included)
    /// always win their overlaps against model spans.
    static func process(_ text: String, mode: DeIdMode, profile: DeIdProfile = .strict,
                        knownNames: Set<String> = [],
                        augmenting provider: (any NERProvider)? = nil) -> DeIdResult {
        // One draw per run so every date in the document moves by the same
        // offset and relative ordering survives. Zero is excluded: a 0-day
        // shift would silently make the mode a no-op.
        let offsetDays: Int = {
            if mode == .dateShift {
                return (1...30).randomElement()! * (Bool.random() ? 1 : -1)
            }
            if mode == .surrogate {
                // Surrogate mode is deterministic end to end, dates included:
                // the offset derives from the document's own hash, so the
                // same document always shifts its dates identically on every
                // re-run — the contract that makes surrogate output diffable.
                let digest = hash8(text)
                let value = Int(digest.prefix(4), radix: 16) ?? 1
                return (value % 30) + 1
            }
            return 0
        }()

        // The v1 NER seam: rules findings (bare rules + the roster) are the
        // floor; model spans survive only where the rules found nothing
        // (NERProvider.merge — same doctrine as detect(text:augmenting:)).
        var rules = detect(text: text)
        rules.append(contentsOf: detectKnownNames(text: text, knownNames: knownNames))
        let candidates = merge(rules: rules, proposedBy: provider, in: text)
        let accepted = resolveOverlaps(candidates)

        // Mission 5.1: the same walk now records the rendering each
        // finding produced (verbatim bytes + span into `scrubbed`), so
        // review surfaces read the core's own output instead of
        // re-deriving replacements. The appended sequence — and thus
        // `scrubbed` — is byte-identical to the pre-5.1 loop.
        let ordered = accepted.sorted { $0.range.lowerBound < $1.range.lowerBound }
        let reviews = ordered.filter { $0.kind == .reviewCandidate }
        var scrubbed = ""
        var cursor = text.startIndex
        var offset = 0
        var reviewIndex = 0
        var renderings: [DeIdRendering] = []
        func absorbReview(_ review: DeIdFinding) {
            let relative = text.distance(from: cursor, to: review.range.lowerBound)
            renderings.append(DeIdRendering(finding: review, rendered: review.original,
                                            lowerBound: offset + relative,
                                            renderedLength: review.original.count))
        }
        for finding in ordered where finding.kind != .reviewCandidate {
            // Review candidates inside this gap ride it verbatim; their
            // rendered span is their offset within the gap.
            while reviewIndex < reviews.count,
                  reviews[reviewIndex].range.lowerBound < finding.range.lowerBound {
                absorbReview(reviews[reviewIndex])
                reviewIndex += 1
            }
            let gapLength = text.distance(from: cursor, to: finding.range.lowerBound)
            scrubbed += text[cursor..<finding.range.lowerBound]
            let rendered = replacement(for: finding, mode: mode, offsetDays: offsetDays)
            scrubbed += rendered
            renderings.append(DeIdRendering(finding: finding, rendered: rendered,
                                            lowerBound: offset + gapLength,
                                            renderedLength: rendered.count))
            offset += gapLength + rendered.count
            cursor = finding.range.upperBound
        }
        while reviewIndex < reviews.count {
            absorbReview(reviews[reviewIndex])
            reviewIndex += 1
        }
        scrubbed += text[cursor...]

        return DeIdResult(
            scrubbed: scrubbed,
            findings: ordered,
            renderings: renderings,
            profile: profile)
    }

    // MARK: - Replacement rules

    private static func replacement(for finding: DeIdFinding, mode: DeIdMode, offsetDays: Int) -> String {
        switch finding.kind {
        // Pinned class rules: ZIP keeps its first three digits (Safe Harbor
        // geographic granularity) and ages ≥ 90 always render the same token,
        // independent of mode.
        case .zip:
            return String(finding.original.prefix(3)) + "**"
        case .age:
            return "[AGE>89]"
        case .reviewCandidate:
            return finding.original
        case .date where mode == .dateShift || mode == .surrogate:
            return shifted(finding.original, offsetDays: offsetDays)
        default:
            switch mode {
            case .mask, .dateShift:
                return maskLabel(for: finding.kind)
            case .redact:
                return "████"
            case .hash:
                return hash8(finding.original)
            case .surrogate:
                return surrogate(for: finding)
            }
        }
    }

    private static func maskLabel(for kind: DeIdKind) -> String {
        switch kind {
        case .ssn: "[SSN]"
        case .phone: "[PHONE]"
        case .fax: "[FAX]"
        case .email: "[EMAIL]"
        case .ip: "[IP]"
        case .url: "[URL]"
        case .mrn: "[MRN]"
        case .date: "[DATE]"
        case .deviceSerial: "[DEVICE]"
        case .zip: "[ZIP]"
        case .age: "[AGE>89]"
        case .personName: "[NAME]"
        case .npi: "[NPI]"
        case .streetAddress: "[ADDRESS]"
        case .patientID: "[ID]"
        case .nationalID: "[NATIONAL-ID]"
        case .licenseNumber: "[LICENSE]"
        case .reviewCandidate: ""
        }
    }

    private static func hash8(_ entity: String) -> String {
        SHA256.hash(data: Data(entity.utf8)).prefix(4)
            .map { String(format: "%02x", $0) }
            .joined()
    }

    // MARK: - Deterministic surrogates (OpenMed-inspired, v0.2)

    /// Every surrogate derives from the entity's SHA-256 — no RNG — so the
    /// same original always yields the same fake, per document and per
    /// re-run. Fakes live in ranges reserved as fictional (555-01xx, the
    /// 900-90 SSN block, example.com, RFC1918 10.x.x.x), so a surrogate can
    /// never collide with a real identifier or be mistaken for one.
    private static let surrogateSurnames = [
        "Alvarez", "Bennett", "Carver", "Dawson", "Ellis", "Foster", "Grant",
        "Hayes", "Ibarra", "Jensen", "Kim", "Larsen", "Mercer", "Novak",
        "Okafor", "Patel",
    ]

    private static func surrogate(for finding: DeIdFinding) -> String {
        guard rendersSurrogateValue(kind: finding.kind) else {
            // Pinned classes keep their deterministic rules; NPI/address
            // degrade to labels until the v1 NER pass.
            return maskLabel(for: finding.kind)
        }
        let digest = hash8(finding.original)
        // Two hex chars of the digest → a stable index; offsets spread the
        // entropy across the entity's classes so phone and SSN fakes for the
        // same entity still differ.
        func slot(_ offset: Int, _ count: Int) -> Int {
            let start = digest.index(digest.startIndex, offsetBy: min(offset * 2, digest.count - 2))
            let hex = digest[start...].prefix(2)
            return Int(hex, radix: 16).map { $0 % count } ?? 0
        }
        switch finding.kind {
        case .personName:
            let index = slot(0, surrogateSurnames.count)
            let initial = UnicodeScalar(("A" as Character).asciiValue! + UInt8(index % 26))
            return "\(Character(initial)). \(surrogateSurnames[index])"
        case .phone:
            return "555-01" + String(format: "%04d", slot(1, 10_000))
        case .fax:
            return "555-02" + String(format: "%04d", slot(2, 10_000))
        case .ssn:
            return "900-90-" + String(format: "%04d", slot(3, 10_000))
        case .email:
            return "patient\(digest)@example.com"
        case .mrn, .patientID, .nationalID, .licenseNumber:
            return "SYN-" + digest
        case .deviceSerial:
            return "DEV-" + digest
        case .ip:
            return "10.\(slot(4, 256)).\(slot(5, 256)).1"
        case .url:
            return "https://example.com/\(digest)"
        case .date, .zip, .age, .npi, .streetAddress, .reviewCandidate:
            // Unreachable for these kinds — the guard below routed them
            // to their pinned renderings before the value switch.
            return maskLabel(for: finding.kind)
        }
    }

    /// Whether a class renders a VALUE surrogate (a deterministic fake
    /// the surgeon may re-author) or a pinned/label rendering. The PHI
    /// Guardian walk reads this so surrogate EDITABILITY stays the
    /// core's decision, never the review surface's.
    static func rendersSurrogateValue(kind: DeIdKind) -> Bool {
        switch kind {
        case .personName, .phone, .fax, .ssn, .email, .mrn, .patientID,
             .nationalID, .licenseNumber, .deviceSerial, .ip, .url:
            return true
        case .date, .zip, .age, .npi, .streetAddress, .reviewCandidate:
            return false
        }
    }

    // MARK: - Date shifting

    private static func shifted(_ original: String, offsetDays: Int) -> String {
        let full = NSRange(original.startIndex..., in: original)
        for detector in dateDetectors {
            guard detector.regex.firstMatch(in: original, options: [.anchored], range: full) != nil else { continue }
            let matched = original
            for format in detector.formats {
                let parser = makeParser(format: detector.yearless ? format + " yyyy" : format)
                guard let parsed = parser.date(from: detector.yearless ? matched + " 2000" : matched) else { continue }
                let shiftedDate = parsed.addingTimeInterval(TimeInterval(offsetDays) * 86_400)
                if detector.yearless {
                    let renderer = makeParser(format: format)
                    return renderer.string(from: shiftedDate)
                }
                return parser.string(from: shiftedDate)
            }
        }
        // Spanish long-form dates shift by the same offset and render back
        // in the same Spanish format — a shifted date must never change shape.
        let fullNS = NSRange(original.startIndex..., in: original)
        if spanishDatePattern.firstMatch(in: original, options: [.anchored], range: fullNS) != nil {
            for format in spanishDateFormats {
                let parser = makeParser(format: format, locale: "es_ES")
                if let parsed = parser.date(from: original) {
                    let shiftedDate = parsed.addingTimeInterval(TimeInterval(offsetDays) * 86_400)
                    return parser.string(from: shiftedDate)
                }
            }
        }
        // An unparseable candidate renders as a date label rather than
        // leaking the original; the parse step is what proved it a date.
        return "[DATE]"
    }

    // MARK: - DNI control letter (the check digit that decides)

    private static let dniLetters: [Character] = Array("TRWAGMYFPDXBNJZSQVHLCKE")

    private static func isDNIShaped(_ s: String) -> Bool {
        s.count == 9 && s.prefix(8).allSatisfy(\.isNumber) && s.suffix(1).first?.isLetter == true
    }

    /// The Spanish DNI control letter: the 8-digit number mod 23 indexes the
    /// official letter table. OpenMed ships validators like this as library
    /// utilities; here the validator is the decision — it separates scrub
    /// (valid letter) from human review (probable typo) from ignore (bare,
    /// invalid). This is the check-digit gating that Luhn could not provide
    /// where the phone pattern pre-claims every bare digit run.
    static func isValidDNICheckLetter(_ s: String) -> Bool {
        guard isDNIShaped(s),
              let number = Int(s.prefix(8)),
              let letter = s.suffix(1).first?.uppercased().first else { return false }
        return dniLetters[number % 23] == letter
    }

    // MARK: - NPI check digit (Luhn over the 80840 prefix)

    /// The NPI check digit: standard Luhn over the 10 digits prefixed with
    /// the CMS "80840" category identifier (the official NPI validation).
    /// Same doctrine as the DNI letter — the validator is the decision.
    /// Labeled and Luhn-valid → scrub as NPI; labeled but Luhn-invalid →
    /// probable typo of a real provider number → human review, not silent
    /// scrubbing and not silent retention. Bare 10-digit runs stay with the
    /// phone detector.
    static func isValidNPICheckDigit(_ s: String) -> Bool {
        guard s.count == 10, s.allSatisfy(\.isNumber) else { return false }
        var sum = 0
        for (offset, digit) in ("80840" + s).reversed().enumerated() {
            guard let value = digit.wholeNumberValue else { return false }
            let doubled = offset.isMultiple(of: 2) ? value : value * 2
            sum += doubled > 9 ? doubled - 9 : doubled
        }
        return sum.isMultiple(of: 10)
    }

    private static func makeParser(format: String, locale: String = "en_US_POSIX") -> DateFormatter {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: locale)
        parser.timeZone = TimeZone(identifier: "UTC")
        parser.calendar = Calendar(identifier: .gregorian)
        parser.isLenient = false
        parser.dateFormat = format
        return parser
    }

    // MARK: - Detection

    private static func allMatches(_ regex: NSRegularExpression, in text: String) -> [Range<String.Index>] {
        regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .compactMap { Range($0.range, in: text) }
    }

    static func detect(text: String) -> [DeIdFinding] {
        var findings: [DeIdFinding] = []
        func append(_ kind: DeIdKind, _ range: Range<String.Index>) {
            findings.append(DeIdFinding(kind: kind, range: range, original: String(text[range])))
        }

        for range in allMatches(ssnPattern, in: text) { append(.ssn, range) }
        // OpenMed-style context boost runs BEFORE the bare patterns: a
        // labeled identifier outranks a bare digit run claiming the same
        // span ("NPI: 1234567893" is an NPI, not a phone number), because
        // the resolver breaks exact-span ties by detection order.
        for match in labeledSpaceSSNPattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let digits = Range(match.range(at: 1), in: text) else { continue }
            append(.ssn, digits)
        }
        // National Provider Identifier, Luhn-gated like the DNI: labeled and
        // check-digit-valid → scrub; labeled but invalid → human review.
        for match in npiPattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            // Only the 10 digits are the finding; the "NPI" label stays in
            // the text, same contract as labeled ZIP.
            guard let digits = Range(match.range(at: 1), in: text) else { continue }
            let value = String(text[digits])
            if isValidNPICheckDigit(value) {
                append(.npi, digits)
            } else {
                append(.reviewCandidate, digits)
            }
        }
        for match in patientIDPattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let identifier = Range(match.range(at: 1), in: text) else { continue }
            append(.patientID, identifier)
        }
        // National identifiers. The DNI check letter is the one place where
        // a check digit genuinely DECIDES: labeled and letter-valid → scrub;
        // labeled but letter-invalid → probable typo of a real ID → human
        // review, not silent scrubbing and not silent retention.
        for match in nationalIDPattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let identifier = Range(match.range(at: 1), in: text) else { continue }
            let value = String(text[identifier])
            if isDNIShaped(value) && !isValidDNICheckLetter(value) {
                append(.reviewCandidate, identifier)
            } else {
                append(.nationalID, identifier)
            }
        }
        // Bare DNI-shaped tokens count only with a valid check letter — no
        // label required, the control letter IS the context.
        for range in allMatches(bareDNIPattern, in: text)
        where isValidDNICheckLetter(String(text[range])) {
            append(.nationalID, range)
        }
        for match in licensePattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let identifier = Range(match.range(at: 1), in: text) else { continue }
            append(.licenseNumber, identifier)
        }
        for range in allMatches(phonePattern, in: text) {
            let start = text.index(range.lowerBound, offsetBy: -14, limitedBy: text.startIndex) ?? text.startIndex
            append(text[start..<range.lowerBound].lowercased().contains("fax") ? .fax : .phone, range)
        }
        for range in allMatches(emailPattern, in: text) { append(.email, range) }
        for range in allMatches(ipPattern, in: text) where isValidIPv4(String(text[range])) { append(.ip, range) }
        for range in allMatches(urlPattern, in: text) { append(.url, range) }
        for range in allMatches(mrnPattern, in: text) { append(.mrn, range) }
        for range in allMatches(streetPattern, in: text) { append(.streetAddress, range) }
        for range in allMatches(serialPattern, in: text) { append(.deviceSerial, range) }
        for range in allMatches(lotPattern, in: text) { append(.deviceSerial, range) }
        // Labeled ZIP: only the digits are the finding; the label stays.
        for match in zipLabeledPattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let digits = Range(match.range(at: 1), in: text) else { continue }
            append(.zip, digits)
        }
        for range in allMatches(zipPlus4Pattern, in: text) { append(.zip, range) }
        // Age: number + age phrase, flagged only at 90 and above.
        for match in agePattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let numberRange = Range(match.range(at: 1), in: text),
                  let value = Int(text[numberRange]),
                  let full = Range(match.range, in: text), value >= 90 else { continue }
            append(.age, full)
        }
        for range in allMatches(personPattern, in: text) { append(.personName, range) }
        for detector in dateDetectors {
            for range in allMatches(detector.regex, in: text)
            where parseDate(String(text[range]), formats: detector.formats, yearless: detector.yearless) != nil {
                append(.date, range)
            }
        }
        // Spanish long-form dates ("21 de octubre de 2026") — the first
        // multilingual down-payment; more locales arrive with the v1 NER pass.
        for range in allMatches(spanishDatePattern, in: text)
        where parseDate(String(text[range]), formats: spanishDateFormats, yearless: false, locale: "es_ES") != nil {
            append(.date, range)
        }
        findings.append(contentsOf: reviewCandidates(text: text, excluding: findings))
        return findings
    }

    private static func parseDate(_ s: String, formats: [String], yearless: Bool,
                                  locale: String = "en_US_POSIX") -> Date? {
        // Ordinal suffixes ("1st October 2026") parse on the stripped form;
        // the rendered output comes from the parsed Date, never the ordinal.
        let stripped = s.replacingOccurrences(
            of: "(?<=\\d)(?:st|nd|rd|th)\\b", with: "", options: .regularExpression)
        for format in formats {
            let parser = makeParser(format: yearless ? format + " yyyy" : format, locale: locale)
            if let date = parser.date(from: yearless ? stripped + " 2000" : stripped) { return date }
        }
        return nil
    }

    private static func detectKnownNames(text: String, knownNames: Set<String>) -> [DeIdFinding] {
        var findings: [DeIdFinding] = []
        for name in knownNames where !name.trimmingCharacters(in: .whitespaces).isEmpty {
            // Caller-supplied strings are dynamic patterns: compile directly
            // and skip entries that fail, rather than trusting them.
            guard let regex = try? NSRegularExpression(
                pattern: "(?<!\\w)" + NSRegularExpression.escapedPattern(for: name) + "(?!\\w)",
                options: [.caseInsensitive]) else { continue }
            for range in allMatches(regex, in: text) {
                findings.append(DeIdFinding(kind: .personName, range: range, original: String(text[range])))
            }
        }
        return findings
    }

    /// Isolated capitalized tokens: left in the text, surfaced for review.
    /// Mid-sentence tokens require lowercase words on both sides (multiword
    /// proper phrases like "The Mayo Clinic" stay out via the uppercase
    /// follower). A token that STARTS the text, or follows a sentence
    /// terminator after an uppercase predecessor (an abbreviation like
    /// "mL." or "ICU."), is judged against the sentence-start vocabulary
    /// instead: ordinary narrative starters ("The", "Preoperative",
    /// "Dressing") pass, and anything else — a bare patient surname opening
    /// a dictation ("Vargas tolerated the procedure well…") — becomes a
    /// review candidate rather than passing through unflagged.
    private static func reviewCandidates(text: String, excluding accepted: [DeIdFinding]) -> [DeIdFinding] {
        var findings: [DeIdFinding] = []
        for range in allMatches(capitalizedTokenPattern, in: text) {
            let token = String(text[range]).lowercased()
            let prefix = text[..<range.lowerBound]
            let previousIndex = prefix.lastIndex(where: \.isLetter)
            let previous = previousIndex.map { prefix[$0] }
            let gap = previousIndex
                .map { prefix[prefix.index(after: $0)..<prefix.endIndex] }
                ?? prefix[prefix.startIndex..<prefix.endIndex]
            let next = text[range.upperBound...].first(where: \.isLetter)
            guard !stopList.contains(token),
                  !accepted.contains(where: { $0.range.overlaps(range) }),
                  let next, next.isLowercase
            else { continue }
            if let previous, previous.isLowercase {
                findings.append(DeIdFinding(kind: .reviewCandidate, range: range, original: String(text[range])))
            } else {
                // Sentence-initial shape (no predecessor, or an uppercase
                // predecessor separated by sentence punctuation): flag every
                // capitalized token the clinical narrative does not open
                // sentences with — the fail-safe direction for names.
                let opensSentence = gap.contains { ".!?".contains($0) }
                if (previous == nil || opensSentence), !sentenceStartList.contains(token) {
                    findings.append(DeIdFinding(kind: .reviewCandidate, range: range, original: String(text[range])))
                }
            }
        }
        return findings
    }

    private static let stopList: Set<String> = [
        "january", "february", "march", "april", "may", "june", "july",
        "august", "september", "october", "november", "december",
        "jan", "feb", "mar", "apr", "jun", "jul", "aug", "sep", "sept", "oct", "nov", "dec",
        "clinic", "hospital", "medical", "health", "university", "center", "centre", "institute",
    ]

    /// Words a clinical dictation plausibly OPENS a sentence with — authored
    /// vocabulary, applied only at sentence-initial position so mid-sentence
    /// behavior is untouched. Anything capitalized that opens a sentence and
    /// is not here is surfaced for human review (a bare surname is the case
    /// that motivated the rule).
    private static let sentenceStartList: Set<String> = [
        // Function words and pronouns.
        "the", "this", "that", "these", "those", "there", "then", "they",
        "she", "his", "her", "him", "her", "its", "our", "your", "their",
        "all", "any", "both", "each", "few", "more", "most", "other", "some",
        "such", "only", "same", "than", "very", "just", "also", "not", "yes",
        "and", "but", "nor", "for", "yet", "with", "without", "into", "onto",
        "over", "under", "after", "before", "during", "between", "through",
        "until", "upon", "about", "above", "below", "from", "when", "while",
        "where", "which", "who", "whose", "please", "today", "now", "here",
        // Number words (dictated quantities are deliberately distrusted, but
        // they are not identifiers).
        "one", "two", "three", "four", "five", "six", "seven", "eight",
        "nine", "ten", "eleven", "twelve", "fifteen", "twenty", "thirty",
        "forty", "fifty", "sixty", "seventy", "eighty", "ninety",
        "hundred", "thousand", "several",
        // Clinical narrative starters this product's notes open sentences
        // with; surnames never collide with these in practice.
        "patient", "note", "procedure", "preoperative", "postoperative",
        "intraoperative", "perioperative", "preop", "postop", "estimated",
        "dressing", "tourniquet", "closure", "incision", "specimen",
        "implant", "implants", "follow", "contact", "instruction",
        "instructions", "warning", "anesthesia", "sedation", "position",
        "positioned", "prepped", "draped", "timeout", "counts", "count",
        "sponges", "instruments", "needles", "verified", "confirmed",
        "tolerated", "remained", "resumed", "discharged", "home", "office",
        "clinic", "vitals", "stable", "awake", "alert", "oriented",
        "upper", "lower", "left", "right", "bilateral", "midline",
        "total", "partial", "local", "general", "moderate",
    ]

    private static func isValidIPv4(_ s: String) -> Bool {
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts.allSatisfy {
            (1...3).contains($0.count) && $0.allSatisfy(\.isNumber) && (Int($0) ?? 256) <= 255
        }
    }

    /// Longest span wins at equal starts; otherwise the earlier span wins.
    /// Exact-span ties break by detection order (enumeration index), so the
    /// priority encoded in detect() — context-labeled before bare — is the
    /// deterministic winner; Swift's sort carries no stability guarantee.
    static func resolveOverlaps(_ candidates: [DeIdFinding]) -> [DeIdFinding] {
        let ordered = candidates.enumerated().sorted { a, b in
            let (lhs, rhs) = (a.element, b.element)
            let x = lhs.range.lowerBound, y = rhs.range.lowerBound
            if x != y { return x < y }
            if lhs.range.upperBound != rhs.range.upperBound {
                return lhs.range.upperBound > rhs.range.upperBound
            }
            return a.offset < b.offset
        }.map(\.element)
        var accepted: [DeIdFinding] = []
        for finding in ordered where !accepted.contains(where: { finding.range.overlaps($0.range) }) {
            accepted.append(finding)
        }
        return accepted
    }

    // MARK: - Patterns (compile-time literals; syntax verified when written)

    /// Batch parity with OpenMed's BatchProcessor — sequential by design:
    /// deterministic, auditable order, no concurrency semantics to reason
    /// about. Same engine, same modes, same profiles.
    static func processBatch(_ texts: [String], mode: DeIdMode,
                             profile: DeIdProfile = .strict,
                             knownNames: Set<String> = []) -> [DeIdResult] {
        texts.map { process($0, mode: mode, profile: profile, knownNames: knownNames) }
    }

    private static let ssnPattern = NSRegularExpression.literal(
        pattern: "(?<!\\d)\\d{3}-\\d{2}-\\d{4}(?!\\d)")
    private static let phonePattern = NSRegularExpression.literal(
        pattern: "(?<!\\d)(?:\\+?1[\\s.-]?)?(?:\\(\\d{3}\\)|\\d{3})[\\s.-]?\\d{3}[\\s.-]?\\d{4}(?!\\d)")
    private static let emailPattern = NSRegularExpression.literal(
        pattern: "[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}")
    private static let ipPattern = NSRegularExpression.literal(
        pattern: "(?<!\\d)(?:\\d{1,3}\\.){3}\\d{1,3}(?!\\d)")
    private static let urlPattern = NSRegularExpression.literal(
        pattern: "(?:https?://|www\\.)[^\\s]+")
    private static let mrnPattern = NSRegularExpression.literal(
        pattern: "(?i)\\b(?:MRN|MR\\s*#|medical\\s+record(?:\\s+number)?)\\b\\s*[:#]?\\s*[A-Za-z0-9][A-Za-z0-9-]{2,}")
    private static let serialPattern = NSRegularExpression.literal(
        pattern: "(?i)\\bserial(?:\\s+(?:number|no\\.?))?\\s*[:#]?\\s*[A-Za-z0-9][A-Za-z0-9-]{2,}")
    // "lot" is ordinary English, so a bare "lot <word>" is not a finding;
    // the label needs "lot number"/"lot no." or a colon to count.
    private static let lotPattern = NSRegularExpression.literal(
        pattern: "(?i)\\blot\\s+(?:number|no\\.?)\\s*[:#]?\\s*[A-Za-z0-9][A-Za-z0-9-]{2,}|\\blot\\s*[:#]\\s*[A-Za-z0-9][A-Za-z0-9-]{2,}")
    private static let zipLabeledPattern = NSRegularExpression.literal(
        pattern: "(?i)\\bZIP(?:\\s*code)?\\s*[:#]?\\s*(\\d{5})(?:-\\d{4})?(?!\\d)")
    private static let zipPlus4Pattern = NSRegularExpression.literal(
        pattern: "(?<!\\d)\\d{5}-\\d{4}(?!\\d)")
    private static let agePattern = NSRegularExpression.literal(
        pattern: "(?<!\\d)(\\d{2,3})[-\\s]*(?:y/o|year[- ]old|years?[\\s]+old)\\b")
    private static let personPattern = NSRegularExpression.literal(
        pattern: "(?i:(?:Mrs|Mr|Ms|Dr|Pt))\\.?\\s+[A-Z][a-z]+(?:\\s+[A-Z][a-z]+)?")
    // OpenMed/Presidio-style context-boosted detectors (v0.2). The labeled
    // space-split SSN merges what the bare pattern misses; NPI and the
    // patient/account/insurance ID capture only the identifier after the
    // label. The street pattern deliberately omits "Dr" as a suffix: in
    // clinical text "Dr." is a person's title far more often than a Drive.
    private static let labeledSpaceSSNPattern = NSRegularExpression.literal(
        pattern: "(?i)\\bSSN\\b\\s*[:#]?\\s*(\\d{3}[\\s-]\\d{2}[\\s-]\\d{4})(?!\\d)")
    private static let npiPattern = NSRegularExpression.literal(
        pattern: "(?i)\\bNPI\\b\\s*[:#]?\\s*(\\d{10})(?!\\d)")
    private static let patientIDPattern = NSRegularExpression.literal(
        pattern: "(?i)\\b(?:patient|account|insurance|member)\\s+(?:id|number|#)\\s*[:#]?\\s*([A-Za-z0-9][A-Za-z0-9-]{2,})(?!\\w)")
    private static let nationalIDPattern = NSRegularExpression.literal(
        pattern: "(?i)\\b(?:DNI|NIE|NSS|national\\s+id)\\b\\s*[:#]?\\s*([A-Z0-9][A-Z0-9\\-]{3,})(?!\\w)")
    private static let bareDNIPattern = NSRegularExpression.literal(
        pattern: "(?<![A-Za-z0-9])\\d{8}[A-Za-z](?![A-Za-z0-9])")
    private static let licensePattern = NSRegularExpression.literal(
        pattern: "(?i)\\b(?:driver'?s?\\s+license|license|lic)\\b\\s*(?:number|no\\.?|#)?\\s*[:#]?\\s*([A-Z0-9][A-Z0-9\\-]{3,})(?!\\w)")
    private static let streetPattern = NSRegularExpression.literal(
        pattern: "(?<!\\d)\\d{1,5}\\s+(?:[A-Z][a-z]+\\.?\\s+)?(?:Street|St|Avenue|Ave|Road|Rd|Boulevard|Blvd|Lane|Ln|Drive|Court|Ct|Way|Terrace|Ter|Place|Pl|Circle|Cir)\\b\\.?")
    private static let capitalizedTokenPattern = NSRegularExpression.literal(
        pattern: "[A-Z][a-z]{2,}")

    private static let spanishDatePattern = NSRegularExpression.literal(
        pattern: "(?i)(?<!\\d)\\d{1,2}\\s+de\\s+(?:enero|febrero|marzo|abril|mayo|junio|julio|agosto|septiembre|octubre|noviembre|diciembre)\\s+de\\s+\\d{4}(?!\\d)")
    private static let spanishDateFormats = ["d 'de' MMMM 'de' yyyy"]
    private static let dateDetectors: [(regex: NSRegularExpression, formats: [String], yearless: Bool)] = [
        (NSRegularExpression.literal(pattern: "(?<!\\d)(\\d{4}-\\d{2}-\\d{2})(?!\\d)"), ["yyyy-MM-dd"], false),
        (NSRegularExpression.literal(pattern: "(?<!\\d)(\\d{4}/\\d{2}/\\d{2})(?!\\d)"), ["yyyy/MM/dd"], false),
        (NSRegularExpression.literal(pattern: "(?<!\\d)(\\d{2}\\.\\d{2}\\.\\d{4})(?!\\d)"), ["dd.MM.yyyy"], false),
        (NSRegularExpression.literal(pattern: "(?<!\\d)(\\d{1,2}/\\d{1,2}/\\d{2})(?!\\d)"), ["MM/dd/yy"], false),
        (NSRegularExpression.literal(pattern: "(?<!\\d)(\\d{1,2}/\\d{1,2}/\\d{4})(?!\\d)"), ["MM/dd/yyyy"], false),
        (NSRegularExpression.literal(pattern: "(?<!\\d)([A-Za-z]+\\.?,?\\s+\\d{1,2}(?:st|nd|rd|th)?,\\s*\\d{4})(?!\\d)"),
         ["MMMM d, yyyy", "MMM. d, yyyy", "MMM d, yyyy"], false),
        (NSRegularExpression.literal(pattern: "(?<!\\d)(\\d{1,2}(?:st|nd|rd|th)?\\s+[A-Za-z]+\\.?,?\\s+\\d{4})(?!\\d)"),
         ["d MMMM yyyy", "d MMM. yyyy", "d MMM yyyy"], false),
        (NSRegularExpression.literal(pattern: "(?<![A-Za-z\\d])([A-Za-z]+\\.?\\s+\\d{1,2}(?:st|nd|rd|th)?)(?!\\s*,?\\s*\\d{4})(?!\\d)"),
         ["MMMM d", "MMM. d", "MMM d"], true),
    ]
}

// MARK: - Redaction report (OpenMed-inspired auditability, v0.2)

/// What a human must do before this artifact may leave the machine
/// (release doctrine: residual-PII release is acknowledged, never ignored).
enum DeIdReleaseRequirement: Equatable, Sendable {
    /// Grades A and B — nothing open; release needs no extra sign-off.
    case none
    /// Grades C and D — the review-candidate count and grade must be
    /// explicitly acknowledged before export or copy.
    case acknowledgement(reviewCandidates: Int, grade: DeIdRiskGrade)
}

extension DeIdResult {
    /// Findings grouped and counted per class.
    var findingsByKind: [DeIdKind: Int] {
        findings.reduce(into: [:]) { counts, finding in
            counts[finding.kind, default: 0] += 1
        }
    }

    /// Tokens left in the text that a human must adjudicate before the
    /// document may leave the machine — the release-gate input. Residual-PII
    /// release requires this count to be acknowledged, never ignored.
    var reviewCandidates: [DeIdFinding] {
        findings.filter { $0.kind == .reviewCandidate }
    }

    /// Deterministic release-risk grade. Green: nothing to leak. Yellow:
    /// everything found was replaced and no candidate is open. Orange: a
    /// few candidates need sign-off. Red: candidate overload or unusually
    /// dense identifiers — supervised export only.
    var riskGrade: DeIdRiskGrade {
        let replacedCount = findings.filter { $0.kind != .reviewCandidate }.count
        let candidates = reviewCandidates.count
        let densest = findingsByKind.values.max() ?? 0
        if replacedCount == 0 && candidates == 0 { return .green }
        if candidates == 0 && densest <= 5 { return .yellow }
        if candidates <= 3 && densest <= 5 { return .orange }
        return .red
    }

    /// What releasing this artifact requires from a human: the release
    /// doctrine says residual-PII release requires the review-candidate
    /// count to be ACKNOWLEDGED, never ignored — this turns that doctrine
    /// into a value the export surfaces can gate on deterministically.
    var releaseRequirement: DeIdReleaseRequirement {
        switch riskGrade {
        case .green, .yellow:
            return .none
        case .orange, .red:
            return .acknowledgement(reviewCandidates: reviewCandidates.count, grade: riskGrade)
        }
    }

    /// The one-line acknowledgment prompt for a gated release: names the
    /// count, the grade, and what a review candidate is. Deterministic,
    /// PHI-free (counts and grade labels only).
    var releasePrompt: String {
        guard case .acknowledgement(let count, let grade) = releaseRequirement else { return "" }
        return "Risk grade \(grade.rawValue): \(count) capitalized term(s) were left in the teaching copy for a human to review before release. Acknowledge to continue."
    }

    /// One audit line for the export log: what was replaced per class, what
    /// still needs human sign-off, the release-risk grade, and — under the
    /// teaching profile — the explicit teaching-readiness verdict.
    /// Deterministic; safe to persist alongside the export (no original text).
    func redactionReport() -> String {
        let replaced = findingsByKind
            .filter { $0.key != .reviewCandidate }
            .sorted { $0.key.rawValue < $1.key.rawValue }
            .map { "\($0.value)x[\(reportLabel($0.key))]" }
        let replacedLine = replaced.isEmpty
            ? "replaced: none" : "replaced: " + replaced.joined(separator: " ")
        var line = "De-ID report — \(replacedLine); "
            + "review candidates: \(reviewCandidates.count) (human sign-off required); "
            + "risk grade: \(riskGrade.rawValue)."
        if profile == .teaching && (riskGrade == .green || riskGrade == .yellow) {
            line += " Teaching-file ready."
        }
        return line
    }

    private func reportLabel(_ kind: DeIdKind) -> String {
        switch kind {
        case .ssn: "SSN"
        case .phone: "PHONE"
        case .fax: "FAX"
        case .email: "EMAIL"
        case .ip: "IP"
        case .url: "URL"
        case .mrn: "MRN"
        case .date: "DATE"
        case .deviceSerial: "DEVICE"
        case .zip: "ZIP"
        case .age: "AGE>89"
        case .personName: "NAME"
        case .npi: "NPI"
        case .streetAddress: "ADDRESS"
        case .patientID: "ID"
        case .nationalID: "NATIONAL-ID"
        case .licenseNumber: "LICENSE"
        case .reviewCandidate: "REVIEW"
        }
    }
}

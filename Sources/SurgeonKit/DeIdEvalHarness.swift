// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: Apache-2.0

// G2 de-ID evaluation harness (evals/eval-strategy.md §1, corpus G2): the
// machine that measures what the strategy promises — de-ID recall ≥ 97% and
// residual-PII 0 — by scoring the REAL DeIdentifier against a deterministic
// synthetic corpus. MedKit-bound like DeIdentifier itself: Foundation-only,
// UI-free, free of Kestrel app types, staged for extraction into the
// standalone `kestrel-medkit` package.
//
// Doctrine (the harness never gets to bend it):
// - DETERMINISTIC, ZERO RANDOMNESS. The corpus is fixed template × value
//   tables; nothing here calls random(). Benchmark data must reproduce
//   exactly, forever, to count as evidence.
// - ALL SYNTHETIC. Invented names, 555-01xx phones, 555-02xx faxes,
//   900-90-xxxx SSNs, example.com mail, RFC1918 10.x.x.x IPv4s, invented
//   streets, 12345-style ZIPs, the classic valid NPI. Nothing resembles a
//   real person.
// - GROUND TRUTH BY CONSTRUCTION. Every planted identifier is recorded with
//   its class and the exact span the detector is expected to own; recall is
//   scored against those records — never against a second parser that could
//   be wrong in the same way as the first.
// - HONESTY OVER FLATTERY. The report never massages a number. Covered
//   classes must hold recall 1.0 (a miss means a detector changed under us
//   — the regression net); anything not yet detector-owned is printed on
//   its own line, never hidden.
// - Review candidates (labeled-invalid NPI/DNI) are retained BY DESIGN for
//   human sign-off, so they are excluded from residual-leak scanning: they
//   are loudly reported in every redaction report, never silently scrubbed
//   and never silently kept.

import Foundation

/// One planted identifier with its class and the exact substring planted.
struct GroundTruthEntry: Sendable, Equatable {
    let text: String
    let kind: DeIdKind
}

/// Scored result for one class over the corpus.
struct ClassScore: Sendable, Equatable {
    let kind: DeIdKind
    /// Ground-truth entries of this class.
    let planted: Int
    /// Findings of this class that match a planted entry.
    let detected: Int
    /// detected / planted (1.0 when planted == 0, by convention).
    var recall: Double {
        planted == 0 ? 1.0 : Double(detected) / Double(planted)
    }
}

/// One passage: synthetic text plus what was planted in it.
struct EvalPassage: Sendable, Equatable {
    let text: String
    let planted: [GroundTruthEntry]
}

// MARK: - Corpus

/// The whole corpus, built from fixed tables inside this enum. Deterministic;
/// 120 passages (6 carrier templates × 20 slot permutations), ~780 planted
/// identifiers covering every DeIdKind the v0 detector set owns.
enum DeIdEvalCorpus {
    /// Classes the current detector set is expected to own end-to-end. Every
    /// one must hold recall 1.0 by construction; a miss is a detector
    /// regression, never a corpus rounding error.
    static var coveredClasses: [DeIdKind] { everyKind }

    /// The roster the harness passes as `knownNames` — the documented v0
    /// person-name mechanism alongside the honorific pattern.
    static let knownNamesRoster: Set<String> = Set(names)

    static var passages: [EvalPassage] {
        (0..<20).map(operativeNote)
            + (0..<20).map(clinicNote)
            + (0..<20).map(referralLetter)
            + (0..<20).map(teachingVignette)
            + (0..<20).map(phoneNote)
            + (0..<20).map(dischargeSummary)
    }

    // MARK: Fixed value tables (all fictional; zero randomness)

    /// Every Safe Harbor class the v0 detectors own, including the review
    /// candidate path (labeled-invalid NPI → human review, never scrubbed).
    private static let everyKind: [DeIdKind] = [
        .ssn, .phone, .fax, .email, .ip, .url, .mrn, .date, .deviceSerial,
        .zip, .age, .personName, .npi, .streetAddress, .patientID,
        .nationalID, .licenseNumber, .reviewCandidate,
    ]

    /// 12 invented two-word names (the roster; also passed as knownNames).
    private static let names = [
        "Ada Sinclair", "Bree Calloway", "Cole Fairbanks", "Dana Whitfield",
        "Eli Marsden", "Fern Holloway", "Gus Thorne", "Hana Ostrowski",
        "Ivo Larkin", "Juno Castellano", "Kip Draper", "Lark Pemberton",
    ]

    private static let honorifics = ["Dr.", "Ms.", "Mr.", "Mrs."]

    /// SSNs in the unassigned 900-90 block, dash and labeled space-split form.
    private static let ssns = [
        "900-90-1023", "900-90-2461", "900-90-3885",
        "900-90-4109", "900-90-5537", "900-90-6752",
    ]
    private static let spaceSplitSsns = [
        "900 90 1023", "900 90 2461", "900 90 3885",
        "900 90 4109", "900 90 5537", "900 90 6752",
    ]

    /// Phones in the fictional 555 area code, 01xx exchanges; faxes 02xx.
    /// Ten digits in the codebase's established fictional shape ("(555)
    /// 010-2345" in the v0 fixtures) so the real phone detector claims them.
    private static let phones = [
        "(555) 010-2288", "(555) 011-3947", "(555) 012-4605",
        "(555) 013-7719", "(555) 014-0852", "(555) 015-3960",
    ]
    private static let faxes = [
        "(555) 020-1476", "(555) 021-2538", "(555) 022-3684",
        "(555) 023-4791", "(555) 024-5826", "(555) 025-6937",
    ]

    private static let emails: [String] = names.map {
        $0.lowercased().replacingOccurrences(of: " ", with: ".") + "@example.com"
    }

    /// RFC1918 addresses — fictional by construction (never routed).
    private static let ips = [
        "10.42.7.19", "10.23.9.44", "10.77.3.128",
        "10.14.52.7", "10.96.31.83", "10.5.120.216",
    ]

    /// Invented streets (deliberately not real thoroughfares).
    private static let streets = [
        "450 Riveview Avenue", "12 Calton Road", "308 Dorney Boulevard",
        "77 Maplewood Lane", "915 Brantwood Court", "23 Harlow Terrace",
    ]

    private static let zips = ["12345", "54321", "24680", "13579", "98765", "11223"]

    private static let mrnValues = ["448821", "552104", "663340", "771463", "884527", "995608"]
    private static let patientIDValues = ["PT-88213", "AC-44102", "IN-77310", "MB-60924", "PT-19057", "AC-33681"]
    private static let serialValues = ["SN-99120", "SN-100234", "SN-774518", "SN-881234", "SN-450902", "SN-661107"]
    private static let lotValues = ["L-8842", "L-9917", "L-4506", "L-7784", "L-2330", "L-6129"]
    private static let licenses = ["B-8734-9921", "D-4402-8871", "C-9218-3345", "M-5567-2210"]

    /// Spanish DNIs with VALID mod-23 control letters (the detectors ignore,
    /// and route to review, letter-invalid values).
    private static let dnis = ["12345678Z", "23456789D", "87654321X", "34567890V"]

    /// URLs on the reserved example.com domain, digit-free so no date or IP
    /// detector can claim a substring of them.
    private static let urls = [
        "https://records.example.com/patient-view",
        "https://referrals.example.com/intake-form",
        "https://imaging.example.com/scan-portal",
        "https://portal.example.com/message-center",
    ]

    /// The classic valid NPI (Luhn over the 80840 prefix) and its classic
    /// invalid neighbor: the invalid one is planted as an expected REVIEW
    /// candidate — the check digit decides, exactly as with the DNI letter.
    private static let npiValid = "1234567893"
    private static let npiInvalid = "1234567894"

    /// Ages at the Safe Harbor scrub boundary (90+) in both spellings.
    private static let agesNinetyAndAbove = ["90 y/o", "93 year-old"]
    /// Under-90 ages: realistic text noise, deliberately NOT planted — the
    /// Safe Harbor rule does not own them, so they must survive scrubbing.
    private static let underNinetyAges = ["44 years old", "61 years old", "38 y/o", "57 years old"]

    /// Date slots across every supported format, Spanish long-form included.
    private static let dateSlots = [
        "2026-01-06", "2026/03/15", "15.03.2026", "03/15/26",
        "March 15, 2026", "15 March 2026", "March 15",
        "04/02/2026", "3rd September 2026", "January 6, 2026",
    ]
    private static let spanishDates = ["21 de octubre de 2026", "3 de marzo de 2027"]

    /// Two-date passages (discharge summaries). Pairs are ordered and ≥ 32
    /// days apart so no ±30-day date shift can land one date on the other's
    /// exact string — a surrogate-mode leak would be a false positive.
    private static let datePairs: [(String, String)] = [
        ("2026-01-06", "2026-04-01"),
        ("2026/02/09", "2026/06/15"),
        ("09.02.2026", "16.06.2026"),
        ("02/09/26", "06/15/26"),
        ("February 9, 2026", "June 15, 2026"),
        ("9 February 2026", "15 June 2026"),
        ("04/02/2026", "07/16/2026"),
        ("21 de octubre de 2026", "3rd December 2026"),
        ("3rd September 2026", "21 de noviembre de 2026"),
        ("January 6, 2026", "2026-04-01"),
    ]

    private static func pick(_ values: [String], _ i: Int) -> String {
        values[i % values.count]
    }

    // MARK: Carrier templates (6 × 20 variants)

    private static func operativeNote(_ i: Int) -> EvalPassage {
        let date = pick(dateSlots, i)
        let surgeon = "\(pick(honorifics, i)) \(pick(names, i))"
        let assistant = "\(pick(honorifics, i + 2)) \(pick(names, i + 5))"
        let mrn = "MRN: \(pick(mrnValues, i))"
        let ssn = pick(ssns, i)
        let lot = "lot number \(pick(lotValues, i))"
        let serial = "Serial: \(pick(serialValues, i))"
        let age = pick(agesNinetyAndAbove, i)
        let observer = pick(underNinetyAges, i)
        return EvalPassage(
            text: """
                OPERATIVE NOTE (FRAGMENT). Procedure date \(date).
                Surgeon: \(surgeon). Assistant: \(assistant).
                \(mrn) confirmed. SSN: \(ssn) on file.
                Implant \(lot) verified. \(serial) recorded.
                Patient is \(age); the student observer is \(observer).
                """,
            planted: [
                .init(text: date, kind: .date),
                .init(text: surgeon, kind: .personName),
                .init(text: assistant, kind: .personName),
                .init(text: mrn, kind: .mrn),
                .init(text: ssn, kind: .ssn),
                .init(text: lot, kind: .deviceSerial),
                .init(text: serial, kind: .deviceSerial),
                .init(text: age, kind: .age),
            ])
    }

    private static func clinicNote(_ i: Int) -> EvalPassage {
        let patient = pick(names, i)
        let date = pick(dateSlots, i)
        let phone = pick(phones, i)
        let email = pick(emails, i)
        let street = pick(streets, i)
        let zip = pick(zips, i)
        let ip = pick(ips, i)
        return EvalPassage(
            text: """
                CLINIC NOTE (FRAGMENT). Patient: \(patient) seen \(date).
                Callback \(phone); secure results emailed to \(email).
                Address: \(street), ZIP: \(zip).
                Outside imaging uploaded from \(ip) to the review queue.
                """,
            planted: [
                .init(text: patient, kind: .personName),
                .init(text: date, kind: .date),
                .init(text: phone, kind: .phone),
                .init(text: email, kind: .email),
                .init(text: street, kind: .streetAddress),
                .init(text: zip, kind: .zip),
                .init(text: ip, kind: .ip),
            ])
    }

    private static func referralLetter(_ i: Int) -> EvalPassage {
        let patient = "\(pick(honorifics, i)) \(pick(names, i))"
        let date = pick(dateSlots, i + 3)
        let patientID = pick(patientIDValues, i)
        let fax = pick(faxes, i)
        let license = pick(licenses, i)
        let dni = pick(dnis, i)
        let referrer = "\(pick(honorifics, i + 1)) \(pick(names, i + 7))"
        return EvalPassage(
            text: """
                REFERRAL LETTER (FRAGMENT). Re: \(patient), evaluated \(date).
                Insurance ID: \(patientID) on file. Records may go by fax: \(fax).
                Referring clinician \(referrer), license \(license) in good standing.
                National ID: \(dni) carried over from the outside record.
                """,
            planted: [
                .init(text: patient, kind: .personName),
                .init(text: date, kind: .date),
                .init(text: patientID, kind: .patientID),
                .init(text: fax, kind: .fax),
                .init(text: license, kind: .licenseNumber),
                .init(text: dni, kind: .nationalID),
                .init(text: referrer, kind: .personName),
            ])
    }

    private static func teachingVignette(_ i: Int) -> EvalPassage {
        let patient = "\(pick(honorifics, i + 3)) \(pick(names, i))"
        let spanishDate = pick(spanishDates, i)
        let ip = pick(ips, i + 3)
        let url = pick(urls, i)
        let spaceSsn = pick(spaceSplitSsns, i)
        return EvalPassage(
            text: """
                TEACHING VIGNETTE (FRAGMENT). \(patient) presented after a fall.
                Imaging dated \(spanishDate) was reviewed; PACS source \(ip).
                Outside portal \(url) kept for reference.
                SSN \(spaceSsn) transcribed from the transfer sheet.
                """,
            planted: [
                .init(text: patient, kind: .personName),
                .init(text: spanishDate, kind: .date),
                .init(text: ip, kind: .ip),
                .init(text: url, kind: .url),
                .init(text: spaceSsn, kind: .ssn),
            ])
    }

    private static func phoneNote(_ i: Int) -> EvalPassage {
        let caller = "\(pick(honorifics, i + 1)) \(pick(names, i))"
        let phone = pick(phones, i + 2)
        let email = pick(emails, i + 6)
        let account = pick(patientIDValues, i + 3)
        let age = pick(agesNinetyAndAbove, i + 1)
        return EvalPassage(
            text: """
                PHONE NOTE (FRAGMENT). \(caller) called about results.
                Callback \(phone); secure message sent to \(email).
                Account number: \(account) referenced on the form.
                The patient's mother is \(age); geriatrics consult requested.
                """,
            planted: [
                .init(text: caller, kind: .personName),
                .init(text: phone, kind: .phone),
                .init(text: email, kind: .email),
                .init(text: account, kind: .patientID),
                .init(text: age, kind: .age),
            ])
    }

    private static func dischargeSummary(_ i: Int) -> EvalPassage {
        let patient = pick(names, i)
        let pair = datePairs[i % datePairs.count]
        let nurse = "\(pick(honorifics, i + 2)) \(pick(names, i + 5))"
        let phone = pick(phones, i + 4)
        let dni = pick(dnis, i + 2)
        // Even variants plant the classic valid NPI; odd variants plant its
        // invalid neighbor as an expected REVIEW candidate.
        let valid = i.isMultiple(of: 2)
        let npi = valid ? npiValid : npiInvalid
        let visitor = pick(underNinetyAges, i + 2)
        return EvalPassage(
            text: """
                DISCHARGE SUMMARY (FRAGMENT). \(patient) discharged \(pair.0); follow-up \(pair.1).
                Nursing follow-up by \(nurse), reachable at \(phone).
                Identity check: DNI \(dni) matched at admission.
                Billing provider NPI: \(npi). The patient, \(visitor), tolerated the procedure.
                """,
            planted: [
                .init(text: patient, kind: .personName),
                .init(text: pair.0, kind: .date),
                .init(text: pair.1, kind: .date),
                .init(text: nurse, kind: .personName),
                .init(text: phone, kind: .phone),
                .init(text: dni, kind: .nationalID),
                .init(text: npi, kind: valid ? .npi : .reviewCandidate),
            ])
    }
}

// MARK: - Harness

enum DeIdEvalHarness {
    /// Scores the REAL DeIdentifier over the corpus in the given mode,
    /// matching every planted entry against findings of the same class and
    /// the same exact string. Deterministic for deterministic modes (mask,
    /// redact, hash, surrogate); dateShift is random by contract.
    static func evaluate(mode: DeIdMode = .mask) -> DeIdEvalReport {
        let started = Date()
        let corpus = DeIdEvalCorpus.passages
        var plantedByKind: [DeIdKind: Int] = [:]
        var detectedByKind: [DeIdKind: Int] = [:]
        var characters = 0
        for passage in corpus {
            characters += passage.text.count
            let result = DeIdentifier.process(
                passage.text, mode: mode, knownNames: DeIdEvalCorpus.knownNamesRoster)
            var consumed: Set<Int> = []
            for entry in passage.planted {
                plantedByKind[entry.kind, default: 0] += 1
                if let hit = zip(result.findings.indices, result.findings)
                    .first(where: { index, finding in
                        finding.kind == entry.kind && finding.original == entry.text
                            && !consumed.contains(index)
                    })?.0 {
                    consumed.insert(hit)
                    detectedByKind[entry.kind, default: 0] += 1
                }
            }
        }
        let scores = plantedByKind
            .map { kind, planted -> ClassScore in
                ClassScore(kind: kind, planted: planted, detected: detectedByKind[kind, default: 0])
            }
            .sorted {
                $0.planted != $1.planted ? $0.planted > $1.planted
                    : $0.kind.rawValue < $1.kind.rawValue
            }
        let elapsed = Int(Date().timeIntervalSince(started) * 1000)
        return DeIdEvalReport(
            passages: corpus.count, scores: scores,
            totalCharacters: characters, elapsedMilliseconds: elapsed)
    }

    /// Leak descriptions for planted identifiers that survive scrubbing
    /// verbatim. Review candidates are excluded: they are retained BY DESIGN
    /// for human sign-off and reported in every redaction report. Zero leaks
    /// is the release requirement (eval-strategy.md §5).
    static func residualLeaks(mode: DeIdMode = .mask) -> [String] {
        DeIdEvalCorpus.passages.enumerated().flatMap { index, passage -> [String] in
            let result = DeIdentifier.process(
                passage.text, mode: mode, knownNames: DeIdEvalCorpus.knownNamesRoster)
            return passage.planted
                .filter { $0.kind != .reviewCandidate && result.scrubbed.contains($0.text) }
                .map { "passage \(index): '\($0.text)' (\($0.kind.rawValue)) survives scrubbing" }
        }
    }
}

// MARK: - Report

struct DeIdEvalReport: Sendable, Equatable {
    let passages: Int
    /// Sorted by planted descending (ties by class name) — the biggest nets
    /// read first.
    let scores: [ClassScore]
    let totalCharacters: Int
    /// Measured wall time over the whole corpus; information only, never a
    /// gate — and deliberately never rendered, so the report reproduces
    /// character for character on every run.
    let elapsedMilliseconds: Int

    /// One human-readable block, identical every run: per-class planted /
    /// detected / recall, worst class named, and a coverage line for classes
    /// not yet detector-owned (reported, never hidden).
    func renderedReport() -> String {
        let totalPlanted = scores.reduce(0) { $0 + $1.planted }
        let totalDetected = scores.reduce(0) { $0 + $1.detected }
        let classWidth = max(
            "class".count,
            (scores.map { $0.kind.rawValue.count }.max() ?? 0) + 1)
        var lines = [
            "G2 de-ID eval — recall by identifier class",
            "passages: \(passages) · planted identifiers: \(totalPlanted) · characters: \(totalCharacters)",
            "\(pad("class", classWidth)) planted detected recall",
        ]
        for score in scores {
            lines.append(
                "\(pad(score.kind.rawValue, classWidth))"
                    + " \(cell(score.planted)) \(cell(score.detected))"
                    + " \(String(format: "%.3f", score.recall))")
        }
        let overall = totalPlanted == 0 ? 1.0 : Double(totalDetected) / Double(totalPlanted)
        lines.append("overall recall: \(String(format: "%.3f", overall))")
        if let worst = scores.filter({ $0.planted > 0 }).min(by: worstFirst) {
            lines.append(
                "worst class: \(worst.kind.rawValue)"
                    + " (recall \(String(format: "%.3f", worst.recall)))")
        }
        let covered = Set(scores.map(\.kind))
        let notCovered = DeIdEvalCorpus.coveredClasses.filter { !covered.contains($0) }
        let listed = notCovered.isEmpty
            ? "none" : notCovered.map(\.rawValue).joined(separator: ", ")
        lines.append("not yet covered: \(listed).")
        lines.append(
            "Unlabeled person names outside the roster are not planted — the v0"
                + " detectors do not own them (they arrive with the v1 NER pass);"
                + " reported here rather than hidden.")
        return lines.joined(separator: "\n")
    }

    /// Total order for the worst-class pick: lowest recall first, then most
    /// planted, then class name — deterministic even under full ties.
    private func worstFirst(_ lhs: ClassScore, _ rhs: ClassScore) -> Bool {
        if lhs.recall != rhs.recall { return lhs.recall < rhs.recall }
        if lhs.planted != rhs.planted { return lhs.planted > rhs.planted }
        return lhs.kind.rawValue < rhs.kind.rawValue
    }

    private func pad(_ s: String, _ width: Int) -> String {
        s + String(repeating: " ", count: max(1, width - s.count))
    }

    private func cell(_ n: Int) -> String {
        String(format: "%7d", n)
    }
}

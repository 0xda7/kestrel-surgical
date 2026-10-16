// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

// Mission 4.3 — the EULA acceptance flow. The terms the sheet presents
// are a FAITHFUL SUMMARY of the shipped engineering template
// (docs/LEGAL/EULA-TEMPLATE.md), rendered as SurgeonKit data so the
// check gate can pin the correspondence section-by-section — the app
// never paraphrases legal text on its own. Acceptance is RECORDED,
// never assumed: a JSON record on this machine names the template
// version, the UTC instant, and who accepted, written only when the
// surgeon presses Accept and believed only when the record on disk
// says so (a newer template version re-presents honestly; a damaged
// record reads as not-accepted, never as a crash). The gate is
// independent of licensing: an unlicensed machine works in
// trial-equivalent mode after acceptance, and a licensed machine
// still meets the EULA first — fail-open-to-trial is about licenses,
// not about consent.

/// The EULA the app presents: the shipped template's terms, summarized
/// faithfully, plus the honesty the template itself carries (it is an
/// engineering template pending counsel review) and the pointer to the
/// third-party notices. English data, like engine refusals — legal
/// text is not chrome; the sheet's chrome around it is bilingual.
public enum EULATerms {
    /// The shipped template this summary renders. A change to the
    /// template's version line bumps this constant and every machine
    /// re-presents the EULA honestly (a recorded acceptance of an
    /// older version is not an acceptance of the new terms).
    public static let templateVersion = "2026-10-16"

    /// Where the full template ships (relative to the repository root;
    /// the check gate reads this file to pin the summary's fidelity).
    public static let templateDocumentPath = "docs/LEGAL/EULA-TEMPLATE.md"

    /// Where the third-party notices ship (named by the template's own
    /// restrictions and ownership sections).
    public static let noticeDocumentPath = "LICENSE-NOTICE.md"

    /// The template's own status line, carried verbatim in spirit: the
    /// summary is legal TEXT FROM ENGINEERING, not legal advice, and
    /// says so to the surgeon.
    public static let engineeringDisclaimer =
        "ENGINEERING TEMPLATE — NOT LEGAL ADVICE. This summary renders the shipped EULA template (version \(templateVersion)), drafted to match the product's check-pinned behavior. Qualified counsel must review and finalize the terms before any paid production use."

    /// The shipped LICENSE-NOTICE pointer.
    public static let noticePointer =
        "Third-party components are used under their own notices — see the shipped \(noticeDocumentPath)."

    /// The template's closing truth, as the sheet's last line.
    public static let closingLine =
        "By installing or using the Software, You accept these terms."

    /// The template's sections, summarized faithfully — one entry per
    /// numbered section of docs/LEGAL/EULA-TEMPLATE.md, headings
    /// verbatim. The check gate proves the correspondence.
    public static let sections: [(heading: String, summary: String)] = [
        ("License Grant",
         "Subject to payment and these terms, Licensor grants You a non-exclusive, non-transferable license to install and use the Software on up to the number of Macs covered by Your license key(s), solely for Your own surgical-practice operations."),
        ("License Keys & Term",
         "Validation is offline. Licenses are issued with an expiration date; an absent, invalid, or expired license leaves the Software in a trial-equivalent mode. You may not circumvent license validation or distribute license keys."),
        ("Restrictions",
         "You may not rent, lease, lend, or resell the Software; reverse engineer it except as permitted by law; remove or obscure notices; use it to provide service-bureau or timesharing functionality to third parties; or redistribute embedded third-party components separately."),
        ("Clinical Role — The Binding Truth",
         "The Software is not a medical device and is not FDA-cleared or approved for any diagnostic or treatment purpose. The surgeon is the final clinical authority: every note, code selection, and patient document must be reviewed and accepted or signed by a licensed clinician, solely responsible for its clinical and billing use. Coding assistance is decision support only."),
        ("Data Handling — Local-Only Architecture",
         "The Software runs entirely on Your Mac and transmits no patient data to Licensor or any third party. Records are stored encrypted under a key held in Your machine's Keychain; optional model augmentation runs loopback-only by design; backups and retention of Your data are Your responsibility."),
        ("Ownership",
         "The Software and all intellectual property in it belong to Licensor and its licensors. This Agreement grants a license, not title. Third-party components are used under their own notices (see the LICENSE-NOTICE)."),
        ("Updates & Support",
         "Licensor may provide updates at its discretion. Support terms, if any, are as stated in Your purchase documentation."),
        ("Disclaimer of Warranties",
         "THE SOFTWARE IS PROVIDED \"AS IS\" WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE, ACCURACY OF CLINICAL OR CODING OUTPUT, OR NON-INFRINGEMENT. Output is drafting assistance that requires physician review."),
        ("Limitation of Liability",
         "To the maximum extent permitted by law, Licensor's total liability arising out of or related to this Agreement shall not exceed the fees You paid for the Software in the twelve months preceding the claim; no indirect, incidental, special, consequential, or punitive damages, lost profits, or costs of substitute goods."),
        ("Term & Termination",
         "This Agreement runs until terminated and terminates automatically on breach. On termination You may stop using the Software; Your data remains Yours, on Your machines."),
        ("General",
         "Entire agreement; amendments in writing; unenforceable provisions sever; no assignment without Licensor consent; governing law and venue as finalized by counsel; U.S. Government end users: commercial computer software."),
    ]
}

/// One recorded acceptance: the template version accepted, the UTC
/// instant, and who accepted. This is the whole evidence — there is no
/// implied, inherited, or default acceptance anywhere.
public struct EULAAcceptanceRecord: Sendable, Equatable {
    public let templateVersion: String
    public let acceptedAt: Date
    public let acceptedBy: String

    public init(templateVersion: String, acceptedAt: Date, acceptedBy: String) {
        self.templateVersion = templateVersion
        self.acceptedAt = acceptedAt
        self.acceptedBy = acceptedBy
    }

    /// The record's own ISO-8601 UTC instant, as written and read.
    public var acceptedAtISO8601: String {
        EULAAcceptanceStore.iso.string(from: acceptedAt)
    }
}

/// The per-machine EULA acceptance record: one JSON file in
/// Application Support. Reading is truth-from-disk (nothing in memory
/// counts); writing is the only path that creates acceptance; a record
/// that is absent, damaged, or for a different template version is NOT
/// an acceptance — the app re-presents. Local-only (ADR-003).
public enum EULAAcceptanceStore {
    /// The record's file name inside the store directory.
    public static let recordFilename = "eula-acceptance.json"

    static let iso = ISO8601DateFormatter()

    /// The product's per-user support root, beside the case store's
    /// backups and the license file.
    public static func defaultDirectory() -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Kestrel Surgical", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        return support
    }

    private static func recordURL(_ directory: URL) -> URL {
        directory.appendingPathComponent(recordFilename, isDirectory: false)
    }

    /// The recorded acceptance, or nil when none exists or the record
    /// cannot be parsed. A damaged record reads as not-accepted —
    /// refuse, don't guess; never a crash.
    public static func acceptanceRecord(at directory: URL) -> EULAAcceptanceRecord? {
        struct Wire: Decodable {
            let templateVersion: String
            let acceptedAt: String
            let acceptedBy: String
        }
        guard let data = try? Data(contentsOf: recordURL(directory)),
              let wire = try? JSONDecoder().decode(Wire.self, from: data),
              let acceptedAt = iso.date(from: wire.acceptedAt)
        else { return nil }
        return EULAAcceptanceRecord(templateVersion: wire.templateVersion,
                                    acceptedAt: acceptedAt,
                                    acceptedBy: wire.acceptedBy)
    }

    /// Whether THIS machine has accepted the CURRENT template's terms.
    /// Only a readable record whose version equals the shipped
    /// template version says yes — acceptance of an older version, a
    /// damaged file, or nothing at all says no, and the sheet
    /// re-presents.
    public static func isAccepted(at directory: URL) -> Bool {
        guard let record = acceptanceRecord(at: directory) else { return false }
        return record.templateVersion == EULATerms.templateVersion
    }

    /// Record an acceptance. Returns the record only when the write
    /// provably landed (write, then read back from disk); any failure
    /// returns nil and accepts nothing — the caller keeps presenting
    /// the sheet and saying why.
    @discardableResult
    public static func record(acceptedBy: String, at directory: URL, now: Date) -> EULAAcceptanceRecord? {
        struct Wire: Encodable {
            let templateVersion: String
            let acceptedAt: String
            let acceptedBy: String
        }
        let record = EULAAcceptanceRecord(templateVersion: EULATerms.templateVersion,
                                          acceptedAt: now,
                                          acceptedBy: acceptedBy)
        let wire = Wire(templateVersion: record.templateVersion,
                        acceptedAt: iso.string(from: record.acceptedAt),
                        acceptedBy: record.acceptedBy)
        guard let data = try? JSONEncoder().encode(wire) else { return nil }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: recordURL(directory), options: .atomic)
        } catch {
            return nil
        }
        // Truth from disk: the record must read back equal, or nothing
        // was accepted.
        return acceptanceRecord(at: directory) == record ? record : nil
    }

    /// Remove the record (checks and drills; the machine returns to
    /// not-accepted, honestly).
    public static func remove(at directory: URL) {
        try? FileManager.default.removeItem(at: recordURL(directory))
    }
}

// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

// PS-3 — THE EYES (part 1): the standardized photo protocol catalog.
// Photos are the plastic surgeon's clinical record and their biggest
// liability; the doctrine's answer is a NAMED angle set per procedure
// class so every case carries the same views, captured in the same
// order, filed under the case's own custody.
//
// This file is DATA, not chrome: each angle carries a stable, de-
// identified FILE code (what file names are built from — never a
// patient name) and the AppChrome key that names it for the surgeon in
// the app's live language. An unknown procedure class REFUSES by name —
// the sheet never guesses a protocol.

import Foundation

/// One standardized capture angle: the file code (de-identified, what
/// custody names photos with) plus the chrome key that renders the
/// surgeon-facing name in either language.
public struct PhotoProtocolAngle: Equatable, Sendable {
    public let code: String
    public let nameKey: AppChromeKey

    public init(code: String, nameKey: AppChromeKey) {
        self.code = code
        self.nameKey = nameKey
    }
}

/// The named angle set for one procedure class.
public struct PhotoProtocol: Equatable, Sendable {
    /// Stable class identifier ("breast", "rhinoplasty", …).
    public let id: String
    /// The chrome key naming the procedure class for the surgeon.
    public let classNameKey: AppChromeKey
    /// The ordered angle checklist, capture order included.
    public let angles: [PhotoProtocolAngle]

    public init(id: String, classNameKey: AppChromeKey, angles: [PhotoProtocolAngle]) {
        self.id = id
        self.classNameKey = classNameKey
        self.angles = angles
    }
}

public enum PhotoProtocolCatalog {

    public static let breast = PhotoProtocol(
        id: "breast",
        classNameKey: .photoClassBreast,
        angles: [
            PhotoProtocolAngle(code: "FR", nameKey: .photoAngleFrontal),
            PhotoProtocolAngle(code: "LOBL", nameKey: .photoAngleLeftOblique),
            PhotoProtocolAngle(code: "ROBL", nameKey: .photoAngleRightOblique),
            PhotoProtocolAngle(code: "LLAT", nameKey: .photoAngleLeftLateral),
            PhotoProtocolAngle(code: "RLAT", nameKey: .photoAngleRightLateral),
        ])

    public static let rhinoplasty = PhotoProtocol(
        id: "rhinoplasty",
        classNameKey: .photoClassRhinoplasty,
        angles: [
            PhotoProtocolAngle(code: "FR", nameKey: .photoAngleFrontal),
            PhotoProtocolAngle(code: "LLAT", nameKey: .photoAngleLeftLateral),
            PhotoProtocolAngle(code: "RLAT", nameKey: .photoAngleRightLateral),
            PhotoProtocolAngle(code: "LOBL", nameKey: .photoAngleLeftOblique),
            PhotoProtocolAngle(code: "ROBL", nameKey: .photoAngleRightOblique),
            PhotoProtocolAngle(code: "BASE", nameKey: .photoAngleBase),
        ])

    public static let face = PhotoProtocol(
        id: "face",
        classNameKey: .photoClassFace,
        angles: [
            PhotoProtocolAngle(code: "FR", nameKey: .photoAngleFrontal),
            PhotoProtocolAngle(code: "LPRO", nameKey: .photoAngleLeftProfile),
            PhotoProtocolAngle(code: "RPRO", nameKey: .photoAngleRightProfile),
            PhotoProtocolAngle(code: "LOBL", nameKey: .photoAngleLeftOblique),
            PhotoProtocolAngle(code: "ROBL", nameKey: .photoAngleRightOblique),
        ])

    public static let hand = PhotoProtocol(
        id: "hand",
        classNameKey: .photoClassHand,
        angles: [
            PhotoProtocolAngle(code: "BDORS", nameKey: .photoAngleBilateralDorsal),
            PhotoProtocolAngle(code: "BPALM", nameKey: .photoAngleBilateralPalmar),
        ])

    public static let all: [PhotoProtocol] = [breast, rhinoplasty, face, hand]

    /// The protocol for a procedure class id, or nil when the class is
    /// unknown — the caller refuses, naming what was asked.
    public static func photoProtocol(forClass id: String) -> PhotoProtocol? {
        all.first { $0.id == id }
    }

    /// The refusal sentence for an unknown procedure class: names the
    /// asked-for class, never guesses a protocol. Deterministic core
    /// vocabulary (the store-refusal doctrine): English, check-pinned.
    public static func unknownClassRefusal(_ id: String) -> String {
        let asked = id.trimmingCharacters(in: .whitespacesAndNewlines)
        let named = asked.isEmpty ? "(empty)" : asked
        return "No photo protocol exists for procedure class '\(named)'. Nothing was filed; pick a cataloged protocol."
    }
}

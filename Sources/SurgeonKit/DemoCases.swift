// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

/// One synthetic demonstration case: everything the Dictate screen needs
/// to load a complete, walkable story. The dictations reuse the same
/// fictional ranges the check fixtures and the sample dictation use (Dr.
/// Synth, the 555-01xx phone block, the 555-01 SSN prefix, reserved-style
/// lot numbers) — synthetic by construction, verifiable by check, and
/// carrying no real person or identifier anywhere.
public struct DemoCase: Sendable, Equatable {
    /// Stable id; also the Demo/ file basename.
    public let id: String
    /// Short menu label.
    public let title: String
    /// One line: what this case demonstrates.
    public let summary: String
    /// The dictation text itself.
    public let dictation: String

    public init(id: String, title: String, summary: String, dictation: String) {
        self.id = id
        self.title = title
        self.summary = summary
        self.dictation = dictation
    }
}

/// The five bundled demo cases, spanning the library's laterality kinds
/// (required-bilateral, required-left, none, required-right), the implant
/// and tourniquet declarations, both advisory paths (coded suggestion and
/// component-coded refusal), and the patient-comms covered set — so a
/// design partner can walk every surface of the product from five files.
public enum DemoCases {
    public static var all: [DemoCase] {
        [
            DemoCase(
                id: "augmentation-bilateral",
                title: "Bilateral breast augmentation",
                summary: "Implants, lot numbers, and a CPT suggestion with the bilateral modifier",
                dictation: """
                    This is Dr. Synth dictating. Preoperative diagnosis: bilateral mammary hypoplasia. \
                    Postoperative diagnosis: same. We proceeded with bilateral breast augmentation. \
                    Three hundred fifty cc — dictated as 350 cc — high profile silicone gel implants \
                    from Mentor, lot number SY7N421, were placed in the subpectoral plane. \
                    Estimated blood loss was approximately 75 mL. There were no complications. \
                    Dressing: steri-strips and a surgical bra. The patient was discharged home. \
                    Contact at SSN 555-01-2345 or phone (555) 010-2345 for follow-up.
                    """),
            DemoCase(
                id: "carpal-tunnel-left",
                title: "Left carpal tunnel release",
                summary: "Required laterality plus the tourniquet-time field",
                dictation: """
                    This is Dr. Synth dictating. Preoperative diagnosis: left carpal tunnel syndrome. \
                    Postoperative diagnosis: same. We performed a left carpal tunnel release. \
                    Tourniquet time was 45 minutes. The transverse carpal ligament was divided \
                    under direct vision and the median nerve was decompressed. \
                    Estimated blood loss was 5 mL. There were no complications. \
                    Dressing: soft compressive bandage. The patient was discharged home. \
                    Follow-up at phone (555) 010-2810.
                    """),
            DemoCase(
                id: "septorhinoplasty",
                title: "Septorhinoplasty",
                summary: "A midline procedure — and a component-coded CPT refusal, by design",
                dictation: """
                    This is Dr. Synth dictating. Preoperative diagnosis: deviated nasal septum with dorsal hump. \
                    Postoperative diagnosis: same. We proceeded with septorhinoplasty. \
                    The septum was straightened and the dorsal hump was reduced. \
                    Estimated blood loss was 30 mL. There were no complications. \
                    Dressing: nasal splint and tape. The patient was discharged home.
                    """),
            DemoCase(
                id: "diep-flap-left",
                title: "Left DIEP flap reconstruction",
                summary: "Microsurgical breast reconstruction with a laterality-modified code",
                dictation: """
                    This is Dr. Synth dictating. Preoperative diagnosis: left breast status post mastectomy, \
                    desiring autologous reconstruction. Postoperative diagnosis: same. \
                    We performed a left DIEP flap breast reconstruction. The deep inferior epigastric \
                    perforators were dissected with a small cuff of fascia and anastomosed to the \
                    internal mammary vessels. Estimated blood loss was 150 mL. \
                    There were no complications. Dressing: abdominal binder and surgical bra. \
                    The patient was discharged home on 03/14/2026. Follow-up at phone (555) 010-3004.
                    """),
            DemoCase(
                id: "skin-lesion-right",
                title: "Right forearm lesion excision",
                summary: "A quick local case — laterality required, coding refused as component-coded",
                dictation: """
                    This is Dr. Synth dictating. Preoperative diagnosis: right forearm skin lesion, \
                    suspicious for atypical nevus. Postoperative diagnosis: same. \
                    We performed an excision of lesion with primary closure. The specimen was sent \
                    for pathology. Estimated blood loss was 5 mL. There were no complications. \
                    Dressing: adhesive strips and a pressure dressing. The patient was discharged home.
                    """),
        ]
    }

    /// The demo case with this id, or nil — never a closest-match guess.
    public static func find(id: String) -> DemoCase? {
        all.first { $0.id == id }
    }
}

// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

// Mission 2.5 — medical vocabulary biasing for on-device recognition.
// The recognizer is told what to listen for: every procedure name and
// synonym in the fifty-procedure library, plus the surgical and
// anatomical vocabulary the library's notes actually use, so "subpectoral"
// and "septorhinoplasty" are words the model has seen before the surgeon
// says them.
//
// Honest boundary, stated up front: `contextualStrings` on
// `SFSpeechAudioBufferRecognitionRequest` is a best-effort HINT, not a
// guarantee. Apple documents no measurable accuracy claim for it, the
// on-device recognizer weights it more weakly than the server one (which
// this product never uses), and no fixture in this repository can prove
// an audio-level improvement — that would need live speech in a harness
// with a microphone. What CAN be pinned, and is: the vocabulary is built
// deterministically from the whole library (all names, all synonyms)
// plus a documented common-terms list, and the dictation controller
// actually attaches it to every recognition request it opens. The
// mission's acceptance is the honest-documented-attempt path, and this
// file is that attempt, stated plainly.

/// The recognition-biasing vocabulary: procedure-library terms plus
/// common surgical/anatomical vocabulary, deterministically ordered.
public enum MedicalVocabulary {

    /// The full bias list handed to the recognizer's contextual-strings
    /// hint. Built from the procedure library (every name, every
    /// synonym — recognition hears "breast aug" as often as the formal
    /// name) plus `commonSurgicalTerms`; deduplicated and sorted so the
    /// list is byte-stable across runs and machines.
    public static let contextualStrings: [String] = {
        var terms: Set<String> = []
        for procedure in ProcedureLibrary.all {
            terms.insert(procedure.name)
            for synonym in procedure.synonyms {
                terms.insert(synonym)
            }
        }
        for term in commonSurgicalTerms {
            terms.insert(term)
        }
        return terms.sorted()
    }()

    /// Common surgical and anatomical terms the library's notes use
    /// beyond the procedure names themselves — operative vocabulary,
    /// approaches, and instruments that recognition routinely mangles
    /// ("laparoscopic cholecystectomy" arriving as "laparoscopic
    /// colesystectomy"). Curated and fixed; lowercase except where the
    /// eponym capitalizes itself (Mohs).
    static let commonSurgicalTerms: [String] = [
        "adenoidectomy",
        "anastomosis",
        "appendectomy",
        "arthroplasty",
        "arthroscopy",
        "capsulorrhaphy",
        "carpal tunnel",
        "cerclage",
        "cholecystectomy",
        "craniotomy",
        "curettage",
        "debridement",
        "dermabrasion",
        "discectomy",
        "electrocautery",
        "fasciectomy",
        "hemostasis",
        "herniorrhaphy",
        "laminectomy",
        "laparoscopic",
        "lithotripsy",
        "mammary hypoplasia",
        "Mohs",
        "myringotomy",
        "osteotomy",
        "panniculectomy",
        "parotidectomy",
        "submandibular",
        "subpectoral",
        "stapedectomy",
        "sternocleidomastoid",
        "subcutaneous",
        "sialadenectomy",
        "tenosynovectomy",
        "thoracostomy",
        "thyroplasty",
        "tonsillectomy",
        "tourniquet",
        "uvulopalatopharyngoplasty",
    ]
}

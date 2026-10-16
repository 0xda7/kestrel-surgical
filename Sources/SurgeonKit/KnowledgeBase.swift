// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

/// One bundled patient-education document: a stable id, a display title,
/// and titled sections of authored prose. Tuples in `sections` block
/// synthesized `Equatable`, so conformance is hand-written.
public struct KnowledgeDocument: Sendable, Equatable, Identifiable {
    /// Stable slug, e.g. `"abdominoplasty"`. Never reused, never renamed.
    public let id: String
    public let title: String
    public let sections: [(heading: String, body: String)]

    public init(id: String, title: String, sections: [(heading: String, body: String)]) {
        self.id = id
        self.title = title
        self.sections = sections
    }

    public static func == (lhs: KnowledgeDocument, rhs: KnowledgeDocument) -> Bool {
        lhs.id == rhs.id && lhs.title == rhs.title
            && lhs.sections.count == rhs.sections.count
            && zip(lhs.sections, rhs.sections).allSatisfy {
                $0.heading == $1.heading && $0.body == $1.body
            }
    }
}

/// A verbatim pointer into the corpus: which document, which section, and
/// the exact excerpt quoted. The excerpt is always a substring of the cited
/// section's body — never generated prose.
public struct Citation: Sendable, Equatable {
    public let documentID: String
    public let heading: String
    public let excerpt: String

    public init(documentID: String, heading: String, excerpt: String) {
        self.documentID = documentID
        self.heading = heading
        self.excerpt = excerpt
    }
}

/// The only two results `KnowledgeBase.ask` can produce. `.abstained` is a
/// first-class answer, not an error: its reason names what was missing, and
/// G4 (zero hallucination on unanswerable questions) is enforced by
/// returning it whenever the corpus cannot support a cited answer.
public enum KnowledgeAnswer: Sendable, Equatable {
    case answered(summary: String, citations: [Citation])
    case abstained(reason: String)
}

/// Offline knowledge base v0 (E6 pulled forward): deterministic retrieval
/// with citations over a bundled, product-authored corpus. No embeddings,
/// no LLM, no network — the same question yields the same answer forever.
///
/// Retrieval v0, in full:
///
/// 1. Safety rail. Any question whose words include `mg` (bare or glued to
///    a number, e.g. `500mg`), `dose(s)`, `dosage(s)`, or `milligram(s)`
///    abstains immediately: this corpus never discusses medicine strength
///    or timing, and dosage questions must reach a clinician, not a score.
/// 2. Normalize. Lowercase; split on non-alphanumeric characters; drop
///    single characters, pure numbers, and stopwords; fold plurals
///    (`weights` → `weight`, `activities` → `activity`).
/// 3. Score. Every section is scored by weighted term overlap: a query term
///    found in the section heading counts `headingWeight`, in the body
///    `bodyWeight`. Coverage = score ÷ (terms × headingWeight).
/// 4. Abstain. If no query term hits the corpus at all, or the best
///    section's coverage is below `answerCoverageThreshold`, the result is
///    `.abstained` naming the missing terms — never a best-effort guess.
/// 5. Answer. The top section's sentences are ranked by how many question
///    terms each contains; the best `maxAnswerSentences` (in original
///    reading order) become the cited excerpts, and the summary is those
///    excerpts joined — every character of it citable.
public enum KnowledgeBase {

    // MARK: - Corpus

    /// The bundled corpus, in stable order. Product-authored,
    /// public-domain-level peri-operative education: recovery expectations,
    /// wound care, activity, and warning signs. No medicine strengths, no
    /// diagnosis, no treatment recommendations — educational framing only.
    public static var documents: [KnowledgeDocument] { corpus }

    /// One-click example questions the app's knowledge surface offers.
    /// Pinned here — not in the view — so the check gate can hold them to
    /// the corpus: every suggestion must be answerable with citations. The
    /// surface demonstrates abstention only when a clinician's own question
    /// demands it, never by offering a broken example.
    public static let suggestedQuestions: [String] = [
        "when can I lift weights after a tummy tuck",
        "how do I care for my scar",
        "when can I return to work after carpal tunnel release",
        "what are warning signs after breast augmentation",
        "how do I prepare for surgery",
    ]

    // MARK: - Asking

    /// Answer a patient-style question from the bundled corpus, or abstain
    /// with a reason naming what was missing. Deterministic and pure: no
    /// clock, no randomness, no dictionary-order dependence.
    public static func ask(_ question: String) -> KnowledgeAnswer {
        ask(question, over: corpus)
    }

    /// The same deterministic retrieval over ANY corpus in the bundled
    /// format — the seam the CorpusManager (mission 3.4) passes the
    /// combined corpus through: bundled documents first (stable order),
    /// then imported documents in add order. Over the bundled corpus the
    /// result is identical to `ask(_:)` by construction — one code path,
    /// one corpus order, unchanged thresholds, stopwords, sentence
    /// logic, and abstention copy.
    static func ask(_ question: String, over documents: [KnowledgeDocument]) -> KnowledgeAnswer {
        if hasDosageTerm(question) {
            return .abstained(reason:
                "This knowledge base never answers questions about medicine " +
                "strength or timing, including anything mentioning 'mg', " +
                "'dose', or 'dosage'. Medication questions must go to your " +
                "surgical team or pharmacist — Kestrel declines for safety " +
                "and will not guess.")
        }

        let queryTerms = indexedTerms(in: question)
        guard !queryTerms.isEmpty else {
            return .abstained(reason:
                "The question contains no terms the knowledge base can " +
                "search for. Name a procedure or a topic — for example " +
                "recovery, activity, wound care, or warning signs — and " +
                "try again.")
        }

        var bestIndex = -1
        var bestScore = 0.0
        var bestMatched: Set<String> = []
        var anyHit = false
        for (index, section) in sectionIndexes(in: documents).enumerated() {
            var score = 0.0
            var matched = Set<String>()
            for term in queryTerms {
                if section.headingTerms.contains(term) {
                    score += headingWeight
                    matched.insert(term)
                    anyHit = true
                } else if section.bodyTerms.contains(term) {
                    score += bodyWeight
                    matched.insert(term)
                    anyHit = true
                }
            }
            if bestIndex < 0 || score > bestScore {
                bestIndex = index
                bestScore = score
                bestMatched = matched
            }
        }

        guard anyHit else {
            let list = queryTerms.map { "'\($0)'" }.joined(separator: ", ")
            return .abstained(reason:
                "None of the question's terms (\(list)) appear anywhere in " +
                "the bundled patient-education corpus. Kestrel answers only " +
                "from its bundled documents and declines to guess; ask your " +
                "surgical team, or try a covered topic such as recovery, " +
                "activity, or wound care.")
        }

        let coverage = bestScore / (Double(queryTerms.count) * headingWeight)
        guard coverage >= answerCoverageThreshold else {
            let missing = queryTerms
                .filter { !bestMatched.contains($0) }
                .map { "'\($0)'" }.joined(separator: ", ")
            return .abstained(reason:
                "The bundled corpus only partly covers this question: its " +
                "best section matched \(Int(coverage * 100)) percent of the " +
                "question's terms, below the \(Int(answerCoverageThreshold * 100)) " +
                "percent answer threshold, and no section addresses " +
                "\(missing) directly. Kestrel declines to answer from " +
                "partial matches — ask your surgical team.")
        }

        let section = sectionIndexes(in: documents)[bestIndex]
        let sentenceList = sentences(in: sectionBody(section, in: documents))
        let candidates = sentenceList.enumerated().map { pair -> (index: Int, hits: Int) in
            let terms = Set(indexedTerms(in: sentenceList[pair.offset]))
            return (pair.offset, queryTerms.filter { terms.contains($0) }.count)
        }
        let chosen = candidates
            .sorted { $0.hits == $1.hits ? $0.index < $1.index : $0.hits > $1.hits }
            .prefix(maxAnswerSentences)
            .sorted { $0.index < $1.index }
        let excerpts = chosen.map { sentenceList[$0.index] }
        let citations = excerpts.map {
            Citation(documentID: section.documentID, heading: section.heading, excerpt: $0)
        }
        // The summary is the excerpts themselves, joined — the product never
        // generates prose it cannot cite.
        return .answered(summary: excerpts.joined(separator: " "), citations: citations)
    }

    // MARK: - Calibration

    /// The coverage ratio a section must reach before `ask` will answer at
    /// all. Coverage is the fraction of the question's indexable terms
    /// found in one section, with a heading hit worth full weight (2.0) and
    /// a body hit half (1.0).
    ///
    /// Calibration (2026-10-13, v0 corpus): on-topic patient questions name
    /// their topic, so the section heading alone supplies half the weight
    /// and measured coverage lands at 0.6–1.0 ("when can I lift weights
    /// after a tummy tuck" → 0.75; "how do I care for my scar" → 1.0).
    /// Off-topic and adjacent-topic questions match at most one incidental
    /// term ("tell me about hip replacement recovery" → 0.25) — they never
    /// name a covered heading.
    ///
    /// Recalibrated 0.5 → 0.6 (2026-10-15) on G4 evidence: the G4 harness's
    /// 100-question set caught "how long does cataract surgery take" being
    /// answered at exactly 0.50 — one generic heading word ("surgery" in a
    /// patient-safety heading) plus one incidental body word ("take") is an
    /// incidental half-match, and answering from it quotes a section that
    /// does not address the question: a G4 hallucination. The answerable
    /// G4 band measures 0.6–1.0 when questions name their topic; the
    /// incidental band measures ≤ 0.5, so 0.6 separates them. A genuinely
    /// on-topic question diluted with many uncovered words can also land at
    /// 0.5 and will abstain — the designed safe answer under
    /// refuse-rather-than-guess, and the reason question wording that names
    /// its topic is what the corpus is calibrated for. G4 makes
    /// hallucination on unanswerable questions intolerable: when in doubt
    /// v0 abstains. Recalibrate upward (never down) if the corpus grows.
    public static let answerCoverageThreshold: Double = 0.6

    /// Heading hits count double: headings are authored topic labels, so a
    /// term found there is worth two body mentions.
    private static let headingWeight = 2.0
    private static let bodyWeight = 1.0

    /// How many sentences an answer may quote, maximum.
    private static let maxAnswerSentences = 3

    // MARK: - Dosage safety rail

    private static let dosageTerms: Set<String> = [
        "mg", "mgs", "mcg", "milligram", "milligrams",
        "dose", "doses", "dosage", "dosages",
    ]

    private static func hasDosageTerm(_ question: String) -> Bool {
        rawTokens(in: question).contains { token in
            if dosageTerms.contains(token) { return true }
            guard token.hasSuffix("mg") else { return false }
            let prefix = String(token.dropLast(2))
            return !prefix.isEmpty && prefix.allSatisfy(\.isNumber)
        }
    }

    // MARK: - Normalization

    /// Words too common to discriminate between sections. Question words,
    /// articles, pronouns, auxiliaries, prepositions — content words like
    /// lift, work, sleep, scar, and swelling are deliberately kept.
    private static let stopwords: Set<String> = [
        "a", "an", "the", "and", "or", "but", "if", "then", "so", "than",
        "that", "this", "these", "those", "there", "here", "when", "where",
        "what", "which", "who", "whom", "whose", "why", "how", "all", "any",
        "both", "each", "few", "more", "most", "other", "some", "such",
        "no", "nor", "not", "only", "own", "same", "too", "very", "can",
        "cannot", "could", "may", "might", "must", "shall", "should",
        "will", "would", "do", "does", "did", "doing", "done", "have",
        "has", "had", "having", "i", "me", "my", "mine", "myself", "we",
        "us", "our", "ours", "you", "your", "yours", "he", "him", "his",
        "she", "her", "hers", "it", "its", "they", "them", "their",
        "theirs", "am", "is", "are", "was", "were", "be", "been", "being",
        "at", "by", "for", "from", "in", "into", "of", "off", "on", "onto",
        "out", "over", "under", "up", "down", "again", "further", "once",
        "about", "above", "below", "between", "during", "before", "after",
        "to", "with", "without", "within", "as", "until", "while",
        "because", "get", "got", "getting", "long", "much", "many", "also",
        "just", "ever", "never", "always", "okay", "please", "thanks",
        "thank", "hi", "hello",
    ]

    /// Split on any non-alphanumeric character: "500mg" stays one token,
    /// "mg." becomes "mg", "tummy-tuck" becomes two tokens.
    private static func rawTokens(in text: String) -> [String] {
        text.lowercased()
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }

    /// The question's indexable terms: raw tokens minus single characters,
    /// pure numbers, and stopwords, then plural-folded, deduplicated in
    /// first-occurrence order (that order is the only order anywhere in
    /// retrieval — never dictionary or set order).
    private static func indexedTerms(in text: String) -> [String] {
        var seen = Set<String>()
        var terms: [String] = []
        for token in rawTokens(in: text)
        where token.count >= 2 && !token.allSatisfy(\.isNumber) && !stopwords.contains(token) {
            let term = stem(token)
            if seen.insert(term).inserted {
                terms.append(term)
            }
        }
        return terms
    }

    /// Plural fold: `weights` → `weight`, `activities` → `activity`.
    /// Terminal `ss` (`dress`), `us` (`status`), and `is` (`dermatitis`)
    /// are left alone. Applied symmetrically to questions and corpus, so
    /// singular/plural mismatches cannot cost a match.
    private static func stem(_ term: String) -> String {
        if term.count > 4, term.hasSuffix("ies") {
            return String(term.dropLast(3)) + "y"
        }
        if term.count > 3, term.hasSuffix("s"), !term.hasSuffix("ss"),
           !term.hasSuffix("us"), !term.hasSuffix("is") {
            return String(term.dropLast())
        }
        return term
    }

    // MARK: - Section index

    /// One scored unit: a section's stemmed heading and body term sets.
    /// Built in corpus order — array order only, never set order.
    private struct SectionIndex {
        let documentID: String
        let heading: String
        let headingTerms: Set<String>
        let bodyTerms: Set<String>
    }

    /// The passed corpus's section index, in document order. Built per
    /// call so the same builder serves the bundled corpus and the
    /// CorpusManager's combined corpus — identical behavior by
    /// construction, array order only, never set order.
    private static func sectionIndexes(in documents: [KnowledgeDocument]) -> [SectionIndex] {
        documents.flatMap { document in
            document.sections.map { section in
                SectionIndex(documentID: document.id,
                             heading: section.heading,
                             headingTerms: Set(indexedTerms(in: section.heading)),
                             bodyTerms: Set(indexedTerms(in: section.body)))
            }
        }
    }

    private static func sectionBody(_ section: SectionIndex, in documents: [KnowledgeDocument]) -> String {
        documents.first { $0.id == section.documentID }?
            .sections.first { $0.heading == section.heading }?.body ?? ""
    }

    // MARK: - Sentences

    /// Matches one sentence: any run of non-terminal characters plus its
    /// closing punctuation. Corpus bodies are authored without
    /// abbreviations, so `.`, `!`, `?` only end sentences.
    private static let sentencePattern =
        NSRegularExpression.literal(pattern: "[^.!?\\n]+[.!?]*")

    /// Split a section body into sentences, verbatim slices of the body.
    private static func sentences(in body: String) -> [String] {
        sentencePattern
            .matches(in: body, range: NSRange(body.startIndex..., in: body))
            .compactMap { Range($0.range, in: body) }
            .map { String(body[$0]).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    // MARK: - The bundled corpus (8 documents, product-authored)

    private static let corpus: [KnowledgeDocument] = [
        KnowledgeDocument(
            id: "breast-augmentation",
            title: "Breast Augmentation (Augmentation Mammoplasty)",
            sections: [
                ("What breast augmentation is",
                 "Breast augmentation is a cosmetic procedure that makes the breasts larger using implants or transferred fat. " +
                 "Some people choose it to restore breast volume after pregnancy, weight change, or aging. " +
                 "Every surgical plan is made together with a board-certified plastic surgeon. " +
                 "This article is general education, not personal medical advice."),
                ("Recovery after breast augmentation",
                 "Most people feel sore and tired for the first few days after breast augmentation. " +
                 "Swelling and bruising are common and usually improve over the first two weeks. " +
                 "Many people return to desk work one to two weeks after surgery, when their surgeon agrees. " +
                 "Full recovery of energy and comfort often takes several weeks, and results settle over a few months."),
                ("Activity and exercise after breast augmentation",
                 "Short, gentle walks are encouraged right away to help circulation. " +
                 "Avoid heavy lifting and strenuous upper-body exercise for the first several weeks, as your surgical team advises. " +
                 "Supportive garments or a soft bra are often suggested during early healing. " +
                 "Ease back into exercise gradually and stop if the chest feels tight or painful."),
                ("Warning signs after breast augmentation",
                 "Contact the surgical office for new fever, worsening redness, or drainage from the incisions. " +
                 "Increasing pain, swelling on one side only, or a firm, warm breast should also be checked the same day. " +
                 "Chest pain with shortness of breath needs urgent medical care right away. " +
                 "When in doubt, call the office — early questions are always welcome."),
            ]),
        KnowledgeDocument(
            id: "breast-reduction",
            title: "Breast Reduction (Reduction Mammoplasty)",
            sections: [
                ("What breast reduction is",
                 "Breast reduction removes extra breast tissue, fat, and skin to make the breasts smaller and lighter. " +
                 "Many people seek relief from back, neck, and shoulder discomfort caused by heavy breasts. " +
                 "The surgery also lifts the breasts into a higher, more comfortable position. " +
                 "A board-certified plastic surgeon tailors the plan to each person's body and goals."),
                ("Recovery after breast reduction",
                 "The chest feels sore and tight for the first week or two after breast reduction. " +
                 "Dressings and any drains are managed by the surgical team and removed at a follow-up visit. " +
                 "Most people return to light daily routines within two to three weeks. " +
                 "Tiredness fades as the body heals, and the breasts settle into their new shape over months."),
                ("Activity and exercise after breast reduction",
                 "Gentle walking starts on the day of surgery or the day after. " +
                 "Avoid heavy lifting, pushing, and strenuous exercise until the surgeon clears them, often after several weeks. " +
                 "A supportive bra worn around the clock helps comfort during early healing. " +
                 "Return to sports slowly, beginning with low-impact activity."),
                ("Warning signs after breast reduction",
                 "Call the office for fever, spreading redness, warmth, or pus at an incision. " +
                 "New one-sided swelling, severe pain, or a bad smell from a wound needs prompt attention. " +
                 "Nipple or skin color changes that look dark or dusky should be reported right away. " +
                 "Urgent symptoms, such as chest pain or trouble breathing, call for emergency care."),
            ]),
        KnowledgeDocument(
            id: "mastopexy",
            title: "Breast Lift (Mastopexy)",
            sections: [
                ("What a breast lift is",
                 "A breast lift, or mastopexy, raises and reshapes breasts that have sagged after pregnancy, weight change, or aging. " +
                 "The nipple and areola are moved to a higher position, and extra skin is removed. " +
                 "A lift alone does not make the breasts noticeably larger. " +
                 "Surgeons sometimes combine the lift with implants or a reduction, based on each person's goals."),
                ("Recovery after a breast lift",
                 "Expect soreness, swelling, and bruising for the first one to two weeks after a breast lift. " +
                 "Most people sleep better with extra pillows that keep the chest slightly raised. " +
                 "Stitches are often absorbable, and follow-up care is explained by the surgical team. " +
                 "Many people feel ready for light activities within two weeks."),
                ("Activity after a breast lift",
                 "Walk early and often, but keep arm movements gentle for the first weeks. " +
                 "Avoid lifting anything heavier than a small bag until the surgeon allows more. " +
                 "Strenuous exercise, swimming, and heavy housework usually wait several weeks. " +
                 "Return to activity in steps, guided by comfort and the surgical team's advice."),
                ("Warning signs after a breast lift",
                 "Report fever, increasing pain, or spreading redness along the incisions to the surgical office. " +
                 "Incisions that open, drain fluid, or bleed steadily need to be seen promptly. " +
                 "Any dark or dusky skin near the nipple or incisions is urgent. " +
                 "For chest pain or shortness of breath, seek emergency care immediately."),
            ]),
        KnowledgeDocument(
            id: "rhinoplasty-septorhinoplasty",
            title: "Nose Surgery (Rhinoplasty and Septorhinoplasty)",
            sections: [
                ("What rhinoplasty and septorhinoplasty are",
                 "Rhinoplasty reshapes the nose for appearance, breathing, or both, and is sometimes called a nose job. " +
                 "Septorhinoplasty also straightens the septum, the wall between the nostrils, to improve airflow through the nose. " +
                 "Surgery plans differ from person to person and are set with a board-certified surgeon. " +
                 "This article offers general education, not personal medical advice."),
                ("Recovery in the first weeks after nose surgery",
                 "A splint or cast protects the nose for about the first week after surgery. " +
                 "Swelling and bruising around the nose and eyes are common and improve over one to two weeks. " +
                 "Sleeping with the head raised helps swelling settle. " +
                 "Blowing the nose is usually discouraged early on, and the surgical team explains when it is safe."),
                ("Activity after nose surgery",
                 "Walking is fine right away, but avoid exercise that raises the heart rate for the first week or two. " +
                 "Contact sports and activities that could bump the nose wait several weeks to months. " +
                 "Glasses that rest on the nose may need taping or a different support while healing. " +
                 "Sun protection helps the healing skin of the nose over the following months."),
                ("Warning signs after nose surgery",
                 "Call the surgical office for fever, worsening pain, or spreading redness after nose surgery. " +
                 "Steady bleeding that does not settle with light pressure needs prompt attention. " +
                 "A nose that looks suddenly different in shape or feels unusually warm should be checked. " +
                 "Trouble breathing that is new or getting worse deserves an urgent call."),
            ]),
        KnowledgeDocument(
            id: "abdominoplasty",
            title: "Tummy Tuck (Abdominoplasty)",
            sections: [
                ("What a tummy tuck is",
                 "A tummy tuck, called abdominoplasty in medicine, removes extra skin and fat from the belly and tightens stretched abdominal muscles. " +
                 "It is common after pregnancy or major weight loss. " +
                 "The surgery leaves a scar along the lower belly, and its position is planned with the surgeon. " +
                 "A tummy tuck is not a weight-loss method and works best at a stable weight."),
                ("Recovery after a tummy tuck",
                 "The belly feels tight and sore for the first one to two weeks, and walking slightly bent at the waist is common at first. " +
                 "Most people need help at home for the first few days. " +
                 "Short, frequent walks start right away to support healing. " +
                 "Many people return to desk work two to three weeks after surgery, with the surgeon's agreement."),
                ("Activity and lifting after a tummy tuck",
                 "Avoid heavy lifting and straining after a tummy tuck, because the repaired muscles need time to heal. " +
                 "Most surgeons clear patients to return to the gym and lift weights around four to six weeks. " +
                 "Walking is encouraged every day from the start. " +
                 "Core exercises and abdominal workouts come back last, guided by the surgical team."),
                ("Warning signs after a tummy tuck",
                 "Contact the surgical office for fever, spreading redness, or drainage from the incision. " +
                 "New leg swelling, especially on one side, or calf pain should be reported promptly. " +
                 "Pain that worsens instead of improving after the first days deserves a call. " +
                 "Trouble breathing or chest pain needs emergency care right away."),
            ]),
        KnowledgeDocument(
            id: "carpal-tunnel-release",
            title: "Carpal Tunnel Release",
            sections: [
                ("What carpal tunnel release is",
                 "Carpal tunnel release is a surgery that relieves pressure on the median nerve at the wrist. " +
                 "People with carpal tunnel syndrome often feel numbness, tingling, and weakness in the hand and fingers. " +
                 "The surgery creates more room in the carpal tunnel so the nerve can glide freely. " +
                 "It is one of the most common hand surgeries and is generally well tolerated."),
                ("Recovery after carpal tunnel surgery",
                 "The hand and wrist may feel sore, swollen, or stiff for the first few weeks after carpal tunnel surgery. " +
                 "Keeping the hand raised above the heart when resting helps swelling settle. " +
                 "Grip strength usually returns gradually over weeks to months. " +
                 "Stitches come out or dissolve within the first two weeks, as the surgical team arranges."),
                ("Return to work after carpal tunnel release",
                 "Office workers often return to desk work and typing one to two weeks after carpal tunnel release. " +
                 "Jobs with heavy manual labor, vibrating tools, or forceful gripping may need four to six weeks or more. " +
                 "Hand therapy is sometimes prescribed to guide strengthening. " +
                 "The surgical team tailors return-to-work timing to the actual work and the healing hand."),
                ("Warning signs after carpal tunnel surgery",
                 "Call the office for fever, spreading redness, warmth, or drainage at the incision. " +
                 "Numbness that was improving but suddenly returns, or severe new pain, deserves a prompt check. " +
                 "Fingers that look pale, blue, or very swollen should be seen quickly. " +
                 "Any wound that opens needs same-day attention."),
            ]),
        KnowledgeDocument(
            id: "wound-and-scar-care",
            title: "Wound and Scar Care Basics",
            sections: [
                ("Incision care at home",
                 "Keep healing incisions clean and dry, and follow the written wound instructions from the surgical team. " +
                 "Wash hands before and after touching the incision area. " +
                 "Showers are often allowed after a day or two, while soaking, baths, and swimming usually wait longer. " +
                 "Do not scrub incisions or pick at stitches, tape, or scabs."),
                ("Scar care basics",
                 "Scars are a natural part of healing and slowly fade over six months to a year. " +
                 "Once the surgical team approves, gentle massage can help a softening scar stay flat. " +
                 "Protect healing scars from the sun with clothing or sunscreen, because sun exposure can darken them long-term. " +
                 "Silicone sheets or gels are options some teams suggest for maturing scars; ask at a visit."),
                ("How wounds heal",
                 "Wounds close in the first one to two weeks, while stitches hold the edges together. " +
                 "Under the skin, healing tissue keeps gaining strength for many months. " +
                 "Healthy habits support healing: not smoking, eating balanced meals, and following activity guidance. " +
                 "Mild tingling or numbness around a healing scar is common while nerves recover."),
                ("When to call about a wound",
                 "Spreading redness, warmth, swelling, or pus at a wound can signal infection and needs a call. " +
                 "A wound edge that separates, opens, or bleeds steadily should be seen promptly. " +
                 "Fever with a healing wound is a reason to contact the surgical office the same day. " +
                 "Pain that suddenly worsens after the first few days also deserves a check."),
            ]),
        KnowledgeDocument(
            id: "patient-safety-basics",
            title: "Patient Safety Basics",
            sections: [
                ("How to prepare for surgery",
                 "Give the surgical team a complete list of medicines, supplements, and allergies before the operation. " +
                 "Arrange a responsible adult to drive you home and stay with you the first night. " +
                 "Follow the team's instructions about eating and drinking before arriving. " +
                 "Stopping tobacco well before surgery lowers the risk of healing problems."),
                ("Preventing infection",
                 "Clean hands are the simplest protection: wash them before and after touching incisions or dressings. " +
                 "Visitors should not touch the wound area, and pets should stay off healing surfaces. " +
                 "Keep dressings clean, dry, and in place until the team says otherwise. " +
                 "Attend every follow-up visit so healing is checked on schedule."),
                ("Swelling and bruising after surgery",
                 "Mild swelling and bruising are a normal part of healing after most operations. " +
                 "Swelling usually peaks in the first few days and then improves week by week. " +
                 "Holding the treated area raised above heart level when resting helps it settle. " +
                 "Sudden large swelling, or swelling on one side only, is different and should be reported."),
                ("Medicine safety after surgery",
                 "Take every medicine exactly as prescribed, and never start, stop, or change one without the surgical team. " +
                 "Bring all medicine bottles, including supplements, to follow-up visits. " +
                 "Prescription pain medicine can cause sleepiness, so do not drive or sign important papers while taking it. " +
                 "This knowledge base never discusses medicine strength or timing; ask the team or a pharmacist."),
                ("Moving safely at home",
                 "Anesthesia and pain medicine can make the first days at home unsteady. " +
                 "Remove loose rugs, cords, and clutter from walking paths, and use night lights. " +
                 "Stand up slowly to avoid dizziness, and use handrails or a helper when needed. " +
                 "Ask the team exactly when driving is safe again."),
            ]),
    ]
}

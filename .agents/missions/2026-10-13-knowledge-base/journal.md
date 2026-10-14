# Journal — Offline knowledge base v0: cited answers, honest abstention (E6 pulled forward)

Date: 2026-10-13 · Executor: atomic agent · Worktree: `kestrel-surgical-wt-kb`
(branch `factory/knowledge`, base = `main` @ db64089) · NOT COMMITTED
(supervisor gates the merge).

## What shipped

1. **`Sources/SurgeonKit/KnowledgeBase.swift`** (new, LicenseRef-Commercial) —
   `KnowledgeDocument`, `Citation`, `KnowledgeAnswer`
   (`.answered(summary:citations:)` / `.abstained(reason:)`), and the
   `KnowledgeBase` enum: `documents` (the bundled corpus, stable order) and
   `ask(_:)`. Tuples in `KnowledgeDocument.sections` block synthesized
   `Equatable`, so `==` is hand-written (Sendable synthesizes fine). Fully
   offline: no embeddings, no LLM, no network, no clock — a pure function
   from question to answer.
2. **Corpus** — 8 product-authored documents (33 sections, 3–6 sections ×
   3–6 sentences each): breast augmentation, breast reduction, mastopexy,
   rhinoplasty/septorhinoplasty, abdominoplasty, carpal tunnel release,
   wound & scar care basics, patient safety basics.
3. **Checks** — 6 new, all registered in `__checkSet` (see Evidence).

## Threshold calibration note (DoD)

`answerCoverageThreshold = 0.5`, documented at the constant in code.
Coverage = fraction of the question's indexable terms found in one
section; a heading hit counts 2.0 (headings are authored topic labels),
a body hit 1.0. Measured bands on the v0 corpus:

- **On-topic questions: 0.6–1.0.** "when can I lift weights after a
  tummy tuck" → 0.75; "how do I care for my scar" → 1.0; "when can I
  return to work after carpal tunnel surgery" → 0.9; "how should I
  prepare for surgery" → 1.0.
- **Off-topic / medical-but-absent: ≤ 0.25.** "what stock should I buy"
  → 0.0 (zero corpus hits, its own abstention branch); "tell me about
  hip replacement recovery" → 0.25 (one incidental term, "recovery" —
  measured, not estimated; my pre-authoring guess of 0.33 was wrong
  because "tell" counts in the denominator. The doc comment now states
  the measured value).

0.5 sits in the empty band between them. G4 (zero hallucination on
unanswerable questions) sets the tie-breaking philosophy: when in doubt,
abstain. Standing rule recorded in the doc comment: recalibrate upward
(never down) if the corpus grows.

## Corpus authorship decisions (DoD)

- **Educational framing only (FDA posture).** Recovery expectations,
  wound care, activity, warning signs — the same non-controversial
  peri-operative knowledge level as PatientComms sheets. No dosages, no
  diagnosis, no treatment recommendations. The words
  dose/dosage/mg/milligram never appear in the corpus at all, so the
  dosage rail can never fire on corpus vocabulary.
- **Headings are the retrieval vocabulary.** Since v0 retrieval is
  term overlap with headings weighted 2×, headings were written in the
  patient's own words ("Return to work after carpal tunnel release",
  "How to prepare for surgery", "Activity and lifting after a tummy
  tuck") rather than clinician phrasing. One ranking defect found by
  probing made this rule explicit: "Preparing for surgery" never matches
  a query's "prepare" (plural-fold doesn't cross the -ing gap), leaving
  a 0.5 tie that corpus order broke toward rhinoplasty's recovery
  section. Renaming the heading to "How to prepare for surgery" fixed
  it to 1.0. Lesson: author headings from the query side.
- **Colloquial synonyms seeded once per document** ("nose job",
  "tummy tuck") so patient phrasing scores heading hits without
  duplicating procedure-library synonyms.
- **Known v0 boundary, accepted:** plural-fold stemming does not unify
  prepare/preparing or swim/swimming, so e.g. "when can I swim after a
  facelift" abstains even though a body clause mentions swimming. The
  doctrine prefers under-answering over half-supported answers; fixing
  this needs suffix stripping, deliberately out of scope for v0.

## Evidence (supervisor gate)

- `swift build` (clean, scratch path `/tmp/kb-clean-build`) — **Build
  complete!**, zero errors. Clean-build warnings: 5 diagnostics, ALL
  pre-existing in `Sources/surgeon-checks/CheckRunner.swift` (untouched;
  same 5 documented in the comms mission journal). **No new warnings**
  from `KnowledgeBase.swift` or `SurgeonChecks.swift`.
- `swift run surgeon-checks` — **Executed 125 checks, 0 failures**
  (119 baseline + 6 new; all 6 `ok`):
  - `testCorpusShape` — ≥ 8 documents, unique ids, non-empty titles,
    ≥ 3 sections per document, non-empty headings and bodies.
  - `testAnswerableQuestionIsAnsweredWithCitations` — "when can I lift
    weights after a tummy tuck" → answered, ≥ 1 citation, every excerpt
    verbatim present in the cited section.
  - `testUnanswerableQuestionAbstains` — "what stock should I buy" and
    "who won the world series" (off-corpus) plus "tell me about hip
    replacement recovery" (medical-but-absent) → all abstained with
    non-empty reasons.
  - `testCitationsAreVerbatim` — 5 fixed questions across the corpus;
    every excerpt a substring of its cited section body; no generated
    prose (the summary is the excerpts joined).
  - `testRetrievalIsDeterministic` — same question 5× → identical
    answer, for answered and abstained questions both.
  - `testDosageQuestionsAbstain` — 5 dosage phrasings (including glued
    "500mg" and "double dose") → all abstained, reason names the
    medication-safety rail.
- **Adversarial probe beyond the checks** (scratch harness, /tmp):
  10 questions spanning answerable, off-corpus, absent-topic, dosage —
  10/10 correct band; the probe is what caught the prepare/preparing
  ranking defect above.
- `git status` — exactly `M Sources/surgeon-checks/SurgeonChecks.swift`
  and `?? Sources/SurgeonKit/KnowledgeBase.swift`; **nothing committed**.

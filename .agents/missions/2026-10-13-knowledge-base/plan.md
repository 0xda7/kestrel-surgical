# Mission — Offline knowledge base v0: cited answers, honest abstention

Repo: fresh worktree the supervisor creates (branch `factory/knowledge`, base = `main` after wave-1 merges)
Date: 2026-10-13 · Executor: atomic agent · Supervisor gate: checks all green in the worktree.

## Purpose

Epic E6 (Sprint 7) pulled to v0: an OFFLINE knowledge base over a bundled,
product-authored corpus with **citations on every answer** and a hard
**abstention policy** — when the corpus cannot support an answer, the
product says so and names why (G4: hallucination rate must be 0 on
unanswerable questions; this mission makes abstention structural).

## Doctrine

- Deterministic retrieval: keyword/phrase scoring over the bundled corpus —
  no embeddings, no LLM, no network. Same query → same answer, forever.
- Every answer is EXTRACTED from the corpus (sentence-level spans with the
  source document and section named) — the product never generates prose
  it cannot cite.
- Abstention is a first-class result: below the relevance threshold, the
  result is `.abstained(reason)` — never a best-effort guess.

## Deliverable 1 — `Sources/SurgeonKit/KnowledgeBase.swift` (LicenseRef-Commercial)

```swift
struct KnowledgeDocument: Sendable, Equatable, Identifiable {
    let id: String            // stable slug
    let title: String
    let sections: [(heading: String, body: String)]
}

struct Citation: Sendable, Equatable { let documentID: String; let heading: String; let excerpt: String }

enum KnowledgeAnswer: Sendable, Equatable {
    case answered(summary: String, citations: [Citation])
    case abstained(reason: String)   // names what was missing
}

enum KnowledgeBase {
    static var documents: [KnowledgeDocument]      // the bundled corpus
    static func ask(_ question: String) -> KnowledgeAnswer
}
```

Corpus (product-authored, public-domain level content, ~8 documents):
one per major area — augmentation, reduction, mastopexy, rhinoplasty/
septorhinoplasty, abdominoplasty, carpal tunnel, wound/scar care basics,
patient-safety basics. Each 3–6 sections of 3–6 sentences of standard,
non-controversial peri-operative knowledge (recovery expectations, wound
care, activity, warning signs). No dosages, no diagnosis, no treatment
recommendations — educational framing only (FDA posture).

Retrieval v0 (documented in code): normalize question; score each section
by weighted term overlap (with simple stemming: plural fold); answer =
top section's most relevant sentences (max 3) + citations; abstain when
the best score is below a calibrated threshold or when the question's
terms have zero corpus hits. The threshold is a named constant with its
calibration note in a doc comment.

## Deliverable 2 — checks (ALL registered)

1. `testCorpusShape` — ≥ 8 documents, every section non-empty; ids unique.
2. `testAnswerableQuestionIsAnsweredWithCitations` — e.g. "when can I lift
   weights after a tummy tuck" → answered, ≥ 1 citation whose excerpt is
   verbatim present in the cited section.
3. `testUnanswerableQuestionAbstains` — e.g. "what stock should I buy" →
   abstained with a non-empty reason. Also a medical-but-absent topic
   (e.g. "hip replacement") → abstained.
4. `testCitationsAreVerbatim` — for 5 fixed questions, every excerpt is a
   substring of the cited section (no generated prose).
5. `testRetrievalIsDeterministic` — same question 5× → identical answer.
6. `testDosageQuestionsAbstain` — any question containing "mg", "dose",
   "dosage" → abstained (safety rail).

## DoD

1. `swift build` zero errors, no new warnings; checks ALL green.
2. Journal: threshold calibration note, corpus authorship decisions.
3. NO commit.

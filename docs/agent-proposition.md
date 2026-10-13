# Kestrel Surgical AI Agent — Formal Proposition

**Version:** 1.0 · **Date:** 2026-10-13 · **Status:** Proposed to operator for approval
**Author:** Agent lead engineer (ZCode session, surgical-mvp branch, kestrel-checks 412/412 green)

---

## 1. Proposition

Kestrel Surgical becomes the first **local-first surgical AI agent**: a
dictation-driven documentation agent that turns a surgeon's voice into a
signed operative note, de-identified teaching material, and coding support —
entirely on the surgeon's Mac, with every decision auditable and every
generation refusal visible. The moat is not a model; it is the **guarantee
that no patient data can leave the machine by construction**, backed by
deterministic code that never guesses.

Three commitments define the agent:

1. **Determinism where correctness matters.** Parsing, gating, de-identification,
   and note assembly are pure functions: same input, same output, forever
   (enforced by check). The LLM augments — field extraction assist, verification
   pass — and its failure degrades capability, never correctness.
2. **Refusal over guessing.** Ambiguous laterality refuses (wrong-site hazard);
   unrecognized procedures refuse (wrong-template hazard); unparsed quantities
   render "Not dictated" (mis-heard-value hazard). Every refusal surfaces in
   the review UI for the surgeon to resolve.
3. **Evidence-gated releases.** Every capability ships with golden fixtures and
   mutation-proven checks in `kestrel-checks`; product claims (≥97% de-ID
   recall, ≥80% CPT top-3) are enforced as CI gates per `evals/eval-strategy.md`.

## 2. What exists today (all claims check-verified, 2026-10-13)

| Capability | State | Evidence |
|---|---|---|
| Engine: local inference, tools endpoint, resumable streams, Whisper STT | Live (Kestrel Engineer v0.89.5) | installed app; `Sources/Servers`, `Sources/Audio` |
| Procedure library (10 procedures, laterality/implant/tourniquet gating) | Done | `ProcedureLibrary.swift`; 8 checks |
| Deterministic dictation parser (3 dictation styles, refusal design) | **Delivered this session** | `DictationParser.swift`; 14 checks, mutation-proven |
| Op-note builder (gated fields, rendered note, Codable round-trip) | Done | `OpNoteBuilder.swift`; 11 checks |
| De-identifier v0.2: 16 identifier classes, 5 redaction modes incl. deterministic surrogates, redaction report | **Extended this session (OpenMed-inspired)** | `DeIdentifier.swift`; 37 checks, mutation-proven |
| CPT suggestion engine | Not started (Sprint 4) | backlog E3 |
| Scribe UI (dictation surface, review flow, export + audit) | Not started (Sprint 2) | backlog E2 |
| Local RAG knowledge base | Not started (Sprint 7) | backlog E6 |

## 3. Model assignment (hardware fact: Intel Mac, AMD 5500M 8 GB, 106 GB local models)

| Role | Model (on disk today) | Why |
|---|---|---|
| Note-quality chat / verification pass | gemma-4-26B-A4B-it (Q4) | currently serving; MoE efficiency on 8 GB VRAM |
| Fast field-extraction assist | Qwen3.5-9B distilled (IQ4) or GLM-4-9B (Q4) | 4–8B class per the model-gate policy; local, cheap |
| Coding / structured tasks | Qwen3-Coder-30B-A3B (Q4) | proven route (kestrel-local default in provider config) |
| Dictation (speech → text) | Whisper (whisper-small installed) | already bound in the engine |
| Embeddings for Sprint-7 RAG | `~/models/embedding` present | local retrieval without cloud |

Gate policy (per eval-strategy §4): a model enters the Surgical catalog only
after G1 note-completeness ≥ 95% and G4 abstention = 100%. Deterministic paths
never depend on LLM output.

## 4. OpenMed (openmed.life) — ported, credited, bounded

OpenMed is Apache-2.0, local-first, Presidio-inspired. Ported to our
deterministic Swift core this session (credit in the source header):

- **Context-boosted identifiers** — a label outranks a bare digit run claiming
  the same span ("NPI: 1234567893" is an NPI, not a phone). This required a
  principled fix: context detectors run before bare detectors and the overlap
  resolver breaks exact-span ties by detection order.
- **Smart entity merging** — space-split SSNs after a label ("SSN: 555 01 2345")
  merge into one finding.
- **Street address class** — house number + named street + suffix word.
- **Fifth redaction mode: deterministic surrogates** — fictional-range fakes
  (555-01xx phones, 900-90-xxxx SSNs, example.com mail, RFC1918 IPs), stable
  per entity and per document (dates shift by a document-hash offset), so
  surrogate output is diffable and re-runnable.
- **Redaction report** — per-class counts + review-candidate flagging; feeds
  the residual-PII release gate and the export audit entry.

Deliberately **not** ported yet, with reasons on record: check-digit (Luhn)
NPI validation (every bare 10-digit run here is already claimed by the phone
detector — it would gate nothing; arrives with the v1 NER pass), and their
2,200-model NER zoo (v1 evaluates a compact token-classification model via
ONNX Runtime under the OpenMedKit pattern).

## 5. Agent architecture (three cooperating roles, one process boundary)

```
dictation (Whisper, local)
   → DictationParser      [deterministic]  procedure + fragments; refuses ambiguity
   → Scribe assembly      [deterministic]  OpNoteBuilder gating + render
   → LLM assist           [local model]    field-extraction suggestions, confidence-flagged
   → Auditor pass         [local model]    verifies note vs dictation; contradictions flagged
   → PHI Guardian         [deterministic]  DeIdentifier v0.2: 5 modes + report
   → Export               [deterministic]  PDF/DOCX + audit entry + redaction report
```

The Analyst (differential diagnosis) role is **out of scope by ADR and FDA
posture**: this agent documents and verifies; it does not diagnose. That line
is what keeps the product administrative software, not a medical device.

## 6. Delivery plan (unchanged cadence, now with sharper entry assets)

- **Sprint 2 (next):** Scribe UI — bind Whisper surface → parser → builder →
  review → export with audit entry. Exit demo: full loop in the app.
- **Sprint 3–4:** 50-procedure library; CPT engine (G3 golden set); teaching
  mode with surrogate previews and before/after diff.
- **Sprint 5:** G2 de-ID eval harness ≥ 97% recall, residual-PII 0 on the
  400-passage set — now measurable against 16 classes instead of 13.
- **Sprint 7–8:** local RAG with citations and abstention; notarized 1.0-rc1
  to design partners.

## 7. Claims and their enforcement

| Claim | Enforcement |
|---|---|
| "Never guesses a side / procedure / quantity" | Refusal checks + mutation drill on wrong-site hazard |
| "Same dictation, same note, forever" | Determinism checks on parser and surrogate mode |
| "Surrogates cannot collide with real identifiers" | Fictional-range checks (555-01xx / 900-90 / example.com / RFC1918) |
| "Nothing leaves the machine" | Architecture: no network path exists in the surgical pipeline; exports are the only egress and each carries an audit entry |
| "≥ 97% de-ID recall at 1.0" | G2 harness in CI (Sprint 5); today 16 classes fenced by 37 checks |

---

## Addendum v1.1 (2026-10-13, later session) — the beat-OpenMed pass

Shipped in the standalone repo this pass, all gated (75 checks green,
two mutation drills):

| Dimension | OpenMed | Kestrel Surgical v0.3 |
|---|---|---|
| De-ID methods | 5 (Faker surrogates are **random**) | 5 (**deterministic** surrogates in reserved fictional ranges; diffable, re-runnable) |
| Check digits | Luhn/NIR/etc. as utility validators | DNI mod-23 letter **decides**: scrub vs human review vs ignore |
| Identifier classes | 50-type catalog (model-backed) | 18 deterministic classes; NER v1 closes the recall gap via their own ONNX artifacts |
| Dates | date-shift | date-shift + **shape-preserving** rendering incl. Spanish long-form |
| Auditability | signed reports, risk scoring | redaction report + deterministic A–D risk grade + teaching-file verdict |
| Batch | BatchProcessor (3.3× CPU) | processBatch — sequential, deterministic by design |
| Multilingual | 35 languages | EN + ES down-payment (honest gap; v1 NER path planned) |
| **Document production** | none | dictation → structured op note with wrong-site refusal (they de-identify documents; we **produce** them) |
| **Coding assist** | none | CPT + modifiers 50/RT/LT/59 with refusal-first doctrine |
| Domain depth | generic clinical NLP | plastic & reconstructive procedure library, laterality gating, implant traceability |

Where OpenMed remains ahead (on record): multilingual breadth, NER-model
recall, REST/gRPC serving, model zoo. The v1 ONNX-adapter work
(docs/inference-plan.md) adopts their artifacts to close recall while keeping
every product differentiator above.

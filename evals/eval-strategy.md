# Kestrel Surgical — Evaluation Strategy

The product makes claims ("≥ 97% de-ID recall", "top-3 CPT ≥ 80%"). This doc
defines how every claim is measured, on what data, and how results gate releases.

## 1. Golden corpora (all synthetic or public — never real PHI in repo)

### G1 — Op-note fixture set (Sprint 1)
- 60 synthetic operative notes across the top-10 procedures; 3 dictation-style
  variants each (terse resident style, verbose attending style, noisy ASR-output
  style with substitution errors).
- Every fixture carries ground-truth structured fields (procedure, laterality,
  implant params, EBL, tourniquet time, complications).
- Metrics: field extraction precision/recall/F1 per field type; note-structure
  completeness (all mandatory sections present).

### G2 — De-ID golden set (Sprint 4)
- 400 synthetic clinical-text passages seeded with all 18 Safe Harbor
  identifier classes at realistic densities (names incl. clinicians, dates in 8
  formats, MRN/SSN/phone/fax/email/IP/URL/device IDs/ZIPs, ages ≥ 90 rule).
- Plus public de-ID research corpora where licenses permit (i2b2 2014/2016
  tracks are the standard; verify redistribution terms before bundling — if
  restricted, use as private benchmark only).
- Metrics: **recall per identifier class (primary — misses are the danger)**,
  precision, processing rate (chars/sec), residual-PII count must be **0** on
  the 400-passage set for release.

### G3 — CPT golden set (Sprint 4)
- 120 synthetic structured notes with ground-truth CPT assignments incl.
  laterality pairs, bundled/unbundled traps, add-on codes.
- Metrics: top-1 / top-3 accuracy, laterality error rate, bundling error rate.

### G4 — Knowledge Q&A set (Sprint 7)
- 100 questions over the bundled corpus: 70 answerable (must cite correct
  source), 30 unanswerable (must abstain — hallucination rate must be 0 on this
  subset for release).

## 2. Harness integration
All evals run inside `kestrel-checks` as new suites (`SurgicalEvalG1`…`G4`),
so CI enforces them on every push. Thresholds are versioned with the code;
tightening a threshold is a deliberate, reviewed change.

## 3. Human eval (design partners, Sprint 3+)
- Weekly: 5 dictated notes → note acceptance rate (edits < 20% of characters),
  time-to-signed-note (self-reported stopwatch, anonymized).
- Quarterly: de-ID spot-audit — partner's own scrubbed outputs reviewed by a
  second clinician; misses feed fixture growth (partner-supplied, synthetic-ized).

## 4. Model gate policy (local LLM sizing)
- Candidate local models (4–8B quantized class) run G1/G4 before inclusion in
  the model catalog. A model ships in-catalog only if: G1 note-structure
  completeness ≥ 95%, G4 abstention on unanswerable = 100%.
- Deterministic paths (template filling, rule de-ID, CPT lookup) must never
  depend on LLM output — the LLM only augments (field extraction assist,
  verification passes). Failure of the LLM degrades capability, never correctness.

## 5. Release gate table
| Release | Required |
|---|---|
| 1.0-rc1 | G2 recall ≥ 97% & residual-PII 0 · G3 top-3 ≥ 80% · G1 completeness ≥ 95% · G4 abstention 100% · kestrel-checks green · security review closed |
| 1.0 | + 10 design partners actively using; ≥ 70% acceptance rate over 4 consecutive weeks |

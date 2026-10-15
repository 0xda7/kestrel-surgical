# Kestrel Surgical — Inference Plan

**Version:** 1.0 · 2026-10-13 · Researched from openmed.life and
github.com/maziyarpanahi/openmed (both verified this date).

## 1. Doctrine

The deterministic core never calls a model. Models only **augment**: field
extraction assist, a verification pass, and (v1) NER for de-identification
recall. A model failing degrades capability, never correctness. Nothing in
this app talks to the network; any inference happens against a locally
configured endpoint or embedded artifacts.

## 2. What OpenMed actually does (verified facts)

- **Runtime matrix:** Python/HF transformers + ONNX on CPU; **MLX** on Apple
  Silicon (iOS via OpenMedKit, CoreML fallback); **ONNX Runtime Mobile** on
  Android; Transformers.js in browser. MLX does not run on Intel — the Swift
  SDK path is not viable on our target hardware.
- **The portable asset is their ONNX exports**: fp32/fp16/INT8/.ort
  checkpoints with tokenizer files and *stable tensor names*, plus tokenizer
  parity tests across runtimes. Platform-independent by design.
- **Models:** token-classification transformers for PII and biomedical NER —
  e.g. `pii_superclinical_large` (434M; NAME/DATE/SSN/PHONE/EMAIL/ADDRESS),
  smaller PII models down to ~33M; disease/pharma/anatomy/gene detectors.
- **deidentify():** PII model + smart merging; methods mask / Faker-replace
  (random surrogates; clinical-ID providers incl. NPI) / hash / date-shift;
  policy profiles (HIPAA/GDPR), signed audit reports.

## 3. Our path (Intel Mac, AMD 5500M, fully local)

| Layer | Choice | Rationale |
|---|---|---|
| v0 (now) | Deterministic rules only | shipped: 16 classes, 5 modes, 62 green checks |
| v1 NER (Sprint 5, E4) | OpenMed ONNX artifact via **ONNX Runtime Swift** (CPU EP, x86_64) | their Android path proves artifact portability; Apache-2.0; a 33M-class PII model is CPU-light on this Mac; 434M INT8 is the recall-max option |

> **Landed 2026-10-15 (ADR-004):** v1 runs behind the seam —
> OpenMed-PII-LiteClinical-Small-66M-v1 (fp32) via ONNX Runtime 1.20.1,
> rules floor intact, primary path NOT switched (G2: shipped engine 1.000,
> augmented 1.000 — nothing to beat on the current corpus; see STATUS.md
> for the measured numbers and what a switch decision still needs).
| v1 verification pass (Sprint 4+) | Local OpenAI-compatible endpoint, operator-configured — loopback-only, enforced at the validation seam (every non-loopback host is refused at save) | protocol-level integration — no product entanglement with any engine (ADR-003 §4) |

Two deliberate divergences from OpenMed, kept as differentiators:
**determinism** (their Faker surrogates are random; ours are hash-stable per
entity and per document — output is diffable and re-runnable) and
**fail-closed review candidates** (ambiguous tokens surface for human
sign-off instead of silent scrubbing).

## 4. Model gates (from evals/eval-strategy.md §4)

Any model entering the product passes G1 (note-structure completeness ≥ 95%)
and G4 (abstention on unanswerable = 100%) before catalog inclusion. The NER
model must beat the rule engine on G2 recall before it becomes the primary
de-identification path; rules stay as the deterministic floor.

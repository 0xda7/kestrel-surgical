# Kestrel Surgical

**The operative-note copilot that never leaves the surgeon's Mac.**
Northlatch Labs · 2026-10-15 · working software today

## The problem

A plastic surgeon spends 30–90 minutes per operative day turning dictation into a signed note, coding suggestions, teaching vignettes, and patient instructions — with PHI flowing through cloud transcription and EHR queues that the practice does not control and cannot audit.

## The product

Dictate (on-device) or type → a structured operative note that **refuses rather than guesses** → CPT suggestions with modifiers that attach only on approval → de-identified teaching copy with a release-risk grade → patient instruction sheets and consent explainers in **English or Spanish** → export .txt/PDF with the de-ID report as an audit footer, every export chained into a tamper-evident log. A bundled patient-education knowledge base answers clinical questions with verbatim citations — or abstains.

## The moat: local-first, deterministic, check-gated

- **Nothing leaves the Mac.** No cloud transcription, no telemetry, no account. Dictation runs on-device; the note pipeline is deterministic code with zero model calls.
- **Refusal doctrine.** Ambiguous laterality never resolves to a guessed side (wrong-site prevention). Unrecognized procedures never map to the nearest match. The knowledge base abstains when the corpus cannot support an answer.
- **Every claim is a passing check.** The product ships its own 155-check gate; the numbers below are gate output, not marketing.

## Measured (deterministic corpora, re-runnable)

| Property | Result |
|---|---|
| Note generation (G1, 45 fixtures) | structure completeness 1.000; field recall perfect on covered fields |
| De-identification (G2) | recall 1.000 covered classes, **zero** residual leaks |
| Knowledge base (G4, 70 answerable / 30 unanswerable) | **hallucination rate 0** — abstains when uncited |
| Latency (budgeted in the gate) | dictation parse p50 ≈ 6 ms; full per-case pipeline ≈ 8 ms |

## Pilot terms — synthetic first

- The demo kit (five synthetic cases, `Demo/`) walks the entire product unattended: `docs/DESIGN-PARTNER-DEMO.md`, ~10 minutes, no data shared.
- Pilot onboarding uses synthetic cases until your review says otherwise; real dictation never leaves the pilot Macs and we never receive it.
- Advisory positioning: the surgeon reviews and signs everything; coding suggestions are advisory.

## Contact

Northlatch Labs — opensource@northlatchlabs.com · Repo: `kestrel-surgical` (private)

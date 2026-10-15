# Kestrel Surgical

**The operative-note copilot that never leaves the surgeon's Mac.**
Northlatch Labs · 1.0.0-rc1 · 2026-10-15 · working software today

## The problem

A plastic surgeon spends 30–90 minutes per operative day turning dictation
into a signed note, coding suggestions, teaching vignettes, and patient
instructions — with PHI flowing through cloud transcription and EHR queues
that the practice does not control and cannot audit.

## The product, shipped today (1.0.0-rc1)

Dictate (on-device) or type → a structured operative note that **refuses
rather than guesses** → CPT suggestions with modifiers that attach only on
approval (refusals with reasons where a human must decide) → de-identified
teaching copy with a release-risk grade → patient instruction sheets and
consent explainers in **English or Spanish** → export .txt/PDF with the
de-ID report as an audit footer, every export chained into a
tamper-evident log. A bundled knowledge base (⌘K) answers with verbatim
citations — or abstains. Help (⌘?) in both languages. A 50-procedure
library, sheets for 12 procedures, an 8-document corpus, and five
synthetic demo cases in-app (Load Demo…). macOS 13 or later, universal
(Apple Silicon and Intel, no Rosetta).

## Privacy architecture — enforced, not promised

- **Nothing leaves the Mac.** The deterministic core is Foundation/
  CryptoKit only — no network capability exists in it. The app's one
  possible network touch is a Test Connection probe that only ever fires
  against a locally configured endpoint, and **validation refuses every
  non-loopback host** — cloud, LAN, and `127.`-prefixed look-alikes — so
  no address that is not the Mac itself can even be saved.
- **Dictation is on-device only**, with no server fallback; no microphone
  → type. No telemetry, no analytics, no crash reporting, no update
  phone-home.
- **Teaching copy is scrubbed before display** through the surrogate
  de-identifier (18 Safe Harbor identifier classes, 5 redaction modes,
  deterministic fictional surrogates). Releasing a grade C/D copy requires
  explicitly acknowledging the residual review-candidate count;
  sentence-initial surnames are flagged for review, not passed through.
- **The audit trail stores counts and labels only** — PHI-free bytes,
  pinned by check. Append-only hash chain + anchored head; the app
  refuses to extend a log it cannot prove, detects edits and truncation,
  recovers interrupted writes without losing history, and serializes
  concurrent instances.
- **Demo and fixture data are synthetic by construction** (the fictional
  "Dr. Synth" universe: 555-01xx phones, the 900-90 SSN block). No real
  patient data exists in the repo, the checks, or the demo kit.

## Measured (deterministic corpora; gate output, re-run 2026-10-15)

| Property | Result |
|---|---|
| Note generation (G1, 45 fixtures) | structure completeness 1.000; field recall perfect on covered fields |
| De-identification (G2) | recall 1.000 covered classes; **zero** residual leaks (mask and surrogate modes) |
| Knowledge base (G4, 70 answerable / 30 unanswerable) | **hallucination rate 0** — abstains when uncited; citations verbatim |
| Latency (budgeted in the gate) | dictation parse median 5.90 ms; full per-case pipeline median 8.04 ms |

Every number above is output from `swift run surgeon-checks` — **179
checks, 0 failures** on this build — the same gate CI runs. The numbers
are measurements, not marketing.

## What a design partner gets / gives

**Gets:** the app bundle (universal, ad-hoc signed, one-line install),
the demo kit (five synthetic cases + an unattended ~10-minute
walk-through), the full docs suite (surgeon's guide, operator manual,
security paper), unattended pilot onboarding
(`docs/PILOT-ONBOARDING.md`), and fixes that land only behind the same
179-check gate.

**Gives:** ~15 minutes of unattended onboarding, one weekly feedback
email (step number + what you saw), a named pilot lead, and
synthetic-cases-only discipline until a written review says otherwise.
There is no telemetry in the product — your email *is* the feedback
channel, by design.

## Pilot terms — data-free

- **Synthetic first.** The demo kit walks the entire product with five
  synthetic cases — no data shared at any step. Real dictation never
  leaves the pilot Macs and we never receive it.
- **Written evaluation agreement.** The full commercial EULA is in legal
  review; pilots run on a written agreement with Northlatch Labs until it
  ships.
- **Trial-equivalent licensing.** The app runs full-featured for the
  pilot; there is no license file to configure.
- **Advisory positioning.** The surgeon reviews and signs everything; CPT
  suggestions are advisory. Not a medical device, not a coding
  authority, single macOS user per machine.
- **Known limits, stated:** the verification pass and the app license
  surface are future work; the ONNX NER model is landed behind a seam and
  gate-exercised, but the shipped de-ID path is the deterministic rules
  engine; the app is ad-hoc signed (not notarized — nothing depends on
  it).

## Contact

Northlatch Labs — opensource@northlatchlabs.com · Repo: `kestrel-surgical`
(private)

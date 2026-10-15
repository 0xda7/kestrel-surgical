# Kestrel Surgical 1.0.0-rc1 — Release Notes

**2026-10-15 · Northlatch Labs · macOS 13 or later (universal: Apple
Silicon + Intel)**

The first release candidate: the complete surgeon-facing product on top
of the deterministic 0.x core. Verified at assembly time on the build
machine: **179 checks, 0 failures** (`swift run surgeon-checks`), and
the bundle below is the artifact that gate ran against.

## What a surgeon gets

- **Dictate → Review → Output.** On-device voice dictation (or typing —
  nothing is recorded without permission prompts, nothing is sent to any
  server), a live procedure-match indicator over a 50-procedure library,
  editable structured fields, and a live note preview.
- **Notes that refuse rather than guess.** If the note cannot be built
  honestly — ambiguous laterality, an unrecognized procedure, a
  number-word where a count is needed — the app says so and blocks
  forward navigation until it is fixed. It never invents a field.
- **Coding assist.** CPT suggestions with modifiers derived only from
  documented facts; refusals with reasons where a human must decide.
- **Teaching copies, gated.** De-identified, risk-graded A–D; releasing
  a grade C/D copy asks the surgeon to acknowledge the residual
  review-candidate count. Sentence-initial surnames are flagged for
  review rather than passed through.
- **Patient sheets and consent explainers**, English or Spanish,
  sixth-grade reading level, per procedure.
- **An offline knowledge base (⌘K)** that quotes its sources verbatim or
  abstains with a reason — dosage questions always abstain.
- **Exports**: .txt and deterministic PDF (pinned date, paginated, audit
  line on every page).
- **A tamper-evident audit trail** on disk: every export and clipboard
  copy is hash-chained; entries commit only after the file write
  succeeds; damage is detected and refused, never silently reset.

## Privacy posture

Nothing leaves the Mac — enforced in code: the only configurable
endpoint is loopback, and every other host is refused at the validation
seam. Speech recognition and dictation run on-device. The audit trail
carries counts and labels only, never note text.

## Measured quality (pinned by the check gate)

| What | Result |
|---|---|
| De-ID recall, covered classes (G2 corpus) | 1.000, residual leaks 0 |
| Note completeness (45 fixtures, G1) | 1.000 |
| Knowledge-base abstention (G4) | perfect on unanswerable; 0 hallucinated citations |

## Install

Move `Kestrel Surgical.app` to `/Applications` and clear the quarantine
flag once (the app is ad-hoc signed; no Developer ID account is
involved):

```bash
xattr -cr "/Applications/Kestrel Surgical.app"
```

The same instruction ships beside the app in `dist/INSTALL.txt`.
Onboarding runs once on first launch.

## Known limitations

- **Trial-equivalent licensing.** The app does not yet read a license
  file; the validator and issuance recipe are landed and documented
  (OPERATOR-MANUAL §3), the app surface is future work.
- **EULA pending legal review** (ADR-002/E8.1). Until it ships,
  evaluation and pilot deployments run on a written agreement with
  Northlatch Labs; the license notice inside the bundle says so.
- **Not ad-hoc-to-notarized yet.** Notarization requires a Developer ID
  account (an operator purchase); nothing in the product depends on it.
- **The NER model is not in the primary path.** ONNX NER v1 (ADR-004)
  lives behind the provider seam and is exercised by the check gate; the
  shipped de-identification path remains the deterministic rules engine.
- **Verification pass v1** (consuming a local inference endpoint for
  note verification) is future work; the endpoint setting and its
  loopback-only validation are in.

## Verifying this release

From the repo root: `swift run surgeon-checks` → 179 checks, exit 0.
Where the operator-owned NER artifact (OPERATOR-MANUAL §7) is absent,
the model-tier checks print an explicit SKIP; everything else runs.

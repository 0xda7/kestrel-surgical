# Kestrel Surgical

**The local-first AI copilot for plastic surgery practices.** Dictation in,
signed operative note out, PHI that never leaves the machine.

This is a standalone product. It shares provenance (and, by permission of the
copyright holder, source) with the Kestrel Engineer engine — it shares no
code dependency, no package, no process, and no brand surface with it.
See `adr/ADR-003-new-repo-product-separation.md`.

## What is real today (2026-10-13)

- **SurgeonKit** — the deterministic core, Foundation/CryptoKit only:
  - `ProcedureLibrary` — 10-procedure plastic & reconstructive library with
    laterality/implant/tourniquet declarations
  - `DictationParser` — raw dictation text (typed or ASR) → procedure match +
    structured fragments; **refuses rather than guesses** (ambiguous laterality,
    unrecognized procedures, number-words)
  - `OpNoteBuilder` — gated assembly + rendered operative note
  - `DeIdentifier` v0.2 — 16 Safe Harbor classes, 5 redaction modes
    (mask / redact / hash / date-shift / **deterministic surrogates**),
    context-boosted labeled identifiers, redaction report for release gates.
    OpenMed-inspired, Apache-2.0-compatible, MedKit-bound.
- **surgeon-checks** — this repo's own zero-dependency check runner
  (clean-room; no GPL code crosses the product boundary). 62 checks, green,
  mutation-proven.

## Verify

```bash
swift run surgeon-checks
```

Exits non-zero on any failure — the same contract CI expects.

## Layout

```
Sources/SurgeonKit/       deterministic core (library)
Sources/surgeon-checks/   check runner + suites
adr/                      architecture decision records
docs/                     product spec, sprint plan, inference plan, proposition
backlog/, evals/          epics and evaluation strategy (release gates)
```

## License

© Northlatch Labs. Product code: commercial EULA (LicenseRef-Commercial
headers). The de-identifier is Apache-2.0 and staged for extraction as the
open-source `kestrel-medkit` package.

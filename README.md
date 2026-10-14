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
  - `DeIdentifier` v0.3 — 18 identifier classes, 5 redaction modes
    (mask / redact / hash / date-shift / **deterministic surrogates**),
    context-boosted labeled identifiers, a **deciding DNI check-letter
    validator** (scrub vs human-review vs ignore), license and national-ID
    classes, Spanish long-form dates that shift **in shape**, deterministic
    risk grades A–D, a teaching-file verdict, and batch processing.
    OpenMed-inspired, Apache-2.0-compatible, MedKit-bound.
  - `CPTAssist` — deterministic coding assist: library CPT codes with
    modifiers 50 / RT / LT / 59 derived only from documented facts, and
    **refusals with reasons** for component-coded procedures and missing
    laterality. Advisory; no code is ever invented.
- **surgeon-checks** — this repo's own zero-dependency check runner
  (clean-room; no GPL code crosses the product boundary). 75 checks, green,
  mutation-proven (wrong-site hazard and DNI validator drills caught, exit 1).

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


## Installing without a Developer ID account

The app is ad-hoc signed (no Apple Developer account needed). After moving
`Kestrel Surgical.app` to `/Applications` (or running from `dist/`), clear
the quarantine flag once:

```bash
xattr -cr "/Applications/Kestrel Surgical.app"
```

`make-app.sh` writes the same instruction into `dist/INSTALL.txt` beside
the app. Notarization is intentionally out of scope until a Developer ID
exists; nothing in the product depends on it.

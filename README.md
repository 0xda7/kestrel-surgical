# Kestrel Surgical

**The local-first AI copilot for plastic surgery practices.** Dictation in,
signed operative note out, PHI that never leaves the machine.

This is a standalone product. It shares provenance (and, by permission of the
copyright holder, source) with the Kestrel Engineer engine — it shares no
code dependency, no package, no process, and no brand surface with it.
See `adr/ADR-003-new-repo-product-separation.md`.


## Verify it yourself (third parties)

```bash
git clone <this repo> && cd kestrel-surgical
swift run surgeon-checks        # 530+ checks; model-artifact checks SKIP loudly on machines without them
```

A fresh clone is green by design: the dist-bundle checks (untracked
build output) skip with a printed notice, exactly like the ONNX-artifact
checks. What the green gate proves — and what it cannot — is written in
`docs/VERIFICATION-PLAN.md`; every clinical constant's primary citation
and (unsigned) verification status is in
`docs/CLINICAL-CONSTANTS-TRACEABILITY.md`. The labeled engine fixtures
live in `evals/ground-truth/cases.json`, each `verifiedBy: null` until
a certified audit signs them.

## What is real today (2026-10-17, rc11)

A complete, working Mac app (`swift run KestrelSurgicalApp`, or the built
`Kestrel Surgical.app`) on top of a deterministic, check-gated core:

- **The scribe flow** — Dictate → Review → Output. On-device voice dictation
  (or typing/paste), live library-match indicator, 50-procedure library,
  editable structured fields, live note preview, and forward navigation that
  refuses — with the reason on screen — while the note cannot build honestly.
- **SurgeonKit** — the deterministic core, Foundation/CryptoKit only:
  - `DictationParser` / `OpNoteBuilder` / `ScribeEngine` — structured op
    notes that **refuse rather than guess** (ambiguous laterality, unknown
    procedures, number-words).
  - `DeIdentifier` v0.3 — 18 Safe Harbor identifier classes, 5 redaction
    modes including **deterministic surrogates**, DNI check-letter
    validation, risk grades A–D, teaching-file verdict. Apache-2.0,
    MedKit-bound.
  - `CPTAssist` — advisory coding with modifiers 50/RT/LT/59 derived only
    from documented facts; refusals with reasons for component-coded
    procedures.
  - `PatientComms` — instruction sheets + consent explainers, EN/ES, 12
    procedures, sixth-grade reading level.
  - `KnowledgeBase` — 8-document bundled corpus, cited retrieval, first-class
    abstention (dosage rail); the ⌘K window renders answers verbatim.
  - `AuditLog` / `AuditLogStore` — hash-chained export audit trail that
    persists tamper-evidently (append-only entries + anchored head) and
    refuses to extend a log it cannot prove.
  - `NotePDFComposer` — deterministic pinned-date paginated PDF with the
    audit line on every page (export from the Output step, ⌘E).
  - Onboarding, help (⌘?, EN/ES), demo kit (5 synthetic cases, Load Demo…
    menu), localized chrome tables — all fixed data behind the same gate.
- **MedKitNER** — ONNX NER v1 (ADR-004): OpenMed's small PII
  token-classification artifact through ONNX Runtime's C API, behind the
  `NERProvider` seam, in Swift 6 / strict concurrency. The repo's first —
  and only — external dependency (exact-pinned); the model artifact is
  operator-owned outside the repo (OPERATOR-MANUAL §7) and hash-pinned by
  the gate. The deterministic core still never calls a model: the app runs
  rules-only, and the model only AUGMENTS detection where the rules found
  nothing — exercised by the check gate, not wired into the product yet.
- **surgeon-checks** — this repo's own check runner (clean-room; no GPL
  code crosses the product boundary), including performance budgets
  (launch-path, parse, note-generation, pipeline, de-ID) that fail when
  exceeded, and the NER model tier that degrades loudly when the artifact
  is absent. **179 checks, green**, mutation-proven.

## Docs

| Doc | For |
|---|---|
| `docs/QUICKSTART.md` | first note in 90 seconds |
| `docs/USER-GUIDE.md` | surgeons — the 5-minute read |
| `docs/OPERATOR-MANUAL.md` | install, license issuance, audit, backup, troubleshooting |
| `docs/SECURITY.md` | local-only architecture, Safe Harbor classes, audit chain properties |
| `docs/DESIGN-PARTNER-ONE-PAGER.md`, `docs/DESIGN-PARTNER-DEMO.md`, `Demo/` | the demo kit |

## Verify

```bash
swift run surgeon-checks
```

Exits non-zero on any failure — the same contract CI expects.

## Layout

```
Sources/SurgeonKit/       deterministic core (library, Foundation/CryptoKit only)
Sources/MedKitNER/        ONNX NER v1 (model behind the NERProvider seam)
Sources/KestrelSurgicalApp/  the SwiftUI app (chrome only)
Sources/surgeon-checks/   check runner + suites (incl. PerfChecks, NERModelChecks)
Demo/                     five synthetic demo cases (check-gated)
adr/                      architecture decision records
docs/                     product spec, guides, demo kit, plans
backlog/, evals/          epics and evaluation strategy (release gates)
```

## License

© Northlatch Labs. Product code: commercial EULA (LicenseRef-Commercial
headers) — see `LICENSE-NOTICE.md` for the terms state (the full EULA is
drafted for legal review before 1.0-rc1, per ADR-002; a copy ships inside
the .app bundle at `Contents/Resources/LICENSE-NOTICE.txt`). The
de-identifier is Apache-2.0 and staged for extraction as the open-source
`kestrel-medkit` package.

## Installing without a Developer ID account

The app is ad-hoc signed (no Apple Developer account needed) and
universal — Apple Silicon and Intel Macs both run it natively. After
moving `Kestrel Surgical.app` to `/Applications` (or running from
`dist/`), clear the quarantine flag once:

```bash
xattr -cr "/Applications/Kestrel Surgical.app"
```

`make-app.sh` writes the same instruction into `dist/INSTALL.txt` beside
the app. Notarization is intentionally out of scope until a Developer ID
exists; nothing in the product depends on it.

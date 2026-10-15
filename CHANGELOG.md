# Changelog

Notable, user-visible changes to Kestrel Surgical. One entry per release,
outcome-first — the commit history stays in git. The check gate
(`swift run surgeon-checks`) backs every claim below; its count is the
number the release shipped with.

## 1.0.0-rc1 — 2026-10-15

First release candidate. Everything below is new since the 0.x line
(0.3.0: the deterministic core — parser, note builder, de-ID engine,
CPT assist — with no app).

### Added

- **The app.** `Kestrel Surgical.app` for macOS 13+, universal (Apple
  Silicon and Intel, no Rosetta): Dictate → Review → Output in one
  window. On-device voice dictation or typing; nothing is sent to any
  server. A 3-step first-launch setup, Help (⌘?) in English and Spanish,
  VoiceOver labels, and a full keyboard surface.
- **Notes that refuse rather than guess.** Structured op notes over a
  50-procedure library (was 10 at 0.x). Ambiguous laterality, unknown
  procedures, and number-words are refused with the reason on screen —
  forward navigation is blocked until the note can build honestly.
- **Coding assist.** CPT suggestions with modifiers (50/RT/LT/59) derived
  only from documented facts; component-coded procedures are refused with
  a reason instead of guessed.
- **Teaching copies with a release gate.** De-identified teaching copy
  graded A–D; grade C/D exports ask the surgeon to acknowledge the
  residual review-candidate count first. Sentence-initial surnames
  ("Vargas tolerated…") are flagged for review, not passed through.
- **Patient communications.** Instruction sheets and consent explainers
  in English or Spanish, sixth-grade reading level, 12 procedures.
- **An offline knowledge base (⌘K).** Answers quote their sources
  verbatim or abstain with a reason; dosage questions always abstain.
- **PDF export.** Deterministic, pinned-date, paginated, with the audit
  line on every page.
- **A tamper-evident audit trail.** Every export (.txt, PDF, patient
  sheet) and every clipboard copy is recorded in an on-disk hash-chained
  log — entries commit only after the file write succeeds; edits,
  truncation, and interrupted writes are detected and refused (with a
  verified, history-preserving repair for the interrupted-write shape);
  two app instances serialize through an inter-process lock.
- **A demo kit.** Five synthetic cases in-app (Load Demo…), plus a
  design-partner one-pager and an unattended demo script.
- **Measured quality, pinned by the gate.** On the repo's deterministic
  corpora: de-ID recall 1.000 on covered classes with 0 residual leaks;
  note completeness 1.000 across 45 fixtures; knowledge-base abstention
  perfect on unanswerable questions, 0 hallucinated citations.

### Security & privacy

- **Local-only is enforced, not promised.** The only configurable
  inference endpoint is loopback; cloud, LAN, and look-alike hosts are
  refused at the validation seam all reads/writes/probes go through.
- Ad-hoc signed distribution with a one-line quarantine-clear install
  step (`xattr -cr`); the license notice ships inside the bundle.

### Known limitations (stated, not hidden)

- The app runs trial-equivalent; the license file surface is not wired
  yet (the validator, format, and signing recipe are landed and gated —
  OPERATOR-MANUAL §3).
- The full commercial EULA is pending legal review (ADR-002/E8.1);
  pilots run on a written evaluation agreement.
- Notarization waits on a Developer ID account (an operator purchase,
  not code); nothing in the product depends on it.
- The ONNX NER model (ADR-004) is landed behind the seam and exercised
  by the check gate, but the shipped de-ID path remains rules-only.

## 0.3.0 — 2026-10-13

The 0.x baseline: deterministic core only (dictation parser, op-note
builder, de-identifier v0.3 with 18 identifier classes / 5 modes /
deterministic surrogates / DNI check letters, CPT assist, risk grades).
No app.

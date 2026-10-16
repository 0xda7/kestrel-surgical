# Changelog

Notable, user-visible changes to Kestrel Surgical. One entry per release,
outcome-first — the commit history stays in git. The check gate
(`swift run surgeon-checks`) backs every claim below; its count is the
number the release shipped with.

## 1.0.0-rc3 — 2026-10-16

Wave 2 — the Agent Core: the "AI" becomes real, quarantined every step
(179 → 300 checks, 0 failures). Everything below is new since 1.0.0-rc2.

### Added

- **The agent pipeline.** Every derivation of a note — dictation parse →
  structured note → codes → patient comms — runs as typed steps through
  one entry point with a REPLAY LOG (re-running a note's whole
  derivation reproduces it byte-exactly), per-step surgeon overrides as
  first-class records (verified old value, who, when), and per-field
  provenance (deterministic vs model-assisted).
- **AI augmentation, quarantined.** With the practice's own local model
  endpoint (loopback-only, consent-gated before any socket, audited
  content-free — endpoint, model, byte counts, never content): four
  passes — field-extraction assist, dictation-vs-note discrepancy
  checking, missing-field prompting, prose polish — surface as
  field-by-field diffs the surgeon accepts or rejects. NOTHING enters a
  note unaccepted, and the gate proves it: a note carrying unaccepted
  AI text fails the build. The app is fully functional with no model at
  all (the deterministic floor is byte-pinned).
- **Live on-device dictation.** Real-time transcript with pause/resume;
  English and Spanish voice commands ("new paragraph", "punto",
  "detener dictado") that punctuate and control and never transcribe as
  text; medical vocabulary biasing across all 50 procedures. Audio
  never leaves the Mac — pinned by check.
- **The NER model, linked honestly.** The de-identification model runs
  in-app as SUGGESTIONS ONLY: a name the rules missed appears as a
  model-flagged review candidate; the rules always win; accepted
  candidates are provenance-stamped. No model file? Full rules
  protection, stated plainly, no crash.
- **The Model Manager.** A check-pinned catalog of local models with
  sha256-verified downloads (operator-initiated only), honest hardware
  guidance (an impractical model says so), and gate badges that claim
  only evaluations that actually exist.

### Verification

- Gate: **300 checks, 0 failures** (rc2 shipped 217), every suite
  mutation-drilled (deliberately broken → red → restored). Wave 2's six
  missions: pipeline framework, endpoint client, augmentation passes +
  G5, model manager, live ASR, NER linked.

## 1.0.0-rc2 — 2026-10-15

Wave 1 — the harness shell: the single-window scribe grew into a
workspace. Everything below is new since 1.0.0-rc1 (gate: 179 → 217
checks, 0 failures).

### Added

- **A workspace, not a wizard.** A sidebar (Cases · Scribe · Knowledge ·
  Help, ⌘1–⌘4) and a full menu suite: the entire app drives from the
  menu bar and keyboard. File ▸ New Case… ⌘⇧N, Save Draft ⌘S, Load Demo,
  Export ▸ (.txt / PDF ⌘E / patient sheet), Edit ▸ Copy Note ⌘⇧C, Note ▸
  Continue ⌘⏎ / Back ⌘←, View ▸ Toggle Sidebar ⌘\, Help ▸ Keyboard
  Shortcuts ⌘/ — a sheet generated from the same catalog the menus bind,
  so it can never list a key that isn't wired.
- **Cases, encrypted on this Mac.** Create → sign → archive, one way:
  signing demands a note the deterministic core will actually build and
  a named surgeon, then freezes the case behind a SHA-256 content hash.
  Case content (title, dictation, approved codes, signed note) exists
  only inside AES-GCM seals; the key lives in the macOS Keychain and is
  never written to disk; filenames are opaque UUIDs. Search runs by
  decrypting in memory — nothing indexable is ever written in the
  clear. Three built-in templates (blank, structured skeleton, the
  synthetic demo) plus your own, stored encrypted.
- **Crash-safe drafts.** Every change the scribe shows is on disk before
  the next one begins (no debounce): kill -9 mid-dictation, relaunch,
  and the recovered draft is exactly what you last saw. A torn
  half-write is dropped and reported — never half-read. The whole
  timeline is versioned (autosave / manual / restore / sign, labeled),
  previewable, and restorable — restoring appends, it never destroys.
- **Undo everywhere it matters.** ⌘Z/⌘⇧Z now cover review edits, code
  approvals, and version restores (text undo was always there) — one
  timeline per window, standard macOS behavior.
- **The whole UI speaks your language.** App ▸ Language switches
  English/Español once and everything follows immediately — sidebar,
  menus, scribe flow, cases, knowledge, help, settings, dialogs — and
  the choice persists. (Engine refusal messages stay in the core's
  pinned clinical English; chrome is bilingual, logic output is not.)

### Changed

- State restoration: the open section and sidebar survive relaunch
  (atomic, schema-keyed; a state file it cannot prove is refused, not
  guessed).
- Accessibility hardened: every control self-describes to VoiceOver
  (pinned by the gate), text scales with system Dynamic Type (semantic
  fonts only, pinned), and dark mode uses only system-adaptive colors
  (pinned).
- Two shortcut collisions from the older shell were fixed (onboarding's
  Next no longer fights ⌘→; ⌘K/⌘E/⌘⏎ each live in exactly one place).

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

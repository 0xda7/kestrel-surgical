# Mission — Enterprise completion: docs, UI polish, perf, demo kit, provider settings

Repo: `~/KimiK3_Nvidia/kestrel-surgical` worktree (fresh, from main after PDF merge)
Date: 2026-10-14 · Executor: atomic · Supervisor gates: checks green, docs review, launch verify
**Resource cap 65% in force. Do not alter existing product utility — every
change must preserve all 125+ checks green and existing behavior.**

## Deliverable 1 — Documentation suite (`docs/`)

- `USER-GUIDE.md` — surgeon-facing, plain language, screenshots-free
  (text-first): the 3-step flow, dictation (typed + voice), review edits,
  refusals explained (why the app refuses and what to do), CPT approval,
  teaching copy + risk grades, patient sheets EN/ES, knowledge base use,
  export & audit. Written for a doctor's 5-minute first read.
- `OPERATOR-MANUAL.md` — install (xattr posture), first-launch, license
  issuance end-to-end (the signing recipe: claims JSON + Ed25519 signature
  via the operator's key file, exact commands), backup/restore, log/audit
  reading, troubleshooting matrix, update procedure.
- `SECURITY.md` — local-only architecture, Safe Harbor classes table, the
  refusal doctrine, audit chain properties (incl. the known prefix/truncation
  property and its planned persistence-layer fix), license validation
  fail-open rationale.
- `QUICKSTART.md` — one page: install, first note in 90 seconds.

## Deliverable 2 — UI professional polish (no utility change)

- Keyboard-first: ⌘N new note, ⌘⏎ parse/advance, ⌘E export, Escape closes
  sheets; full keyboard navigation of review rows.
- VoiceOver labels on every control; focus order = visual order.
- Empty/loading/error states: every view has a purposeful empty state
  (never blank), parse feedback appears in <50ms (it is deterministic —
  show it live as typing stops, debounced 300ms).
- Typography/spacing consistency pass; dark/light both verified.
- About box: version, build, "local-only" statement, docs links.

## Deliverable 3 — Performance, measured

- Add `PerfChecks` to surgeon-checks: dictation parse p50 on the G1 corpus
  < 10ms; de-ID mask pass over G2 corpus < 2s total; note build < 1ms
  median. Deterministic (fixed corpora, wall-clock recorded but thresholds
  generous 5x so CI machines don't flake).
- App cold-start: no blocking work before first frame (verify: main is a
  shell; engines load async).

## Deliverable 4 — Out-of-the-box demo & marketing kit

- `Demo/` folder: 5 synthetic full-case files (Dr. Synth universe) loadable
  from the Dictate screen ("Load demo case" menu).
- `docs/DESIGN-PARTNER-ONE-PAGER.md` — the pitch: problem, product, the
  local-first moat, eval numbers (G1 1.000, G2 1.000/zero leaks), pilot
  terms (synthetic-data-first), contact.
- In-app "Give feedback" → writes a scrubbed (surrogate mode) notes file to
  ~/Documents/Kestrel-Surgical-Feedback/ with the redaction report attached.

## Deliverable 5 — Provider settings (local-only posture, explicit)

- Settings pane: "Inference (local only)": shows the engine endpoint the
  app will use for future LLM-assist (default `http://127.0.0.1:8080/v1`,
  editable, test-connection button, clear badge "Local only — nothing
  leaves this Mac"). No cloud options exist; the pane says so plainly.
- Stored via the existing settings mechanism; check pins the default.

## DoD

1. `swift run surgeon-checks` green (125 + new docs-free checks: perf suite,
   provider default, demo files parse cleanly through the full pipeline).
2. Docs exist and are accurate (verify every command in OPERATOR-MANUAL by
   running it; journal any correction).
3. Supervisor launches the built app and walks the polished flow live.
4. Journal; NO commit.

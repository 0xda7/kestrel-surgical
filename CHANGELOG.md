# Changelog

Notable, user-visible changes to Kestrel Surgical. One entry per release,
outcome-first — the commit history stays in git. The check gate
(`swift run surgeon-checks`) backs every claim below; its count is the
number the release shipped with.

## 1.0.0-rc12 — 2026-10-17

The second polish pass: workarounds found and killed; testable by
others (537 checks, 0 failures).

### Fixed

- **Readiness probes lied under denied permission**: the first-run
  wizard and System Health hardcoded `.granted`; both now resolve the
  live microphone+speech permission. Drill-proven red.
- **Safety attestations evaporated**: VTE factors and nicotine status
  lived in view `@State`; they are model state now — surviving view
  remounts, resetting with a case open. "Recorded" is a record.
- **The entity battery reloaded ~1.8 GB of ONNX weights on every
  parse**: sessions are cached per detector.
- **The wizard's surgeon name was dead data**: it now seeds the
  practice profile when none exists.
- **The Dose Check was copy-only**: its verdict records a content-free
  `doseChecked` audit entry (agent, class, mg, ceiling — no patient
  data), pinned through the real store.

### Added

- **Fresh clones are green by design**: the three dist-bundle checks
  skip with a printed notice instead of failing (the NER precedent,
  extended) — third parties run `swift run surgeon-checks` on any
  clone. README carries the verify-it-yourself section.
- **Timezone invariance proven**: the full derivation (parse, note,
  teaching copy, export document) is byte-identical under UTC,
  Europe/Madrid, and Pacific/Honolulu — byte-exact replay is a
  cross-machine property, not a single-machine claim.

## 1.0.0-rc11 — 2026-10-17

The polish pass (533 checks, 0 failures).

### Added

- **The marker sweep** — `GroundTruthChecks.testNoConflictMarkersAnywhere`
  refuses any conflict marker anywhere in Sources/, docs/, or evals/,
  any file type. Both of today's merge incidents (Swift markers that
  broke a build; markdown markers inside SECURITY.md that sailed
  through a green gate) are now structurally unshippable. The check
  constructs its marker literals at runtime — its first red was
  catching itself.

### Fixed

- **Stale shipped documents:** KNOWN-ISSUES rewritten to the current
  truth (532→533 checks, PS capabilities, verification-plan pointers,
  engine status); OPERATOR-MANUAL gains the missing sections (safety
  gates, dose check, device registry + recall, photos + face de-ID,
  pre-op packet, follow-ups, System Health, first run) and its verify
  section no longer cites the rc1-era count; SECURITY.md's "license
  surface is future work" note corrected (landed in 4.3).
- **Repository hygiene:** all 24 merged mission worktrees removed and
  every merged factory/* branch deleted — the clutter class that hid
  yesterday's amended-after-merge losses is gone.

## 1.0.0-rc10 — 2026-10-17

The Plastic Surgery wave complete + the Ground-Truth pass (532 checks,
0 failures — up from 474 at rc9).

### Added

- **PS-4 — Plastic coding depth.** The 14000-series adjacent-tissue
  ladder (10/30 cm² tiers pinned), Mohs-repair stacking, -50/-58/-76
  modifier logic with the rule sentence shown per code; ambiguity
  refuses with both candidates stated; G3 golden set extended.
- **PS-3 — The eyes.** Standardized per-procedure photo protocols
  (breast/rhinoplasty/face/hand angle sets) filed under per-case
  encrypted custody as de-identified files; face-aware de-ID inside
  the PHI Guardian (Apple Vision, on-device): detection candidates,
  eyes-only or full mask, reject restores original bytes; nothing
  exports without the walk when faces are present.
- **PS-2 — Device registry + discrepancy re-reader.** Implant/device
  rows (manufacturer, catalog, size/profile, lot, serial, side)
  immutable after sign, one-query FDA-recall lookup in the admin
  console, and the three-source re-reader (dictation vs note vs
  registry) that catches said-300cc/wrote-250cc red.
- **PS-5 — The agent.** Pre-op packet assembly (orders, procedure-
  specific consent drafts incl. the aesthetic-expectation language,
  patient instructions in the patient's language — unsigned export
  refuses by name) and the post-op guardian (per-procedure follow-up
  schedules, drain triggers, red-flag escalation prompts — never
  diagnoses; overdue is a state, not an alarm).
- **The Ground-Truth pass.** Clinical-constants traceability matrix
  (21 constants ↔ Klein/Caprini/CPT/FDA citations ↔ checks ↔ honest
  verification status), ISO-14971-discipline risk file (14 hazards,
  every mitigation mapped to a live check), the external verification
  plan (surgeon sign-off, coder κ≥0.8 audit, red-team, 62304 review),
  the 15-case ground-truth corpus driving the real engines, dose-
  engine property proofs (monotonicity, 85%/100% transitions, cap
  dominance), and GroundTruthChecks (8) enforcing all of it.

### Fixed

- **A lane merge committed conflict markers to main** (four files,
  build broken): the merge tool's pipelines read tail's exit code
  instead of git's. Repaired by union; the workflow now uses
  pipefail/PIPESTATUS (generation 8) so the class is structurally
  dead. PS-5's merge was supervisor-completed inline under the same
  rules after pausing the lane's legacy tool.

## 1.0.0-rc9 — 2026-10-16

PS-1 Safety Core + the Copyability Doctrine (474 checks, 0 failures).

### Added

- **Local-anesthetic toxicity interlock (Dose Check).** Deterministic
  dose math against published ceilings (mg/kg with sources, absolute
  caps, both guards always applied); 85% = APPROACHING with the margin;
  the ceiling = REFUSED with mg, ceiling, and over-by in the sentence —
  a refusal that cannot be clicked past into a recording.
- **VTE risk gate.** Caprini-class scoring over surgeon-attested
  factors; risk class + recorded conversation; prophylaxis remains the
  surgeon of record's decision, stated in the sentence.
- **Nicotine healing gate.** Elective flap/graft/implant + attested
  nicotine use surfaces the recorded healing-risk conversation.
- **SafetyChecks (9)** — known-value math pins, ceiling pins verbatim,
  the 85% threshold, refusal sentences with numbers, VTE bands,
  nicotine gate semantics, surface pins.

### Changed

- **Zero macOS alerts in the app.** All nine error/notice alerts
  (admin export, case store, comms export, corpus refusals, boundary
  gate, knowledge, workspace restore, audit with Repair, export) are
  now the inline, dismissable, SELECTABLE InlineNotice banner — alert
  text cannot be copied on macOS, and every error must be copyable.
  Pinned absolute: no alert calls may return to the app target.

## 1.0.0-rc8 — 2026-10-16

Pass E — Operator Command (464 checks, 0 failures).

### Added

- **System Health (Admin Console).** Six probes, one screen, honest
  sentences: EULA consent, case-store custody, clinical-entity battery
  artifacts, dictation readiness, license state, engine reachability —
  every failure mode from this week reports itself before a human
  finds it. Re-probe on demand; every sentence selectable.
- **Wizard Done pinned** at logic and mechanism level (the dark-button
  class is dead: no default-shortcut, focus dismissed, real Done).

### Fixed

- **Cold-engine assist timeout:** first model call after engine start
  now has a 45s budget (audit-proven: the 10s budget timed out the
  first call; the next three succeeded).
- **Every error sentence is copyable** — the central warning banner,
  case-store notices, dictation refusals.

## 1.0.0-rc7 — 2026-10-16

Phase 1 — The Human Shell (461 checks, 0 failures).

### Fixed

- **"Open in Scribe" now opens in Scribe.** The button loaded the
  case into an invisible surface and never switched the tab; it now
  opens AND navigates, and disables itself with the store's refusal
  when the case store cannot run.

### Added

- **First-run wizard.** Language → surgeon identity → dictation
  readiness (with the one-click System Settings fix) → engine
  reachability (pinned default endpoint). Gated behind the EULA,
  recorded per machine, never nags; every refusal carries its
  sentence.
- **The real documents, in the app.** Help now opens the Operator
  Manual and an honest Known-Issues list — bundled from docs/ at
  build time, selectable text, one source of truth.
- **FlowChecks (6)** — the human-shell armor: CTA navigation pinned
  to the compound line, Settings scene presence, overlay-not-sheet,
  wizard gating, bundled documents, chrome parity. Drill-proven red.

## 1.0.0-rc6 — 2026-10-16

The OpenMed 3 pass (455 checks, 0 failures).

### Added

- **Clinical-entity battery (OpenMed 3).** Three task-specific
  detectors — DiseaseDetect-SuperClinical-434M, AnatomyDetect-
  SuperClinical-141M, ChemicalDetect-TinyMed-135M (all INT8, all
  SHA-256-pinned, all operator-owned beside the PII model) — run over
  every fresh dictation and surface labeled review chips: diseases,
  anatomy, medications/materials. Read-only candidates: nothing enters
  the note without the surgeon's act, and with the artifacts absent or
  drifted the app says so and runs on the deterministic floor.
- **Prompt-free key custody.** Store encryption keys moved from the
  macOS Keychain to 0600 owner-only files under
  `~/.kestrel-surgical/keys/` — the six-password first run is gone
  (ad-hoc builds churned the code identity the Keychain challenges).

### Fixed

- EULA ghost-window blocker (sheet → overlay gate) and unselectable
  EULA/error text — both shipped in rc5 and carried here.

## 1.0.0-rc5 — 2026-10-16

The market-readiness pass: a first-use blocker fixed, two mission
amendments recovered, and the product gets its face (447 checks,
0 failures).

### Fixed

- **The EULA could block the whole app after acceptance.** The
  first-use sheet, once dismissed, could leave an empty unclickable
  window stacked above the workspace on some macOS builds — the app
  looked frozen with no way forward. The acceptance gate is now drawn
  as an in-window overlay with no sheet machinery to haunt; acceptance
  still requires the recorded, read-back, current-version record.
- **EULA and error text can now be selected and copied** for support
  and records (terms, disclaimers, and failure sentences).

### Added

- **Mission 4.2 final amendment recovered** — the admin-console
  worker's last commit (114 more lines of admin-console checks, pane
  and journal finals) had been amended after its merge and never
  reached main; reconciled by union.
- **Mission 4.4 final amendment recovered** — the data-lifecycle
  worker's last commit (File ▸ Data menu with Restore Backup… and
  Securely Wipe behind their confirmations, fuller checks, operator
  manual, journal) — same amended-after-merge loss, same union fix.
- **App icon and brand seed** — a surgical teal K-monogram with an
  incision accent, shipped in the bundle and wired into the Finder,
  Dock, and About identity.

### Verification

- **447 checks, 0 failures** at tag time, run twice on the release
  commit (the reconciliation red — the File ▸ Data source pin — was
  caught live by the gate and fixed before this section was written).
- Drills this release: EULA assumed-acceptance sabotage →
  `LicensingChecks.testEULARePresentsOnVersionChangeAndDamagedRecordsRefuse`
  RED; bilateral-detection sabotage → 8 named parse/coding checks RED;
  green restored after each.

## 1.0.0-rc4 — 2026-10-16

Waves 3, 4 and 5 — the practice runs on it, the enterprise survives
hostile input, and the backlog is empty (300 → 446 checks, 0 failures).
Everything below is new since 1.0.0-rc3.

### Added

- **Safety interlocks (Wave 3).** Bilateral site confirmation, implant
  unit/count validation, and per-procedure never-events checklists —
  every interlock a named refusal; wrong-side stops hard, and the gate
  proves each refusal red-then-green under sabotage drills.
- **Coding workbench + G3 golden set.** Modifier logic visible at the
  point of coding, with a golden set of bilateral/modifier/bundling
  shapes whose recall and precision run in the gate itself.
- **Practice procedure manager.** A versioned library of the practice's
  own procedures with import/export — the practice teaches the tool,
  not the reverse.
- **Corpus manager.** Local PDF/MD reference ingest with honest
  licensing badges: what the practice may share is stated, not assumed.
- **Practice settings (Wave 4).** Practice profile, staff roster that
  feeds de-ID end to end, roles, and template governance — who may edit
  what is a record, not a hope.
- **Admin console.** Show-only audit-chain viewer, usage stats, and an
  audited compliance export for the practice administrator.
- **Data lifecycle.** Sealed (encrypted, integrity-checked) backups,
  all-or-nothing restore, secure wipe, and retention controls — off by
  default, because deleting clinical data must be a decision.
- **Licensing.** First-use EULA with recorded per-machine acceptance;
  offline two-line license files signed by either the production or the
  PILOT key (dual-key validation); the Settings ▸ License pane shows the
  entitlement — licensed-until or trial-equivalent, seats as signed.
  No server, no network; invalid or absent licenses degrade to trial
  and never block clinical work (fail-open-to-trial, check-pinned).
- **PHI Guardian workspace (Wave 5).** The scrub surface as a
  first-class destination: side-by-side BEFORE/AFTER document diff,
  candidate-by-candidate accept/reject (rejection restores the original
  bytes and is recorded), editable surrogates that re-seal
  deterministically, and a replayable decision log — every decision
  comes from the core de-ID engine, never a parallel scrub path.
- **Audit completeness.** Every path data leaves the app — exports,
  claim bundle, patient sheet, compliance export, teaching copies,
  clipboard, backups — is proven logged by checks that drive the real
  paths; the store-repair tool is fuzz-verified against every damage
  shape the store can produce and refuses everything else; SECURITY.md
  claims map 1:1 to named checks, and drift fails the gate.
- **Hostile-input hardening.** 10,000 generated hostile dictations,
  corrupted/truncated/oversized licenses, malformed PDFs, and
  garbage model artifacts — every one yields a parse or a named
  refusal sentence, never a crash. A 1,000-operation case-store soak
  and a 500-autosave storm run in the gate with bounded memory and a
  bounded journal. `tools/security-scan.sh` (dependency pins vs a
  known-good snapshot, secrets sweep, artifact checksums) is wired into
  the release checks. Performance caps tightened to measured×3 with
  99th-percentile headroom — tight, never aspirational.

### Changed

- **Repository hygiene.** The 54 MB ONNX dylib and other build binaries
  are untracked from `dist/` (history preserved, no rewrite); release
  checks now verify the BUILT bundle and CI builds it first — the repo
  stops shipping artifacts it can verify only by trust.
- **Performance budgets** re-pinned to measured reality (pipeline
  median ~7 ms against a tightened threshold) instead of wide-open
  placeholders.

### Fixed

- **All open red-team findings closed** (wave-2's accepted LOWs F6/F7
  documented as accepted residuals with reasons; F11 upgraded from
  accepted-untested to pinned through the real validation seam; F12 —
  both network surfaces now disclosed beside the loopback claim).
- **Wave debt swept empty**: zero TODO/FIXME/HACK markers in Swift
  sources, drill leftovers grepped and proven absent.

### Verification

- **446 checks, 0 failures** at tag time (`swift run surgeon-checks`),
  including the fuzz batteries, soak, supply-chain scan, licensing
  constitution pins, EULA gating, and audit-coverage proofs above.
- Universal binary (arm64 + x86_64) evidenced on the app binary and the
  linked dylib; the notarization path is self-arming and ships ad-hoc
  with SHA-256 verification until the operator's Developer ID identity
  is imported to the keychain (an operator step, not code).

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

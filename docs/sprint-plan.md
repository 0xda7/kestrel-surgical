# Kestrel Surgical — Sprint Plan & Operating Model

> **2026-10-14 note:** superseded in part by ADR-003 (standalone repo) and the
> factory run through Sprint 3. STATUS.md is the live tracker.

## Cadence & rituals (lightweight by design — two humans + agents)
- **1-week sprints**, Monday start. Sprint review = working demo on the real
  app, no slides. Retrospective = 5 bullet points appended to this file.
- **Agent labor model:** mission-scoped work orders (see `../mission/`) executed
  by the `atomic` agent on cheap high-speed models; supervisor (ZCode session)
  reviews, gates, and merges. Same pattern that shipped Kestrel v0.89.3.
- **Cost rule:** every story must be achievable with local compute ($0 marginal
  inference) — cloud model calls allowed only for eval bootstrap, capped.

## Sprint 0 (this engagement) — Bootstrap
- [x] Product spec, positioning, compliance posture (`docs/product-spec.md`)
- [x] 9-epic backlog + 8-sprint plan to 1.0 (`backlog/EPICS.md`)
- [x] ADR-001 module placement, ADR-002 licensing
- [x] Eval strategy with release gates (`evals/eval-strategy.md`)
- [ ] Branch `surgical-mvp`; E1 stories via atomic agent; checks green
- [ ] Business/technical/market plan PDF delivered

## Sprint 1 — E1 Surgical Module Foundation
Stories S1.1–S1.6 (see backlog). Exit demo: dictation text in → structured
op note out (10 procedures), de-ID v0 with mask/redact/hash/date-shift,
SurgicalChecks suite ≥ 25 checks, all green in `kestrel-checks`.

## Sprint 2 — E2 Scribe UX (part 1)
Whisper-binding dictation surface, review/edit flow, PDF/DOCX export with audit
entries. Exit demo: full dictate → review → export loop in the app.

## Sprint 3 — E2 (part 2) + E9 launch
50-procedure library, live dictation, design-partner one-pager, first 3 partners.

## Sprint 4 — E3 + E4 (part 1)
CPT catalog + suggestion engine + review UI; teaching-mode scrub UI.

## Sprint 5 — E4 (part 2)
De-ID eval harness (G2), LLM verification pass, release-gate thresholds live in CI.

## Sprint 6 — E5 Patient Comms
EN/ES instruction sheets, consent explainer, template governance.

## Sprint 7 — E6 Offline Knowledge
Corpus bundling, local RAG with citations, abstention policy, G4 gate.

## Sprint 8 — E7 + E8 → 1.0-rc1
Security review closure, audit-log hardening, licensing/entitlements, notarized
installer, onboarding wizard. **1.0-rc1** ships to design partners.

## Definition of fun (economic)
"Delivered product > effort + cost" is enforced by: 80% of runtime already
exists CI-green (engine reuse); agent labor on flash-class models; zero infra
spend; every sprint ends in a demo-able increment — value is banked weekly,
never deferred to a big-bang release.

# Kestrel Surgical — Epic Backlog (Sprint 0 baseline)

> **2026-10-14 note:** E1's in-tree placement was superseded by ADR-003 (standalone
> repo, zero engine entanglement). This file is the Sprint-0 baseline; STATUS.md is
> the live tracker.

Cadence: 1-week sprints · Story points in parentheses · DoD at bottom.
Priority order = build order. Everything runs through the existing
`kestrel-checks` harness; no story closes without checks green.

---

## E1 — Surgical Module Foundation (Sprint 1) 🔨
**Goal:** a compiling, tested `Sources/Surgical/` module inside KestrelCore on branch `surgical-mvp`.
- S1.1 Create `Sources/Surgical/` module area: `ProcedureLibrary`, `OpNoteBuilder`, `DeIdentifier`, `CPTAssist` types + registry wiring. (5)
- S1.2 Procedure model + top-10 procedure templates (structured fields, laterality, implant fields). (5)
- S1.3 `OpNoteBuilder`: template + dictation fragments → structured note; deterministic, no LLM required. (8)
- S1.4 `DeIdentifier` v0: Safe Harbor classes for names (surgeon-known roster + honorifics), dates, MRN/SSN/phone/fax/email/IP/URL patterns; modes mask/redact/hash/date-shift. (8)
- S1.5 kestrel-checks: `SurgicalChecks` suite, ≥ 25 checks covering library lookup, note building, de-ID recall on golden fixtures. (5)
- S1.6 ADR-001/ADR-002 merged into workspace docs. (2)

## E2 — Op-Note Scribe UX (Sprints 2–3)
- S2.1 Surgical workspace tab: dictation surface (Whisper engine binding), live note preview. (8)
- S2.2 Note review/edit flow with field-level diff vs template defaults. (5)
- S2.3 Export: PDF, DOCX, plain text; macOS share sheet; audit-log entry per export. (5)
- S2.4 Procedure library expansion 10 → 50 procedures with field validation. (8)

## E3 — Coding Assist (Sprint 4)
- S3.1 CPT catalog for the 50-procedure library (code, laterality rules, bundled/unbundled rules, common add-ons). (8)
- S3.2 Suggestion engine: structured note → ranked CPT candidates with rationale text. (8)
- S3.3 Review UI: accept/reject per code, disclaimer, export of approved set. (5)

## E4 — PHI Guardian (Sprints 4–5)
- S4.1 Teaching mode: whole-document scrub with before/after diff view. (5)
- S4.2 De-ID eval harness: golden corpus (synthetic + i2b2-style public), recall/precision report per identifier class. (8)
- S4.3 LLM verification pass (local model) over rule-based output; confidence flags. (8)

## E5 — Patient Communication (Sprint 6)
- S5.1 Instruction-sheet generator (pre-op/post-op per procedure, reading-level target, EN/ES). (8)
- S5.2 Consent explainer: procedure → plain-language walkthrough sections. (5)
- S5.3 Template governance: practice-level editable templates, versioning. (5)

## E6 — Offline Specialty Knowledge (Sprint 7)
- S6.1 Corpus bundling format + build script (public-domain/licensed docs). (8)
- S6.2 Local RAG pipeline over the Kestrel chat engine; citation rendering. (8)
- S6.3 Answer-abstention policy: refuse + say why when corpus insufficient. (5)

## E7 — Security & Compliance Hardening (Sprints 1–8, continuous)
- S7.1 Intended-use statement, in-app disclaimers, surgeon-attestation UX. (3)
- S7.2 Audit log: append-only, tamper-evident (hash chain), export events. (8)
- S7.3 At-rest encryption for surgical workspace data; secure wipe. (5)
- S7.4 External security review of Surgical surfaces (extend 2026-10-10 assessment). (8)
- S7.5 SOC 2 control mapping doc + evidence collection started. (5)

## E8 — Packaging, Licensing, Distribution (Sprint 8)
- S8.1 License split: Kestrel engine GPL-3.0 (Northlatch-owned, dual-license rights reserved); Kestrel Surgical product under commercial EULA; MedKit extraction plan. (5)
- S8.2 Entitlement/licensing system (offline key validation, fail-open-to-trial). (8)
- S8.3 Installer: notarized DMG (Developer ID acquisition — open item from handout), onboarding wizard. (8)

## E9 — Design-Partner Program (parallel from Sprint 3)
- S9.1 Partner one-pager + agreement template (data-free pilot: their Mac, synthetic data first). (3)
- S9.2 Onboard 10 design partners; structured feedback loop (weekly). (5)
- S9.3 Instrumentation-free feedback: in-app feedback export (PHI-scrubbed). (5)

---

## Definition of Done (every story)
1. Code compiles in Swift 6 mode; `swift run --disable-sandbox kestrel-checks` green (350+ baseline + new checks).
2. Unit checks for all logic paths incl. failure/degenerate cases.
3. No PHI in code, fixtures, logs, or telemetry; fixtures are synthetic.
4. UI stories: keyboard-navigable, VoiceOver labels, EN/ES strings.
5. Docs/changelog updated; story reviewed in sprint review demo.
6. Security-sensitive stories (E7) additionally pass red-team checklist.

## Sprint plan (8 sprints to 1.0)
| Sprint | Epics | Exit demo |
|---|---|---|
| 1 | E1 | Dictation text → structured op note (10 procedures), de-ID v0, checks green |
| 2 | E2 | Scribe workspace tab, PDF export |
| 3 | E2, E9 start | 50-procedure library, live dictation; first design partners |
| 4 | E3, E4 | CPT suggestions + teaching mode scrub |
| 5 | E4 | De-ID eval report ≥ 97% recall on golden set |
| 6 | E5 | EN/ES instruction sheets + consent explainer |
| 7 | E6 | Offline Q&A with citations |
| 8 | E7, E8 | Security review closed, notarized installer, licensing live → **1.0-rc1** |

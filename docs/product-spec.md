# Kestrel Surgical — Product Specification

**Version:** 1.0 · **Date:** 2026-10-13 · **Owner:** Northlatch Labs · **Status:** Approved (Sprint 0)

---

## 1. Product Statement

**Kestrel Surgical is the local-first AI copilot for plastic surgery practices.**
It turns dictation into structured operative notes, suggests procedure codes for
surgeon approval, de-identifies PHI on-device, drafts patient communication, and
answers specialty questions from an offline knowledge base — **all on the
surgeon's Mac. Nothing leaves the machine.**

Kestrel Surgical is a standalone enterprise B2B product (ADR-003): its own
repository, application and release train, with zero code dependency on the
Kestrel engine. Buyers are practices, clinics and surgery centers; users are
their physicians, fellows and coders.

## 2. Why This Product Exists

| Pain | Today's answer | Why it fails |
|---|---|---|
| Op notes take 30–60 min/day of surgeon time after hours | Template EHRs, cloud scribes (Abridge, DAX) | Cloud scribes send PHI off-prem, cost ~$1k/mo/surgeon, are generic — not plastic-surgery aware |
| Coding errors & undercoding cost practices 5–15% of revenue | Human coders, generic encoders | No specialty-aware assist at the point of documentation |
| Sharing cases (teaching, journals, second opinions) risks PHI leaks | Manual redaction | Manual redaction is slow and error-prone; OpenMed solved this for developers only, not clinicians |
| Patients don't understand consents & instructions | Verbal, generic handouts | Reading levels too high, no Spanish, no personalization |
| Surgeons want evidence at point of care | UpToDate, Google, OpenEvidence | Cloud accounts, not specialty-deep, not usable in air-gapped ORs |

## 3. Positioning

**Every competitor asks a surgeon to ship PHI off-prem. Kestrel asks nothing to leave the Mac.**

- vs. **OpenMed** (open-source de-ID/NER library): OpenMed is infrastructure for
  ML engineers — no product, no surgery content, no clinician UI, no validation,
  no support, no revenue. Kestrel Surgical is a clinician product; we may even
  consume OpenMed-style techniques, but the *product* is the moat.
- vs. **Cloud ambient scribes** (Abridge, Nuance DAX): they are general-purpose,
  cloud-dependent, and priced for health systems. We are specialty-specific,
  local, and priced for private practice.
- vs. **OR video AI** (Theator, Touch Surgery, Caresyntax): hospital-enterprise,
  camera-in-OR hardware plays. We are a software copilot; no OR integration needed.
- vs. **Crisalix** (3D simulation): single-purpose visualization SaaS. Complementary, not competing.
- vs. **Practice management EHRs** (Nextech, Symplast, PatientNow): systems of
  record. Kestrel is a system of intelligence alongside them; export into them.

## 4. MVP Feature Set (Release 1.0)

### F1 — Op-Note Scribe
- Dictate or type; Whisper-based local transcription (engine already in Kestrel).
- Structured operative note generation from the procedure library: procedure
  performed, laterality, technique, implants/grafts (type, size, manufacturer,
  lot), EBL, tourniquet time, complications, dressing, EBL/drains.
- Procedure library: **top 50 plastic & reconstructive procedures** at 1.0
  (augmentation mammoplasty, reduction mammoplasty, mastopexy, rhinoplasty,
  septorhinoplasty, blepharoplasty, rhytidectomy, brow lift, liposuction,
  abdominoplasty, gynecomastia excision, carpal tunnel release, trigger finger,
  skin graft, local/random flaps, free flap (DIEP/TRAM), excision skin lesion,
  Mohs reconstruction, scar revision, burn debridement, hand tendon repair,
  fracture fixation (hand), ear reconstruction, cleft lip/palate revision, …).
- Output: copy, export (PDF/DOCX), or paste into any EHR.
- **Surgeon reviews and signs every note.** No auto-commit anywhere.

### F2 — Coding Assist (non-device by design)
- Suggests CPT codes with laterality/adjacent-procedure awareness from the
  structured note; ICD-10 CM mapping for common diagnoses.
- All suggestions are **advisory**: the surgeon or coder approves; app never
  bills, never transmits. This keeps the feature administrative, not diagnostic
  (FDA CDS non-device criteria + 21st Century Cures Act carve-outs).

### F3 — PHI Guardian
- One-click de-identification of any text before export/share/teaching use:
  Safe Harbor 18 identifier classes; redaction modes: mask, redact, hash, date-shift.
- Powers a "Teaching mode" that scrubs case notes into shareable vignettes.
- v0: rule-based + local-LLM verification pass; v1: fine-tuned local NER model
  (this is the piece that becomes open-source **MedKit**).

### F4 — Patient Communication
- Pre-op and post-op instruction sheets, procedure explanations, and consent
  walk-throughs generated at a target reading level (default 6th grade), EN/ES
  from day one (i18n infrastructure already exists: ~1,859 keys).
- Surgeon-editable templates; export to PDF.

### F5 — Offline Specialty Knowledge
- Local RAG over a bundled, licensed/public reference corpus (ASPS/ASAPS
  patient-safety guidelines where redistributable, public FDA implant labeling,
  public textbook chapters, developer-authored procedure reviews).
- Every answer cites its source; if the corpus doesn't support an answer, it says so.
- Fully offline — usable in the OR, on planes, in air-gapped clinics.

## 5. Explicit Non-Goals (1.0)

- No diagnosis, triage, or treatment recommendation (stays below FDA device line).
- No cloud mode, no accounts, no telemetry (opt-in, PHI-scrubbed crash reports only).
- No EHR write-back integration (export-only; FHIR/HL7 write-back is post-1.0).
- No DICOM viewer, no video analysis, no outcome analytics (post-1.0 roadmap).
- No patient-facing app (surgeon-facing only at 1.0).

## 6. Users & Personas

1. **Private-practice plastic surgeon** (primary): 2–8 surgeon practice, Mac-using
   or practice-agnostic; wants notes done before leaving the building.
2. **Fellow / resident**: teaching files, case vignettes, study aid.
3. **Practice manager / coder** (secondary): coding review, template governance.

## 7. Success Metrics

| Metric | 1.0 target | Year 1 target |
|---|---|---|
| Note generation acceptance rate (edits < 20% of text) | ≥ 70% | ≥ 85% |
| Median time from dictation to signed note | < 5 min | < 3 min |
| De-ID recall on Safe Harbor identifiers (golden set) | ≥ 97% | ≥ 99% |
| CPT suggestion top-3 accuracy (golden set) | ≥ 80% | ≥ 90% |
| Design partners on board | 10 | 40 paying practices |

## 8. Compliance Posture (enterprise standards)

- **HIPAA:** local-only architecture — the tool itself never transmits PHI; no
  BAA required for the tool; customer remains covered entity. Security rule
  controls: encryption at rest (App Sandbox + FileVault-aligned), Keychain
  secrets, audit log of all exports/de-ID actions.
- **FDA:** positioned as administrative documentation software (§ 21 CFR 807.81 /
  CDS non-device criteria): does not acquire/process signals for diagnosis,
  doesn't inform clinical decisions, human reviews all output. Documented
  intended-use statement ships with the product. Optional regulated CDS path is
  a Year-2+ board decision.
- **GDPR:** no data processing by us (nothing leaves device); DPIA template
  provided to EU customers; data-subject rights are trivially satisfied locally.
- **SOC 2:** Type I audit targeted 4 quarters post-launch; controls built from
  day 1 (change management via signed releases, CodeQL, security assessments —
  largely already practiced in the Kestrel repo).
- **Accessibility:** VoiceOver, full keyboard navigation, WCAG-aligned UI targets.

## 9. Naming & Brand

- Product: **Kestrel Surgical** (by Kestrel / Northlatch Labs).
- Open-source component: **MedKit** (`kestrel-medkit`, Apache-2.0).
- Versioning: shares Kestrel engine versioning until 1.0 split (`0.9x → 1.0`).

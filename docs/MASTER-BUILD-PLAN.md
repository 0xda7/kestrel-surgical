# Kestrel Surgical — Master Build Plan

**Program:** the Harness Program · **Architect:** lead engineer (ZCode session)
**Status:** Accepted as the governing execution plan · **Date:** 2026-10-15
**Supersedes:** the sprint-level roadmap in `docs/sprint-plan.md` (Sprint-0 baseline) for
execution purposes; `Kestrel-Surgical-Plan.pdf` remains the business/market document.

---

## 1. End state — the definition of "finished"

A surgeon opens **Kestrel Surgical** on any practice Mac and gets a complete working
environment, not a wizard:

- A **workspace**: full menu suite, sidebar of cases (draft → signed → archived),
  crash-safe drafts, versioned note history, undo everywhere.
- An **agent harness**: she dictates (voice, on-device); the pipeline runs visibly —
  parse → structured note → codes → comms — with model augmentation from the practice's
  own local endpoint (default `http://127.0.0.1:8080/v1`, any OpenAI-compatible server).
  Every AI-touched field is quarantined behind a diff the surgeon accepts or rejects;
  every field carries provenance (deterministic vs model-assisted).
- **Surgical depth**: a coding workbench with visible modifier logic and laterality/
  bundling warnings; a procedure library the practice can extend; safety interlocks
  (bilateral confirmation, implant unit validation, never-events checklists).
- **Practice operations**: practice profile, surgeon roster, roles, template governance,
  an admin console with a live audit-chain viewer, EULA + offline licensing.
- **Trust**: PHI Guardian as a first-class scrub workspace; every PHI exit (files AND
  clipboard) audited; a repair tool for the audit store; universal binary.
- All of it local. Nothing phones home. The surgeon signs everything.
  Non-device posture unchanged.

Exit criteria for the program: every mission below gated green, red-teamed per wave,
drilled, the terminal audit wave closed, and `1.0.0` assembled with docs, pilot kit and
acceptance scripts.

## 2. Constitution (invariants every line of code obeys)

1. **Local-only PHI.** No network path exists for patient data. The model endpoint is
   loopback-default, consent-gated, audited (endpoint, model, byte counts — never content).
2. **The deterministic floor.** Models augment; they never gate correctness. A dead
   model degrades capability, never safety. Rules must be beaten on eval before any
   model becomes primary on any path.
3. **Refuse, don't guess.** Ambiguity surfaces for a human. Wrong-side is a never-event.
4. **The surgeon signs everything.** No auto-commit, no silent AI text in a signed note.
5. **Gate-green or it didn't happen.** `swift run surgeon-checks` after every mission;
   mutation drills per wave; claims in docs are check-pinned.
6. **ADR-003 boundary.** The Kestrel engine is a protocol peer (an endpoint), never a
   dependency. No GPL crosses; product stays one auditable proprietary codebase.
7. **Operator resource law.** One mission at a time, ~65% ceiling, modest builds,
   never while the operator's foreground work runs.

## 3. Current position (2026-10-15)

Shipped at `v1.0.0-rc1` (179 checks, mutation-proven): deep deterministic core
(50 procedures, refusing parser, note builder, de-ID v0.3 with 18 classes / 5 modes /
risk grades / teaching verdict, CPT assist, knowledge base with 100% abstention,
EN/ES comms, persisted hash-chained audit) under a minimal 3-step shell.
**Open gaps:** no model use in-app; NER module built but unlinked; ~no menus/cases/
workbench/admin; Intel-only; EULA surface thin; 8 low findings open.
Kill-list mapping: every open finding and gap is a numbered mission below.

## 4. The waves

Each wave = one workflow run in the amend-chain (warm cache, one mission at a time,
gate + drill + red-team per wave). Check-count trajectory is the progress metric.

### WAVE 1 — HARNESS SHELL → `1.0.0-rc2`
| # | Mission | Exit demo |
|---|---|---|
| 1.1 | App scaffold: full menu suite, sidebar navigation, multi-window, state restoration, shortcuts sheet | Drive the whole app from the menu bar and keyboard |
| 1.2 | Case & session management: encrypted local store, lifecycle, search, case templates, no-PHI keys | Create/sign/archive cases across restart |
| 1.3 | Draft safety: autosave, crash recovery, versioned note history, undo/redo | Kill -9 mid-dictation; relaunch loses nothing |
| 1.4 | Chrome parity: dynamic type, dark mode, VoiceOver pass, full EN/ES chrome (kills finding: language choice ignored) | Switch language once; entire UI follows |

### WAVE 2 — AGENT CORE → `1.0.0-rc3` (the "AI" becomes real)
| # | Mission | Exit demo |
|---|---|---|
| 2.1 | Agent pipeline framework: typed steps, replay log, per-step override, provenance per field | Replay a note's whole derivation; audit its provenance |
| 2.2 | Endpoint client: OpenAI-compatible chat client, loopback-default, consent gate, content-free audit entries | Test Connection green against the operator's engine |
| 2.3 | Augmentation passes: field-extraction assist, discrepancy checker (dictation vs note), missing-field prompting, prose polish — all quarantined diff-accept | Dictate a messy note; review AI suggestions field-by-field; nothing enters the note unaccepted |
| 2.4 | Model manager: local catalog, download/verify, VRAM guidance, G-gate badges | Pick a model; badge shows its gate status |
| 2.5 | Live ASR: on-device dictation view, voice commands, medical vocabulary | Dictate by voice with live transcript |
| 2.6 | NER v1 linked: MedKitNER wired into the app target, artifact fetch UX, rules-vs-model agreement display | A surname the rules missed gets flagged by the model, shown as a suggestion |

### WAVE 3 — SURGICAL DEPTH → `1.0.0`
| # | Mission | Exit demo |
|---|---|---|
| 3.1 | Procedure library manager: browse/edit/add, field schemas, per-practice templates, import/export, versioning | Add a practice-specific procedure; it flows through note+codes |
| 3.2 | Coding workbench: CPT/ICD search, visible modifier rules, laterality/bundling warnings, favorites, claim-ready export; G3 golden harness | Code a bilateral case; warnings fire; export a claim bundle |
| 3.3 | Safety interlocks: bilateral confirmation, implant unit validation, per-procedure never-events checklist | Attempt a wrong-side sequence; the app stops you |
| 3.4 | Knowledge corpus manager: add/remove licensed documents, contextual "evidence for this step" lookup | Drop in a PDF; it becomes citable |

### WAVE 4 — PRACTICE OPERATIONS
| # | Mission | Exit demo |
|---|---|---|
| 4.1 | Practice settings: profile, surgeon roster (feeds de-ID knownNames), roles, template governance | Roster name gets scrubbed in teaching copy |
| 4.2 | Admin console: audit-chain viewer with health indicator, usage stats, compliance export bundles | Verify the chain; export an evidence bundle |
| 4.3 | Licensing: EULA acceptance flow, offline keys, seats, trial state (fail-open stays) | Enter a key; seats enforced; no server needed |
| 4.4 | Data lifecycle: encrypted store hardening, backup/restore, secure wipe, retention controls | Back up, restore, and securely wipe a case store |

### WAVE 5 — TRUST & SHIP HARDENING
| # | Mission | Exit demo |
|---|---|---|
| 5.1 | PHI Guardian workspace: side-by-side scrub diff, per-candidate accept/reject, surrogate editing | Walk a document candidate-by-candidate |
| 5.2 | Audit completeness + repair: every PHI exit logged (files AND clipboard); re-anchor/repair tool (retires the crash-window high finding permanently) | Corrupt the store on purpose; repair preserves history |
| 5.3 | Universal binary (arm64 + x86_64); notarization executes the day a Developer ID exists | lipo shows both slices |
| 5.4 | Open-finding burn-down: the 8 low findings + any wave-introduced debt | Red-team returns clean |

### WAVE 6 — VALIDATION & AUDIT (the terminal wave)
| # | Mission | Exit demo |
|---|---|---|
| 6.1 | Mockup-driven UI acceptance: walkthrough specs per surface, partner-ready demo path | A stranger navigates the app unattended |
| 6.2 | Human test scripts: live-dictation kit, pilot onboarding run, acceptance checklists | Pilot-ready |
| 6.3 | External-grade audit: fresh-eyes security review, compliance evidence bundle (HIPAA/GDPR/SOC-2 posture mapped to shipped controls), full eval re-run | Audit report with zero open highs |
| 6.4 | Release `1.0.0`: assembly, notes, drills, delivery report | Shipped |

## 5. New evaluation surfaces (added with their waves)

- **G5 — Agent-output gate (Wave 2):** every model suggestion quarantined pre-accept;
  provenance complete on every field; consent+audit present on every endpoint call;
  refusal ledger consistent. A note containing unaccepted AI text fails the gate.
- **G6 — Case-store integrity (Wave 1):** crash-mid-write recovery; encrypted at rest;
  no-PHI key invariant.
- **G3 — CPT golden set (Wave 3.2).** Existing G1/G2/G4 re-run every wave.

## 6. Execution mechanics

- One dynamic-workflow run per wave, amended forward (warm cache between waves).
- Missions strictly one-at-a-time (operator ceiling); `surgeon-checks` gate after each;
  mutation drill + fresh-eyes red-team per wave; confirmers for every finding.
- Every mission updates `STATUS.md`; this document changes only by explicit revision.
- Sequencing honors the operator's instruction: code first; mockups, human test scripts
  and audits are Wave-6 terminal activities. Automated gates stay continuous — they are
  free, and they are why the claims in our docs are true.

## 7. Standing risks & owners
| Risk | Owner | Standing mitigation |
|---|---|---|
| Operator machine busy (engine running) | Operator | Wave waits or operator authorizes |
| Developer ID absent | Architect | 5.3's publish-release.sh is self-guarding: the day a Developer ID identity exists in the keychain, the same script signs + notarytool-submits + staples. Until then: checksum-verified universal DMG on the private release channel (pilot-grade) |
| EULA legal review | Architect | Shipped: EULA + Pilot Evaluation Agreement templates (docs/LEGAL/), counsel-review markers; pilot phase runs on the Pilot Agreement (no fee → liability cap at $0) |
| Design partner acquisition | Architect | Shipped: full outbound kit (docs/partner-kit/) + live landing page; operator sends ready drafts (the one human step) |
| Model quality on practice hardware | Architect | G5 + deterministic floor; endpoint is swappable per practice |
| Solo-keyperson continuity | Architect | Missions, gate, this plan + private remote (github.com/0xda7/kestrel-surgical) as offsite backup — any engineer can inherit |

### 7.1 Operator directive 2026-10-16 — zero-budget GTM ownership

The operator overruled the earlier "operator-owned walls" framing: every
external dependency gets an architect-owned zero-budget path, built up to the
last automatable step. Executed same day:

1. **Licensing E2E without the production pass phrase** — pilot signing key
   generated (`~/KimiK3_Nvidia/KESTREL-SURGICAL-PILOT-SIGNING-KEY.txt`, 0600,
   raw Ed25519; public half `W3ptLu2NN8E2m+t0eVYYKP7B9A2Y2a45QBaO9eYH1b8=`),
   a real pilot license signed and openssl-verified. Mission 4.3 amended:
   bake production + pilot public keys; in-app E2E acceptance uses
   `~/KimiK3_Nvidia/pilot-license.txt`; the operator's pass-phrase step
   remains only for production licenses (scripted, 30 seconds, launch day).
2. **Legal instruments shipped** — docs/LEGAL/EULA-TEMPLATE.md +
   PILOT-EVALUATION-AGREEMENT-TEMPLATE.md, matched to check-pinned product
   claims, plainly marked for counsel review before paid production use.
3. **Distribution channel live** — private remote `0xda7/kestrel-surgical`
   (main + rc tags pushed; also the offsite backup), and
   `tools/publish-release.sh`: clean-tree/tag preconditions, DMG + SHA256SUMS,
   gh release with post-verify download-and-rechecksum, notarization
   self-guarding on Developer ID presence.
4. **Partner funnel live** — docs/partner-kit/ (ICP, outreach sequence,
   objection table) + public landing page
   https://0xda7.github.io/kestrel-surgical-site/ (verified HTTP 200).

Standing truth this directive does NOT waive: notarization itself cannot run
without Apple-issued credentials (the script is ready the day they exist);
counsel sign-off is still required before paid EULA use; the outreach emails
are sent by the operator, not the factory.

# Mission journal — G2 De-ID Evaluation Harness (2026-10-13)

Executor: atomic agent · Mode: inline (the plan is the execution graph; gate =
`swift build` + `swift run surgeon-checks`, all green at 95)

Assistant-workflow: inline
Assistant-duration: ~15m converged, estimated 45m (18:54 → 19:09)
Assistant-verification: swift build passed: zero errors, zero warnings in the three touched files (the 10 warnings that appear on a full recompile live in untouched CheckRunner.swift and reproduce at HEAD — verified by stash + forced recompile — so they are pre-existing, not new)
Assistant-verification: swift run surgeon-checks terminal passed: Executed 95 checks, 0 failures (89 existing + the 6 mandated G2 checks, all registered in __checkSet; all six individually ok)
Assistant-verification: scratch @testable binary (symlinked SurgeonKit sources, /tmp, deleted after) passed: corpus stats 120 passages / 780 planted / 18 distinct classes / every passage planted ≥ 1; every class recall 1.000; overall recall 1.000; mask-mode leaks 0; surrogate-mode leaks 0; worst-class + coverage lines rendered

## What was built

**`Sources/SurgeonKit/DeIdEvalHarness.swift`** (new, Apache-2.0, MedKit-bound,
Foundation-only) — the plan's API verbatim:
- `GroundTruthEntry` (text + kind), `ClassScore` (recall computed, never
  stored, so it cannot disagree with planted/detected), `EvalPassage`,
- `DeIdEvalCorpus`: 120 passages = 6 carrier templates (operative note, clinic
  note, referral letter, teaching vignette, phone note, discharge summary) × 20
  slot permutations from fixed value tables; 780 planted identifiers covering
  all 18 detector-owned DeIdKinds (dates in all 9 supported shapes including
  Spanish long-form and ordinals; space-split labeled SSNs; labeled MRN /
  patient / account / insurance IDs; lot + serial labels; ZIPs; two ages ≥ 90
  plus under-90 noise that must survive; streets; RFC1918 IPs; example.com
  mail and URLs; valid DNIs; licenses; the classic valid NPI 1234567893 and
  its invalid neighbor 1234567894 planted as an expected REVIEW candidate;
  personName via honorific pattern AND the 12-name roster passed as
  `knownNames` — the documented v0 mechanism, so both name paths are exercised),
- `DeIdEvalHarness.evaluate(mode:)` — scores the REAL DeIdentifier, matching
  each planted entry against findings of the same class and exact string
  (greedy, one finding consumed per plant); `residualLeaks(mode:)` — planted
  identifiers surviving scrubbing verbatim, review candidates excluded
  (retained by design for human sign-off; loudly reported, never silently
  kept),
- `DeIdEvalReport.renderedReport()` — byte-identical every run (elapsed
  milliseconds deliberately never rendered), per-class planted/detected/recall,
  worst class named under a total order (recall asc, planted desc, name asc),
  and an honest not-yet-covered line (currently "none", plus the explicit
  disclaimer that unlabeled out-of-roster names are unmeasured until v1 NER).

**`Sources/surgeon-checks/SurgeonChecks.swift`** — `// MARK: - G2 eval harness`
with the 6 mandated checks, all registered in `__checkSet`:
determinism (two builds identical), size floor (≥120 passages, every passage
≥1 planted, ≥400 total — actual 120/780), covered-class recall == 1.0 in mask
mode plus a coherence assertion that every covered class actually has planted
entries (a class with nothing planted proves nothing), residual leaks zero in
mask mode, rendered report deterministic + contains "recall" and "worst",
surrogate-mode leaks zero.

## Decisions taken (and why)

1. **Detector strengthened at the corpus-compat boundary: labeled NPI is now
   Luhn-gated over the 80840 prefix** (`isValidNPICheckDigit`, mirroring the
   DNI check-letter branch exactly): labeled+valid → scrub as `.npi`;
   labeled+invalid → `.reviewCandidate`. The plan mandates planting
   1234567894 "as an expected REVIEW candidate"; without the gate the v0.3
   detector scrubbed it silently, hiding a probable typo of a real provider
   number. This is a strengthening (the deciding-check-digit doctrine v0.3
   established for DNI), never a weakening; the header comment that said
   Luhn was "deliberately NOT ported" was updated. The existing
   `testLabeledNPIIsMaskedAndPlainDigitsAreNot` already used the Luhn-valid
   1234567893 and passes unchanged; bare 10-digit runs still go to the phone
   detector, as that comment requires.
2. **Phone/fax value shape fixed on the corpus side, not the detector's**:
   first run failed 0/60 phone and 0/20 fax recall — my initial "555-01"+4
   digits values are only 9 digits and the phone pattern correctly requires
   10. The codebase's own fictional-phone convention (existing fixtures:
   "(555) 010-2345") is 10-digit `(555) 01X-XXXX`; the corpus now uses that
   shape in the 555-01xx / 555-02xx blocks. The detector was right; the
   values were not phone-shaped. (Noted in passing: DeIdentifier's surrogate
   generator emits the 9-digit "555-01"+4 shape — harmless for scrubbing but
   not re-detectable as a phone; left untouched, out of mission scope.)
3. **Review candidates are excluded from residual-leak scanning** and that is
   documented in both the harness doc and the leak descriptions: the invalid
   NPI (and any letter-invalid DNI) is retained BY DESIGN for human sign-off;
   a leak is a planted identifier the pipeline claims to scrub but doesn't.
   The residual-PII-zero release requirement still holds for every scrubbed
   class.
4. **Two dates in one passage are always ≥ 32 days apart** (discharge pairs
   table): surrogate/dateShift offsets are ≤ 30 days, so a shifted date can
   never land exactly on another planted date's string and fake a leak.
5. **`elapsedMilliseconds` is stored but never rendered** — the report must be
   byte-identical every run; timing stays information-only, never a gate.

## Gate evidence

- `swift build` → Build complete! — zero errors; zero warnings from the
  touched files (CheckRunner.swift's 10 warnings pre-date the mission,
  reproduced at HEAD with a forced recompile after `git stash`).
- `swift run surgeon-checks` → **Executed 95 checks, 0 failures** (89 + 6,
  exit 0). All six G2 checks individually `ok`.
- Scratch `@testable` run (outside the repo, since the types are internal):
  passages 120 · planted 780 · classes 18 · per-class recall all 1.000 ·
  overall 1.000 · mask leaks 0 · surrogate leaks 0 · 32,623 chars · ~393 ms
  whole-corpus (information only).
- The first gate run caught exactly what the harness exists to catch (the
  9-digit phone shapes, 60+20 misses named by class and passage) and the fix
  was made in the value tables — no detector was weakened anywhere.
 - Diff scope: 3 files (DeIdEvalHarness.swift 486 lines new, DeIdentifier.swift
   +34/−5, SurgeonChecks.swift +55) — nothing else touched.
- Nothing committed — tree left dirty for supervisor review.

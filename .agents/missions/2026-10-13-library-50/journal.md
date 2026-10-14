# Mission journal — Procedure Library 10 → 50 (2026-10-13)

Executor: atomic agent · Mode: inline (the plan is the execution graph; gate =
`swift build` + `swift run surgeon-checks`, all green at 89)

Assistant-workflow: inline
Assistant-duration: ~10m converged, estimated 45m (18:32 → 18:42)
Assistant-verification: swift build passed: zero errors, zero warnings (ProcedureLibrary.swift, SurgeonChecks.swift, ScribeEngine.swift all recompiled clean)
Assistant-verification: swift run surgeon-checks terminal passed: Executed 89 checks, 0 failures (83 existing + the 6 mandated Library-50 checks, all registered in __checkSet)
Assistant-verification: python field-for-row audit passed: independent parser compared every one of the 40 new Swift rows against the plan table (id, name, synonyms, region, laterality, implant, tourniquet, cpt) — PASS; original ten untouched and in order; coded 17 / refused 33 as computed from the tables

## What was built

**`Sources/SurgeonKit/ProcedureLibrary.swift`** — `all` grown from 10 to
exactly 50, rows 11–50 appended in table order after `carpal-tunnel-release`:
- Synonyms exactly as listed per row (lowercase, including the short keys
  "diep", "stsg", "ftsg", "orif hand", "port-a-cath").
- Laterality per the table: 21 `.required`, 16 `.optional`, 13 `.none`
  (across all 50).
- `requiresImplantFields: true` on exactly two rows — `tissue-expander-breast`
  and `port-placement-chemo`; every other new row false.
- `requiresTourniquetField: false` on all 40 (tourniquet stays with
  carpal-tunnel-release, as the plan's `tourn.` column dictates).
- cptCode on exactly 11 new rows (11–16, 18, 25, 26, 27, 34 → 67916, 19300,
  19328, 19357, 19364, 19367, 15100, 26055, 26123, 25111, 10520); the other
  29 carry `nil` — the "component/variant-coded, human decides" refusal, not
  a gap. Nothing invented, nothing completed.
- Header doc comment refreshed from "the ten procedures" to the fifty-row
  spine, restating the nil-cptCode doctrine.

**`Sources/surgeon-checks/SurgeonChecks.swift`** — `// MARK: - Library 50`
section with the 6 mandated checks, all registered in `__checkSet`:
1. `testLibraryCarriesExactlyFiftyProcedures` — `all.count == 50`.
2. `testLibraryIdentifiersAreUnique`.
3. `testLibraryKeysAreCollisionFree` — re-implements the library's fold
   (case/whitespace/dash collapse) and asserts every name+synonym key maps to
   exactly one procedure id (same-procedure fold dups such as "browlift"
   ≡ "Brow lift" are not cross-procedure collisions and pass by design).
4. `testSpotLookupsAcrossTheForty` — the 10 listed lookups (diep, trigger
   finger, stsg, brachioplasty, ear pinning, gyno excision, chemo port,
   lipoma removal, dupuytren release, forehead lift) resolve to the tabled ids.
5. `testCodedVersusRefusedCounts` — exactly 17 non-nil cptCode, 33 refused
   (6 original + 11 new; integer computed from the tables, asserted exactly).
6. `testNoLateralityLeaksIntoMidlineProcedures` — brow lift, abdominoplasty,
   rhytidectomy each built with left/right/bilateral dictated → builder
   renders "Not applicable" for all three on every side.

## Decisions taken (and why) — changes outside the table itself

1. **`testLibraryCarriesExactlyTheTenSpecProcedures` evolved into
   `testLibraryStillCarriesTheOriginalTen`** (registration updated, check
   count unchanged): the v0 check pinned `all.count == 10` and an exact id
   set, mutually exclusive with a 50-row library. It now fences the original
   ten ids as a subset (notes and CPT suggestions reference them; "stable
   forever" means they survive growth); the exact-count pin moved to the
   mission's own check 1.
2. **`testLateralityDeclarationsMatchTheSpec` expected dictionary extended
   from 10 to all 50 entries** (laterality column of the table): a missing
   key makes the dictionary lookup nil and would false-fail every new row.
   Extending it keeps this check the authoritative laterality fence for the
   whole library — strictly stronger, same name, same loop.
3. **`testScribeRefusesUnknownProcedureWithGuidance` assertion "10" → "50"**:
   the engine's refusal renders `ProcedureLibrary.all.count` live ("Choose …
   from the 50 library procedures"); the check pinned the old count.
4. **Stale "ten procedures" doc comments refreshed** (ProcedureLibrary
   header, ScribeEngine.begin comment): comment-only, no behavior change.
5. **New `testLibraryIdentifiersAreUnique` deliberately coexists with the
   pre-existing `testProcedureIdentifiersAreUnique`**: the plan mandates the
   new name explicitly; both are registered and both green.

## Deviations

- None against the table: implemented row for row, verified by an independent
  field-by-field audit (python) of the Swift source against the plan —
  PASS on all 40 rows, original ten untouched, order preserved.
- The five check-file/comment changes above are the only edits outside the
  table; each is journaled with its reason (1–3 were forced: the suite cannot
  go green at 50 with the old count pins in place).

## Gate evidence

- `swift build` → Build complete! — zero errors, zero warnings.
- `swift run surgeon-checks` → **Executed 89 checks, 0 failures**
  (83 + 6, exit 0). All six Library-50 checks individually `ok`
  (testLibraryCarriesExactlyFiftyProcedures, testLibraryIdentifiersAreUnique,
  testLibraryKeysAreCollisionFree, testSpotLookupsAcrossTheForty,
  testCodedVersusRefusedCounts, testNoLateralityLeaksIntoMidlineProcedures).
- Coded vs refused: 17 / 33 across the 50 (6 original coded + 11 new coded).
- Diff scope: 3 files (ProcedureLibrary.swift +371, SurgeonChecks.swift +139,
  ScribeEngine.swift 1 comment line) — nothing else touched.
- Nothing committed — tree left dirty for supervisor review.

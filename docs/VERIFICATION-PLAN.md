# Verification Plan — what proves this product, beyond its builders

The machine gate (500+ checks, drill-tested) proves the software does
what its pins say. It cannot prove the pins say what medicine requires.
These are the external verifications, with owners and status. The
product is not "validated" until each row is signed — and it says so
honestly in-app until then.

| # | Verification | Owner | Method / tool | Acceptance | Status |
|---|--------------|-------|---------------|------------|--------|
| 1 | Clinical constants expert review | Board-certified plastic surgeon (operator to appoint) | Read `CLINICAL-CONSTANTS-TRACEABILITY.md` against the cited sources; sign the CTM table | Every row `expert-verified` with signature + date | **open** |
| 2 | Coding engine audit vs certified coder | CCS/CPC-certified auditor | Run the ground-truth corpus (`evals/ground-truth/cases.json`) blind; compare to labels; compute Cohen's κ | κ ≥ 0.8 and every disagreement resolved with a citation | **open** |
| 3 | External red-team (fresh eyes) | Independent security reviewer | Wave-6 scope: source review, PHI-path probing, hostile-input battery | Written findings all fixed or documented-accepted | **open** |
| 4 | Regulatory classification & 62304 review | Regulatory consultant (SaMD/health-software) | Review RISK-FILE.md + architecture vs IEC 62304 / FDA SaMD guidance | Written classification opinion + gap list | **open** |
| 5 | Notarized distribution | Operator (Developer ID holder) | Import Developer ID into Keychain; publisher signs/notarizes/staples | Stapled binary verifies on a clean Mac | **open** (cert purchased, not imported) |
| 6 | Human-factors walkthrough | 1+ practicing surgeon, scripted flows | Capture→note→codes→sign→export→packet, first-run included | All flows complete without support intervention | **open** |
| 7 | Determinism replay audit | Any reviewer | Re-run signed cases on a second machine; byte-compare | Byte-identical | ready to run (machine gate covers local replay; cross-machine pending) |

**Standing rule:** no release note, sales sheet, or in-app claim may
say "validated", "FDA-cleared", or "expert-reviewed" while any row
above is open. The KNOWN-ISSUES document carries the same list in
operator language.

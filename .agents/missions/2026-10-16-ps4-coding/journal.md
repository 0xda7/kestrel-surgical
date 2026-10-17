# Mission journal — PS-4 Coding Depth: the plastic golden set (2026-10-16)

Executor: sole implementer, inline (no workflow, no subagents).

Assistant-workflow: inline
Assistant-duration: 110m total (75m + 35m machine-evidence repair) converged, estimated 90m
Assistant-verification: swift build -j 2 (under nice) passed: 0 errors on the final committed-tree shape (registration reverted, byte-exact)
Assistant-verification: surgeon-checks terminal gate GREEN TWICE in both shapes after ./make-app.sh built dist/ (untracked, gitignored): committed tree Executed 474 checks, 0 failures (twice) and transient-registration tree Executed 487 checks, 0 failures (twice; 474+13=487), all 13 PlasticCodingChecks ok and byte-identical across runs — round 1's "3 baseline failures" were the three ReleaseChecks dist-artifact checks (testDistBundleIsStampedWithTheCurrentVersion, testDistBinaryIsUniversal, testInstallNotesKeepTheAdHocDistributionPosture) failing on the missing unbuilt bundle, not code failures; the built bundle is a gate prerequisite
Assistant-verification: mutation drill, real gate run on the green baseline: tier boundary `attLowTierCeilingCM2 = 10.0` flipped to `9.9` → Executed 487 checks, 4 failures — exactly the 4 named RED (PlasticCodingChecks.testATTSizeLadderTiersKnownDefectSizesExactly, testTwoWayTierOverlapRefusesStatingBothCandidates, testG3PlasticGoldenSetNumbersArePinned, testWorkbenchRendersPlasticRuleSentencesAndRefusals — the last is the named-constant source pin catching the sabotage itself); restored `= 10.0`, re-run green (487/0)

## What landed (all in this worktree, branch factory/ps4-coding)

- `Sources/SurgeonKit/PlasticCoding.swift` — the deterministic plastic
  engine. The 14000-series ATT ladder as DATA (nine rows, each carrying
  its rule sentence: code × site family × defect-size tier, with
  `PlasticTierConstants` as named clinical constants — 10.0 / 10.1–30.0 /
  over 30.0 cm², plus the layered-repair 7.5/12.5/25.0 and graft
  100.0-cm² / 2.5-cm² unit constants). Mohs repair stacking: one
  reconstruction per defect — flap → the ATT ladder; graft → the carried
  15100/15260 families with part-thereof unit arithmetic (each unit its
  own labeled suggestion); layered repair → the carried 13100-series
  subset; graft-and-flap both documented → named stacking refusal; a
  table the catalog does not carry → the not-carried refusal (the
  component-coded doctrine), never a plausible code. Modifier web:
  bilateral → -50 (byte-identical sentence to CPTAssist), left/right →
  LT/RT, staged → -58, same-session repeat → -76 — every modifier's
  reason rides the suggestion's rationale. Ambiguity REFUSES by name:
  missing defect size → the refusal asks for the measurement; site text
  naming two (or three) families → refusal stating every size-resolved
  candidate code with its tier phrase; laterality naming more than one
  side without a bilateral statement → conflict refusal; no site family
  named → refusal for the site.
- `Sources/SurgeonKit/PlasticEvalHarness.swift` — the G3 plastic arm
  (the CPTEvalHarness doctrine, same scoring semantics): 28 fixtures /
  26 expected pairs / 6 byte-exact refusal fixtures across six case
  classes. Numbers measured IN the gate:
  attLadder 11/11, mohsRepair 9/9, plasticBilateral 2/2,
  stagedSession 2/2, repeatSession 2/2 — recall 1.000 AND precision
  1.000 per class and overall, refusals exact 6/6, invented 0, missed 0.
  A regression in any number is a red gate (pinned by
  testG3PlasticGoldenSetNumbersArePinned; the drill proved it red).
- `Sources/KestrelSurgicalApp/CodingWorkbenchView.swift` — the plastic
  section: shape (ATT / Mohs), defect size, site-as-documented,
  laterality, session, and (Mohs) documented method in; the model's
  derivation out. Suggestions render through the EXISTING
  suggestionCard (the modifier-note pattern — rule sentence beside every
  code); refusals render as warning banners, now `.textSelection(.enabled)`
  (selectable, per the PS-1 copyability doctrine). The sheet never runs
  the engine (source-pinned: no `PlasticCoding.suggest`, no
  `PlasticCodingInput(` in the view; ScribeModel forwards).
- `Sources/KestrelSurgicalApp/ScribeModel.swift` — `plasticCoding`
  published outcome + `runPlasticCoding(...)` forward; unparseable size
  text is an unmeasured defect and the engine says so by name.
- `Sources/SurgeonKit/AppChrome.swift` — 19 new plastic keys, EN + ES
  (parity auto-covers: ChromeParity iterates all cases).
- `Sources/surgeon-checks/PlasticCodingChecks.swift` — 13 checks (list
  in the CheckSet below), no XCTest framework, CheckSet-listed,
  UNREGISTERED in main.swift per protocol.

## Artifacts for the supervisor merge (protocol)

STATUS.md and Sources/surgeon-checks/main.swift are UNTOUCHED by the
committed tree (git-clean). The registration was applied TRANSIENTLY to
execute the suite, then reverted byte-exact (`git checkout --`;
git-status-proven above). Registration line — append after
`        SurgeonChecks.__codingWorkbenchCheckSet,` in the registry array:

    SurgeonChecks.__plasticCodingCheckSet,

Post-registration expectation on this tree: 487 checks, 0 failures
(all 13 PlasticCodingChecks ok), provided dist/ has been built once
via ./make-app.sh — the three ReleaseChecks dist-artifact checks pin
the untracked bundle (dist/ is gitignored build output).

Paste-ready STATUS line:

    Last update: 2026-10-16 (night, PS-4 — CODING DEPTH) — **the plastic golden set: the 14000-series adjacent-tissue-transfer ladder as data with named clinical-constant cm tiers (10.0 / 10.1–30.0 / over-30 boundaries pinned per site family), Mohs repair stacking (one reconstruction per defect — flap/graft/layered-repair, graft part-thereof unit arithmetic, not-carried tables refuse honestly), and the modifier web with its reasons visible (-50 both shapes byte-identical, -58 staged, -76 repeat); ambiguity REFUSES by name — missing measurement asks for the measurement, two-way tier overlap states BOTH candidates, conflicting laterality never codes a side; the workbench renders rule sentences per suggestion and selectable refusal banners, chrome EN/ES.** Gate 474/0 committed and 487/0 registered, green twice each (13/13 PlasticCodingChecks; dist/ built once via ./make-app.sh — the ReleaseChecks artifact pins); tier drill: attLowTierCeilingCM2 10.0→9.9 → 4 named RED → restored → green. Journal: .agents/missions/2026-10-16-ps4-coding/.

## Drill evidence (what was sabotaged, the named red checks, green restored)

- Sabotage: `PlasticTierConstants.attLowTierCeilingCM2 = 10.0` → `9.9`
  (one tier boundary flipped; 10.0 cm² defects would fall into the
  10.1–30.0 tier).
- Named RED (real gate run on the green baseline, 487 executed / 4
  failures — all four named, nothing else):
  - `PlasticCodingChecks.testATTSizeLadderTiersKnownDefectSizesExactly`
    — the ladder boundary pins (10.0 → 14000/nose → 14020/etc. broke).
  - `PlasticCodingChecks.testTwoWayTierOverlapRefusesStatingBothCandidates`
    — the stated candidates' tier phrases changed with the boundary.
  - `PlasticCodingChecks.testG3PlasticGoldenSetNumbersArePinned`
    — golden-set recall regressed below 1.000.
  - `PlasticCodingChecks.testWorkbenchRendersPlasticRuleSentencesAndRefusals`
    — the named-constant source pin (`static let attLowTierCeilingCM2 = 10.0`).
- Restored: `= 10.0`, rebuilt, gate re-run → 487 / 0,
  13/13 PlasticCodingChecks green.

## The 13 checks (CheckSet-listed; registered via the journal line above)

testATTSizeLadderTiersKnownDefectSizesExactly ·
testATTCatalogCarriesTheFullLadderAsRuleSentenceData ·
testMissingDefectSizeRefusesByNameAskingForTheMeasurement ·
testTwoWayTierOverlapRefusesStatingBothCandidates ·
testConflictingLateralityRefusesRatherThanCodingASide ·
testBilateralModifierFiresOnBothShapesWithTheReasonSentence ·
testStagedModifierFiresWithTheReasonSentence ·
testRepeatModifierFiresWithTheReasonSentence ·
testMohsRepairStackingRulesTierEachMethodOnce ·
testG3PlasticGoldenSetNumbersArePinned ·
testG3PlasticReportIsDeterministicByteForByte ·
testPlasticEngineIsDeterministicAcrossCalls ·
testWorkbenchRendersPlasticRuleSentencesAndRefusals

## Honest boundaries (proven vs deferred)

- PROVEN: everything the checks pin, on this tree, twice, plus the
  drill above. Round 1's three non-plastic failures were the
  ReleaseChecks dist-artifact checks on the missing untracked bundle;
  ./make-app.sh (run in round 2) builds it and both gates are 0-failure.
- OPS NOTE: DraftSafetyChecks.testAutosaveThroughputAndBoundedGrowthFitTypingBudgets
  is load-sensitive by calibration (honest I/O ~8 ms vs the 10 ms
  budget): two concurrent gate runs on one machine push it over —
  run gates sequentially.
- DEFERRED, with reasons:
  - Plastic suggestions are RENDER-ONLY in the workbench (no
    approve/export of plastic codes into the claim bundle yet) — the
    contract's UI criterion is render-side ("rule sentences +
    refusals"); approval plumbing touches the audited claim-bundle
    path and belongs to a follow-up.
  - Graft/layered tables are the deliberate subset the catalog carries
    (trunk/arms/legs grafts, eyelid-nose-ear-lip FTSG, trunk/arms/legs
    layered repair); other families refuse by name (the component-coded
    doctrine) rather than carrying codes the product does not own.
  - Mohs surgery stage codes (17311–17315) are not modeled; the shape
    codes the reconstruction on the defect, which is what the stacking
    rule needs. The library's 50 procedure rows are untouched (their
    nil-coded plastic rows keep their component-coded refusals).
  - Engine sentences are English, byte-pinned logic output per the
    stated ChromeParity boundary; the EN/ES chrome covers every new
    UI string (19 keys, both languages, parity-checked).

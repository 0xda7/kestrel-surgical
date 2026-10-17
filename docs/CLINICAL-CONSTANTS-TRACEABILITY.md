# Clinical Constants Traceability Matrix (CTM)

Every clinical constant in Kestrel Surgical, traced to its primary
source, the check that enforces it, and its human-verification status.
**A row without a citation is a defect; a row without a signature is
unverified — however green the gate.** Verification status vocabulary:
`unverified` (machine-pinned only) → `expert-verified` (signed below by
a board-certified reviewer with date).

| # | Constant | Value | Lives in | Primary source | Enforcing check | Status |
|---|----------|-------|----------|----------------|-----------------|--------|
| 1 | Lidocaine plain ceiling | 4.5 mg/kg | `SafetyGates.swift` `.lidocainePlain` | Standard anesthesia pharmacology teaching values; FDA lidocaine labeling (plain, infiltrative) | `SafetyChecks.testCeilingsArePinnedToPublishedValues` | unverified |
| 2 | Lidocaine + epinephrine ceiling | 7.0 mg/kg | `SafetyGates.swift` `.lidocaineWithEpinephrine` | FDA labeling / ASA teaching value with vasoconstrictor | `SafetyChecks.testCeilingsArePinnedToPublishedValues` | unverified |
| 3 | Lidocaine tumescent ceiling | 35.0 mg/kg | `SafetyGates.swift` `.lidocaineTumescent` | Klein JA. "Tumescent technique for regional anesthesia permits lidocaine doses of 35 mg/kg." J Dermatol Surg Oncol. 1990;16(3):248-263 | `SafetyChecks.testCeilingsArePinnedToPublishedValues` | unverified |
| 4 | Bupivacaine plain ceiling | 2.5 mg/kg | `SafetyGates.swift` `.bupivacainePlain` | FDA bupivacaine labeling; Miller's Anesthesia (standard teaching value) | `SafetyChecks.testCeilingsArePinnedToPublishedValues` | unverified |
| 5 | Bupivacaine + epinephrine ceiling | 3.0 mg/kg | `SafetyGates.swift` `.bupivacaineWithEpinephrine` | FDA labeling with vasoconstrictor | `SafetyChecks.testCeilingsArePinnedToPublishedValues` | unverified |
| 6 | Lidocaine plain absolute cap | 300 mg | `SafetyGates.swift` | Standard teaching absolute maximum | `SafetyChecks.testCeilingsArePinnedToPublishedValues` | unverified |
| 7 | Lidocaine + epi absolute cap | 500 mg | `SafetyGates.swift` | Standard teaching absolute maximum | `SafetyChecks.testCeilingsArePinnedToPublishedValues` | unverified |
| 8 | Tumescent absolute cap | 5_000 mg | `SafetyGates.swift` | Derived from 35 mg/kg at ~143 kg (the cap never governs below that); conservative | `SafetyChecks.testCeilingsArePinnedToPublishedValues` | unverified |
| 9 | Bupivacaine plain absolute cap | 175 mg | `SafetyGates.swift` | Standard teaching absolute maximum | `SafetyChecks.testCeilingsArePinnedToPublishedValues` | unverified |
| 10 | Bupivacaine + epi absolute cap | 225 mg | `SafetyGates.swift` | Standard teaching absolute maximum | `SafetyChecks.testCeilingsArePinnedToPublishedValues` | unverified |
| 11 | Approaching threshold | 85% of effective ceiling | `SafetyGates.swift` `verdict` | Product policy (margin warning), not a clinical constant | `SafetyChecks.testApproachingThresholdAt85Percent` | policy |
| 12 | Caprini: age 41–60 | 1 pt | `SafetyGates.swift` `Factor.points` | Caprini JA. "Thrombosis risk assessment as a guide to quality patient care." Dis Mon. 2005;51(2-3):70-78 | `SafetyChecks.testVTEKnownScoresAndBands` | unverified |
| 13 | Caprini: age 61–74 | 2 pt | `SafetyGates.swift` | Caprini 2005 (ibid.) | `SafetyChecks.testVTEKnownScoresAndBands` | unverified |
| 14 | Caprini: age 75+ | 3 pt | `SafetyGates.swift` | Caprini 2005 (ibid.) | `SafetyChecks.testVTEKnownScoresAndBands` | unverified |
| 15 | Caprini: BMI>25, minor surgery, varicose veins, hormones/OCP | 1 pt each | `SafetyGates.swift` | Caprini 2005 (ibid.) | `SafetyChecks.testVTEKnownScoresAndBands` | unverified |
| 16 | Caprini: major surgery >45 min, malignancy, reduced mobility | 2 pt each | `SafetyGates.swift` | Caprini 2005 (ibid.) | `SafetyChecks.testVTEKnownScoresAndBands` | unverified |
| 17 | Caprini: prior VTE, known thrombophilia | 3 pt each | `SafetyGates.swift` | Caprini 2005 (ibid.) | `SafetyChecks.testVTEKnownScoresAndBands` | unverified |
| 18 | Caprini risk bands | 0 low / 1-2 moderate / 3-4 high / ≥5 highest | `SafetyGates.swift` `RiskClass.from` | Caprini 2005 (ibid.), as applied in plastic-surgery validation cohorts | `SafetyChecks.testVTEKnownScoresAndBands` | unverified |
| 19 | ATT low-tier ceiling | 10.0 cm² | `PlasticCoding.swift` `attLowTierCeilingCM2` | AMA CPT, Adjacent Tissue Transfer or Rearrangement guidelines (14000-series), Professional Edition — verify against current-year book | `PlasticCodingChecks` ladder pins | unverified |
| 20 | ATT high-tier ceiling | 30.0 cm² | `PlasticCoding.swift` `attHighTierCeilingCM2` | AMA CPT ATT guidelines (ibid.) | `PlasticCodingChecks` ladder pins | unverified |
| 21 | ATT site families | scalp/arms/legs · forehead/cheek/chin/mouth/neck/axilla/genitalia/hands/feet · eyelids/nose/ears/lips | `PlasticCoding.swift` `PlasticSiteFamily` | AMA CPT ATT guidelines (ibid.) | `PlasticCodingChecks` | unverified |

## Expert sign-off

| Reviewer | Credentials | Constants reviewed | Date | Signature |
|----------|-------------|--------------------|------|-----------|
| _(empty)_ | | | | |

*This table is the product's clinical warranty. It stays in the app
bundle and the repository; the check gate refuses any constant that
loses its row here (GroundTruthChecks.testCTMIsBidirectional).*

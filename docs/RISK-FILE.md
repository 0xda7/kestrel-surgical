# Risk Management File (ISO 14971 discipline)

Every core hazard of using Kestrel Surgical in clinical practice, its
mitigation in the product, and **the named check that proves the
mitigation exists**. A hazard whose mitigation has no green check is an
open hole, whatever the prose says. Severity: S3 (major harm) / S2
(moderate harm) / S1 (minor or administrative). This file is software
lifecycle evidence in the IEC 62304 sense: the product is clinical
decision support (the surgeon of record decides and signs; the software
refuses, records, and surfaces — it never prescribes).

| # | Hazard | Sev | Mitigation in the product | Proving check |
|---|--------|-----|--------------------------|---------------|
| 1 | Local anesthetic systemic toxicity (over-ceiling dose recorded) | S3 | Hard refusal at the published ceiling with the numbers in the sentence; approaching-margin at 85%; both guards (mg/kg and absolute cap) always applied | `SafetyChecks.testOverCeilingRefusesWithNumbers`, `SafetyChecks.testApproachingThresholdAt85Percent`, `GroundTruthChecks.testDoseEngineBoundaryAndMonotonicityProperties` |
| 2 | Wrong implant size/site/side in the record (bilateral trap) | S3 | Device registry immutable after sign; bilateral interlock; three-source discrepancy re-reader (dictation vs note vs registry) | `DeviceRegistryChecks` reader pins, `SurgeonChecks` bilateral interlock suite |
| 3 | Missed VTE risk assessment before surgery | S3 | Caprini-class gate: score + class + recorded conversation; prophylaxis decision stays with the surgeon, stated in the sentence | `SafetyChecks.testVTEKnownScoresAndBands` |
| 4 | Elective flap/graft on nicotine-compromised perfusion without the conversation | S3 | Nicotine gate: recorded healing-risk conversation for elective tissue procedures | `SafetyChecks.testNicotineGateRequiresConversationForElectiveTissue` |
| 5 | PHI leak (faces/identifiers) through exports or teaching copies | S3 | PHI Guardian candidate walk (text + faces); every export path audited; face-de-ID with restore-on-reject | `PhotoGuardChecks`, `AuditCompletenessChecks` |
| 6 | Silent model failure passes as clinical truth | S2 | Deterministic floor is the note's truth; model outputs are candidates only; battery/engine states self-report in System Health | `ClinicalEntityChecks.testExtractionRefusesWithoutVerifiedArtifacts`, `FlowChecks.testAdminConsoleCarriesSystemHealth` |
| 7 | Note does not match what the surgeon dictated (silent divergence) | S3 | Byte-exact replay; provenance per field; discrepancy re-reader | `SurgeonChecks.testScribeFlowIsDeterministic`, `DeviceRegistryChecks` reader pins |
| 8 | Audit trail tampering or loss breaks clinical defensibility | S3 | Sealed hash-chain; repair tool fuzz-verified; backup/restore lifecycle | `SurgeonChecks` chain drills, `DataLifecycleChecks` |
| 9 | Software update changes clinical constants silently | S3 | Constants pinned verbatim by checks; CTM must carry every constant (bidirectional); ceiling drill proved the pin bites | `SafetyChecks.testCeilingsArePinnedToPublishedValues`, `GroundTruthChecks.testCTMIsBidirectional` |
| 10 | Licensing blocks clinical work | S2 | Fail-open-to-trial doctrine, check-pinned | `LicensingChecks` constitution pins |
| 11 | First-use lockout/confusion (consent, custody, settings) | S2 | EULA overlay gate; file custody (no keychain prompts); first-run wizard; Settings scene pinned | `FlowChecks` suite |
| 12 | Uncopyable error sentences hide failures from support/records | S1 | Zero macOS alerts (pinned absolute); selectable InlineNotice | `FlowChecks.testNoMacOSAlertsAnywhereInApp` |
| 13 | Coding ambiguity guessed (wrong claim, compliance exposure) | S2 | Refuse-on-ambiguity with both candidates stated; visible rule sentences | `PlasticCodingChecks` ambiguity pins |
| 14 | Unverified clinical constant trusted as expert-reviewed | S3 | CTM verification-status column; expert sign-off table empty until signed; ground-truth corpus carries `verifiedBy: null` | `GroundTruthChecks.testCTMCarriesCitationAndVerificationStatus`, `GroundTruthChecks.testCorpusCarriesHonestAttestation` |

**Open items (honestly):** every clinical constant is `unverified`
pending board-certified review (see CTM); external red-team not yet run;
notarization pending Developer ID import. These are tracked in
VERIFICATION-PLAN.md with owners.

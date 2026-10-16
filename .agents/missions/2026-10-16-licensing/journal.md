# Mission journal — Licensing, Mission 4.3 (2026-10-16)

Executor: atomic agent (delegated worker; supervisor context handed off
complete — baseline, conventions, and seams all preflighted before
implementation began).

Assistant-workflow: goal (run dbd0d5e1 worker)
Assistant-duration: ~55m implementation + validation, one worker session
Assistant-verification: baseline 390/0 on the clean tree BEFORE any edit (orchestrator's run, /tmp/license-baseline.log); transient-registered full gate 402/0 TWICE (390 existing + 12 LicensingChecks); suite STANDALONE 12/0 (registry temporarily only the new suite); final gate 390/0 run TWICE on the committed-tree shape with main.swift reverted byte-exact (git-diff-proven, exit-code-checked); drills ×3, each a real full-gate run — (a) fail-open removed (the expired-license degradation deleted: `now < Date.distantFuture`) → 3 red (SurgeonChecks.testExpiredMalformedAbsentAllFallOpenToTrial — the PRE-EXISTING constitutional pin went red too; LicensingChecks.testFailOpenToTrialNeverBlocksClinicalWork; LicensingChecks.testShippedPilotKeyVerifiesTheRealPilotLicenseFile) — reverted, 402/0 restored; (b) pilot key unbaked (one base64 char of the baked pilot literal flipped) → 2 red (testShippedPilotKeyVerifiesTheRealPilotLicenseFile — the real pilot license file stopped verifying; testLicensingIsLocalOnlyAndBothKeysStayBaked — the literal pin) — reverted, 402/0 restored; (c) EULA bypassable (a MISSING acceptance record treated as accepted) → 2 red (testEULAGatesFirstUseAndAcceptanceIsRecordedNeverAssumed; testEULARePresentsOnVersionChangeAndDamagedRecordsRefuse) — reverted, 402/0 restored. `nice -n 19 swift build -j 2` throughout, one build at a time, staggered against sibling worktrees.

## What landed

**`Sources/SurgeonKit/License.swift`** (edited, additive) — dual-key
validation:

- BOTH public halves baked: the production key (unchanged literal) and
  the PILOT key `W3ptLu2NN8E2m+t0eVYYKP7B9A2Y2a45QBaO9eYH1b8=` (raw
  base64, OPERATOR-MANUAL §3 / MASTER-BUILD-PLAN §7.1). A license
  signed by either anchor verifies; corrupt-literal handling stays
  `try? → nil → everything trial`.
- `LicenseClaims` gains `seats: Int` (init default 1; wire decode
  `seats ?? 1`; unknown JSON fields stay ignored — no invented
  validation). The existing public API (`Entitlement`,
  `validate(_:now:)`) keeps its exact shape and behavior: the
  pre-existing license checks (`testValidLicenseIsAccepted`,
  `testExpiredMalformedAbsentAllFallOpenToTrial`) compile and pass
  UNEDITED, and they proved it — drill (a) turned the old suite red
  the moment the degradation was sabotaged.
- `LicenseTrack` (.production/.pilot) + `LicenseInspection`
  (entitlement + track + honest English refusal sentence) via
  `LicenseValidator.inspect(_:now:)` — nil = absent. ONE private
  verification core serves both entry points, so the constitutional
  verdict and the surface's richer read cannot drift. Refusal
  sentences are engine-truth data (absent / malformed /
  wrong-signature / wrong-product / expired-with-instant), rendered
  verbatim by the surface; chrome localizes around them, never them.
- `displayLines()` — the entitlement display block as pinned data:
  `Licensee:` verbatim (a PILOT licensee's prefix rendered, never
  stripped), `Licensed until:` ISO-8601 UTC deterministic,
  `Seats:` as signed, `Track: production license` /
  `Track: pilot license (pilot signing key)`.
- The pilot PUBLIC-TEST vector: an INTERNAL overload
  `inspect(_:now:pilotKeys: [Data])` letting `@testable` checks prove
  the pilot path against a check-generated keypair. The passed keys
  REPLACE the baked pilot anchor inside the call only; the shipped raw
  key stays baked in parallel; production stays baked inside the seam;
  the public no-argument paths never change behavior (pinned: the
  generated key's signature is trial through the public path, and a
  `public…pilotKeys` regex finds nothing).

**`Sources/SurgeonKit/EULAAcceptance.swift`** (new) — the EULA record
+ terms:

- `EULATerms`: templateVersion `"2026-10-16"` (matches the shipped
  template's version line), the 11 section summaries (headings
  VERBATIM from docs/LEGAL/EULA-TEMPLATE.md — check-pinned
  section-by-section), the engineering-template disclaimer (counsel
  review before paid production use stays stated), the LICENSE-NOTICE
  pointer, and the template's closing line. Legal text is English
  DATA like engine refusals; the sheet's chrome around it is
  bilingual.
- `EULAAcceptanceStore`: one JSON record
  (`eula-acceptance.json`, Application Support, injectable directory):
  templateVersion + acceptedAt (ISO-8601 UTC) + acceptedBy (verbatim).
  `isAccepted` is truth-from-disk only — a readable record whose
  version equals the CURRENT template version; absent, damaged, or
  different-version records read as not-accepted (re-present
  honestly), never a crash. `record()` writes then READS BACK — the
  record must equal what was written or nothing was accepted.

**`Sources/SurgeonKit/LicenseFileStore.swift`** (new) — the
one-file persistence for the operator's chosen license
(`license.txt`, Application Support, injectable): import copies the
file's exact bytes; every launch re-reads them; the verdict survives
the round trip byte-exact (check-pinned); removal returns the machine
to the plain absent truth. Files only — no network construct.

**`Sources/KestrelSurgicalApp/LicensePaneView.swift`** (new) +
minimal wiring:

- Settings ▸ License, the SEVENTH tab (one tabItem + one controller in
  SettingsTabsView; the shell's doc comment updated to seven tabs):
  one open panel (NSOpenPanel) → validate → persist → the entitlement
  block rendered VERBATIM from `displayLines()`; the refusal sentence
  rides along when a loaded file is refused (trial + the honest
  sentence, never a crash); the local-only note and the seats honesty
  note beside it. `LicenseController` holds and publishes, never
  decides.
- The EULA first-use sheet (`EULASheetView` + `EULAController`),
  presented over the workspace WindowGroup: the shipped template's
  terms as data, `interactiveDismissDisabled` — the surgeon signs or
  the app is not used clinically. Accept records through the store
  (acceptedBy = `NSFullUserName()`), then re-proves from disk before
  the sheet closes; a failed write keeps the sheet up with an honest
  sentence; Decline changes nothing on disk and states the truth.
  This gate is CONSENT, not licensing — it never touches
  fail-open-to-trial (a trial machine works after acceptance; a
  licensed machine still meets the EULA first).
- 14 new AppChrome keys, EN/ES parity-audited per key; no bare chrome
  literals (the parity scan covers the new files — one interim miss,
  the interpolated template-version line, was promoted to a format key
  and the scan went green).

**`Sources/surgeon-checks/LicensingChecks.swift`** (new, 12 checks,
UNREGISTERED per the parallel-merge protocol):

1. `testPilotKeyAcceptanceThroughThePublicTestVector` — generated
   pilot keypair through the internal seam → licensed + `.pilot` +
   seats/licensee; the same file is TRIAL through the public path;
   production stays baked inside the seam.
2. `testShippedPilotKeyVerifiesTheRealPilotLicenseFile` — the
   operator's REAL `~/KimiK3_Nvidia/pilot-license.txt` verifies
   against the SHIPPED baked pilot key (track `.pilot`, licensee
   `PILOT — Kestrel Surgical Design-Partner Program` verbatim, seats
   default 1, past-expiry → trial); graceful skip with an explicit
   note when the file is absent — never a hard dependency. (Exercised
   for real on this machine every run above.)
3. `testWrongKeyRefusalIsByteExact` — a third key's signature →
   trial + the EXACT sentence; still refused through the seam with a
   different pilot key active.
4. `testFailOpenToTrialNeverBlocksClinicalWork` — absent/empty/
   whitespace/malformed/garbage/one-line/three-lines/tampered/
   expired/wrong-product → trial through BOTH public paths, every
   loaded-and-refused shape with its true sentence.
5. `testSeatsDecodeDefaultsToOneAndDisplaysAsSigned` — absent → 1
   (production fixture), carried 5 → 5 in the display block.
6. `testEntitlementDisplayDataTellsTheTruth` — the licensed block
   line-by-line (PILOT prefix verbatim, ISO until, seats, track), the
   production fixture's track, the refused-trial block, the absent
   block.
7. `testEULAGatesFirstUseAndAcceptanceIsRecordedNeverAssumed` —
   fresh → not accepted; record → accepted (version + instant +
   identity verbatim, ISO rendering); truth re-read from disk;
   removal ends acceptance.
8. `testEULARePresentsOnVersionChangeAndDamagedRecordsRefuse` —
   older AND future template versions → not accepted; damaged bytes →
   nil + not accepted, no crash; recording over damage recovers.
9. `testEULASummaryMatchesTheShippedTemplateFaithfully` — the
   template's numbered headings extracted and matched one-for-one
   (verbatim) against `EULATerms.sections`; the version line pin; the
   binding clinical truths survive the summary; the disclaimer,
   notice pointer, and closing line.
10. `testLicenseFilePersistsAcrossReloads` — byte-exact persist →
    identical inspection; removal → absent truth.
11. `testLicensingIsLocalOnlyAndBothKeysStayBaked` — no network
    construct in any licensing source (SurgeonKit trio + the pane);
    both public halves baked; the seam regex-pinned internal.
12. `testSurfacesTellTheTruthAndChromeCarriesBothLanguages` — the
    seventh tab, the pane's data lines + honesty notes, the sheet's
    no-dismiss + record-then-believe wiring, the app's sheet attach,
    all 14 new chrome keys non-empty in EN and ES, and
    OPERATOR-MANUAL §3's pilot-key truth still matches the baked
    literal.

## Honest notes

- **Seats are displayed, NOT enforced.** No multi-user infrastructure
  exists in this product this mission; the count renders exactly as
  signed and the UI says so plainly (the honesty note) — nothing more
  is claimed.
- **The EULA summary is the engineering template.** It is rendered
  faithfully from docs/LEGAL/EULA-TEMPLATE.md (headings verbatim,
  check-pinned) and carries the template's own status: NOT LEGAL
  ADVICE, counsel review required before any paid production use.
- **Sheet order on a truly fresh machine:** the EULA sheet attaches at
  the window level and first-launch onboarding attaches deeper in the
  workspace; with both pending, SwiftUI presents one and the other
  presents on its dismissal — either order satisfies the contract
  (acceptance recorded before the workspace is clinically usable),
  and on the fleet's already-onboarded machines the EULA sheet is the
  only one that appears.
- **The wrong-product refusal sentence embeds the signed product
  string** (`The license is signed, but for product "…" — not
  kestrel-surgical.`) — engine-truth data quoting the license's own
  bytes, the refuse-don't-guess doctrine.
- Permissive decode, per the contract: no seats-range rules, no extra
  required claims fields, unknown JSON fields ignored, licensee
  rendered verbatim.
- Deferred (out of mission scope, pre-existing): OPERATOR-MANUAL §3's
  "The app does not yet read a license file" paragraph is now stale —
  this mission lands exactly that wiring; the manual's §3 rewrite
  belongs to the supervisor's merge-time STATUS pass (the §3 pilot
  recipe and public half stay accurate as written).
- `STATUS.md` and `Sources/surgeon-checks/main.swift` were NOT
  committed-touched (protocol); the registration line below is the
  supervisor's to apply.

## Artifacts for the supervisor merge (protocol)

main.swift untouched by the committed tree. Registration line — append
after `    SurgeonChecks.__dataLifecycleCheckSet,` in the registry
array:

    SurgeonChecks.__licensingCheckSet,

Post-registration expectation on this tree: 402 checks, 0 failures
(verified transient-registered above; main-side merged count will be
390 + 12 = 402).

Paste-ready STATUS line:

Last update: 2026-10-16 (evening, MISSION 4.3 — LICENSING; WAVE 4,
4 of 4) — **the licensing surface: dual-key offline validation
(production + PILOT public halves baked; a license signed by either
verifies and the entitlement block says WHICH anchor vouched —
licensee verbatim with its PILOT prefix, ISO-8601 UTC licensed-until,
seats as signed), Settings ▸ License (seventh tab: open-panel import
→ validate → persist → entitlement shown, refusal sentences rendered
verbatim, EN/ES), the first-use EULA sheet (the shipped template's
terms summarized faithfully as check-pinned data — headings verbatim,
the engineering-template disclaimer carried, LICENSE-NOTICE pointed
at; acceptance RECORDED per machine — version, UTC instant, name —
read back from disk before the no-dismiss sheet closes; consent, not
licensing, so fail-open-to-trial is untouched), and seats displayed
honestly, not enforced (no multi-user infra yet — stated plainly in
UI and journal)** — LicensingChecks (12 checks) proves pilot-key
acceptance through a generated public-test vector AND against the
operator's real pilot-license.txt when present (graceful skip
otherwise), byte-exact wrong-key refusal, the fail-open constitution
(pinned twice — the old suite's pin went red in the drill), EULA
first-use gating with damaged/version-mismatched records refusing,
and local-only source pins; gate 390/0 TWICE on the branch (suite
unregistered per the parallel-merge protocol; transient-registered
402/0 TWICE + standalone 12/0, main.swift byte-exact,
git-diff-proven); drills ×3 (expired-degradation deleted → 3 red
incl. the pre-existing constitutional pin; pilot key unbaked → 2 red;
EULA bypassable → 2 red), green restored after each. Journal:
.agents/missions/2026-10-16-licensing/.

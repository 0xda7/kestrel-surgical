# Mission journal — Open-finding burn-down, Mission 5.4 (2026-10-16)

Executor: atomic agent (sole implementer, inline — no subagents per the
economy law). Worktree /Users/admin/KimiK3_Nvidia/kestrel-surgical-wt-burn,
branch factory/burn-down, fast-forwarded to main 3e41511d.

Assistant-workflow: inline
Assistant-duration: ~35m converged, estimated 45m (first file write 11:38,
final gate 11:48; context reading before 11:38 unmeasured)
Assistant-verification: swift build `-j 2` under `nice` throughout, one build
at a time; transient-registered full gate **418/0 TWICE** (412 baseline +
6 BurnDownChecks), standalone suite run **6/0** (registry temporarily only
the new suite), committed-shape gate (suite unregistered, main.swift
byte-exact, cmp-proven against the pre-transient backup) **412/0 TWICE**;
drills ×4 below, each a real full-gate run with the named check red, green
restored after each revert (final post-drill run 418/0).

## Finding map — every open finding at 3e41511, each FIXED or DOCUMENTED-ACCEPTED

The repo's only formally enumerated finding ledger is
`docs/redteam/wave-2-report.md` (12 findings: F2 HIGH; F1/F3/F4/F5/F10 MED;
F6/F7/F8/F9/F11/F12 LOW). State on arrival, after the wave2-review fix
(bbaa712): F1–F5, F8, F9, F10 already FIXED with their own confirming
checks — not re-derived here, their suites stayed green in every gate run
of this mission. This mission closed what remained:

| Finding | Disposition | Check / reason |
|---|---|---|
| F6 (LOW) model bytes inside our discard notices | **DOCUMENTED-ACCEPTED, made durable** — acceptance lived only in the wave2-review journal; now shipped in docs/SECURITY.md §Known accepted residuals | Reason: display-only, length-bounded (field name ≤40 chars; value ≤2,000 by the F5 caps, control/bidi/zero-width scalars refused upstream), reachable only from an operator-configured loopback endpoint. Pinned present: `testSecurityDocDisclosesEveryNetworkSurfaceAndTheAcceptedResiduals` |
| F7 (LOW) consent withdrawal cannot stop an in-flight call | **DOCUMENTED-ACCEPTED, made durable** (same section) | Reason: window bounded to one call (10 s chat budget), the completed call is audited, and every later attempt re-checks consent and fails closed. Pinned present: same check |
| F11 (LOW) loopback battery missed parser edge forms | **UPGRADED accepted→PINNED, FIXED as an untested gap** | `testLoopbackValidatorPinsTheStrictAllowEdgeForms` drives the real `InferenceProvider.validatedEndpoint` seam: refuses `0.0.0.0`, `127.1`, `localhost.`, `0x7f000001`, `2130706433`, `127.000.000.999`; accepts by design `127.000.000.001` and `user@127.0.0.1` (every reachable address is 127/8). Strict-allow is now proven, not incidental |
| F12 (LOW) artifact-download egress unstated beside the loopback claim | **FIXED** — docs/SECURITY.md claimed "one possible network operation" while the app has exactly two surfaces | Same doc check: the stale sentence must stay dead; the doc must name both surfaces, `huggingface.co`, the `artifact-download egress` paragraph, and the `modelCall`/`modelDownload` audit kinds |
| Dist binaries tracked (54 MB ONNX dylib, 20 MB DMG, 11 MB app binary — the repo's only >1 MB blobs) | **FIXED (hygiene)** | `testDistStaysUntrackedAndTrackedFilesStayUnderTheBlobCeiling` (dist/ untracked + 1 MB blob ceiling on every tracked file), `testDistIsIgnoredAsGeneratedBuildOutput` (.gitignore line + live `git check-ignore`) |
| Wave debt: TODO/FIXME/HACK in Sources | **FIXED by proof of absence** | `testSourcesCarryNoDebtMarkers` — comment-region scan; the only 3 raw hits are Spanish UI copy meaning "everything" (AppChrome.swift:1202,1218,1219 — string literals, not markers) |
| Mission 5.3 evidence (universal binary + notarization self-arming) | **CLOSED BY EVIDENCE** — no code mission needed | `testPublishReleaseNotarizationGateIsSelfArming` (SOURCE PIN, named as one) + the machine evidence below |

**On the count "8 low findings":** MASTER-BUILD-PLAN §3 (d616cc5, 2026-10-15
14:03 — written before wave 2) says "8 low findings open", but no tracked
document enumerates eight; the only enumerated LOW findings in the entire
history are wave-2's six, of which F8/F9 were already fixed. The exact
eight could not be reconstructed from tracked evidence and I do not claim
to have found "exactly eight". What I claim: every open finding the repo
records at 3e41511 is enumerated above and each is FIXED with a confirming
check or DOCUMENTED-ACCEPTED with a reason.

## Wave-debt sweep

`grep -rn "TODO|FIXME|HACK" Sources/` → 3 hits, all Spanish "TODO" (= all/
everything) inside EN/ES UI strings, enumerated above; zero debt markers in
code. Drill leftovers grepped absent after the drills: marker scan 3/3
string-literal hits, no `.bak` files, sabotaged files restored byte-exact
(cp backups moved back, egress sentence and notarytool line re-verified
present). No TODO/FIXME/HACK was scheduled with an owner because none
exists to schedule — that is the sweep result, not an omission.

## Dist hygiene (no history rewrite)

- `git rm --cached -r dist/` — the eight tracked dist paths leave the index;
  the files stay on disk; history untouched (the blobs remain reachable at
  old commits; no filter-branch/filter-repo was run, per contract).
- `.gitignore` gains `dist/` — a plain `git add dist/...` now refuses
  (proven live in drill A: the sabotage needed `-f`).
- `ReleaseChecks` re-pointed to the BUILT bundle: header and missing-bundle
  failure messages now name dist/ as make-app.sh's untracked output ("run
  ./make-app.sh"); verification logic is unchanged — it verifies whatever
  bundle was actually built on this machine, which after the untrack can
  only be the built one.
- `.github/workflows/ci.yml` builds the bundle (`./make-app.sh`) before the
  gate so a fresh checkout still passes ReleaseChecks without tracked bytes.
- Fresh-clone consequence, stated: `swift run surgeon-checks` without a
  prior `./make-app.sh` fails the three dist-verifying ReleaseChecks loudly
  (by design — package before gating).

## Mission 5.3 closed by evidence (criterion 4)

Machine evidence, captured 2026-10-16 on this worktree's rc3 dist bundle:

```
$ lipo -info "dist/Kestrel Surgical.app/Contents/MacOS/KestrelSurgicalApp"
Architectures in the fat file: … are: x86_64 arm64
$ lipo -info "dist/Kestrel Surgical.app/Contents/lib/libonnxruntime.1.20.1.dylib"
Architectures in the fat file: … are: x86_64 arm64
$ plutil -extract CFBundleShortVersionString raw …/Info.plist → 1.0.0-rc3 == VERSION
$ shasum -a 256 dist/Kestrel-Surgical-1.0.0-rc3.dmg
2a08c26ca9127b2b9f7a50c402f921bdbd755f6de63dd5e97fbe370d96a8985a
```

Notarization self-arming (tools/publish-release.sh): `security find-identity`
gates a two-branch publisher — a "Developer ID Application" identity in the
keychain triggers codesign + `notarytool submit` + `stapler staple` with no
script change; its absence ships the stated AD-HOC + SHA-256 channel. No
Developer ID exists today (an operator purchase); nothing was signed or
submitted by this mission. Held in the gate by
`testPublishReleaseNotarizationGateIsSelfArming` (source pin — it proves the
script's shape, not a notarized artifact).

## Drills (each a real full 418-check gate run)

| # | Sabotage | Red check | Restore |
|---|---|---|---|
| a | dist re-tracked: `git add -f dist/INSTALL.txt` (plain `git add` was already refused by .gitignore — the ignore half proven live first) | `BurnDownChecks.testDistStaysUntrackedAndTrackedFilesStayUnderTheBlobCeiling` → 418/1 | `git rm --cached` → 418/0 |
| b | `// TODO: burn-down drill marker` appended to Sources/SurgeonKit/AgentPipeline.swift | `BurnDownChecks.testSourcesCarryNoDebtMarkers` → 418/1 | backup moved back; the drill-C run shows the debt check ok again |
| c | artifact-download-egress paragraph deleted from docs/SECURITY.md | `BurnDownChecks.testSecurityDocDisclosesEveryNetworkSurfaceAndTheAcceptedResiduals` → 418/1 | backup moved back |
| d | `xcrun notarytool submit …` line deleted from tools/publish-release.sh | `BurnDownChecks.testPublishReleaseNotarizationGateIsSelfArming` → 418/1 | backup moved back → 418/0 |

Note for the reviewer: drill (a) also demonstrates that the check catches
ANY re-tracked dist path (INSTALL.txt is 4 KB — the path pin fires before
the size ceiling), and drill (b) demonstrates the check catches markers in
any Swift source file, not just the files this mission touched.

## Gate ledger (this mission's own runs)

- transient-registered full gate: 418/0, 418/0 (twice)
- standalone BurnDownChecks: 6/0
- drills: 418/1 (×4, one named red each), final post-drill 418/0
- committed shape (suite unregistered): 412/0, 412/0 (twice) — baseline
  preserved, never re-derived mid-mission per the serial amendments
- every build `nice -n 19 swift build -j 2`, one at a time

## Honest notes / deferred

- **No fresh red-team pass.** Mission 5.4's plan exit demo says "red-team
  returns clean"; an adversarial review with fresh eyes is wave-6/6.3
  (external-grade audit) work. This mission closes recorded findings and
  debt with pinned confirmers; it does not self-certify as a red team.
- **SECURITY.md header count line** ("(179 checks) … Last verified
  2026-10-15") is stale, but sibling lane 5.2 (factory/audit-complete)
  already removed it in their SECURITY.md rewrite; I left it untouched to
  avoid a needless merge collision. My edits are confined to §Local-only
  and the new residuals subsection; 5.2's are §The audit chain + header.
- **STATUS.md untouched per protocol.** Observed for the supervisor, not
  fixed here: the "Remaining to 1.0 final" list carries items 5–8 twice
  (verbatim duplicate block). MASTER-BUILD-PLAN §3 is also stale ("Intel-
  only; … 8 low findings open") — its own §6 says it changes only by
  explicit revision, so that edit belongs to the architect.
- The F11 battery expectations (which forms refuse vs accept-by-design)
  were taken from the wave-2 report's code analysis and then PROVEN by the
  first standalone run — the seam behaved exactly as pinned, including
  `127.000.000.999` refused (leading zeros do not relax the octet range).
- One honest build-time lesson: the debt-marker sweep's first run caught
  its own doc comments (the check file itself contained the literal
  tokens). Reworded the comments and split the pattern literal so the
  suite survives its own sweep.

## Artifacts for the supervisor merge (protocol)

STATUS.md and Sources/surgeon-checks/main.swift were NOT touched by the
committed tree (main.swift cmp-proven byte-exact against the pre-transient
backup). To apply at merge:

(a) Suite registration line — append after
`    SurgeonChecks.__phiguardCheckSet,` in the registry array:

    SurgeonChecks.__burnDownCheckSet,

(b) Paste-ready STATUS line (one line, to be placed as the newest
"Last update" entry):

    Last update: 2026-10-16 (MISSION 5.4 — OPEN-FINDING BURN-DOWN; WAVE 5) — **the backlog-emptying wave: every open finding closed or durably accepted** — wave-2's three accepted LOWs (F6/F7/F11) now live in SECURITY.md §Known accepted residuals (F11 upgraded from accepted-untested to PINNED: the loopback strict-allow edge forms driven through the real validation seam), F12 fixed by disclosing BOTH network surfaces beside the loopback claim (inference seam + operator-initiated, digest-pinned model-artifact downloads — the stale "one possible network operation" sentence is dead and pinned dead), the wave-debt sweep proven EMPTY (zero TODO/FIXME/HACK in Swift comments; the only raw hits are Spanish UI copy meaning "everything"), and dist hygiene landed WITHOUT history rewrite: the 54 MB ONNX dylib / 20 MB DMG / 11 MB binary are untracked (git rm --cached, blobs stay reachable in history), .gitignore carries dist/, ReleaseChecks re-pointed to the BUILT bundle, CI builds it first; mission 5.3 CLOSED BY EVIDENCE (rc3 lipo: x86_64+arm64 on app binary AND dylib; publish-release.sh notarization self-arming pinned) — BurnDownChecks (6 checks, unregistered per protocol; transient-registered 418/0 TWICE, standalone 6/0, committed tree 412/0 TWICE); drills ×4 (dist re-tracked → red; debt marker planted → red; egress disclosure deleted → red; notarytool line removed → red), green restored after each. Journal: .agents/missions/2026-10-16-burn-down/.

(c) Post-registration expectation on this tree: 418 checks, 0 failures.

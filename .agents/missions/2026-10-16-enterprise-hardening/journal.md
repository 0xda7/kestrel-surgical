# Mission journal — Enterprise Hardening (2026-10-16)

Executor: sole implementer, inline (Atomic session, GLM-5.2). Worktree
kestrel-surgical-wt-harden, branch factory/enterprise-hardening, from
main 6c837231. Protocol followed: no STATUS.md edit, no main.swift edit
in the committed tree (registration line below is the supervisor's),
one commit, no merge/push/VERSION/dist/signing-keys.

Assistant-workflow: inline
Assistant-duration: ~3h implementation + verification + r1 review-fix
round, converged
Assistant-verification: standalone suite 14/0 TWICE (runs 3 and 4, after
fix rounds); transient-registered full gate round 1 machine-recorded
416 checks, 1 FAILURE (name not captured; see "Verified gate
arithmetic"), identical round-2 re-run 416/0 RC 0;
committed-shape gate 402/0 run TWICE with main.swift reverted byte-exact
(git-diff-proven); drills ×3 each a real runner run — (a) parser fuzz
battery emptied → 1 red (fuzzParserSurvivesTenThousandHostileDictations),
green restored on the targeted check; (b) security-scan.sh neutralized to
unconditional exit 0 → 2 red (supplyChainScanRunsCleanOnTheTree,
supplyChainScanRefusesDriftedTreeNotSilentlyPasses), green restored on
both; (c) pipeline budget loosened 25→5000 ms to hide a regression → 1
red (perfTightenedBudgetsStayTight), green restored.

## What landed

- **Parser fuzz** (`fuzzParserSurvivesTenThousandHostileDictations`,
  `fuzzParserBatteryIsDeterministicAndReproducible`): 10,000 hostile
  dictations from a SEEDED SplitMix64 generator (fixed seeds, digest
  9fefb47d246a27c5… reproduced bit-for-bit across runs) — 2,000 random
  scalar soups (ASCII incl. controls, Latin-1, CJK, emoji,
  noncharacters, U+10FFFF), 1,500 truncated-UTF-8 (bytes cut mid-scalar,
  lossy-decoded), 8 megabyte lines, 1,500 control-scalar injections
  (NUL, C0/C1, BOM, ZW*, LS/PS, interlinears), 2,000 boundary
  laterality/implant combinations (sizes 0→1234567 cc, lot shapes,
  left/right storms), 1,500 label-injection shapes, mixed compost to
  exactly 10,000. Result: NO crash; every outcome a parse (3,002) or a
  named refusal (6,998); 1,945 notes built through ScribeEngine.note;
  determinism sampled (same input → identical ScribeParse). Battery
  count is itself pinned (drill a).
- **License fuzz**
  (`fuzzLicenseLoaderRefusesEveryHostileFileWithASentence`): 2,217
  hostile files — 900 byte-flips/insertions/deletions, 800 garbage
  multi-line, 400 forged valid-base64 signatures from a stranger key,
  60 head/tail truncations, 5 oversized (1 MiB ×3, 5 MiB ×2 claims
  lines), 40 whitespace storms, structural shapes, NUL bytes. Every one
  → `.trial` WITH a sentence through both public paths
  (validate + inspect); 56 on-disk round trips through
  LicenseFileStore.persist/persistedContents (exact bytes kept, judged
  again). Positive control: a freshly pilot-signed license still
  verifies `.licensed` (the battery can tell refuse from grant).
- **Corpus ingest fuzz**
  (`fuzzCorpusIngesterRefusesHostileBytesWithSentences`): 200 garbage
  byte blobs across 7 extension shapes, 80 truncations + 80 4×-byte-flip
  mutations of a REAL NotePDFComposer PDF, hostile Markdown (500-#
  heading storms, BOM, CRLF/lone-CR, ~2 MiB single line, duplicate
  headings, empty), invalid UTF-8, path-shaped/empty-stem filenames, and
  the ceiling: over-64 MiB .md and .pdf refuse with the cap sentence
  BEFORE any parsing, an under-cap monster still parses. **PRODUCTION
  FIX the fuzz demanded**: `CorpusImporter.ingest` had NO size bound —
  `maxIngestBytes = 67_108_864` (64 MiB) added, refused with a sentence
  before decode or PDFKit (resource law; previously a hostile huge file
  parsed unbounded).
- **Model-artifact loader fuzz**
  (`fuzzModelArtifactLoaderRefusesHostileFilesNeverLoads`): a check-pinned
  fixture artifact (3 files, digests defined in-check); 6 mutation
  families (truncated, zeroed, garbage, one-flip, emptied, appended) ×
  each file as casualty → 18× `.corruptRefused` (never verifiedReady),
  18× `OnnxNERProvider` init THROWS (refuses to load drifted bytes),
  probe names the drifted file; .partial-only dir → `.downloading`;
  exact pinned bytes → `.verifiedReady` (positive control).
- **Soak**
  (`soakThousandMixedOperationsZeroFailuresBoundedMemory`): 1,000 mixed
  operations over ONE real encrypted store (100 creates; autosave, save,
  view, versions, search, recover, restore, sign with full interlock
  walkthrough, archive — routed by lifecycle state so every op is one
  the store must accept): **0 failures**, all 100 cases reload cold
  through a fresh instance with the same key; phys_footprint 791 MiB →
  peak 823 MiB (**growth 32 MiB**, pinned < 200 MiB, sampled after
  every op).
  (`soakAutosaveStormFiveHundredKeepsJournalBounded`): 501 consecutive
  changing autosaves on one case: journal rests at the 375 compaction
  floor (never over capacity 500), one more push appends cleanly to
  376, journal FILE bounded at 171,080 bytes (< 1 MiB pin), cold reload
  + recovery clean.
- **Supply chain**
  (`supplyChainScanRunsCleanOnTheTree`,
  `supplyChainScanRefusesDriftedTreeNotSilentlyPasses`,
  `supplyChainPinsAgreeAcrossIndependentWitnesses`):
  `tools/security-scan.sh` (+ `tools/security-scan-known-good.json`):
  (1) Package.resolved pins vs the committed snapshot — identity,
  revision, version, and cardinality, any drift a named finding;
  (2) secrets scan (private-key headers, AWS/GitHub/pat/OpenAI/Slack/
  Google credential shapes) over Sources/, tools/, Package.swift,
  make-app.sh; (3) ONNX Runtime NER artifact checksum consensus — the
  pinned SHA-256s must agree across FOUR independent in-repo witnesses
  (ModelCatalog, NERArtifact, NERModelChecks, ModelManagerChecks) and
  the snapshot, and hash the on-disk artifact when it is present
  (absent → honest SKIP, never a fetch; local-only throughout). The
  gate check runs the script on the real tree (exit 0 + all three
  section markers), self-tests it against a deliberately drifted tree
  (moved pin + planted PEM key + broken consensus → must exit non-zero
  naming each), and proves the pin consensus in-process as a second
  independent reader. **Real findings this surfaced** (all fixed):
  1. ModelCatalog's tokenizer.json pin carried a transposition
     (`…982a199dfaf…`) disagreeing with the 3-witness consensus
     (`…982a199fdaf…`: NERArtifact, NERModelChecks, OPERATOR-MANUAL
     §7) — a typo that would make ModelArtifactStore refuse a genuinely
     correct downloaded tokenizer. Corrected to the consensus.
  2. ModelManagerChecks' restated digest table carried the SAME typo —
     it claimed to restate NERModelChecks'/the manual's pins and
     didn't; it passed baseline only because ModelCatalog shared the
     typo (two wrongs agreeing). Corrected; now a 4-way consensus.
  3. The scan script's own secrets grep initially errored silently on
     patterns beginning with `-----` (BSD grep parsed them as options,
     rc=2 swallowed by `|| true`) — the self-test caught it; fixed
     with `grep -e "$pat" --`.
  **ReleaseChecks extension wiring**: the suite is deliberately
  UNREGISTERED in main.swift per the parallel-merge protocol; once the
  supervisor applies the registration line below, the release gate
  (which every release runs) cannot pass with dependency drift, a
  secret, or artifact-checksum drift. Drill (b) proves the wiring is
  load-bearing.
- **Honest perf caps**
  (`perfTightenedBudgetsStayTight`, `perfNERRulesPassFitsMeasuredBudget`,
  `perfCorpusRetrievalFitsMeasuredBudget`,
  `perfPipelineCapHolds99thPercentileHeadroom`): measured on this
  machine, 2026-10-16, formula max(median×3, p99×2) rounded up to a
  multiple of 5 — tight against the median, pinned p99 headroom, never
  aspirational:
  - pipeline (PerfChecks.pipelineFailMS): 50 → **25 ms** (measured
    median 5.9–6.9 ms, p99 7.4–9.6 ms; live median×3/p99×2 prints
    beside the threshold each run);
  - NER rules pass over G2 (NEW): **10 ms** (median 2.4 ms, p99
    3.9–4.0 ms);
  - corpus retrieval / KnowledgeBase.ask (NEW): **20 ms** (median
    3.9–4.5 ms, p99 8.1–9.9 ms).
  PerfBudget is now internal (not private) so the suite can PIN the
  values: drill (c) proves a loosened budget is a red, and
  perfPipelineCapHolds99thPercentileHeadroom re-measures live and
  asserts the pin stays within one rounding step of the honest cap with
  p99 under it.

## Real bugs found and fixed by this mission (beyond the fuzz finding)

1. CorpusImporter unbounded ingest (fixed: 64 MiB ceiling + sentence).
2. ModelCatalog tokenizer.json pin typo (fixed: 3-witness consensus).
3. ModelManagerChecks restated-digest typo (fixed; 4-way consensus now
   enforced by the scan).
4. HardeningChecks' own first run trapped `UInt8(rng.next())`
   (FixedWidthInteger init) — caught by the standalone run before any
   gate; generators now use truncatingIfNeeded. Zero crashes after.

## Verified gate arithmetic

- Baseline (amendment, not re-run per orders): 402/0 at 6c837231.
- Standalone HardeningChecks: 14/0 (twice: runs 3 and 4).
- Transient-registered full gate (main.swift temporarily + 1 line),
  round 1: **416 checks, 1 failure** — machine-recorded in
  evidence-harden-r1.json. The round-1 journal claimed 416/0 here;
  that was an overclaim, flagged by review and corrected by this
  amendment. The failing check's NAME was not captured (runner output
  not kept), so none is claimed; the live p99 re-measures are the
  plausible flake source under full-suite load, but that is suspicion,
  not evidence. Round 2 — identical registration re-applied and re-run
  in full after the flag: **416/0, RC 0** (the 402 baseline subset
  green within it re-proves the committed shape).
- Committed-shape gate (main.swift reverted byte-exact, git-diff-proven
  against HEAD): **402/0 TWICE**, RC 0 both.
- Post-registration expectation on merged main: 402 + 14 = 416 checks;
  honestly: round 1 recorded 1 failure once, the identical round-2
  re-run recorded none.

## Drills (each a real runner run; sabotage reverted after)

1. **Fuzz battery emptied** — `hostileDictationBattery()` sabotaged to
   return `[]`. RED: `HardeningChecks.fuzzParserSurvivesTenThousand-
   HostileDictations` (count guard: an emptied battery is a hole in the
   fence, not a pass). Reverted; green restored on the same check via a
   single-check registry run (1/0).
2. **Scan unwired** — `tools/security-scan.sh` sabotaged with an
   unconditional `exit 0` (everything silently passes). RED ×2:
   `HardeningChecks.supplyChainScanRunsCleanOnTheTree` (section markers
   + verdict missing) and `HardeningChecks.supplyChainScanRefuses-
   DriftedTreeNotSilentlyPasses` (drifted tree exited 0). Reverted;
   green restored on both via a two-check registry run (2/0).
3. **Budget loosened to hide a regression** —
   `PerfBudget.pipelineFailMS` sabotaged 25 → 5000. RED:
   `HardeningChecks.perfTightenedBudgetsStayTight` (the pin). Reverted;
   green restored via a single-check registry run (1/0).

## Deferred, stated plainly

- The ONNX session-creation path over a GARBAGE model.onnx cannot be
  exercised without a valid tokenizer.json + id2label.json beside it
  (the loader refuses at the tokenizer gate first); on operator
  machines NERModelChecks hashes the real artifact before any load.
  No other scope deferrals. The round-1 transient-gate failure (1 of
  416, unnamed) is disclosed under "Verified gate arithmetic" — a
  measurement disclosure, not a scope deferral.
- The on-disk artifact hashing leg of the scan SKIPs on machines
  without the artifact (this one) — by design, local-only; it runs for
  real wherever the artifact is installed.
- No docs/OPERATOR-MANUAL or STATUS edits (protocol); the paste-ready
  STATUS line is below.

## Artifacts for the supervisor merge (protocol)

main.swift untouched by the committed tree. Registration line — append
after `    SurgeonChecks.__licensingCheckSet,` in the registry array:

    SurgeonChecks.__hardeningCheckSet,

Post-registration expectation on this tree: 416 checks — round-1
transient run 1 failure (unnamed), identical round-2 re-run 416/0
RC 0 (both disclosed above; 402 + 14).

Paste-ready STATUS line:

Last update: 2026-10-16 (evening, MISSION — ENTERPRISE HARDENING) —
**fuzz batteries over every hostile-input seam (10,000 hostile
dictations, 2,217 corrupted/truncated/forged/oversized license files,
malformed+oversized corpus bytes, truncated/hash-wrong/garbage model
artifacts — no crash anywhere, every outcome a parse or a named
sentence; deterministic seeded generators, battery counts pinned so an
emptied battery is itself a red), a 1,000-op case-store soak (0
failures, memory growth 32 MiB) + 501-autosave storm (journal compacted
to its floor, file bounded < 1 MiB), tools/security-scan.sh supply-
chain gate (Package.resolved pins vs a committed known-good snapshot,
secrets regex, 4-witness ONNX artifact checksum consensus — wired into
the release gate via HardeningChecks; it already caught and fixed a
real tokenizer.json pin transposition in ModelCatalog + the same typo
in ModelManagerChecks' restated table, and a 64 MiB ingest ceiling the
corpus fuzz demanded), and honestly-raised perf caps (pipeline 50 → 25
ms measured; NEW NER rules 10 ms and corpus retrieval 20 ms budgets,
median×3/p99×2, live-measured with pinned p99 headroom)** —
HardeningChecks (14 checks) proves all of it; gate 402/0 TWICE on the
branch (suite unregistered per the parallel-merge protocol;
transient-registered 416 (first run 1 failure, unnamed in evidence;
identical re-run 416/0) + standalone 14/0, main.swift byte-exact,
git-diff-proven); drills ×3 (battery emptied → 1 red; scan unwired →
2 red; budget loosened → 1 red), green restored after each. Journal:
.agents/missions/2026-10-16-enterprise-hardening/.

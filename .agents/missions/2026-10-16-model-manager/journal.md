# Mission journal — Model Manager (Local Catalog, Verified Download, VRAM Guidance, G-Gate Badges), Mission 2.4 (2026-10-16)

Executor: atomic agent (delegated worker) · Mode: delegated implementation
(the plan is the execution graph; gate = `swift build` + `swift run
surgeon-checks`, all green — 263/0 on the committed tree, twice)

Assistant-workflow: goal (run 7e254074-86e2-4d8e-a39d-d6e1bf29dd42)
Assistant-duration: ~45m converged, estimated 90m (21:00 → 21:35)
Assistant-verification: swift build passed (SurgeonKit, KestrelSurgicalApp, surgeon-checks targets, `nice -n 15 … -j 2`): zero errors, zero warnings from new code (pre-existing CheckRunner/CasesView warnings untouched)
Assistant-verification: swift run surgeon-checks terminal passed: Executed 263 checks, 0 failures on the committed tree — run TWICE after main.swift was reverted byte-identical to HEAD (suite unregistered per protocol)
Assistant-verification: with the suite locally registered (temporary main.swift edit, reverted before commit): Executed 273 checks, 0 failures (263 existing + 10 ModelManagerChecks); standalone (registry reduced to the Model Manager suite only): Executed 10 checks, 0 failures
Assistant-verification: mutation drill ×3, each a real gate run — (a) hash verification disabled (`guard true` in place of the digest check) → 1 red (ModelManagerChecks.testCorruptArtifactsAreRefusedAndNeverInstalled); (b) the instruct badge flipped to claim "not yet primary" — a status no eval of those models supports → 1 red (ModelManagerChecks.testBadgesClaimOnlyEvalsThatExist); (c) a length-matched corrupt artifact accepted (digest check bypassed when byte counts match) → 1 red (ModelManagerChecks.testCorruptArtifactsAreRefusedAndNeverInstalled) — restored green (273/0) after each

## What was built

**`Sources/SurgeonKit/ModelCatalog.swift`** (new) — the check-pinned
catalog. STATIC SWIFT DATA, not a live scrape (source-pinned by check:
no network constructs in the file). Five entries — the OpenMed NER
artifact (all five files, the three long-pinned digests IDENTICAL to
NERModelChecks'/OPERATOR-MANUAL §7's, cross-pinned by check) plus four
3–8B instruct GGUFs (Llama 3.2 3B, Qwen2.5 7B two-file, Llama 3.1 8B,
BioMistral 7B medical). Every file: name, byte count, lowercase-hex
SHA-256, and an https URL pinning an EXACT upstream 40-hex revision
(`…/resolve/<commit>/…`) so a digest can never float. Every digest is
REAL — fetched and verified against the pinned revision from
HuggingFace on 2026-10-16 (the orchestrator's preflight; the NER
model.onnx digest cross-checks the repo's own pin). Entries carry
quantization, parameter count, context window (nil for the classifier —
honest), RAM working-set estimate (files + serving overhead), license,
kind (instructLLM / nerClassifier), and a G-gate badge. ADR-003: every
entry is a GENERIC OpenAI-compatible-server artifact; no engine
coupling anywhere.

**G-gate badges (truthful by construction)** — `ModelGateBadgeStatus`
is a CLOSED two-case enum: `notEvaluated` and `notYetPrimary`. There
is no `.passed`, no `.primary` — because no model has earned one
(check-pinned: allCases sorted == [notEvaluated, notYetPrimary]). The
NER badge reads EXACTLY "not yet primary" (the mission's example
badge) with gate G2 and evidence naming the real STATUS facts: shipped
engine recall 1.000, augmented 1.000 — a tie, nothing beaten; the
G2-hard corpus is pending, so the rules floor stays primary. Every
instruct badge is "not evaluated": evidence states plainly that
G1/G4 are evals of the deterministic components and G5 gates
suggestion quarantine, not catalog entries — no eval exists, none is
claimed.

**`Sources/SurgeonKit/ModelArtifactStore.swift`** (new) — the artifact
half. Lifecycle states absent / downloading / verifying /
verified-ready / corrupt-refused, DERIVED FROM THE FILESYSTEM (so the
gate pins them deterministically): all files present + every digest
matches → verified-ready; any present-but-mismatched →
corrupt-refused with a refusal SENTENCE (refuse-don't-guess; never
"repair"); any `.partial` staged (or some-but-not-all files) →
downloading (an install in flight or interrupted — never "ready"); else
absent. `.verifying` is the live phase the download reports while a
fetched file's digest is being computed. OPERATOR-INITIATED ONLY: the
one `download` entry point is the only network path that exists —
constructing the store and reading states open zero sockets (proven
against a real listening server that counted ZERO connections). The
download: URLSession (ephemeral, proxy dictionary emptied, redirects
followed only when they stay https or keep the same scheme — the
pinned-host resolve→CDN hop is https; never a downgrade), streamed to
a staging `.partial` BESIDE the destination, full sha256 verified
(streamed hash — multi-GB artifacts hash in constant memory), then
ATOMIC rename into place (`replaceItemAt` over an existing file,
`moveItem` otherwise); a mismatch discards the staging file and
refuses with the sentence naming file, both digests, and the
manual-placement directory. A crash at any point leaves "downloading"
(stale partial discarded, cleanly re-fetched — pinned by check) or
"absent" — never a half-installed artifact posing as ready.
Content-free audit (mission 2.2's discipline, verbatim): a new
`modelDownload` audit kind — one entry per file attempt, success AND
refusal: entry id, file name, HOST ONLY (never the URL — query strings
carry tokens), received byte count, received digest, outcome. An
attempt whose audit entry cannot commit is REPORTED AS REFUSED, never
as success.

**`Sources/SurgeonKit/ModelHardwareGuidance.swift`** (new) — honest
VRAM/RAM guidance. `HostMachineProfile` (physical RAM, cores, GPU
name, `gpuUsableForLLM`) with a real probe: RAM/cores from
ProcessInfo, GPU honesty per compiled platform — Apple silicon's
unified-memory GPU serves llama-class models, Intel Macs' discrete
GPUs do not (llama-class runtimes dropped AMD-GPU backends on macOS),
so this product's practice hardware (verified: 2019 Intel MBP, 8-core
i9, 32 GB, AMD 5500M — Metal 3 on paper, CPU-only for LLMs in
practice) reads `gpuUsableForLLM = false` on the x86_64 build, pinned
by check. The RAM law is stated in the code: the working set must fit
what the machine can actually give inference — macOS keeps ~2 GiB,
serving needs 20% of the rest; over that bar → IMPRACTICAL with the
sentence saying so ("Do not download it here"); under it on a
CPU-only machine → slow-but-workable, NEVER "practical", with the
sentence saying CPU-ONLY explicitly and naming the numbers (RAM,
disk, cores). The 66M classifier → practical (light, CPU, local).
On a GPU-capable machine the verdict upgrades honestly (pinned).

**`Sources/KestrelSurgicalApp/ModelManagerPaneView.swift`** (new) +
**`KestrelSurgicalApp.swift`** (modified, the Settings scene only) —
the Model Manager surface: Settings becomes a two-tab window (the
existing Inference pane unchanged, first; Models second). Per entry:
name, the spec line (quantization · parameters · disk · context ·
license, via two format chrome keys), the G-GATE BADGE (status label +
gate + evidence line, rendered verbatim as check-pinned data — the
engine-vocabulary doctrine), the honest guidance sentence (verdict
color, impractical in orange with a warning symbol), the lifecycle
state (chrome labels; corrupt-refused shows the refusal sentence
verbatim), and the Download button (operator-initiated only; disabled
while a download/verify is in flight or the artifact is verified).
Footer: intro (local-only posture, click-to-download, verified
installs, corrupt-refused) + the EXACT install path for
operator-managed placement (text-selectable). The pane performs NO
networking of its own — it drives the SurgeonKit store
(source-pinned by check, the 2.2 doctrine).

**`Sources/SurgeonKit/AppChrome.swift`** (modified) — 15 new keys ×
EN/ES: the two tab titles, modelsIntro, download button, five state
labels, the refused prefix, the path note (with %@ path), the badge
heading, and the two spec format strings. ChromeParity passes (both
languages, no bare literals — the new view file is inside the scan's
directory by construction).

**`Sources/SurgeonKit/AuditLog.swift`** (modified) — one new enum
case `modelDownload` with its content-free contract documented
alongside `modelCall`'s. No exhaustive switches existed; nothing else
changed.

**`Sources/surgeon-checks/ModelManagerChecks.swift`** (new) — the
ModelManagerChecks suite, 10 checks, UNREGISTERED per the
parallel-merge protocol: catalog integrity (unique ids, 64-hex pins,
https revision-pinned URLs, sizes, ≥5 entries, NER digests ==
NERModelChecks'/OPERATOR-MANUAL §7's three pins, catalog/guidance
sources carry no network constructs); verified download happy path
against a CHECK-OWNED REAL mock HTTP server on 127.0.0.1 (real TCP,
ephemeral port, recording every request — the EndpointClientChecks
pattern): GET per file, exact bytes installed, no staging survives,
live phases downloading→verifying per file, audit committed; corrupt
refusal (wrong bytes on the wire → refusal sentence, corrupt file
never installed, the earlier verified file stays, staging discarded,
refusal STILL audited, and a hand-placed corrupt file refused from
disk state too); stale `.partial` never installed + clean restart;
whole-lifecycle state derivation incl. operator-managed placement
(hand-placed verified bytes read verified-ready — judged by digest
alone; disk rot reads corrupt-refused naming the file);
no-network-unless-operator-initiated (ZERO connections to a REAL
listening server across construction + full state sweep; pane has no
URLSession; Settings hosts the tab); byte-level content-free audit
proof (labels/counts/host/digest present; URL and a canary byte
sequence planted IN the artifact provably absent from the audit
FILE's raw bytes; the chain still re-proves); badge truthfulness
(closed enum, NER badge verbatim "not yet primary" with 1.000+pending
evidence, instruct badges "not evaluated", no "beats" claim); honest
VRAM guidance (real-shape 32 GB CPU-only profile: classifier
practical, every instruct entry slow-but-workable with CPU-ONLY +
numbers named; 8 GiB fixture: 7B/8B IMPRACTICAL with "Do not
download", 3B slow-but-workable; GPU-capable profile upgrades
honestly; x86_64 probe pinned false); chrome + surface (15 keys in
both languages, pane reads them, badge/guidance rendered as data).

## Verification trail

Every run from inside the worktree, `nice -n 15`, one at a time,
`-j 2` builds (operator resource law; no sibling build running at any
point — checked before each).

1. Preflight: `ps aux | grep swift` — no sibling builds; tree clean
   at 4d0882d.
2. Baseline BEFORE any edit: `swift build -j 2` clean, then
   `swift run surgeon-checks` TWICE: **263 checks, 0 failures** both
   times.
3. Implementation; `swift build -j 2`: zero errors, zero warnings
   from new code.
4. First combined run (one honest fix inside it): the VRAM-honesty
   check failed on BioMistral at the 8 GiB fixture — the ×1.5-headroom
   rule let a 5.07 GiB working set "fit" 8 GiB. The RULE was the
   defect, not the check: replaced with the stated RAM law (macOS
   keeps ~2 GiB, serving gets 80% of the rest). 273/1 → after the
   fix: **Executed 273 checks, 0 failures** (263 + 10).
5. Standalone (registry reduced to `SurgeonChecks.__modelManagerCheckSet`
   only): **Executed 10 checks, 0 failures**.
6. Drill A (hash verification disabled — `guard true` in place of the
   digest check): **FAIL ModelManagerChecks.testCorruptArtifactsAreRefusedAndNeverInstalled
   (273 executed, 1 failure)** → restored → green.
7. Drill B (badge claims a status its eval doesn't support — the
   instruct badge flipped to "not yet primary"): **FAIL
   ModelManagerChecks.testBadgesClaimOnlyEvalsThatExist (273
   executed, 1 failure)** → restored → green.
8. Drill C (corrupt artifact accepted — digest check bypassed when
   byte counts match): **FAIL
   ModelManagerChecks.testCorruptArtifactsAreRefusedAndNeverInstalled
   (273 executed, 1 failure)** → restored → **273 checks, 0
   failures** (post-drill green run).
9. main.swift reverted (`git checkout --`; `git diff HEAD --` on it:
   0 lines). Final regression gate on the committed-candidate tree:
   **Executed 263 checks, 0 failures — TWICE**.
10. `git status --porcelain`: exactly the 8 intended files (5 new,
    3 modified); STATUS.md and main.swift ABSENT from the diff
    (verified: `git diff HEAD -- STATUS.md Sources/surgeon-checks/main.swift`
    → 0 lines). VERSION/dist/signing untouched.
11. Not run: a live multi-gigabyte download from HuggingFace (see
    Honest boundary) and the interactive Settings walkthrough (no GUI
    in this harness; every path it exercises is check-pinned — the
    human wave drill, per the mission convention).

## For the supervisor (parallel-merge protocol)

STATUS.md and Sources/surgeon-checks/main.swift were NOT touched;
`git diff HEAD` proves both byte-identical. Two artifacts to apply at
merge:

(a) STATUS.md one-line entry, ready to paste:

**The one document to open.** New top entry: 2026-10-16 (late night,
MISSION 2.4 — MODEL MANAGER) — the Model Manager: a CHECK-PINNED local
catalog (5 entries — the OpenMed NER artifact with all five files
digest-identical to NERModelChecks'/OPERATOR-MANUAL §7's pins, plus
four 3–8B instruct GGUFs: Llama 3.2 3B, Qwen2.5 7B, Llama 3.1 8B,
BioMistral 7B medical; every file pinned to a REAL sha256 fetched and
verified against an exact revision-pinned https URL on 2026-10-16 —
static data, never a live scrape, ADR-003-clean: generic
OpenAI-compatible-server artifacts, zero engine coupling);
artifact lifecycle absent/downloading/verifying/verified-ready/corrupt-refused
DERIVED FROM DISK; OPERATOR-INITIATED-ONLY verified downloads (zero
sockets unless the operator clicks — proven against a real counting
server): stream → stage → full sha256 → ATOMIC install; corrupt =
REFUSED with a sentence and never installed, never "repaired"; stale
partials never count as installed, restart is clean; every attempt
audited CONTENT-FREE (new `modelDownload` audit kind: entry id, file,
HOST ONLY — never the URL, bytes, received digest, outcome; unauditable
= reported refused; byte-level canary proof); honest VRAM/RAM guidance
against the real machine (Intel i9, 32 GB, AMD 5500M — Metal 3 on
paper, CPU-ONLY for LLMs in practice: every instruct entry says
slow-but-workable + CPU-ONLY + numbers, and an 8 GiB machine hears
7B/8B IMPRACTICAL — stated, never listed); G-GATE BADGES truthful by
construction (a CLOSED two-case enum — notEvaluated / notYetPrimary;
NER reads exactly "not yet primary" on the real G2 tie 1.000/1.000
with the hard corpus pending; instruct badges "not evaluated"; NO
badge status exists that could claim a passed or primary eval because
none has); Settings gains a Models tab (EN/ES chrome, 15 new keys;
the pane performs no networking of its own — it drives the SurgeonKit
store; the install path is documented for operator-managed placement).
ARTIFACTS ONLY — nothing downloads, loads, or executes a model by
default; no inference wiring (2.3+ owns that). New ModelManagerChecks
suite (10 checks) — UNREGISTERED per parallel-merge protocol,
registration line in the mission journal; gate 263/0 twice on the
committed tree + 273/0 with the suite registered + 10/0 standalone;
drilled ×3 (hash verification disabled → 1 red; badge claims an
unevaluated status → 1 red; length-matched corrupt artifact accepted
→ 1 red) — restored green each time. Journal:
.agents/missions/2026-10-16-model-manager/.

(b) Suite registration line — append to the registry in
`Sources/surgeon-checks/main.swift`, directly after
`SurgeonChecks.__endpointClientCheckSet,`:

    SurgeonChecks.__modelManagerCheckSet,

(c) Post-registration expectation: 273 checks, 0 failures (verified in
this worktree, runs 4 and 8 of the trail above).

## Honest boundary (the live download)

The gate proves the download path against a CHECK-OWNED REAL mock
HTTP server (real TCP on 127.0.0.1, ephemeral port, recording every
request): fetch → stage → verify → atomic install → audit, the whole
real code path, with small deterministic fixtures. It never downloads
from HuggingFace and never moves multi-gigabyte artifacts — that is a
deliberate boundary, not an oversight: the mission manages artifacts,
and pulling 4.9 GB through a CI-shaped gate on the operator's machine
would spend the operator's bandwidth to re-prove what the digest pins
already prove. The catalog's pins are the real, revision-pinned
digests (the orchestrator fetched and verified every one on
2026-10-16, including the NER model.onnx against the repo's own
long-standing pin); the day an operator clicks Download on a real
entry, the same verified path runs, and any upstream drift past the
pinned revision is refused by digest, exactly as designed. The live
download walkthrough is DEFERRED and stated as such (STATUS.md,
above).

## Stated boundaries

- **Redirect policy**: downloads follow redirects ONLY when they stay
  on https or keep the original scheme (loopback fixtures) — the
  pinned `resolve/…` URL redirects within https to the CDN that holds
  the bytes, so a blanket no-redirect policy would break every real
  download while pretending to be stricter. No scheme downgrade is
  ever followed; the proxy dictionary is emptied (a system proxy is a
  path around the pinned host).
- **Timeouts**: 4 h per file (real artifacts are multi-gigabyte on
  practice links); injectable via Configuration, and the checks pin
  15 s against the instantly-serving mock.
- **Partial multi-file installs**: a refusal mid-entry leaves earlier
  verified files installed (atomic PER FILE); the entry state reads
  "downloading" (restartable) until every file verifies. Re-running
  the download re-verifies and re-fetches only what is missing.
- **The NER artifact's canonical operator location**
  (~/KimiK3_Nvidia/models/OpenMed-…, OPERATOR-MANUAL §7) is unchanged
  and untouched by this mission; the manager's own install root is
  Application Support/Kestrel Surgical/models/<entry-id>/ (documented
  in the pane footer, text-selectable). Hand-placing verified files
  in the manager's root works — judgement is by digest alone (pinned
  by check).
- **GPU honesty is per-arch, not per-device**: `gpuUsableForLLM` is
  decided by the compiled platform (Apple silicon = usable,
  Intel = not) because that is the honest discriminator for
  llama-class runtimes on macOS; naming a specific GPU model would
  require a device probe this mission does not need. The guidance
  sentence carries the GPU name string either way.
- **No removal button**: the manager installs and refuses; deleting
  artifacts is Finder work on a documented path. Nothing in the
  mission asks for more.

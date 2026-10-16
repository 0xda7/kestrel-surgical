# Mission journal — Corpus Manager (Local PDF/MD Ingest, Citable Imports, Honest Licensing Badges), Mission 3.4 (2026-10-16)

Executor: atomic agent (delegated worker) · Mode: delegated implementation
(the plan is the execution graph; gate = `swift build` + `swift run
surgeon-checks`, all green — 285/0 on the committed tree, twice)

Assistant-workflow: goal (run 1aa02808-ccae-4f4e-9199-b876398b9a55)
Assistant-duration: ~55m converged, estimated 90m (21:53 → 22:48 UTC)
Assistant-verification: swift build passed (SurgeonKit, KestrelSurgicalApp, surgeon-checks targets, `nice -n 15 … -j 2`): zero errors, zero warnings from new code (pre-existing CheckRunner 94/113/133 + CasesView 63 diagnostics and the onnxruntime ld deployment-target notice untouched, environment)
Assistant-verification: swift run surgeon-checks terminal passed: Executed 285 checks, 0 failures on the committed tree — run TWICE after main.swift was reverted byte-identical to HEAD (suite unregistered per protocol)
Assistant-verification: with the suite locally registered (temporary main.swift edit, reverted before commit): Executed 296 checks, 0 failures (285 existing + 11 CorpusManagerChecks); standalone (registry reduced to the corpus suite only): Executed 11 checks, 0 failures
Assistant-verification: mutation drill ×3, each a real gate run — (a) the manager padded an answered summary with uncitable prose → 2 red (testImportedPDFBecomesCitableVerbatim + testBundledCorpusBehaviorUnchangedWithoutImports; the existing 285 stayed green — the defect was confined to the manager seam); (b) removal wiped the citation ledger → 1 red (testRemovalNeverInvalidatesPastCitations); (c) a URLSessionConfiguration.default construct inside CorpusImporter → 1 red (testIngestPathCarriesNoNetworkConstructs) — restored green (285/0 ×2) after each

## What was built

**`Sources/SurgeonKit/KnowledgeBase.swift`** (modified, minimal) — the
retrieval algorithm now runs over ANY corpus in the bundled format:
`ask(_:)` delegates to a new internal
`ask(_:over documents: [KnowledgeDocument])`; the static
`sectionIndexes`/`corpusSectionBody` became per-call
`sectionIndexes(in:)`/`sectionBody(_:in:)`. ONE code path, one corpus
order — over the bundled corpus the behavior is identical by
construction (thresholds, stopwords, weights, sentence logic, and
abstention copy untouched; the G4 harness and every existing knowledge
check stayed green throughout). No duplication, no retuning.

**`Sources/SurgeonKit/CorpusManager.swift`** (new) — the corpus manager.

- **Ingestion, LOCAL ONLY** (`CorpusImporter.ingest(data:filename:license:addedAt:)`):
  PDF via PDFKit's on-device text extraction (the in-repo pattern;
  PDFKit appears in SurgeonKit for READING only), Markdown decoded and
  split in-process. No network construct anywhere in the file —
  check-pinned by source scan (the ModelCatalog discipline). Dates are
  INJECTED by the caller; nothing inside the parse path samples the
  clock. REFUSE-DON'T-GUESS at every boundary: unsupported extension,
  non-UTF-8 Markdown, bytes that are not a PDF, a PDF with no
  extractable text (a scan with no text layer), empty text, and the
  same content twice each return a refusal SENTENCE and leave the store
  untouched.
- **Deterministic chunking**: same bytes + filename + date → the same
  document always. Markdown: ATX headings (`#`–`######`) open sections;
  the first `#` heading is the title AND opens the title's own section
  (text before it merges there — a document's (id, heading) pairs stay
  unique so a citation resolves to exactly one body); consecutive lines
  join with single spaces, blank-line runs become paragraph breaks.
  PDF: whitespace-flat normalization of the extracted text (every
  whitespace run folds to one space — line wraps carry no meaning) into
  one section titled from the file name; excerpts stay verbatim slices
  of the body this builds.
- **Identity**: `imported-` + the first 12 hex of the content's SHA-256
  — same bytes → same id (duplicates refuse), different bytes →
  different id, and no bundled id begins with `imported-`, so
  collisions are impossible.
- **The store** (`CorpusManager`): combined corpus = bundled first
  (stable order), then imported in add order — deterministic; `ask` is
  KnowledgeBase's own algorithm over it; `askAndRecord` additionally
  lands every answered result's citations in the citation LEDGER and
  surfaces (never hides) a ledger-write failure — an honest answer is
  never withheld because its record could not persist. Persistence: one
  schema-versioned JSON file under Application Support/Kestrel
  Surgical/corpus (WorkspaceStateStore/ModelArtifactStore conventions:
  explicit schema key that refuses loudly on mismatch — never migrated
  by guess, never silently reset; staged write + atomic rename).
  Mutations commit to disk BEFORE in-memory state — a throw leaves the
  manager exactly as it was.
- **REMOVAL NEVER INVALIDATES PAST CITATIONS**: the ledger records each
  citation self-contained — question, document id, TITLE CAPTURED AT
  ANSWER TIME, heading, excerpt, date. `remove` edits retrieval only
  and is check-pinned to leave the ledger byte-identical; the surface
  says so in plain words.
- **Licensing honesty**: the badge is DERIVED, never stored —
  `CorpusLicenseBadge.unverified` for no/blank declaration (always
  visible, never blocks: the document stays fully retrievable and
  citable), `.declared(String)` shows the operator's words verbatim;
  `declareLicense` edits metadata only.

**`Sources/KestrelSurgicalApp/CorpusManagerSheet.swift`** (new) —
`CorpusController` (@MainActor ObservableObject; owns the SurgeonKit
manager, mirrors published state, routes every mutation through it, no
logic of its own, no networking — the NoteExporter panel discipline)
+ the manager sheet: bundled-corpus section (count, "always present"),
imported documents with title, Sections/Source/Added metadata line,
the badge (orange warning label when unverified, declaration verbatim
when given), per-document license TextField + Save (enabled only when
the draft differs), Remove with a confirmation dialog that states the
removal contract, and the Past-citations section (newest 8, titles
captured at answer time — the visible proof removal never breaks a
past citation). Import… = NSOpenPanel limited to pdf/md/markdown;
cancel is a no-op; every refusal surfaces as an alert with its
sentence. Semantic fonts/colors, text-selection on citations,
help tooltips — the ChromeParity discipline.

**`Sources/KestrelSurgicalApp/KnowledgeView.swift`** (modified) — the
ask path routes through the corpus controller
(`askAndRecord`: combined corpus + ledger), citation titles resolve
over the combined corpus (imported documents render their titles), and
the toolbar gains Manage Corpus… opening the sheet; a store refusal at
any time surfaces as an alert. The surface still owns chrome only.

**`Sources/SurgeonKit/AppChrome.swift`** (modified) — 24 new keys ×
EN/ES (formal usted, the auditLocalizedPair contract: same punctuation
class per pair, no English function words in ES): manager title/intro,
bundled + imported sections, import/remove + confirm title/message,
license heading/placeholder/save, the unverified badge, four format
strings (license/source/added/sections), past-citations heading/empty/
note, import-refused + store-refused alert titles. ChromeParity green
over the new file by construction (the scan covers the directory).

**`Sources/surgeon-checks/CorpusManagerChecks.swift`** (new) — the
CorpusManagerChecks suite, 11 checks, UNREGISTERED per the
parallel-merge protocol: the EXIT DEMO against a REAL PDF composed
in-check by NotePDFComposer (seroma content, proven absent from the
bundled corpus) — ingested, answered, every citation naming the
imported id with excerpts provably verbatim substrings of the imported
section body and the summary exactly the joined excerpts; the
ingest-cite-abstain cycle over Markdown (covered → cited answer;
uncovered → abstention, G4 intact); removal safety (ledger complete
with captured title → remove → ledger byte-identical → re-ask abstains
or cites elsewhere, never the removed doc); no-network source pin over
the ingest path; dosage rail over imports (an import that MENTIONS
500mg still cannot make a dosage question answerable — the rail fires
on the question before any corpus); determinism across ingest calls,
manager instances, and reloads; refusal paths (six boundaries, each a
sentence, each leaving the store untouched); license badge honesty
(unverified STILL answers with citations; declaration shows verbatim;
blank = unverified — derived, never stored); store round-trip across
instances + corrupt-store refusal (loud, never reset); bundled
behavior unchanged (no imports ⇒ every pinned question answers exactly
as `KnowledgeBase.ask`, plus the seam-over-bundled equivalence);
markdown chunking shape (preamble merge, heading sections, paragraph
joins).

## Verification trail

Every run from inside the worktree, `nice -n 15`, `-j 2`, one build at
a time (operator resource law). Each launch waited for
`ps aux | grep swift` to go clear; one baseline run overlapped a
transient sibling process that appeared between the check and the
launch — every subsequent run used a wait-until-clear loop BEFORE
launching.

1. Preflight: tree clean at 3b2437a on factory/corpus-manager; sibling
   processes seen at first check had finished before the build.
2. Baseline BEFORE any edit: `swift build -j 2` clean, then
   `swift run surgeon-checks` TWICE: **285 checks, 0 failures** both
   times.
3. Implementation; `swift build -j 2`: zero errors, zero warnings from
   new code.
4. First registered run (one honest fix inside it):
   **296 executed, 1 failure** — testMarkdownChunkingShapeIsDeterministic
   caught a REAL parser defect: preamble text plus a `#` title produced
   TWO sections with the same heading in one document (a citation
   would resolve to only the first body), and the check's own
   paragraph-break expectation was wrong for consecutive lines. Fix:
   preamble merges into the title's own section ((id, heading) pairs
   unique); expectations corrected. → **Executed 296 checks, 0
   failures** (285 + 11).
5. Standalone (registry reduced to `SurgeonChecks.__corpusManagerCheckSet`
   only): **Executed 11 checks, 0 failures**. main.swift then reverted
   (`git checkout --`).
6. UI + chrome work; full gate unregistered: **285/0** (ChromeParity
   green over the new sheet file).
7. Drill A (answered summary padded with uncitable prose at the manager
   seam): **296 executed, 2 failures** — `FAIL
   CorpusManagerChecks.testImportedPDFBecomesCitableVerbatim`, `FAIL
   CorpusManagerChecks.testBundledCorpusBehaviorUnchangedWithoutImports`;
   the existing 285 stayed green (the defect was confined to the
   manager path, not the core). Restored.
8. Drill B (removal wipes the past-citation ledger): **296 executed,
   1 failure** — `FAIL
   CorpusManagerChecks.testRemovalNeverInvalidatesPastCitations`.
   Restored.
9. Drill C (a URLSessionConfiguration.default construct inside
   CorpusImporter): **296 executed, 1 failure** — `FAIL
   CorpusManagerChecks.testIngestPathCarriesNoNetworkConstructs`.
   Restored.
10. main.swift reverted byte-identical (`git diff HEAD --
    Sources/surgeon-checks/main.swift STATUS.md` → 0 lines). Final
    regression gate on the committed-candidate tree (suite
    unregistered): **Executed 285 checks, 0 failures — TWICE**.
11. `git status --porcelain`: exactly the 7 intended files (4 new, 3
    modified incl. this journal); STATUS.md and main.swift ABSENT from
    the diff; VERSION/dist/signing untouched; force-unwrap scan over
    the touched sources → 0 hits.
12. Not run: the interactive Knowledge-window walkthrough (no GUI in
    this harness; every path the sheet exercises is check-pinned at
    the core, and the chrome is audit-pinned — the human wave drill,
    per the mission convention).

## For the supervisor (parallel-merge protocol)

STATUS.md and Sources/surgeon-checks/main.swift were NOT touched;
`git diff HEAD` proves both byte-identical. Two artifacts to apply at
merge:

(a) STATUS.md one-line entry, ready to paste:

**The one document to open.** New top entry: 2026-10-16 (small hours,
MISSION 3.4 — CORPUS MANAGER) — drop in a PDF; it becomes citable.
Local-only ingestion (PDF via on-device text extraction + Markdown)
into the bundled-corpus format with DETERMINISTIC chunking (same bytes
→ same sections always; ids are content-derived, prefixed
`imported-`, never colliding with bundled ids; refuse-don't-guess at
every boundary — wrong format, unreadable bytes, textless scans,
duplicates each refuse with a sentence and leave the store untouched);
retrieval over the COMBINED corpus is KnowledgeBase's own algorithm
(one code path — no citation, no answer, ALWAYS; the dosage rail fires
before any corpus, imported or bundled; bundled behavior unchanged,
check-pinned); verbatim citations with excerpts proven substrings of
the cited section; REMOVAL edits retrieval only — every answered
result's citations live in a ledger as self-contained data (titles
captured at answer time), so past citations stay complete and
renderable forever, check-pinned; per-document metadata (title, source,
license declaration, added date); LICENSING HONESTY: the operator
declares a license per document, an undeclared import is BADGED
"License unverified" — always visible, never a block (it stays fully
retrievable and citable); schema-versioned JSON store under
Application Support (loud refusal on mismatch, atomic writes); the
Knowledge window gains Manage Corpus (EN/ES chrome, 24 new keys;
import via open panel, license editing, removal with the contract
stated, past citations on display). New CorpusManagerChecks suite (11
checks — incl. the in-check REAL-PDF exit demo, ingest-cite-abstain
cycle, removal safety, no-network source pin, dosage rail on imports)
— UNREGISTERED per parallel-merge protocol, registration line in the
mission journal; gate 285/0 twice on the committed tree + 296/0 with
the suite registered + 11/0 standalone; drilled ×3 (uncitable summary
padding → 2 red; removal wiped the ledger → 1 red; a network construct
in the ingest path → 1 red) — restored green each time. Journal:
.agents/missions/2026-10-16-corpus-manager/.

(b) Suite registration line — append to the registry in
`Sources/surgeon-checks/main.swift` (the parallel-merge protocol), as
the line directly following the endpoint-client suite's entry:

    SurgeonChecks.__corpusManagerCheckSet,

(c) Post-registration expectation: 296 checks, 0 failures (verified in
this worktree, run 4 of the trail above; 285 existing + 11
CorpusManagerChecks).

## Honest boundary

- No GUI walkthrough ran (no GUI in this harness): the sheet's every
  action (import/parse, license edit, removal, ledger display) is the
  check-pinned core; the chrome is audit-pinned by ChromeParity. The
  human wave drill owns the visual pass.
- PDF text-extraction determinism is pinned within one build of
  PDFKit (same process, same bytes → identical output — the check's
  scope). Across OS/PDFKit versions the extracted string could change
  spacing; ingestion would still chunk deterministically from whatever
  PDFKit returns, and citations remain verbatim slices of that body.
- A composed-PDF import's first cited excerpt can include masthead/
  title words fused to the first body sentence (the PDF is flattened
  to one section; sentence splitting only breaks on `.!?`). Honest
  verbatim quoting — never invented prose — and visible as such.

## Decisions the spec left open (with the evidence)

- **PDF chunking = one whitespace-flat section** (heading from the
  file name): arbitrary PDFs carry no reliable heading structure to
  split on (the composer's masthead is a title, not a topic), and the
  retrieval unit that matters for citations is the sentence ranker,
  which already picks excerpts inside a section. Markdown keeps real
  sections because the format HAS structure.
- **`#` heading doubles as title AND opens the title's own section**
  (preamble merges there): keeps every (id, heading) pair unique so a
  citation resolves to exactly one body — the alternative (two
  same-named sections) was the defect drill-run 4 caught.
- **askAndRecord records after answering; a ledger-write failure is
  surfaced, not thrown**: retrieval honesty never depends on a disk
  write; catalog mutations (ingest/remove/declare) DO throw before
  mutating memory — durable state never diverges silently.

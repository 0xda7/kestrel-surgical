# Mission journal — PDF export + first-launch onboarding (2026-10-13/14)

Executor: atomic agent · Mode: inline (the plan is the execution graph; gate =
`swift build` + `swift run surgeon-checks`, all green). NO commit, per the
mission contract. Resource cap honored: `nice -n 10` + `-j 2`, single builds
at a time.

Assistant-workflow: inline
Assistant-duration: ~22m converged, estimated 45m (06:08 → 06:30, incl. probes and forced-clean rebuild)
Assistant-verification: swift build passed: forced-clean recompile → Build complete!, 0 errors; 10 warning-header lines, all 5 documented pre-existing CheckRunner.swift diagnostics echoed ×2; zero warnings in the five files this mission touched
Assistant-verification: swift run surgeon-checks terminal passed: Executed 128 checks, 0 failures, exit 0 — 125 existing untouched and green + the plan's 3 mandated checks, all registered in __checkSet, each individually ok
Assistant-verification: standalone pagination probe passed: long 80-paragraph document → 5 pages, "Page n of" footer on each, De-ID report extractable on page 1, last paragraph present (no content lost), PDFKit reads the pinned CreationDate (2025-11-13T02:13:20Z), and the file is byte-identical across two separate process runs (shasum 0b476723…)
Assistant-verification: force-unwrap scan passed: grep over the five touched files for postfix `!`, `try!`, `as!` → 0 hits (the standing repo scan stays clean)

---

## What shipped

1. **`Sources/SurgeonKit/NotePDFComposer.swift`** (new, LicenseRef-Commercial)
   — `NotePDFComposer.pdfData(for:title:pinnedDate:)`: Core Text lays the
   export document into a CGPDFContext (US Letter), then a fixed-width byte
   pass pins Quartz's wall-clock metadata. Masthead "Kestrel Surgical —
   Operative Note" + case title, serif/mono body mix, per-page footer with
   the hoisted De-ID report line + "Page n of m", running header on
   continuation pages. System frameworks only (CoreGraphics/CoreText/
   CryptoKit/Foundation — PDFKit appears only inside the check).
2. **`Sources/SurgeonKit/FirstLaunchStore.swift`** (new) — `OnboardingKeys`
   (the two pinned UserDefaults key strings, single source of truth),
   `FirstLaunchState`, and `FirstLaunchStore` read/write/validate against
   an injected `UserDefaults`. Language reuses `CommsLanguage` (en/es).
3. **`Sources/KestrelSurgicalApp/OnboardingView.swift`** (new) —
   `FirstLaunchController` (@MainActor ObservableObject; forwards every
   decision to `FirstLaunchStore`) + the 3-screen sheet: language (persists
   on selection, UI re-renders in the chosen language live), privacy
   doctrine in plain words (local-only / no cloud / surgeon signs), and
   "See It Work" which loads the Dr. Synth sample via the existing
   `model.loadSample()` and completes. EN/ES chrome, formal usted, plain
   words — same conventions as the comms bundles.
4. **`Sources/KestrelSurgicalApp/MainWindow.swift`** — exactly one addition:
   `@StateObject FirstLaunchController` + `.sheet(isPresented:)` bound to
   its `showOnboarding` (true only while the onboarded key is absent),
   `interactiveDismissDisabled` so the flow can't be Esc'd into limbo.
5. **`Sources/surgeon-checks/SurgeonChecks.swift`** — `import PDFKit` +
   the 3 mandated checks under `// MARK: - PDF export + first-launch
   onboarding`, registered in `__checkSet`.

## Evidence (supervisor gate)

- `swift build` (after `swift package clean`): **Build complete!**, 0
  errors. Warning-header lines: 10, every one of them the documented
  pre-existing `CheckRunner.swift` diagnostics (lines 94/113/133). Nothing
  from NotePDFComposer, FirstLaunchStore, OnboardingView, MainWindow, or
  SurgeonChecks.
- `swift run surgeon-checks`: **Executed 128 checks, 0 failures** (125
  baseline re-run green before any edit + 3 new, all `ok`):
  - `testPDFDataIsProducedAndStable` — fixed document, pinned
    2026-10-13: non-empty, `%PDF` magic, byte-identical across two calls.
  - `testPDFContainsTheAuditFooter` — real pipeline (verbose dictation →
    `ScribeEngine.exportDocument`) → PDFKit-extractable text contains
    "De-ID report", "risk grade:", "Page 1 of 1", "Kestrel Surgical",
    "Operative Note".
  - `testOnboardingKeysRoundTrip` — test-only suite
    `test.com.northlatch.kestrel-surgical.onboarding`: fresh state reads
    un-onboarded/nil; `setLanguage(.es)` + `completeOnboarding` round-trip
    through `state(defaults:)` AND at the exact pinned key strings;
    language validator accepts exactly "en"/"es", rejects "fr"/"EN"/""/nil.
- Standalone probe (not registered; evidence for the layout requirements):
  80-paragraph document → **5 pages**, footer marker on every page, nothing
  lost, pinned CreationDate readable via PDFKit, **byte-identical across
  two separate processes** (stronger than the same-process check).
- Resource cap: every build `nice -n 10 swift build -j 2`, no concurrent
  builds.

## Decisions taken (and why)

- **CGPDFContext + Core Text, not NSAttributedString/NSPrintOperation**
  (the plan's journaled tradeoff). A byte probe of Quartz output showed the
  ONLY wall-clock-dependent regions are the Info dict's `/CreationDate` and
  `/ModDate` and the trailer `/ID` (an MD5 Quartz partly seeds from the
  clock) — all fixed-width. The print-operation path bakes the same
  metadata in with no place to intervene; CGPDFContext leaves exactly three
  movable byte ranges, so determinism is a 30-line pass instead of a fight.
- **`kCGPDFContextCreationDate` does not exist in the installed SDKs**
  (MacOSX15/26 headers, Swift 6.3) — pinning via auxiliary info was not an
  option; that fact forced the canonicalizing post-pass design.
- **Same-length substitution keeps the xref table valid.** Dates are
  rewritten to `D:YYYYMMDDHHmmSSZ00'00'` (Quartz's own shape, UTC); the
  file ID is replaced with the MD5 of every byte before the `/ID` marker.
  Identical documents → identical IDs; different documents → different IDs;
  `startxref` offsets never move. Unpinned runs differ from each other only
  in those two 23-byte date strings (the /ID stays content-derived).
- **The De-ID report line is hoisted into the running footer** on every
  page, and the footer height is measured from the audit line's wrapped
  line count before body layout starts — no clipping ever, the body always
  clears the rule, and every page of a filed document carries the audit
  line next to its page number. A document without a De-ID line gets page
  numbers only (graceful, still deterministic).
- **Serif/mono mix is a pure line-local predicate**: Menlo 9.5 for lines
  starting with a five-digit CPT code, bold Georgia for headings
  ("PROCEDURE NOTE" or trailing colon), Georgia 10.5 prose. Same document →
  same mix, forever checkable.
- **`FirstLaunchStore` lives in SurgeonKit even though the plan names an
  app-target controller.** The app layer's own standing rule ("logic that
  lives here would be logic the check gate cannot reach") plus the plan's
  "(suite: a test-only UserDefaults suite)" make the store the checkable
  production path; `FirstLaunchController` in OnboardingView.swift is the
  thin publishing shell, exactly the DictationAvailability/
  DictationController pattern. The two key strings live once, in
  `OnboardingKeys`, shared by app and checks — a key in two places drifts.
- **Language persists on selection, not on finish** — a surgeon who quits
  mid-onboarding keeps the choice (and the sheet reopens in their
  language); onboarding completion is a separate key so the sheet returns
  only if the flow truly never finished. Language reuses `CommsLanguage`
  so patient comms, onboarding, and the app speak one en/es vocabulary.
- **No "Export PDF" button was added.** The plan's deliverables end at the
  composer + checks; OutputView wiring is the obvious next slice, recorded
  below, not smuggled in.

## Notes for future missions

- Wire the composer into OutputView: an "Export PDF" action next to
  "Export .txt" (`NSSavePanel`, `allowedContentTypes = [.pdf]` from
  UniformTypeIdentifiers, filename `op-note.pdf`, feed it
  `model.exportDocument` + the case title, `pinnedDate: nil`). The
  composer's API already matches that call shape.
- Cross-process byte stability was demonstrated on this machine's fonts;
  if the app ever ships fonts that vary by OS build, the pinned-date
  contract still holds per-machine but not necessarily across OS versions
  — fine for the filing use case, worth knowing if a golden-file check is
  ever added.
- The onboarding sheet's ES strings passed a self-review against the comms
  conventions (usted, plain words, no regional pins); a native review pass
  would be cheap if the comms ES review ever happens as a batch.

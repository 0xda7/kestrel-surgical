# Mission — PDF export + first-launch onboarding

Repo: fresh worktree the supervisor creates (branch `factory/pdf-onboarding`, base = `main` after wave-1 merges)
Date: 2026-10-13 · Executor: atomic agent · Supervisor gate: checks all green in the worktree.

## Purpose

The export a practice actually files is a PDF, and a surgeon's first five
minutes decide the product. This mission: native PDF export of the note
package (no third-party dependency — AppKit/CoreGraphics only) and a
first-launch onboarding flow (language EN/ES, privacy statement, sample
tour) persisted via UserDefaults.

## Deliverable 1 — `Sources/SurgeonKit/NotePDFComposer.swift` (LicenseRef-Commercial)

Deterministic PDF document layout using AppKit (`NSAttributedString` +
`NSPrintOperation`/`NSPDFImageRep`, or `CGPDFContext` — your call, journal
the tradeoff):

```swift
enum NotePDFComposer {
    /// Lays out the export document (note + approved codes + De-ID report
    /// footer) as PDF data. Deterministic: same input → identical bytes
    /// except the CreationDate metadata, which the caller may pin for tests.
    static func pdfData(for document: String, title: String, pinnedDate: Date? = nil) -> Data
}
```

Layout requirements: title header ("Kestrel Surgical — Operative Note"),
body in a readable serif/mono mix, footer with the de-ID report line and
page numbers "n of m". Single-page for typical notes; pagination for long
documents.

## Deliverable 2 — onboarding (app target, territory-safe)

- `Sources/KestrelSurgicalApp/OnboardingView.swift` (NEW file) + a
  `FirstLaunchController` reading/writing UserDefaults keys
  `com.northlatch.kestrel-surgical.onboarded` and `.language` ("en"/"es").
- Flow (3 screens, Next/Back, finish → main window): 1) language choice
  (English / Español) — persists; 2) privacy statement (the doctrine in
  plain words: everything on this Mac, cloud never used, surgeon signs
  every note); 3) "See it work" — loads the synthetic Dr. Synth sample
  dictation into the scribe (the existing sample loader) and finishes.
- MainWindow shows OnboardingView as a sheet on first launch only.

## Deliverable 3 — checks (register ALL; deterministic parts only)

1. `testPDFDataIsProducedAndStable` — pdfData for a fixed document with a
   pinned date: non-empty, starts with "%PDF", and identical across two
   calls (pinned date makes it deterministic).
2. `testPDFContainsTheAuditFooter` — the De-ID report line appears in the
   PDF's extractable text (extract via PDFKit's PDFDocument — system
   framework, allowed for the CHECK even if the composer uses AppKit).
3. `testOnboardingKeysRoundTrip` — the two UserDefaults keys
   (suite: a test-only UserDefaults suite) write and read back; language
   validates to en/es only.

## DoD

1. `swift build` zero errors, no new warnings; checks ALL green.
2. Manual-free guarantee: every screen renders without optional-trap paths
   (no force unwraps — the repo scan is standing).
3. Journal appended; NO commit.

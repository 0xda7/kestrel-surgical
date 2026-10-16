// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation
@testable import SurgeonKit

// Performance budgets (enterprise polish, mission 2026-10-14 deliverable 3).
// Wall-clock over fixed corpora: deterministic inputs, honest clocks. The
// FAIL thresholds are deliberately ~5x the design budgets so a CI machine
// under load does not flake — a real regression (a model call, an O(n²)
// pass, accidental I/O on the note path) blows through 5x; noise does not.
//
// What is measured, exactly:
// - first-frame core work — the synchronous SurgeonKit calls the app's
//   first frame performs (FirstLaunchStore.state + the live library match
//   over the empty dictation). The app shell itself is a static SwiftUI
//   scene; ScribeModel.init wires two Combine sinks and constructs an
//   AVAudioEngine lazily-used by AppKit; AuditLogStore.init stores a URL
//   (the store's files are created on first append, not on init). None of
//   that blocks, so this budget covers the core-side cost of frame one.
// - dictation parse — ScribeEngine.begin over the 45 G1 fixtures.
// - note generation — ScribeEngine.note over the fixtures that build.
// - full pipeline — begin + note + coding + teaching copy (the de-ID
//   surrogate pass) per fixture: the whole Dictate→Review→Output compute.
// - de-ID mask pass — DeIdentifier.process(.mask) over the G2 corpus.

extension SurgeonChecks {

    /// Design budgets (the product promise) vs fail budgets — both named
    /// here so a threshold change is a code review, never an accident.
    /// Internal (not private) so HardeningChecks can pin the tightened
    /// values: a budget silently loosened to hide a regression is a red.
    enum PerfBudget {
        static let firstFrameCoreMS: Double = 50      // fail above
        static let parseMedianMS: Double = 10         // design p50
        static let parseFailMS: Double = 50           // 5x
        static let parseWorstFailMS: Double = 150
        static let noteMedianMS: Double = 1           // design median
        static let noteFailMS: Double = 5             // 5x
        static let noteWorstFailMS: Double = 50
        static let pipelineMedianMS: Double = 10      // design p50 incl. de-ID
        // 2026-10-16 hardening: tightened from the 5x-era 50 ms to the
        // measured honest cap (median×3 / p99×2, rounded up to a whole
        // 5 ms — the formula and the print live in HardeningChecks).
        // This stays a code review: HardeningChecks fails if it drifts
        // up without the measurement being re-taken.
        static let pipelineFailMS: Double = 25        // measured cap
        static let deidCorpusFailSeconds: Double = 10 // design 2s, 5x
    }

    private struct Sample {
        let values: [Double]
        var median: Double {
            let sorted = values.sorted()
            return sorted[sorted.count / 2]
        }
        var worst: Double { values.max() ?? 0 }
    }

    /// Wall-clock one block, in milliseconds.
    private func measureMS(_ body: () throws -> Void) rethrows -> Double {
        let start = Date()
        try body()
        return Date().timeIntervalSince(start) * 1000
    }

    /// A pass over the corpus, reporting the per-item timings; one warm-up
    /// pass runs first so regex compilation and first-touch costs do not
    /// masquerade as steady-state latency.
    private func perItemSamples<T>(_ corpus: [T], runs: Int = 3, _ body: (T) -> Void) -> Sample {
        for item in corpus { body(item) }  // warm-up
        var perItem: [Double] = []
        for _ in 0..<runs {
            for item in corpus {
                perItem.append(measureMS { body(item) })
            }
        }
        return Sample(values: perItem)
    }

    private func report(_ label: String, _ sample: Sample, fail: Double, unit: String = "ms") {
        print("     perf: \(label) median \(String(format: "%.2f", sample.median)) \(unit), worst \(String(format: "%.2f", sample.worst)) \(unit) (fail threshold \(String(format: "%.0f", fail)) \(unit))")
    }

    // MARK: - Checks

    func perfFirstFrameCoreWorkFitsBudget() {
        // Everything SurgeonKit does before the first frame paints, under
        // one generous budget: the stored onboarding/language read plus the
        // live procedure match over an empty dictation field. No I/O beyond
        // UserDefaults, no network, nothing async needed.
        let elapsed = measureMS {
            _ = FirstLaunchStore.state(defaults: .standard)
            _ = DictationParser.matchProcedure("")
            _ = ProcedureLibrary.all.count
        }
        print("     perf: first-frame core work \(String(format: "%.2f", elapsed)) ms (fail threshold \(PerfBudget.firstFrameCoreMS) ms)")
        XCTAssertLessThan(elapsed, PerfBudget.firstFrameCoreMS,
                          "the synchronous core work before the first frame must fit the launch budget")
    }

    func perfDictationParseFitsBudget() {
        // ScribeEngine.begin over the 45-fixture G1 corpus: median near the
        // design p50, worst well under the fail line.
        let sample = perItemSamples(OpNoteEvalHarness.fixtures) { fixture in
            _ = ScribeEngine.begin(dictation: fixture.dictation)
        }
        report("dictation parse (G1 × 45)", sample, fail: PerfBudget.parseFailMS)
        XCTAssertLessThan(sample.median, PerfBudget.parseFailMS,
                          "dictation parse p50 must stay under the \(PerfBudget.parseMedianMS) ms design budget with 5x headroom")
        XCTAssertLessThan(sample.worst, PerfBudget.parseWorstFailMS,
                          "no single dictation parse may exceed the worst-case budget")
    }

    func perfNoteGenerationFitsBudget() {
        // ScribeEngine.note over every fixture that builds: the note the
        // output screen renders, medians sub-millisecond by design.
        let parsable = OpNoteEvalHarness.fixtures.map { ScribeEngine.begin(dictation: $0.dictation) }
            .filter { $0.procedure != nil && $0.refusals.isEmpty }
        XCTAssertGreaterThanOrEqual(parsable.count, 30,
                                    "the perf corpus needs the bulk of the 45 fixtures")
        let sample = perItemSamples(parsable) { parse in
            _ = ScribeEngine.note(from: parse)
        }
        report("note generation", sample, fail: PerfBudget.noteFailMS)
        XCTAssertLessThan(sample.median, PerfBudget.noteFailMS,
                          "note generation median must stay under the \(PerfBudget.noteMedianMS) ms design budget with 5x headroom")
        XCTAssertLessThan(sample.worst, PerfBudget.noteWorstFailMS,
                          "no single note build may exceed the worst-case budget")
    }

    func perfFullScribePipelineFitsBudget() {
        // The complete compute of one case — parse, note, coding, teaching
        // copy with its de-ID surrogate pass — the number a surgeon waits
        // through between clicking Parse and reading the review screen.
        let sample = perItemSamples(OpNoteEvalHarness.fixtures) { fixture in
            let parse = ScribeEngine.begin(dictation: fixture.dictation)
            _ = ScribeEngine.note(from: parse)
            _ = ScribeEngine.coding(from: parse)
            _ = ScribeEngine.teachingCopy(from: parse)
        }
        report("full pipeline (parse+note+coding+de-ID)", sample, fail: PerfBudget.pipelineFailMS)
        XCTAssertLessThan(sample.median, PerfBudget.pipelineFailMS,
                          "the full per-case pipeline must stay under the \(PerfBudget.pipelineMedianMS) ms design budget with 5x headroom")
    }

    func perfDeIdMaskOverEvalCorpusFitsBudget() {
        // One mask-mode de-ID pass over the whole G2 corpus, total wall
        // clock — the batch-processing contract.
        let corpus = DeIdEvalCorpus.passages
        XCTAssertGreaterThanOrEqual(corpus.count, 20, "the G2 corpus must be substantial")
        for _ in 0..<1 { for passage in corpus { _ = DeIdentifier.process(passage.text, mode: .mask) } }  // warm-up
        let elapsed = measureMS {
            for passage in corpus {
                _ = DeIdentifier.process(passage.text, mode: .mask)
            }
        }
        let seconds = elapsed / 1000
        print("     perf: de-ID mask pass over G2 corpus \(String(format: "%.2f", seconds)) s (fail threshold \(PerfBudget.deidCorpusFailSeconds) s)")
        XCTAssertLessThan(seconds, PerfBudget.deidCorpusFailSeconds,
                          "the mask pass over the eval corpus must stay under 2 s by design, 10 s to fail")
    }

    static let __perfCheckSet = CheckSet(
        suite: "PerfChecks",
        instance: { SurgeonChecks() },
        checks: [
            .init(name: "perfFirstFrameCoreWorkFitsBudget") { $0.perfFirstFrameCoreWorkFitsBudget() },
            .init(name: "perfDictationParseFitsBudget") { $0.perfDictationParseFitsBudget() },
            .init(name: "perfNoteGenerationFitsBudget") { $0.perfNoteGenerationFitsBudget() },
            .init(name: "perfFullScribePipelineFitsBudget") { $0.perfFullScribePipelineFitsBudget() },
            .init(name: "perfDeIdMaskOverEvalCorpusFitsBudget") { $0.perfDeIdMaskOverEvalCorpusFitsBudget() },
        ])
}

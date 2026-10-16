// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

// Mission 2.5 — voice commands for live dictation. The surgeon speaks
// punctuation and control ("new paragraph", "period", "stop dictation");
// those words must ACT — become punctuation, break paragraphs, stop the
// session — and must never survive into the transcript as literal text.
//
// This file is the single decision point for that contract, mirroring
// `DictationAvailability`: pure, total, deterministic — a function of the
// recognized string alone, so the check gate can pin it end to end. The
// app layer applies the processor on every path a transcript travels
// (live partials and the final commit) and never re-derives anything.
//
// Vocabulary boundary, stated honestly: the command list is a fixed
// EN+ES table. Recognition runs in whatever locale the machine carries,
// so both languages' phrases are honored in one combined vocabulary —
// a surgeon dictating in Spanish punctuates with "punto" and "coma",
// one in English with "period" and "comma". The word "coma" is also a
// clinical word; like every dictation product, the command wins when it
// is spoken as a standalone word (boundary-matched), and "comatose" —
// a different word — passes through untouched.

/// The result of running one recognized transcript through the command
/// processor: the text with commands replaced by their punctuation, and
/// whether the stop command was spoken.
public struct SpeechCommandOutcome: Sendable, Equatable {
    /// The transcript with every command phrase replaced by its
    /// punctuation (or removed, for the stop command). No command
    /// phrase ever survives here as literal text.
    public let text: String

    /// True when a stop phrase ("stop dictation") was recognized: the
    /// caller must stop the dictation session — the phrase itself never
    /// lands in the text.
    public let stopRequested: Bool

    public init(text: String, stopRequested: Bool) {
        self.text = text
        self.stopRequested = stopRequested
    }
}

/// One command rule: the spoken phrase and what it becomes.
private struct SpeechCommandRule: Sendable {
    let phrase: String
    /// The literal the phrase becomes in the transcript ("" for the
    /// stop command, which acts instead of writing).
    let replacement: String
    let isStop: Bool
}

/// The voice-command processor: recognized speech in, punctuated text
/// (plus a stop signal) out. One entry point, no state, no history.
public enum SpeechCommandProcessor {

    /// Every recognized command phrase, EN and ES, sorted for stable
    /// reference (checks and the journal pin this vocabulary).
    public static let commandPhrases: [String] =
        rules.map(\.phrase).sorted()

    /// The one entry point. Commands act and never transcribe:
    /// punctuation commands glue to the surrounding sentence the way
    /// typing would; the paragraph command breaks the paragraph; the
    /// stop command sets `stopRequested` and leaves no trace.
    public static func process(_ spoken: String) -> SpeechCommandOutcome {
        var text = spoken
        var stopRequested = false
        // Longest phrase first so multi-word commands match before any
        // of their shorter neighbors could.
        for rule in rules {
            guard let regex = try? NSRegularExpression(
                pattern: "\\b\(NSRegularExpression.escapedPattern(for: rule.phrase))\\b",
                options: [.caseInsensitive])
            else { continue }
            let range = NSRange(text.startIndex..., in: text)
            if rule.isStop {
                if regex.firstMatch(in: text, range: range) != nil {
                    stopRequested = true
                }
                text = regex.stringByReplacingMatches(
                    in: text, range: range, withTemplate: "")
            } else {
                text = regex.stringByReplacingMatches(
                    in: text, range: range, withTemplate: rule.replacement)
            }
        }
        return SpeechCommandOutcome(
            text: normalizeSpacing(text),
            stopRequested: stopRequested)
    }

    // MARK: - The vocabulary

    /// The command table. Punctuation and control only — this processor
    /// never invents clinical content; it shapes what recognition heard.
    private static let rules: [SpeechCommandRule] = [
        // Paragraph break.
        SpeechCommandRule(phrase: "new paragraph", replacement: "\n\n", isStop: false),
        SpeechCommandRule(phrase: "nuevo párrafo", replacement: "\n\n", isStop: false),
        // Clause punctuation.
        SpeechCommandRule(phrase: "comma", replacement: ",", isStop: false),
        SpeechCommandRule(phrase: "coma", replacement: ",", isStop: false),
        SpeechCommandRule(phrase: "period", replacement: ".", isStop: false),
        SpeechCommandRule(phrase: "punto", replacement: ".", isStop: false),
        // Session control.
        SpeechCommandRule(phrase: "stop dictation", replacement: "", isStop: true),
        SpeechCommandRule(phrase: "stop dictating", replacement: "", isStop: true),
        SpeechCommandRule(phrase: "detener dictado", replacement: "", isStop: true),
    ].sorted { lhs, rhs in
        if lhs.phrase.count != rhs.phrase.count {
            return lhs.phrase.count > rhs.phrase.count
        }
        return lhs.phrase < rhs.phrase
    }

    /// Tidy the seams the replacements leave, touching nothing else:
    /// punctuation glues to the word before it, paragraph breaks shed
    /// surrounding spaces. Recognition's own output is otherwise
    /// preserved verbatim — never normalized beyond command seams.
    private static func normalizeSpacing(_ text: String) -> String {
        var result = text
        result = result.replacingOccurrences(of: " .", with: ".")
        result = result.replacingOccurrences(of: " ,", with: ",")
        result = result.replacingOccurrences(of: " \n\n", with: "\n\n")
        result = result.replacingOccurrences(of: "\n\n ", with: "\n\n")
        return result
    }
}

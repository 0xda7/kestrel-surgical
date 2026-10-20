// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Combine
import Foundation
import SurgeonKit

/// Mission 2.3 — the quarantined augmentation controller. Presentation
/// state only: the one click runs the four typed passes through the
/// ONE `ModelAssistProvider` conformor (`EndpointModelAssist`, wired
/// against the configured loopback endpoint, the standard consent
/// defaults, and the shared audit trail), and the report that lands is
/// advisory data — suggestions the review surface shows and the
/// surgeon accepts or rejects field-by-field. Nothing here applies a
/// suggestion, constructs an override, or touches a note; acceptance
/// lives in `ScribeModel`, through the 2.1 override machinery.
@MainActor
final class AugmentationController: ObservableObject {

    enum Phase: Equatable {
        case idle
        case running
        /// The passes landed: their honest outcome (count may be zero —
        /// dead engine, refusal, and malformed all report here too).
        case reported
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var report: AugmentationReport?

    /// Run the four passes against the current derivation state. The
    /// provider is constructed per run from the live configuration, so
    /// a settings change takes effect on the next click without state
    /// to invalidate. No consent → the client's own refusal sentence
    /// lands in the notices (the engine never sees a request).
    func review(dictation: String, note: ProvenancedNote?) {
        guard let note else { return }
        guard phase != .running else { return }
        phase = .running
        let provider = EndpointModelAssist.budgeted()
        let context = AugmentationContext(dictation: dictation, note: note)
        let strictness = AgentAugmentation.Strictness.current(defaults: .standard)
        Task { @MainActor in
            let landed = await AgentAugmentation.suggestions(for: context, provider: provider, strictness: strictness)
            self.report = landed
            self.phase = .reported
        }
    }

    /// Drop the report and every pending card (a fresh parse, a new
    /// note, a case open — suggestions belong to the derivation state
    /// they were given on; acceptance bookkeeping lives in the model).
    func reset() {
        phase = .idle
        report = nil
    }
}

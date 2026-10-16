// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import MedKitNER
import SurgeonKit
import SwiftUI

/// Mission 2.6 — the operator-owned NER artifact, surfaced honestly.
///
/// One controller, one truth: probe the artifact directory (absent /
/// hash-mismatch / verified), load the ONNX provider ONLY from
/// `.verified`, and publish the state for both surfaces that show it
/// (the Settings inference pane and the Output teaching pane).
///
/// Doctrine encoded here:
/// - NO FETCH, EVER. The operator places the model by hand
///   (OPERATOR-MANUAL §7); this controller never downloads, never
///   dials, never offers a button that could.
/// - HONTEST ABSENCE. Artifact absent = "not installed", rules still
///   own everything, nothing crashes, nothing falls back.
/// - A PRESENT BUT UNVERIFIED ARTIFACT DOES NOT LOAD. Silent drift is
///   a security boundary: hash mismatch means refuse, not hope.
/// - The probe and load run OFF the launch path: hashing ~260 MB of
///   model bytes belongs behind an await, not in the first frame.
///   The VALUES are deterministic — only their arrival is async.
@MainActor
final class NERModelController: ObservableObject {

    /// The artifact probe's verdict; nil until the first `ensureProbed`
    /// completes. Absent is decided cheaply (file presence); hashing
    /// runs only when the files exist.
    @Published private(set) var state: NERArtifactState?

    /// The provider is non-nil ONLY when the artifact verified AND the
    /// runtime session loaded. Every consumer treats nil as "rules
    /// only" — the deterministic floor.
    private(set) var provider: (any NERProvider)?

    /// A verified artifact the runtime refused to load (an ORT failure
    /// on this machine). Honest, orange, never a crash.
    @Published private(set) var loadFailure: String?

    /// Where the artifact lives (the operator's models area by default).
    let directory: URL

    private var probeTask: Task<(NERArtifactState, (any NERProvider)?, String?), Never>?

    init(directory: URL? = nil) {
        self.directory = directory ?? OnnxNERProvider.defaultModelDirectory
    }

    /// Probe (and, when verified, load) exactly once. Idempotent and
    /// safe to call from every surface that shows the state.
    func ensureProbed() async {
        guard state == nil, probeTask == nil else { return }
        let task = Task { [directory] in
            // Off the main actor: hashing the model bytes and creating
            // the ORT session are pure, Sendable-in/Sendable-out work.
            let probed = OnnxNERProvider.artifactState(at: directory)
            var loaded: (any NERProvider)?
            var failure: String?
            if case .verified = probed {
                do {
                    loaded = try OnnxNERProvider(directory: directory)
                } catch {
                    failure = "\(error)"
                }
            }
            return (probed, loaded, failure)
        }
        probeTask = task
        let (probed, loaded, failure) = await task.value
        state = probed
        loadFailure = failure
        provider = loaded
    }

    /// The artifact path to display (the operator's install target).
    var displayPath: String { directory.path }
}

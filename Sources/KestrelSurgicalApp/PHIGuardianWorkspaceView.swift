// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import SurgeonKit
import SwiftUI

// Mission 5.1 (Wave 5 — Trust): the PHI Guardian workspace — the scrub
// surface as a first-class destination (its own window, opened beside
// the teaching copy it protects). This layer owns CHROME only: the
// candidates, renderings, grades, and editability all come from the
// SurgeonKit walk (`PHIGuardian.walk`, one `DeIdentifier.process`
// call), and every decision applies through the session so no scrub
// logic can drift into the surface.

/// One walk in progress, published: the walk data, the live AFTER text
/// and its segments, the decision trail, and the deterministic seal.
/// The controller holds and publishes — the session (the core's value
/// type) does every bit of derivation.
@MainActor
final class PHIGuardianController: ObservableObject {
    @Published private(set) var walk: PHIGuardianWalk?
    @Published private(set) var decisions: [PHIGuardianDecision] = []
    @Published private(set) var after: String = ""
    @Published private(set) var afterSegments: [PHIGuardianSegment] = []
    @Published private(set) var seal: String = ""
    @Published var cursor: Int = 0
    @Published var surrogateDraft: String = ""
    /// True when the last surrogate edit was refused (empty value or a
    /// pinned rendering) — the surface states it; nothing changed.
    @Published private(set) var editRefused = false

    private var session: PHIGuardianSession?

    /// The candidate under the walk's cursor.
    var currentCandidate: PHIGuardianCandidate? {
        guard let walk, walk.candidates.indices.contains(cursor) else { return nil }
        return walk.candidates[cursor]
    }

    /// Load (or reload) the document to walk. A new walk starts a fresh
    /// session — decisions belong to the dictation they were made on
    /// (the de-ID suggestions' own doctrine).
    func load(_ walk: PHIGuardianWalk?) {
        session = walk.map { PHIGuardianSession(walk: $0) }
        self.walk = walk
        decisions = []
        afterSegments = session?.afterSegments ?? []
        after = session?.after ?? ""
        seal = session?.artifact.seal ?? ""
        cursor = 0
        surrogateDraft = session.map { sessionDraft($0) } ?? ""
        editRefused = false
    }

    /// Move the walk cursor, clamped to the candidate list.
    func step(_ delta: Int) {
        guard let candidates = walk?.candidates, !candidates.isEmpty else { return }
        cursor = min(max(cursor + delta, 0), candidates.count - 1)
        if let session { surrogateDraft = sessionDraft(session) }
        editRefused = false
    }

    /// Accept the candidate under the cursor: the core's rendering stands.
    func keepCurrent() {
        decide { $0.keep($1, at: Date()) }
    }

    /// Reject the candidate under the cursor: the original bytes return.
    func restoreCurrent() {
        decide { $0.restore($1, at: Date()) }
    }

    /// Apply the drafted surrogate to the candidate under the cursor.
    /// A refusal (pinned rendering or empty draft) is reported, not guessed past.
    func applySurrogate() {
        guard let candidate = currentCandidate, var live = session else { return }
        if live.editSurrogate(candidate.id, to: surrogateDraft, at: Date()) {
            session = live
            republish()
            surrogateDraft = sessionDraft(live)
            editRefused = false
        } else {
            editRefused = true
        }
    }

    private func decide(_ apply: (inout PHIGuardianSession, String) -> Bool) {
        guard let candidate = currentCandidate, var live = session else { return }
        if apply(&live, candidate.id) {
            session = live
            republish()
            surrogateDraft = sessionDraft(live)
        }
    }

    /// The draft pre-fills with the candidate's standing text — editing
    /// starts from what the artifact actually carries.
    private func sessionDraft(_ session: PHIGuardianSession) -> String {
        currentCandidate.map { session.effectiveRendering($0) } ?? ""
    }

    private func republish() {
        guard let session else { return }
        decisions = session.decisions
        afterSegments = session.afterSegments
        after = session.after
        seal = session.artifact.seal
    }
}

/// The workspace surface: side-by-side BEFORE/AFTER over the full
/// document, the candidate-by-candidate walk between them, surrogate
/// editing, and the recorded decision trail with its deterministic seal.
struct PHIGuardianWorkspaceView: View {
    @ObservedObject var model: ScribeModel
    @ObservedObject var cases: CasesController
    @EnvironmentObject var chrome: ChromeLanguage
    @StateObject private var controller = PHIGuardianController()
    /// PS-3: which walk the Guardian shows — the document walk, or the
    /// case-photos de-identification walk.
    @State private var walkingPhotos = false

    private static let iso8601UTC: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter
    }()

    var body: some View {
        Group {
            if walkingPhotos {
                PHIGuardianPhotoWalkView(cases: cases)
            } else if let walk = model.phiguardWalk {
                content(walk)
            } else {
                emptyState
            }
        }
        .frame(minWidth: 760, minHeight: 520)
        .onAppear { controller.load(model.phiguardWalk) }
        .onChange(of: model.phiguardWalk) { controller.load($0) }
    }

    /// PS-3 — THE EYES: the Guardian's own surface switcher. The
    /// document walk and the photo walk share the window, the
    /// vocabulary, and the gate discipline.
    private var walkSwitcher: some View {
        Picker(chrome.s(.phiguardTitle), selection: $walkingPhotos) {
            Text(chrome.s(.phiguardWalkDocumentTab)).tag(false)
            Text(chrome.s(.phiguardWalkPhotosTab)).tag(true)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 220)
        .help(chrome.s(.phiguardPhotosTitle))
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "shield.lefthalf.filled")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text(chrome.s(.phiguardEmpty))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            walkSwitcher
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Content

    private func content(_ walk: PHIGuardianWalk) -> some View {
        VStack(spacing: 0) {
            header(walk)
            Divider()
            HSplitView {
                pane(title: chrome.s(.phiguardBeforeHeading), text: beforeText)
                pane(title: chrome.s(.phiguardAfterHeading), text: afterText)
            }
            Divider()
            walkBar(walk)
            Divider()
            trailBar
        }
    }

    private func header(_ walk: PHIGuardianWalk) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Text(chrome.s(.phiguardTitle))
                    .font(.title2.bold())
                Text(walk.riskGrade.rawValue)
                    .font(.callout.monospacedDigit().bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.08)))
                    .help(chrome.s(.phiguardReportHeading))
                Spacer()
                walkSwitcher
            }
            Text(chrome.s(.phiguardIntro))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(walk.redactionReport)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    /// One monospaced scroll pane of the diff.
    private func pane(title: String, text: Text) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.headline)
                text
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
        }
        .frame(minWidth: 300, maxWidth: .infinity)
    }

    /// The BEFORE text: every candidate's original span bold, the
    /// cursor's candidate underlined.
    private var beforeText: Text {
        guard let walk = controller.walk else { return Text("") }
        return segmented(walk.segments)
    }

    /// The AFTER text: every candidate's effective rendering bold, the
    /// cursor's candidate underlined.
    private var afterText: Text {
        segmented(controller.afterSegments)
    }

    private func segmented(_ segments: [PHIGuardianSegment]) -> Text {
        let currentID = controller.currentCandidate?.id
        return segments.reduce(Text("")) { accumulated, segment in
            let run: Text
            if let id = segment.candidateID {
                run = id == currentID
                    ? Text(segment.text).bold().underline()
                    : Text(segment.text).bold()
            } else {
                run = Text(segment.text)
            }
            return accumulated + run
        }
    }

    // MARK: - The walk bar

    @ViewBuilder
    private func walkBar(_ walk: PHIGuardianWalk) -> some View {
        if walk.candidates.isEmpty {
            Text(chrome.s(.phiguardNoCandidates))
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if let candidate = controller.currentCandidate {
            candidateCard(candidate, of: walk.candidates.count)
        }
    }

    private func candidateCard(_ candidate: PHIGuardianCandidate, of total: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text(chrome.s(.phiguardWalkHeading))
                    .font(.headline)
                Text(String(format: chrome.s(.phiguardCandidateCounterFormat),
                            controller.cursor + 1, total))
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                Button(chrome.s(.phiguardPrevious)) { controller.step(-1) }
                    .disabled(controller.cursor == 0)
                    .help(chrome.s(.phiguardPrevious))
                Button(chrome.s(.phiguardNext)) { controller.step(1) }
                    .disabled(controller.cursor >= total - 1)
                    .help(chrome.s(.phiguardNext))
            }
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(chrome.s(.phiguardOriginalLabel)) \(candidate.original)")
                        .font(.system(.body, design: .monospaced).bold())
                        .textSelection(.enabled)
                    Text("\(chrome.s(.phiguardKindLabel)) \(candidate.kind.rawValue)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "arrow.right")
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(chrome.s(.phiguardRenderedLabel)) \(controller.rendering(of: candidate))")
                        .font(.system(.body, design: .monospaced).bold())
                        .textSelection(.enabled)
                    decisionTag(candidate)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 6) {
                    HStack(spacing: 8) {
                        Button(chrome.s(.phiguardAcceptButton)) { controller.keepCurrent() }
                            .buttonStyle(.bordered)
                            .help(chrome.s(.phiguardAcceptButton))
                        Button(chrome.s(.phiguardRejectButton)) { controller.restoreCurrent() }
                            .buttonStyle(.bordered)
                            .help(chrome.s(.phiguardRejectButton))
                    }
                    if candidate.surrogateEditable {
                        HStack(spacing: 8) {
                            TextField(chrome.s(.phiguardSurrogateFieldLabel),
                                      text: $controller.surrogateDraft)
                                .frame(width: 200)
                            Button(chrome.s(.phiguardSurrogateApplyButton)) {
                                controller.applySurrogate()
                            }
                            .disabled(controller.surrogateDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                            .help(chrome.s(.phiguardSurrogateApplyButton))
                        }
                    }
                }
            }
            Text(chrome.s(candidate.surrogateEditable ? .phiguardSurrogateNote : .phiguardPinnedNote))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if controller.editRefused {
                Text(chrome.s(.phiguardEditRefusedSentence))
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func decisionTag(_ candidate: PHIGuardianCandidate) -> some View {
        switch controller.decision(on: candidate.id)?.action {
        case .kept:
            Text(chrome.s(.phiguardAcceptedTag))
                .font(.caption)
                .foregroundStyle(.secondary)
        case .restored:
            Text(chrome.s(.phiguardRejectedTag))
                .font(.caption)
                .foregroundStyle(.secondary)
        case .surrogateEdited:
            Text(chrome.s(.phiguardEditedTag))
                .font(.caption)
                .foregroundStyle(.secondary)
        case nil:
            EmptyView()
        }
    }

    // MARK: - Decision trail + seal

    private var trailBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(chrome.s(.phiguardDecisionsHeading))
                    .font(.headline)
                Spacer()
                Text(String(format: chrome.s(.phiguardSealFormat), controller.seal))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .help(chrome.s(.phiguardSealFormat))
            }
            if controller.decisions.isEmpty {
                Text(chrome.s(.phiguardNoDecisions))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(controller.decisions.enumerated()), id: \.offset) { index, decision in
                    Text("\(index + 1). \(decision.candidateID) — \(actionLabel(decision.action)) — \(Self.iso8601UTC.string(from: decision.instant))")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func actionLabel(_ action: PHIGuardianAction) -> String {
        switch action {
        case .kept: return chrome.s(.phiguardDecisionKept)
        case .restored: return chrome.s(.phiguardDecisionRestored)
        case .surrogateEdited: return chrome.s(.phiguardDecisionEdited)
        }
    }
}

extension PHIGuardianController {
    /// The standing text for one candidate (core rendering, restored
    /// original, or edited surrogate) — convenience for the card.
    func rendering(of candidate: PHIGuardianCandidate) -> String {
        session?.effectiveRendering(candidate) ?? candidate.rendered
    }

    /// The effective decision standing on one candidate, if any.
    func decision(on id: String) -> PHIGuardianDecision? {
        session?.effectiveDecision(on: id)
    }
}

// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import SurgeonKit
import SwiftUI

/// The clinician-facing knowledge query surface: ask the bundled corpus a
/// question, get the answer rendered with verbatim citations — or the
/// abstention and its reason when the corpus cannot support an answer.
/// This view owns chrome only: the answer itself is `KnowledgeBase.ask`,
/// unchanged, so the surface can never answer more (or less) honestly than
/// the check-gated core behind it.
struct KnowledgeView: View {
    @State private var question = ""
    /// The answer on screen, paired with the question that produced it so
    /// the header can echo exactly what was asked.
    @State private var result: (question: String, answer: KnowledgeAnswer)?

    private var documentTitles: [String: String] {
        Dictionary(uniqueKeysWithValues: KnowledgeBase.documents.map { ($0.id, $0.title) })
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            questionBar
            Divider()
            ScrollView {
                content
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minWidth: 560, minHeight: 480)
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Knowledge base")
                .font(.title2.bold())
            Text("Patient-education answers quoted verbatim from \(KnowledgeBase.documents.count) bundled documents. When the corpus cannot support an answer, Kestrel says so instead of guessing.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: - Ask bar

    private var questionBar: some View {
        HStack(spacing: 12) {
            TextField("Ask a recovery, activity, wound-care, or warning-sign question…", text: $question)
                .textFieldStyle(.roundedBorder)
                .onSubmit(ask)
            Button("Ask", action: ask)
                .buttonStyle(.borderedProminent)
                .disabled(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .help("Answer from the bundled corpus with citations, or abstain")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func ask() {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        result = (trimmed, KnowledgeBase.ask(trimmed))
    }

    /// A suggested question fills the field AND asks, in one click.
    private func askSuggested(_ suggested: String) {
        question = suggested
        result = (suggested, KnowledgeBase.ask(suggested))
    }

    // MARK: - Result

    @ViewBuilder
    private var content: some View {
        if let result {
            answeredHeader(result.question)
            switch result.answer {
            case .answered(let summary, let citations):
                answerCard(summary)
                citationsSection(citations)
            case .abstained(let reason):
                abstentionCard(reason)
            }
        } else {
            emptyState
        }
    }

    private func answeredHeader(_ asked: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(asked)
                .font(.headline)
                .textSelection(.enabled)
        }
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The summary is the joined excerpts — every character citable — so it
    /// renders as a quotation block, not as invented prose.
    private func answerCard(_ summary: String) -> some View {
        Text(summary)
            .font(.body)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.green.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.green.opacity(0.35)))
    }

    private func citationsSection(_ citations: [Citation]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Citations — quoted verbatim")
                .font(.headline)
            ForEach(Array(citations.enumerated()), id: \.offset) { index, citation in
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(index + 1). \(documentTitles[citation.documentID] ?? citation.documentID) — \(citation.heading)")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    Text("“\(citation.excerpt)”")
                        .font(.callout.italic())
                        .textSelection(.enabled)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.03)))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.25)))
            }
        }
        .padding(.top, 4)
    }

    /// Abstention rendered as the first-class answer it is: the reason
    /// verbatim, in warning style — never an empty result pane.
    private func abstentionCard(_ reason: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("No cited answer — Kestrel abstains", systemImage: "exclamationmark.octagon.fill")
                .foregroundStyle(.orange)
                .font(.headline)
            Text(reason)
                .font(.body)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Text("Abstention is the designed answer for questions the bundled corpus cannot support with citations.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.orange.opacity(0.4)))
    }

    /// Purposeful empty state: what the surface does, plus one-click
    /// examples pinned in the core (each guaranteed answerable by check).
    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(
                "Ask a question above — answers quote the bundled patient-education corpus word for word, with citations.",
                systemImage: "text.quote")
                .foregroundStyle(.secondary)
            Text("Try one of these")
                .font(.headline)
            ForEach(KnowledgeBase.suggestedQuestions, id: \.self) { suggested in
                Button {
                    askSuggested(suggested)
                } label: {
                    Label(suggested, systemImage: "arrow.turn.down.right")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
            }
            Text("Deterministic and offline: the same question yields the same answer every time. Educational content only — it never replaces your surgical team's guidance.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

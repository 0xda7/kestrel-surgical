// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import SurgeonKit
import SwiftUI

/// The in-app help window (⌘?): the fixed EN/ES topics from
/// SurgeonKit's HelpContent table, rendered verbatim. Chrome only — every
/// sentence on screen comes from the core, where the parity check holds
/// both languages to the same table of contents. The language picker
/// persists through FirstLaunchStore, the same key onboarding wrote, so
/// "change it any time" is true here too.
struct HelpView: View {
    @EnvironmentObject var chrome: ChromeLanguage

    @State private var showingManual = false
    @State private var showingKnownIssues = false

    private var topics: [HelpTopic] { HelpContent.topics(for: chrome.language) }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            // Phase 1 — the real documents, one click away: the manual
            // and the known-issues list ship in the bundle (the same
            // bytes as docs/), selectable text throughout.
            HStack(spacing: 12) {
                Button(chrome.s(.helpManualButton)) { showingManual = true }
                    .buttonStyle(.borderedProminent)
                Button(chrome.s(.helpKnownIssuesButton)) { showingKnownIssues = true }
                    .buttonStyle(.bordered)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            Divider()
            .sheet(isPresented: $showingManual) {
                DocumentReaderView(
                    title: chrome.s(.helpManualButton),
                    markdown: DocumentReaderView.bundled("OPERATOR-MANUAL", ext: "md"))
            }
            .sheet(isPresented: $showingKnownIssues) {
                DocumentReaderView(
                    title: chrome.s(.helpKnownIssuesButton),
                    markdown: DocumentReaderView.bundled("KNOWN-ISSUES", ext: "md"))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(topics, id: \.key) { topic in
                        topicCard(topic)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minWidth: 520, minHeight: 440)
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(chrome.s(.helpTitle))
                    .font(.title2.bold())
                Text(chrome.s(.helpSubtitle))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Picker(chrome.s(.commsLanguage), selection: languageBinding) {
                Text(chrome.s(.languageEnglish)).tag(CommsLanguage.en)
                Text(chrome.s(.languageSpanish)).tag(CommsLanguage.es)
            }
            .pickerStyle(.segmented)
            .frame(width: 160)
            .accessibilityLabel(chrome.s(.helpLanguage))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    /// The picker drives the app-wide language — one choice, the entire
    /// UI follows (ChromeLanguage persists it through FirstLaunchStore).
    private var languageBinding: Binding<CommsLanguage> {
        Binding(
            get: { chrome.language },
            set: { chrome.choose($0) })
    }

    private func topicCard(_ topic: HelpTopic) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(topic.title)
                .font(.headline)
            // Paragraphs render verbatim from the fixed table; splitting on
            // blank lines is presentation, not content.
            ForEach(topic.body.components(separatedBy: "\n\n"), id: \.self) { paragraph in
                Text(paragraph)
                    .font(.body)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.25)))
    }
}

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
    @State private var language: CommsLanguage = FirstLaunchStore.state(defaults: .standard).language ?? .en

    private var topics: [HelpTopic] { HelpContent.topics(for: language) }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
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
                Text("Kestrel Surgical Help")
                    .font(.title2.bold())
                Text("Plain-language answers, offline. Everything here describes deterministic, on-this-Mac behavior.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Picker("Language", selection: $language) {
                Text("English").tag(CommsLanguage.en)
                Text("Español").tag(CommsLanguage.es)
            }
            .pickerStyle(.segmented)
            .frame(width: 160)
            .accessibilityLabel("Help language")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .onChange(of: language) { chosen in
            FirstLaunchStore.setLanguage(chosen, defaults: .standard)
        }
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

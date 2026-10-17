// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import SwiftUI

/// The in-app document reader (Phase 1 — the Human Shell): renders the
/// REAL operator manual and the REAL known-issues list from the app
/// bundle — the same bytes `docs/OPERATOR-MANUAL.md` and
/// `docs/KNOWN-ISSUES.md` ship at build time (make-app.sh copies both
/// into Resources). One source of truth: what you read here is what
/// the repo says, and the check gate pins that the bundle carries
/// them. Selectable text throughout — support means being able to
/// copy the sentence you're looking at.
struct DocumentReaderView: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let markdown: String

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title)
                    .font(.title3.bold())
                Spacer()
                Button(NSLocalizedString("Done", comment: "close reader")) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(12)
            Divider()
            ScrollView {
                Text(markdown)
                    .font(.system(.body, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .textSelection(.enabled)
            }
        }
        .frame(width: 720, height: 560)
    }

    /// Load a bundled document. Missing file = honest empty state with
    /// the expected resource name — never a crash, never blank silence.
    static func bundled(_ resource: String, ext: String) -> String {
        guard let url = Bundle.main.url(forResource: resource, withExtension: ext),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return "# Document unavailable\n\nThe bundle does not carry '\(resource).\(ext)'. This build was assembled without it — that is an assembly defect, not a missing feature."
        }
        return text
    }
}

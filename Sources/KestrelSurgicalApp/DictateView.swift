// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import SurgeonKit
import SwiftUI

/// Synthetic verbose attending-style fixture for the sample button — the
/// same fictional ranges the check fixtures use (Dr. Synth, the 555-01xx
/// phone block, a reserved-style lot), plus a contact line so the teaching
/// copy screen has identifiers to scrub. No real person or identifier
/// appears here or anywhere in this product.
enum SampleDictation {
    static let verbose = """
        This is Dr. Synth dictating. Preoperative diagnosis: bilateral mammary hypoplasia. \
        Postoperative diagnosis: same. We proceeded with bilateral breast augmentation. \
        Three hundred fifty cc — dictated as 350 cc — high profile silicone gel implants \
        from Mentor, lot number SY7N421, were placed in the subpectoral plane. \
        Estimated blood loss was approximately 75 mL. There were no complications. \
        Dressing: steri-strips and a surgical bra. The patient was discharged home. \
        Contact at SSN 555-01-2345 or phone (555) 010-2345 for follow-up.
        """
}

/// Step 1: the dictation. A live match indicator runs the same library
/// matcher the engine will use at parse time, so what the surgeon sees
/// under the editor is exactly what Review will receive — no optimistic
/// preview that parse then contradicts.
struct DictateView: View {
    @ObservedObject var model: ScribeModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Dictation")
                    .font(.title2.bold())
                Spacer()
                Button("Load Sample") { model.loadSample() }
                    .help("Load the synthetic Dr. Synth verbose dictation")
            }
            matchIndicator
            TextEditor(text: $model.dictation)
                .font(.body)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(6)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.secondary.opacity(0.35)))
            Text("Type or paste the dictation, then parse. Recognition and extraction are deterministic — the same text always parses the same way.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Parse → Review") { model.advance() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.hasDictation)
            }
        }
        .padding(16)
    }

    @ViewBuilder
    private var matchIndicator: some View {
        if !model.hasDictation {
            Label("Start dictating, or load the synthetic sample.", systemImage: "circle.dashed")
                .foregroundStyle(.secondary)
        } else if let name = model.liveProcedureName {
            Label("Library match: \(name)", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        } else {
            Label(
                "No library match yet — name a procedure (for example \"breast aug\"), or pick one on the review screen.",
                systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
    }
}

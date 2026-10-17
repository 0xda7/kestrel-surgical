// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import SwiftUI

/// The inline notice banner (PS-1 hardening): every error, refusal, and
/// outcome sentence renders as IN-CONTENT, SELECTABLE text — never a
/// macOS alert, whose text cannot be copied. The operator's standing
/// rule: "I need to copy the errors I am getting" is doctrine; an
/// uncopyable error surface is a bug (FlowChecks pins that zero macOS alert calls
/// remains in the app target).
///
/// The banner pins to the top of its host, carries optional actions
/// (e.g. the audit-trail Repair), and dismisses through the same state
/// the alert did — no behavior change, only copyability.
struct InlineNoticeAction: Identifiable {
    let id = UUID()
    let title: String
    let role: ButtonRole?
    let run: () -> Void

    init(_ title: String, role: ButtonRole? = nil, run: @escaping () -> Void) {
        self.title = title
        self.role = role
        self.run = run
    }
}

struct InlineNoticeModifier: ViewModifier {
    let title: String
    let message: String
    let onDismiss: () -> Void
    var actions: [InlineNoticeAction] = []

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if !message.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(title)
                            .font(.headline)
                        Spacer()
                        ForEach(actions) { action in
                            Button(action.title, role: action.role, action: action.run)
                        }
                        Button("✕") { onDismiss() }
                            .buttonStyle(.borderless)
                            .help("Dismiss")
                    }
                    Text(message)
                        .font(.callout)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: 640, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.orange.opacity(0.10))
                        .overlay(RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(Color.orange.opacity(0.35))))
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .shadow(radius: 6)
            }
        }
    }
}

extension View {
    /// Render a dismissable, selectable inline notice while `message`
    /// is non-empty. Replaces every error-bearing macOS alert.
    func inlineNotice(title: String, message: String,
                      onDismiss: @escaping () -> Void,
                      actions: [InlineNoticeAction] = []) -> some View {
        modifier(InlineNoticeModifier(title: title, message: message,
                                      onDismiss: onDismiss, actions: actions))
    }
}

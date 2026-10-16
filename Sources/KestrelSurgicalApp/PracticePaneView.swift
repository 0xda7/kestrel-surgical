// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import SwiftUI
import SurgeonKit

// Mission 4.1 — the Practice Settings surface: Settings ▸ Practice.
// The practice's operational identity: the profile (practice name and
// contact) and the surgeon roster, both sealed in the practice
// settings store. The pane performs NO logic of its own — SurgeonKit's
// sealed store validates every write and answers every refusal; this
// view renders the store's truth and forwards the operator's say-so,
// exactly like the Procedure Manager pane. The roster note states the
// feed plainly: rostered names are scrubbed from teaching copy.

/// The Settings window's practice tab.
struct PracticePaneView: View {
    @EnvironmentObject var chrome: ChromeLanguage
    @ObservedObject var controller: PracticeSettingsController

    /// The profile form's fields, seeded from the store.
    @State private var profileName = ""
    @State private var profileContact = ""

    /// The add-surgeon row's fields.
    @State private var newSurgeonName = ""
    @State private var newSurgeonRole: PracticeRole = .surgeon

    var body: some View {
        Form {
            Section {
                Text(chrome.s(.practiceIntro))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if controller.storeRefusal != nil {
                Section {
                    refusedStoreSection
                }
            } else {
                profileSection
                rosterSection
            }
            if let refusal = controller.lastActionRefusal {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(chrome.s(.practiceRefusalPrefix))
                            .font(.caption.bold())
                            .foregroundStyle(.orange)
                        Text(refusal)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 620, height: 660)
        .onAppear { seedProfileFields() }
    }

    // MARK: - Store refusal

    /// When the Keychain will not yield the store's key, the pane
    /// states it — no store, no guessing, no roster (today's
    /// behavior).
    private var refusedStoreSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(chrome.s(.practiceStoreRefusedHeading))
                .font(.headline)
            Text(controller.storeRefusal ?? "")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }

    // MARK: - Profile

    private var profileSection: some View {
        Section {
            TextField(chrome.s(.practiceProfileNameField), text: $profileName)
                .help(chrome.s(.practiceProfileNameField))
            TextField(chrome.s(.practiceProfileContactField), text: $profileContact)
                .help(chrome.s(.practiceProfileContactField))
            Button(chrome.s(.practiceProfileSaveButton)) {
                controller.saveProfile(name: profileName, contact: profileContact)
            }
            .help(chrome.s(.practiceProfileSaveButton))
        } header: {
            Text(chrome.s(.practiceProfileHeading))
                .font(.headline)
        }
    }

    // MARK: - Roster

    private var rosterSection: some View {
        Section {
            Text(chrome.s(.practiceRosterNote))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if controller.roster.isEmpty {
                Text(chrome.s(.practiceRosterEmpty))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(controller.roster) { entry in
                    rosterRow(entry)
                }
            }
            TextField(chrome.s(.practiceRosterNameField), text: $newSurgeonName)
                .help(chrome.s(.practiceRosterNameField))
            Picker(chrome.s(.practiceRosterRoleField), selection: $newSurgeonRole) {
                Text(chrome.s(.practiceRoleAdmin)).tag(PracticeRole.admin)
                Text(chrome.s(.practiceRoleSurgeon)).tag(PracticeRole.surgeon)
            }
            .help(chrome.s(.practiceRosterRoleField))
            Button(chrome.s(.practiceRosterAddButton)) {
                controller.addSurgeon(name: newSurgeonName, role: newSurgeonRole)
                newSurgeonName = ""
            }
            .disabled(newSurgeonName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .help(chrome.s(.practiceRosterAddButton))
        } header: {
            Text(chrome.s(.practiceRosterHeading))
                .font(.headline)
        }
    }

    /// One rostered surgeon: the name (data), the role label, and the
    /// remove control. The role rides the roster — changing it is the
    /// operator's say-so, refused by the store only for a duplicate
    /// name.
    private func rosterRow(_ entry: SurgeonEntry) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                    .font(.callout)
                    .textSelection(.enabled)
                Text(roleLabel(entry.role))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(chrome.s(.practiceRosterRemoveButton)) {
                controller.removeSurgeon(entry)
            }
            .help(chrome.s(.practiceRosterRemoveButton))
        }
    }

    /// The role's localized label (chrome data, never a bare literal).
    private func roleLabel(_ role: PracticeRole) -> String {
        switch role {
        case .admin: return chrome.s(.practiceRoleAdmin)
        case .surgeon: return chrome.s(.practiceRoleSurgeon)
        }
    }

    /// Seed the profile form from the store's truth once, on first
    /// render — the form edits; the store decides.
    private func seedProfileFields() {
        if let profile = controller.profile {
            profileName = profile.name
            profileContact = profile.contact
        }
    }
}

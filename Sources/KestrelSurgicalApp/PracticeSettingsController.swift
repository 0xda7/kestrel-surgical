// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Combine
import Foundation
import SurgeonKit

/// The app's one owner of practice settings (mission 4.1): the sealed
/// store plus the published truth derived from it — the practice
/// profile, the surgeon roster, and the refusal sentence of the last
/// refused action (surfaced, never guessed around). The roster is the
/// de-ID feed: `knownNames` is what the scribe model passes to the
/// engine's `knownNames` seam, so a rostered surgeon's name is
/// scrubbed from teaching copy the moment the roster holds it.
/// Keychain refusal means no store — the Practice tab shows the
/// refusal and the product runs without a roster (today's behavior).
final class PracticeSettingsController: ObservableObject {

    /// The first-run wizard's promise, kept: if no practice profile
    /// exists yet and the wizard recorded a surgeon name, that name
    /// seeds the profile — the recorded name was dead data until this
    /// wiring; now it is the profile's first draft (editable, like
    /// everything else).
    private static func prefillProfileFromFirstRunIfEmpty() {
        let recordURL = EULAAcceptanceStore.defaultDirectory()
            .appendingPathComponent("first-run-complete.json")
        guard let data = try? Data(contentsOf: recordURL),
              let record = try? JSONSerialization.jsonObject(with: data) as? [String: String],
              let surgeon = record["surgeon"], !surgeon.isEmpty else { return }
        guard let key = try? PracticeStoreKeychain.loadOrCreateKey() else { return }
        let store = PracticeSettingsStore(directory: PracticeSettingsStore.defaultDirectory(), key: key)
        guard (try? store.loadProfile()) == nil else { return }
        try? store.saveProfile(PracticeProfile(name: surgeon, contact: ""))
    }
    /// The practice profile (nil when none was saved or the store is
    /// unavailable).
    @Published private(set) var profile: PracticeProfile?
    /// Every rostered surgeon, name-sorted — the manager pane's list
    /// and the de-ID feed's source of truth.
    @Published private(set) var roster: [SurgeonEntry] = []
    /// The last refused action's sentence, verbatim (nil after a
    /// successful action).
    @Published var lastActionRefusal: String?
    /// Non-nil when the store cannot run (no key): the honest
    /// sentence.
    @Published private(set) var storeRefusal: String?

    /// The sealed store; nil only when the Keychain refused.
    let store: PracticeSettingsStore?

    init(store injected: PracticeSettingsStore? = nil) {
        Self.prefillProfileFromFirstRunIfEmpty()
        if let injected {
            store = injected
        } else {
            // The default path: make the key, then the store at the
            // product's location. A Keychain refusal is honest — no
            // store, the sentence, an empty roster.
            do {
                let key = try PracticeStoreKeychain.loadOrCreateKey()
                store = PracticeSettingsStore(
                    directory: PracticeSettingsStore.defaultDirectory(), key: key)
            } catch {
                store = nil
                storeRefusal = "\(error)"
            }
        }
        if let store {
            do {
                profile = try store.loadProfile()
                roster = try store.loadRoster()
            } catch {
                lastActionRefusal = "\(error)"
                profile = nil
                roster = []
            }
        }
    }

    /// The roster's one duty toward the deterministic core: the names
    /// the de-identifier scrubs by. Empty when the store refused — the
    /// product then behaves exactly as it did before mission 4.1.
    var knownNames: Set<String> {
        Set(roster.map(\.name))
    }

    // MARK: - Mutations (every refusal surfaced verbatim)

    func saveProfile(name: String, contact: String) {
        guard let store else { return }
        do {
            try store.saveProfile(PracticeProfile(name: name, contact: contact))
            profile = try store.loadProfile()
            lastActionRefusal = nil
        } catch {
            lastActionRefusal = "\(error)"
        }
    }

    func addSurgeon(name: String, role: PracticeRole) {
        guard let store else { return }
        do {
            _ = try store.addSurgeon(name: name, role: role)
            roster = try store.loadRoster()
            lastActionRefusal = nil
        } catch {
            lastActionRefusal = "\(error)"
        }
    }

    func updateSurgeon(_ entry: SurgeonEntry) {
        guard let store else { return }
        do {
            _ = try store.updateSurgeon(id: entry.id, name: entry.name, role: entry.role)
            roster = try store.loadRoster()
            lastActionRefusal = nil
        } catch {
            lastActionRefusal = "\(error)"
        }
    }

    func removeSurgeon(_ entry: SurgeonEntry) {
        guard let store else { return }
        do {
            try store.removeSurgeon(id: entry.id)
            roster = try store.loadRoster()
            lastActionRefusal = nil
        } catch {
            lastActionRefusal = "\(error)"
        }
    }
}

// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import SurgeonKit
import SwiftUI

/// PS-2 — the device registry's controller: the one seam between the
/// surfaces (the review Devices section, the menu's re-read command,
/// the admin console's recall query) and the SurgeonKit store. The
/// store exists only when its key can be had from file custody — a
/// registry that cannot protect its rows refuses to run, and the
/// surfaces show the refusal sentences instead of guessing. Every
/// refusal this controller collects renders verbatim, selectable —
/// never an alert, never silenced.
@MainActor
final class DevicesController: ObservableObject {
    /// The discrepancy re-reader's latest report (nil until first run).
    @Published private(set) var reread: DiscrepancyReReader.Report?

    /// The recall query's outcome: hits, or the store's refusal
    /// sentence when the query refused.
    @Published private(set) var recallHits: [DeviceRecallHit]?
    @Published private(set) var recallRefusal: String?

    /// Registry refusals collected by the last sync (freeze, custody,
    /// untraceable rows) — surfaced verbatim.
    @Published private(set) var registryNotices: [String] = []

    /// The registry's own refusal when the store could not be opened
    /// (no key from custody) — the whole surface shows this instead.
    @Published private(set) var storeRefusal: String?

    private let store: DeviceRegistryStore?
    private let audit = AuditLogStore(directory: AuditLogStore.defaultDirectory())

    init() {
        do {
            let key = try DeviceRegistryKeychain.loadOrCreateKey()
            store = DeviceRegistryStore(directory: DeviceRegistryStore.defaultDirectory(), key: key)
        } catch {
            store = nil
            storeRefusal = "\(error)"
        }
    }

    /// Sync the note's current device rows into the case's registry:
    /// new rows are recorded, changed rows superseded (each landing its
    /// own append-only `deviceRecorded` entry), blank rows are nothing
    /// yet, and every refusal surfaces verbatim. Called when a row's
    /// fields are committed and at the signature.
    func syncRegistry(rows: [DeviceRecord], forCase caseID: String?) {
        registryNotices = []
        guard let store else { return }
        guard let caseID, !caseID.isEmpty else { return }
        do {
            let recorded = try store.registry(forCase: caseID)
            for row in rows where row.hasRenderableContent {
                if let existing = recorded.records.first(where: { $0.id == row.id }) {
                    if existing != row {
                        _ = try store.update(id: row.id, with: row, forCase: caseID, audit: audit)
                    }
                } else {
                    _ = try store.record(row, forCase: caseID, audit: audit)
                }
            }
        } catch let error as DeviceRegistryError {
            registryNotices.append(error.description)
        } catch {
            registryNotices.append("\(error)")
        }
    }

    /// The signature's freeze: the note froze its bytes, the registry
    /// freezes its rows — one event, one immutability.
    func freeze(caseID: String) {
        guard let store else { return }
        do {
            try store.freeze(caseID: caseID)
        } catch let error as DeviceRegistryError {
            registryNotices.append(error.description)
        } catch {
            registryNotices.append("\(error)")
        }
    }

    /// Run the real re-reader over the scribe's current three sources:
    /// the dictation text, the reviewed note's rendering (the same
    /// bytes signing freezes), and the bound case's registry rows.
    /// Pre-signature with no rows recorded yet, the re-reader refuses
    /// by name — refuse, don't guess — and that refusal is the result.
    func runReread(model: ScribeModel) {
        let registryRows = (try? store?.registry(forCase: model.boundCaseID ?? "")) ?? nil
        reread = DiscrepancyReReader.read(
            dictation: model.parse?.dictation ?? model.dictation,
            signedNote: model.notePlainText,
            registry: registryRows.flatMap { $0.records.isEmpty ? nil : $0.records })
    }

    /// The admin console's recall query — show-only, one audited
    /// content-free entry in the trail, refusals surfaced verbatim.
    func runRecall(query: String) {
        recallRefusal = nil
        recallHits = nil
        guard let store else {
            recallRefusal = storeRefusal ?? "The device registry store is unavailable."
            return
        }
        do {
            recallHits = try store.recall(matching: query, audit: audit)
        } catch let error as DeviceRegistryError {
            recallRefusal = error.description
        } catch {
            recallRefusal = "\(error)"
        }
    }
}

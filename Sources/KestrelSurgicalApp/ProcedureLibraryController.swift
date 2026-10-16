// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Combine
import Foundation
import SurgeonKit

/// One practice-procedure draft: the fields the manager form edits.
/// The controller converts a draft into a `SurgicalProcedure` payload;
/// the store's validator is the single honesty gate either path
/// (form or import) answers to.
struct ProcedureDraft: Equatable {
    var name: String = ""
    var synonymsText: String = ""
    var bodyRegion: String = ""
    var laterality: LateralityKind = .none
    var requiresImplantFields: Bool = false
    var requiresTourniquetField: Bool = false
    var cptCodeText: String = ""

    /// Comma-separated synonyms → trimmed terms (empty terms dropped —
    /// the FORM is editing text; the store still refuses a draft whose
    /// terms are blank after trim).
    var synonyms: [String] {
        synonymsText
            .components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// The CPT field: empty means the honest nil refusal (component- or
    /// variant-coded), never an empty string.
    var cptCode: String? {
        let trimmed = cptCodeText.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// The app's one owner of practice procedures: the sealed store plus
/// the published truth derived from it — the records with history, the
/// active catalog the scribe flow chooses from, and the refusal
/// sentence of the last refused action (surfaced, never guessed
/// around). The scribe model subscribes to `catalog`; the manager pane
/// drives the mutations. Keychain refusal means no store — the manager
/// shows the refusal and the product runs on built-ins alone.
final class ProcedureLibraryController: ObservableObject {
    /// Every record (deprecated included), name-sorted — the manager's
    /// list and history view.
    @Published private(set) var records: [PracticeProcedureRecord] = []
    /// The active catalog customs (deprecated hidden) — what new-case
    /// creation may choose. This IS the deprecate-hides semantic.
    @Published private(set) var catalog: ProcedureCatalog = .standard
    /// The last refused action's sentence, verbatim (nil after a
    /// successful action).
    @Published var lastActionRefusal: String?
    /// Non-nil when the store cannot run (no key): the honest sentence.
    @Published private(set) var storeRefusal: String?

    /// The sealed store; nil only when the Keychain refused.
    let store: PracticeProcedureStore?

    init(store injected: PracticeProcedureStore? = nil) {
        if let injected {
            store = injected
        } else {
            // The default path: make the key, then the store at the
            // product's location. A Keychain refusal is honest — no
            // store, the sentence, built-ins alone.
            do {
                let key = try ProcedureStoreKeychain.loadOrCreateKey()
                store = PracticeProcedureStore(
                    directory: PracticeProcedureStore.defaultDirectory(), key: key)
            } catch {
                store = nil
                storeRefusal = "\(error)"
            }
        }
        if let store {
            do {
                records = try store.loadAll()
                catalog = ProcedureCatalog(customProcedures: try store.activeCustoms())
            } catch {
                lastActionRefusal = "\(error)"
                records = []
                catalog = .standard
            }
        }
    }

    /// Re-read the store's truth and recompute the published catalog.
    /// Runs after every mutation and on demand; load damage surfaces as
    /// recovery notes, never a silent reset.
    func reload() {
        guard let store else { return }
        do {
            records = try store.loadAll()
            catalog = ProcedureCatalog(customProcedures: try store.activeCustoms())
        } catch {
            lastActionRefusal = "\(error)"
        }
    }

    // MARK: - Mutations (the store validates; refusals surface verbatim)

    /// Add a practice procedure from a form draft. The id is generated
    /// (a slug — ids are file keys, never free text).
    /// Returns false and surfaces the sentence on refusal.
    @discardableResult
    func add(draft: ProcedureDraft, author: String) -> Bool {
        guard let store else { return refuseNoStore() }
        let procedure = SurgicalProcedure(
            id: Self.generatedID(),
            name: draft.name.trimmingCharacters(in: .whitespacesAndNewlines),
            synonyms: draft.synonyms,
            bodyRegion: draft.bodyRegion.trimmingCharacters(in: .whitespacesAndNewlines),
            laterality: draft.laterality,
            requiresImplantFields: draft.requiresImplantFields,
            requiresTourniquetField: draft.requiresTourniquetField,
            cptCode: draft.cptCode)
        do {
            _ = try store.add(procedure, author: author)
            lastActionRefusal = nil
            reload()
            return true
        } catch {
            lastActionRefusal = "\(error)"
            return false
        }
    }

    /// Append an edit as the next version of an existing procedure.
    @discardableResult
    func edit(id: String, draft: ProcedureDraft, author: String) -> Bool {
        guard let store else { return refuseNoStore() }
        let procedure = SurgicalProcedure(
            id: id,
            name: draft.name.trimmingCharacters(in: .whitespacesAndNewlines),
            synonyms: draft.synonyms,
            bodyRegion: draft.bodyRegion.trimmingCharacters(in: .whitespacesAndNewlines),
            laterality: draft.laterality,
            requiresImplantFields: draft.requiresImplantFields,
            requiresTourniquetField: draft.requiresTourniquetField,
            cptCode: draft.cptCode)
        do {
            _ = try store.edit(id: id, to: procedure, author: author)
            lastActionRefusal = nil
            reload()
            return true
        } catch {
            lastActionRefusal = "\(error)"
            return false
        }
    }

    /// Deprecate: hide from new cases, keep every version and every
    /// existing parse working.
    @discardableResult
    func deprecate(id: String, author: String) -> Bool {
        guard let store else { return refuseNoStore() }
        do {
            _ = try store.deprecate(id: id, author: author)
            lastActionRefusal = nil
            reload()
            return true
        } catch {
            lastActionRefusal = "\(error)"
            return false
        }
    }

    // MARK: - Import / export

    /// Validate import bytes and add the procedure. Every refusal —
    /// bad JSON, unknown fields, a future schema, a colliding name, a
    /// built-in claim — surfaces verbatim; nothing is written.
    @discardableResult
    func importProcedures(from data: Data, author: String) -> Bool {
        guard let store else { return refuseNoStore() }
        switch ProcedureExchange.validateImport(data) {
        case .failure(let sentence):
            lastActionRefusal = sentence
            return false
        case .success(let payload):
            do {
                _ = try store.add(payload.procedure, author: author,
                                  deprecated: payload.deprecated)
                lastActionRefusal = nil
                reload()
                return true
            } catch {
                lastActionRefusal = "\(error)"
                return false
            }
        }
    }

    /// Export bytes for one record (nil when the record is gone).
    func exportData(id: String) -> Data? {
        guard let record = records.first(where: { $0.id == id }) else { return nil }
        do {
            return try ProcedureExchange.exportDocument(for: record)
        } catch {
            lastActionRefusal = "\(error)"
            return nil
        }
    }

    // MARK: - Internals

    private func refuseNoStore() -> Bool {
        lastActionRefusal = storeRefusal ?? "The practice procedure store is unavailable, so the action was refused; nothing was written."
        return false
    }

    /// A fresh slug id: stable, lowercase, filename-safe — never free
    /// text (no names, no PHI, in file keys by construction).
    private static func generatedID() -> String {
        "practice-" + String(UUID().uuidString.prefix(8)).lowercased()
    }
}

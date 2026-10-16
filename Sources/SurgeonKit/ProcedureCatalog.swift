// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

/// The procedures one derivation may choose from: the fifty check-pinned
/// built-ins plus the practice's active (non-deprecated) customs, in ONE
/// immutable value. Mission 3.1's rule is "no parallel path": the
/// deterministic core (parser, engine, pipeline) consumes practice
/// procedures exactly like built-ins through this type — the catalog is
/// just the built-in table with more rows, never a second recognition
/// path that could treat customs differently.
///
/// Deprecated customs are absent from `customProcedures` — the loader
/// (the app's controller, from the sealed store) hides them, so
/// `available` is precisely what new-case creation may choose. Parses
/// and cases that already hold a deprecated procedure keep their value:
/// a parse carries the `SurgicalProcedure` itself, so deprecating never
/// breaks an old case.
public struct ProcedureCatalog: Sendable, Codable, Equatable {
    /// The practice's active custom procedures, in store order.
    public let customProcedures: [SurgicalProcedure]

    public init(customProcedures: [SurgicalProcedure] = []) {
        self.customProcedures = customProcedures
    }

    /// The catalog with no customs: built-ins only, byte-identical to
    /// the product before practice procedures existed. The default for
    /// every core entry point, so every pre-3.1 caller and recorded
    /// replay log behaves exactly as it did.
    public static let standard = ProcedureCatalog()

    /// Everything choosable: the fifty built-ins first in library
    /// order, customs after.
    public var available: [SurgicalProcedure] {
        ProcedureLibrary.all + customProcedures
    }

    /// Exact-id lookup across built-ins and customs.
    public func procedure(id: String) -> SurgicalProcedure? {
        available.first { $0.id == id }
    }
}

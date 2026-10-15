// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

// Mission 1.1's state restoration. What restores is chrome, never clinical
// data: the snapshot holds the selected sidebar section and the sidebar's
// visibility — nothing else. The dictation, the parse, and the approved
// codes are deliberately NOT here: persisting them is draft safety
// (mission 1.3, encrypted case store), and a plaintext UI-state file that
// started carrying dictation would be a local-PHI posture change the
// schema check exists to catch.

/// The workspace snapshot that survives a relaunch: which sidebar section
/// was on screen and whether the sidebar was collapsed. Codable with an
/// explicit schema key so a future shape change refuses loudly instead of
/// half-decoding.
public struct WorkspaceUIState: Sendable, Equatable, Codable {
    /// The persisted snapshot's format version. A file carrying a
    /// different number refuses to load — never migrated by guess.
    public static let schemaVersion = 1

    /// The selected section's raw value.
    public let section: String
    /// True when the sidebar was collapsed at save time.
    public let sidebarCollapsed: Bool

    public init(section: String, sidebarCollapsed: Bool) {
        self.section = section
        self.sidebarCollapsed = sidebarCollapsed
    }

    /// The state a fresh install (or a refused restore) starts from: the
    /// first catalog section, sidebar visible. Derived, not hardcoded —
    /// the first section of the catalog is the front door, whatever it
    /// becomes.
    public static var initial: WorkspaceUIState {
        WorkspaceUIState(
            section: WorkspaceSection.allCases[0].rawValue,
            sidebarCollapsed: false)
    }

    /// A stored section id the catalog no longer knows (a section removed
    /// or renamed between releases) restores deterministically to the
    /// initial section — the value is dropped, never coerced into a guess.
    public func normalized() -> WorkspaceUIState {
        guard WorkspaceSection(rawValue: section) != nil else { return .initial }
        return self
    }

    private enum CodingKeys: String, CodingKey {
        case schema
        case section
        case sidebarCollapsed
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let schema = try container.decode(Int.self, forKey: .schema)
        guard schema == Self.schemaVersion else {
            throw WorkspaceStateError.unsupportedSchema(found: schema)
        }
        section = try container.decode(String.self, forKey: .section)
        sidebarCollapsed = try container.decode(Bool.self, forKey: .sidebarCollapsed)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.schemaVersion, forKey: .schema)
        try container.encode(section, forKey: .section)
        try container.encode(sidebarCollapsed, forKey: .sidebarCollapsed)
    }
}

/// How a state load can refuse. A refusal means the app starts from
/// `WorkspaceUIState.initial` — restoration is best-effort by design, and
/// a file it cannot prove is a file it will not act on.
public enum WorkspaceStateError: Error, Equatable, CustomStringConvertible {
    /// The file exists but is not decodable state (truncated, garbage,
    /// wrong shape). The bytes are never guessed into meaning.
    case corruptState(String)
    /// The file decodes but carries a schema this build does not know.
    case unsupportedSchema(found: Int)

    public var description: String {
        switch self {
        case .corruptState(let why):
            return "The saved workspace state is not readable (\(why)); starting from the default workspace instead."
        case .unsupportedSchema(let found):
            return "The saved workspace state was written by a different version (schema \(found), expected \(WorkspaceUIState.schemaVersion)); starting from the default workspace instead."
        }
    }
}

/// The restoration store: one JSON file under the product's Application
/// Support folder, written atomically, loaded strictly. The logic lives
/// in SurgeonKit so the round trip, the refusal paths, and the no-PHI
/// invariant are all behind the gate; the app layer only holds and
/// forwards state.
public struct WorkspaceStateStore: Sendable {
    public let fileURL: URL

    public init(directory: URL) {
        self.fileURL = directory.appendingPathComponent("workspace-state.json")
    }

    /// The product's default location, beside the audit store: Application
    /// Support, per-user, inside the product's own folder.
    public static func defaultDirectory() -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support
            .appendingPathComponent("Kestrel Surgical", isDirectory: true)
            .appendingPathComponent("workspace", isDirectory: true)
    }

    /// Load the snapshot. A missing file is a fresh start (success,
    /// `.initial`); a file that exists must prove itself — corrupt bytes
    /// or an unknown schema refuse. A valid file whose section id is no
    /// longer in the catalog loads normalized (deterministic fallback).
    public func load() -> Result<WorkspaceUIState, WorkspaceStateError> {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return .success(.initial)
        }
        do {
            let data = try Data(contentsOf: fileURL)
            return .success(try JSONDecoder().decode(WorkspaceUIState.self, from: data).normalized())
        } catch let error as WorkspaceStateError {
            return .failure(error)
        } catch {
            return .failure(.corruptState("\(error)"))
        }
    }

    /// Persist the snapshot atomically. Best-effort by contract: UI state
    /// that fails to save costs restoration, never data — the caller
    /// reports but does not block. The directory is created on first save
    /// (matching the audit store's laziness), so a fresh install's first
    /// interaction is the one that makes the folder.
    public func save(_ state: WorkspaceUIState) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(state)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
    }
}

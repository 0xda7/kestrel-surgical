// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

// Mission 4.3 — where the operator's chosen license file lives on this
// Mac. The entitlement surface's Import button copies the chosen file's
// exact contents here, and every launch re-reads them: the entitlement
// survives relaunch with no server, no account, no network anywhere
// (ADR-003 — files only). Whatever the verdict, the bytes are kept and
// the surface states the truth about them: a refused license is
// displayed AS refused (trial + the honest sentence), never guessed
// into granting, never deleted behind the operator's back.

/// The one-file store for the machine's license file. All paths are
/// injectable so the check gate can exercise the round trip in a
/// throwaway directory; the app passes the default Application Support
/// root. Plain bytes, no crypto of its own — the validator does the
/// proving; this type only persists what the operator chose.
public enum LicenseFileStore {
    /// The file's name inside the store directory.
    public static let licenseFilename = "license.txt"

    /// The product's per-user support root, beside the case store's
    /// backups and the practice settings.
    public static func defaultDirectory() -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Kestrel Surgical", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        return support
    }

    private static func licenseURL(_ directory: URL) -> URL {
        directory.appendingPathComponent(licenseFilename, isDirectory: false)
    }

    /// The persisted license file's exact contents, or nil when none
    /// was ever imported (or the bytes cannot be read — which reads as
    /// absent, never as a crash).
    public static func persistedContents(at directory: URL) -> String? {
        try? String(contentsOf: licenseURL(directory), encoding: .utf8)
    }

    /// Persist the chosen license file's contents verbatim. Returns
    /// false (changing nothing) when the write fails — the caller then
    /// keeps telling the truth about the previous state.
    @discardableResult
    public static func persist(_ contents: String, at directory: URL) -> Bool {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try contents.write(to: licenseURL(directory), atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
        }
    }

    /// Remove the persisted license file (the machine returns to
    /// no-license, i.e. trial-equivalent, honestly).
    public static func remove(at directory: URL) {
        try? FileManager.default.removeItem(at: licenseURL(directory))
    }
}

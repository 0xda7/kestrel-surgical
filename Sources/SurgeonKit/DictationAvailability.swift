// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

/// The dictation privacy doctrine as code. Voice may enter the scribe flow
/// only through Apple's on-device speech recognizer; if that is impossible
/// the surgeon types — the cloud is never a fallback. This file is the
/// single decision point: the controller and views report what it decides
/// and obey; nothing upstream re-derives readiness.
///
/// Pure and total: `readiness` is a function of its three inputs alone —
/// no history, no hidden state, no environment probes — so the check gate
/// can pin the entire truth table.

/// What the system says about microphone/speech authorization, mapped from
/// `AVCaptureDevice` (mic) and `SFSpeechRecognizer` (speech) statuses.
public enum DictationPermission: Sendable, Equatable {
    case granted
    case denied
    case notDetermined
    case restricted
}

/// Why dictation refused. Each case carries the user-facing message that
/// names the fix; every fix ends in "type instead" because typing is the
/// one path that always exists.
public enum DictationRefusal: Sendable, Equatable, CaseIterable {
    /// Permission for the microphone and/or speech recognition is withheld.
    case permissionDenied
    /// A recognizer exists but cannot run on this machine for the locale.
    case onDeviceUnavailable
    /// No recognizer (or no audio machinery) on this machine at all.
    case recognizerUnavailable

    /// User-readable, names the fix, never suggests the cloud. The word
    /// "cloud" appears only to state it is never used.
    public var message: String {
        switch self {
        case .permissionDenied:
            return "Microphone or speech permission is denied — grant both in "
                + "System Settings › Privacy & Security and try again, or type instead."
        case .onDeviceUnavailable:
            return "On-device recognition is unavailable for this locale — type instead. "
                + "Cloud recognition is never used."
        case .recognizerUnavailable:
            return "Speech recognition is unavailable on this Mac (no recognizer or "
                + "microphone was found) — type instead. Audio never leaves this machine."
        }
    }
}

/// The verdict every dictation surface obeys: ready, or refused with the
/// specific reason.
public enum DictationReadiness: Sendable, Equatable {
    case ready
    case refused(DictationRefusal)
}

/// The deterministic decision core. (permission, onDeviceSupported,
/// recognizerPresent) → verdict, for every combination.
public enum DictationAvailability {

    /// Ready only when ALL conditions hold: permission granted AND a
    /// recognizer present AND that recognizer supports on-device
    /// recognition. Every other cell refuses with the specific refusal:
    /// permission first (nothing else matters if the door is shut), then
    /// recognizer presence (on-device support is meaningless without one),
    /// then on-device support.
    public static func readiness(
        permission: DictationPermission,
        onDeviceSupported: Bool,
        recognizerPresent: Bool
    ) -> DictationReadiness {
        if permission != .granted {
            return .refused(.permissionDenied)
        }
        if !recognizerPresent {
            return .refused(.recognizerUnavailable)
        }
        if !onDeviceSupported {
            return .refused(.onDeviceUnavailable)
        }
        return .ready
    }
}

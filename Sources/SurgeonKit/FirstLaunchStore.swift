// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

/// The two first-launch persistence keys, pinned as the single source of
/// truth shared by the app's FirstLaunchController and the check gate —
/// a key string that lives in two places is a key that drifts.
public enum OnboardingKeys {
    /// True once the surgeon has completed first-launch onboarding.
    public static let onboarded = "com.northlatch.kestrel-surgical.onboarded"
    /// The surgeon's UI language, "en" or "es" (the CommsLanguage raw
    /// values — one vocabulary for patient comms and product chrome).
    public static let language = "com.northlatch.kestrel-surgical.language"
}

/// A first-launch snapshot: whether onboarding already ran, and the
/// stored language when one has been chosen. A missing or invalid
/// language reads back as nil — never a guess.
public struct FirstLaunchState: Sendable, Equatable {
    public let onboarded: Bool
    public let language: CommsLanguage?

    public init(onboarded: Bool, language: CommsLanguage?) {
        self.onboarded = onboarded
        self.language = language
    }
}

/// The deterministic first-launch core: reads and writes the two
/// UserDefaults keys against an injected defaults instance (the app
/// passes .standard; checks pass a test-only suite). Lives in SurgeonKit
/// so the round trip is behind the check gate — logic in the app layer
/// is logic the gate cannot reach.
public enum FirstLaunchStore {
    /// The persisted state. Absent keys read as not-onboarded with no
    /// language; an out-of-vocabulary stored value reads as nil rather
    /// than being coerced.
    public static func state(defaults: UserDefaults) -> FirstLaunchState {
        FirstLaunchState(
            onboarded: defaults.bool(forKey: OnboardingKeys.onboarded),
            language: language(forRawValue: defaults.string(forKey: OnboardingKeys.language)))
    }

    /// Persists the language choice the moment it is made — a surgeon
    /// who quits mid-onboarding does not lose their choice.
    public static func setLanguage(_ language: CommsLanguage, defaults: UserDefaults) {
        defaults.set(language.rawValue, forKey: OnboardingKeys.language)
    }

    /// Marks onboarding complete; the sheet never returns unless the key
    /// is removed.
    public static func completeOnboarding(defaults: UserDefaults) {
        defaults.set(true, forKey: OnboardingKeys.onboarded)
    }

    /// Validates a stored raw value against the two-language vocabulary.
    /// Exactly "en" and "es" pass; anything else — wrong language,
    /// casing, whitespace, empty — is nil.
    public static func language(forRawValue rawValue: String?) -> CommsLanguage? {
        CommsLanguage(rawValue: rawValue ?? "")
    }
}

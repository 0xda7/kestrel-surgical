// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import Foundation

extension NSRegularExpression {
    /// Compiles a pattern that is a compile-time literal, for constant
    /// detector properties. The patterns passed here are checked-in strings
    /// whose syntax was verified when they were written, so compilation
    /// cannot fail at runtime; a future edit that breaks a pattern traps at
    /// first use, naming it, instead of disabling a de-identifier detector
    /// silently. Dynamic patterns (user or model supplied) must NOT use
    /// this: construct `NSRegularExpression` directly and handle the error.
    static func literal(pattern: String,
                        options: Options = []) -> NSRegularExpression {
        do {
            return try NSRegularExpression(pattern: pattern, options: options)
        } catch {
            fatalError("Constant regex failed to compile: /\(pattern)/ — \(error)")
        }
    }
}

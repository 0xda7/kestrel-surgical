# Mission — Enterprise audit log + offline entitlements

Repo: this worktree (branch `factory/audit-entitle`, base = `main` @ e7acbbc)
Date: 2026-10-13 · Executor: atomic agent · Supervisor gate: checks all green in THIS worktree.

## Purpose

Epic E7's audit spine (S7.2: append-only, tamper-evident, hash-chained log
of exports and de-ID actions) and E8's licensing floor (S8.2: offline key
validation, **fail-open-to-trial**). Both are deterministic, dependency-free
(CryptoKit only), and enterprise-grade: a compliance reviewer must be able
to prove the log was not edited, and a missing license must never block
clinical work.

## Deliverable 1 — `Sources/SurgeonKit/AuditLog.swift` (LicenseRef-Commercial)

```swift
enum AuditEventKind: String, Sendable, Codable, Equatable {
    case noteBuilt, deidApplied, codesApproved, exportPerformed, teachingCopyExported
}

struct AuditEntry: Sendable, Codable, Equatable {
    let kind: AuditEventKind
    let timestamp: Date            // caller-supplied (testable), UTC
    let detail: String             // NO PHI ever — counts and labels only
    let previousHash: String       // hash chain: SHA-256 of the previous entry
    let entryHash: String          // SHA-256 of this entry's canonical bytes
}

struct AuditLog: Sendable, Equatable {
    private(set) var entries: [AuditEntry] = []
    mutating func append(kind: AuditEventKind, timestamp: Date, detail: String)
    /// Recomputes the chain; first mismatch named by index. Empty log verifies.
    func verify() -> Result<Void, Int>
    /// One deterministic human-readable rendering (compliance export).
    func rendered() -> String
}
```

Rules: canonical serialization = sorted-key JSON of (kind, ISO-8601 UTC
timestamp, detail, previousHash); genesis previousHash = 64 zeros. The
chain lives in memory this mission; persistence + secure wipe is the next
mission's file-layer work (journal the boundary).

## Deliverable 2 — `Sources/SurgeonKit/License.swift` (LicenseRef-Commercial)

```swift
struct LicenseClaims: Sendable, Equatable {
    let product: String            // must equal "kestrel-surgical"
    let licensee: String
    let expiresAt: Date
}

enum Entitlement: Sendable, Equatable {
    case licensed(LicenseClaims)
    case trial                    // invalid, malformed, expired, or absent
}

enum LicenseValidator {
    /// Offline Ed25519 verification (CryptoKit Curve25519 signing).
    /// The PUBLIC key is baked in (below). Fail-open: every failure path
    /// returns .trial — never an error, never a block.
    static func validate(_ licenseFileContents: String, now: Date) -> Entitlement
}
```

Bake the public key as a fixed base64 literal generated from a NEW keypair
you create during the mission (private key goes ONLY into the journal as
the operator's signing secret — clearly marked NEVER COMMIT; the repo keeps
the public key alone). License file format: JSON claims + base64 signature
line. Generate one valid sample license (short expiry) for the checks.

## Deliverable 3 — wiring (minimal, territory-safe)

- `ScribeEngine.exportDocument` gains an optional `audit: inout AuditLog`
  parameter (default none — call sites unchanged) and, when provided,
  appends `exportPerformed` with detail = counts only (procedures, codes,
  de-id classes — zero PHI). Existing checks must stay green untouched.

## Deliverable 4 — checks (ALL registered)

1. `testEmptyAuditLogVerifies` and `testChainTamperDetection` — flip one
   character in a middle entry's detail → verify fails naming its index.
2. `testAuditRenderingIsDeterministic` — same log → identical rendering;
   rendering contains kinds and timestamps, never details with PHI shape.
3. `testValidLicenseIsAccepted` — the generated sample, `now` inside its
   window → .licensed with exact claims.
4. `testExpiredMalformedAbsentAllFallOpenToTrial` — three failure paths,
   each → .trial, no thrown errors.
5. `testExportAppendsAuditEntry` — exportDocument with an audit log appends
   exactly one exportPerformed entry; chain still verifies; the note's text
   does NOT appear in the entry detail.

## DoD

1. `swift build` zero errors, no new warnings; checks ALL green (103 + 5).
2. Journal: the signing private key (marked operator-secret), the baked
   public key, the persistence-mission boundary notes.
3. NO commit.

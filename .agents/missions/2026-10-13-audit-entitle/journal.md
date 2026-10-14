# Mission journal — Enterprise audit log + offline entitlements (2026-10-13)

Executor: atomic agent · Mode: inline (the plan is the execution graph; gate =
`swift build` + `swift run surgeon-checks`, all green). NO commit, per the
mission contract.

Assistant-workflow: inline
Assistant-duration: ~12m converged, estimated 45m (20:06 → 20:18)
Assistant-verification: swift build passed: zero errors; forced-clean-recompile warnings are exactly the 10 documented pre-existing CheckRunner.swift lines (5 diagnostics × 2 echo lines, counted the same way as the G2/NER journals); zero warnings in the four touched files (AuditLog.swift, License.swift, ScribeEngine.swift, SurgeonChecks.swift)
Assistant-verification: swift run surgeon-checks terminal passed: Executed 109 checks, 0 failures, exit 0 — 103 existing untouched and green + the plan's mandated checks, which number SIX named tests across its five numbered items (item 1 names both testEmptyAuditLogVerifies and testChainTamperDetection), all registered in __checkSet, each individually ok. The plan's "(103 + 5)" counts the five numbered items; 103 + 6 = 109 is the same scope.
Assistant-verification: secrets scan passed: git grep for the Ed25519 private key in tracked files → 0 hits; worktree-wide grep outside this journal → 0 hits; the public key exists only in Sources/SurgeonKit/License.swift and the sample license only in Sources/surgeon-checks/SurgeonChecks.swift

---

## ⚠️ OPERATOR SECRET — NEVER COMMIT

If this journal file is ever committed (previous mission journals were),
STRIP EVERYTHING BETWEEN THE SECRET MARKERS FIRST. The key below is the
mission signing keypair's PRIVATE half — the repo keeps the public half
baked into `Sources/SurgeonKit/License.swift` and nothing else.

[REDACTED — the operator secret was extracted at assembly to ~/KimiK3_Nvidia/KESTREL-SURGICAL-SIGNING-KEY.txt (0600, outside the repo)]

Baked PUBLIC key (this one IS in the repo, `License.swift`):

    BvaPiRKhy2Ol5Wda3t+lfCpVdLkVl5GZH0SMOCoc/nw=

Sample license used by the checks (signed by the key above, short expiry,
carried in `SurgeonChecks.sampleLicense`):

    {"expiresAt":"2026-12-31T23:59:59Z","licensee":"Northlatch Labs Evaluation","product":"kestrel-surgical"}
    dUGwjONyagc9L5t8ghPLd8ToafYPKA0nux6fyrDuVBYiU5eXh1b/6DFAQvx7hSkH3KYUsxLadtt9j9IsTbccBg==

Keygen ran in /tmp (script deleted from repo scope; /tmp/kestrel-keygen.swift
may linger in the OS temp dir harmlessly — it contains no secret output, only
code). Self-check at generation: the public key alone re-verified the sample
signature = true.

## What was built

**`Sources/SurgeonKit/AuditLog.swift`** (new, LicenseRef-Commercial) — the
plan's API verbatim, plus the minimum Swift forces public (see decisions):
- `AuditEventKind` (noteBuilt, deidApplied, codesApproved, exportPerformed,
  teachingCopyExported), `AuditEntry` (kind, timestamp, detail,
  previousHash, entryHash), `AuditLog` with `append`, `verify`, `rendered`.
- Canonical bytes = sorted-key compact JSON of
  {detail, kind, previousHash, timestamp} via JSONEncoder
  ([.sortedKeys, .withoutEscapingSlashes]), timestamp as ISO-8601 UTC
  (second precision, ISO8601DateFormatter — documented thread-safe).
  entryHash = lowercase-hex SHA-256 of those bytes. Genesis previousHash =
  64 zeros.
- `verify()` recomputes the whole chain: each entry's previousHash must
  equal the running verified head AND its stored entryHash must equal the
  recomputed hash. First mismatch → `.failure(index)`. Empty log →
  `.success`.
- `rendered()` = one deterministic compliance rendering: per entry the
  index, ISO timestamp, kind, detail, and both hashes; footer names the
  chain head.
- `init(entries:)` is the rehydration seam: it loads stored entries
  VERBATIM (does not re-derive hashes) so verify() judges stored bytes.

**`Sources/SurgeonKit/License.swift`** (new, LicenseRef-Commercial) —
- `LicenseClaims`, `Entitlement` (.licensed / .trial — no third case, no
  error), `LicenseValidator.validate(_:now:) -> Entitlement`.
- Offline Ed25519: the public key is baked as a base64 literal; the
  signature (base64, line 2 of the license file) is verified over the
  claims line's exact UTF-8 bytes BEFORE any claim is trusted. Then:
  product must equal "kestrel-surgical", `now` must precede expiresAt.
- Fail-open is structural: every failure (absent "", malformed JSON, bad
  base64, tampered claims, wrong product, expired, even a corrupt baked
  literal via `try?`) funnels to `.trial`. `validate` cannot throw and
  cannot block — there is no code path to a blocked state.

**`Sources/SurgeonKit/ScribeEngine.swift`** — the export overload pair.
Swift allows no default value on `inout`, so "optional audit parameter,
call sites unchanged" is realized as: the existing 2-arg
`exportDocument(from:approvedCodes:)` delegates to the new
`exportDocument(from:approvedCodes:audit: inout AuditLog)` with a
throwaway log. The 3-arg version is the original body plus exactly one
`audit.append(.exportPerformed, …)` whose detail is counts only:
`procedures=0|1;codes=N;deidClasses=label+label|none` (classes = distinct
kinds found by the teaching-profile surrogate scrub of the dictation,
sorted). The document string is byte-identical between the two overloads
(asserted by testExportAppendsAuditEntry); the 103 existing checks are
untouched and green.

**`Sources/surgeon-checks/SurgeonChecks.swift`** — `// MARK: - Audit log &
entitlements` section, six checks, all registered:
1. testEmptyAuditLogVerifies — empty and rehydrated-empty logs verify.
2. testChainTamperDetection — 5-entry chain verifies; flipping ONE
   character in entry 2's detail (codes=2 → codes=9, hashes kept as
   stored) → `.failure(2)` exactly; pristine twin still verifies.
3. testAuditRenderingIsDeterministic — same log renders identical bytes;
   rehydrated copy renders identical bytes; kinds + ISO timestamps
   present; no "@", no "MRN", no SSN-shaped digit runs.
4. testValidLicenseIsAccepted — sample license, now 2026-10-13 (inside its
   window) → .licensed with EXACT claims (product, licensee, expiresAt
   equality to the parsed instant).
5. testExpiredMalformedAbsentAllFallOpenToTrial — expired (now past
   expiry), truncated JSON, garbage file, empty file, and
   edited-after-signing claims (stale signature) → .trial each; completing
   the check IS the no-throw proof (Entitlement has no error case).
6. testExportAppendsAuditEntry — export with audit: exactly one entry,
   .exportPerformed, chain verifies, detail exactly
   `procedures=1;codes=N;deidClasses=…` (classes independently recomputed
   from DeIdentifier), the dictation's text (SY7N421, Mentor, Synth,
   mammary) nowhere in the detail, and the no-audit overload returns
   byte-identical document bytes.

## Decisions taken (and why)

- **Everything public in the two new files.** `exportDocument` is public
  and gained an `inout AuditLog` parameter; Swift forbids a public method
  exposing a less-visible type, so AuditLog/AuditEntry/AuditEventKind are
  public (the plan snippet shows no modifiers; this is the forced minimum).
  License types are public for the same reason the engine's are: the app
  shell consumes them next.
- **Overload pair instead of a defaulted inout.** "Optional … (default
  none — call sites unchanged)" is unimplementable as a literal Swift
  default; the delegate overload preserves both the existing signature and
  the call sites verbatim.
- **`extension Int: @retroactive Error {}`** — the plan mandates
  `Result<Void, Int>`, and this toolchain requires Int: Error for that.
  The exact pattern ScribeEngine.swift already established for String.
- **Result compared by pattern-match in checks, not ==** — this toolchain's
  `Result<Void, _>` is not Equatable (Void cannot satisfy the conditional
  conformance), so checks use `guard case .success` / `guard case
  .failure(2)`.
- **`Date()` at the audit append inside exportDocument** — the one clock
  the engine now touches, deliberately: the audit timestamp is operational
  (the moment of export), lives only in the side-channel log, and never
  feeds the document. The engine's determinism doctrine (identical inputs →
  identical note bytes) is intact — asserted by the byte-identity line in
  testExportAppendsAuditEntry and the untouched testScribeFlowIsDeterministic.
- **De-id classes recomputed, teachingCopy untouched.** The audit branch
  runs its own `DeIdentifier.process(dictation, .surrogate, .teaching)`
  (pure, deterministic) rather than widening `teachingCopy`'s return type —
  zero blast radius on existing callers.
- **Signature checked before claims are decoded.** Never trust unsigned
  claims, even to produce a nicer failure.

## Boundary notes for the PERSISTENCE mission (file layer)

- **Load path:** read the stored entries, hand them to
  `AuditLog(entries:)` verbatim, then `verify()`. The init deliberately
  does not re-derive hashes — a loader that recomputed them would bless
  any rewritten file. Persist `rendered()` bytes for compliance export.
- **Tail truncation is the open hole.** A hash chain proves no entry was
  EDITED, but any PREFIX of a valid chain also verifies: deleting the last
  k entries is undetectable from the chain alone. Persistence must anchor
  the head (countersign the head hash, or store head+count in Keychain) or
  the tamper-evidence claim is only half true. This mission's checks test
  edit detection, as specified; truncation anchoring belongs to the file
  layer where the head can be stored outside the mutable file.
- **Secure wipe:** entries carry no PHI (counts/labels only), but the
  journal file, buffers, and rendered() copies should still be zeroed on
  wipe per the enterprise story; JSONEncoder Data buffers are copies.
- **Atomic append:** append must be crash-safe (write-ahead entry +
  fsync) or a torn write becomes a permanent verify() failure at the torn
  index — decide recovery policy (truncate-at-failure vs refuse) BEFORE
  shipping persistence.
- **License rotation:** validator currently trusts one baked key. Rotation
  wants a key-list + key-id in the file; keep the fail-open spine — an
  unknown key-id is just another `.trial` path. Trial also wants a
  first-run date persisted so the 30-day trial window (ADR-002) is
  enforceable across launches — still fail-open, never blocking.

## Gate evidence (2026-10-13, this worktree, branch factory/audit-entitle)

- `swift build` (forced clean): 0 errors; 10 warning lines, all
  pre-existing CheckRunner.swift (5 diagnostics × 2), 0 in touched files.
- `swift run surgeon-checks`: `Executed 109 checks, 0 failures`, exit 0.
- `git status`: only the four source files (2 modified, 2 new) + this
  mission folder; NO commit made.
- Private key scan: 0 hits in tracked files and 0 outside this journal.

# ADR-001 — Surgical code lives in `Sources/Surgical/` on branch `surgical-mvp`

**Status:** Accepted 2026-10-13 · **Deciders:** Lead engineer (ZCode), operator

## Context
Kestrel is a SwiftPM package: `KestrelCore` (path `Sources/`, minus `Main`), app
executable (`Sources/Main`), and `kestrel-checks` (path `Tests/`). The surgical
product needs a home that (a) reuses the engine (chat, Whisper, models, agents,
MCP), (b) stays testable by the zero-dependency harness, and (c) can be carved
out later for licensing separation (commercial product vs GPL engine vs
Apache-2.0 MedKit).

## Options considered
1. **New repository, depends on Kestrel as a SwiftPM package.** Cleanest IP
   separation; but the engine is GPL-3.0, the product target must compile
   against `KestrelCore` built in-tree anyway, and CI/release pipeline would
   need duplication. Cost > benefit at MVP.
2. **In-tree `Sources/Surgical/` area** (accepted). Zero pipeline cost, direct
   access to engine internals (Whisper bindings, model manager, i18n), checks
   harness extends naturally. File-header SPDX markers per area preserve the
   future licensing split; extraction to a separate package is a mechanical
   move once entitlements (E8.1) define the boundary.
3. **Fork the whole repo.** Worst of both: 50k LOC of drift, no upstream engine
   fixes. Rejected.

## Decision
Option 2. Branch `surgical-mvp` off `main` (v0.89.5+). Surgical sources carry
`SPDX-License-Identifier: LicenseRef-Commercial` headers; MedKit-bound de-ID
sources carry Apache-2.0 headers so extraction is copy-out, not rewrite.
Merging to `main` happens at 1.0-rc1 with the licensing story (ADR-002) live.

## Consequences
- `Package.swift` unchanged (KestrelCore path already covers `Sources/Surgical`).
- kestrel-checks gains a `SurgicalChecks` suite immediately.
- Extraction cost is paid once, at E8.1, not continuously.

# ADR-003 — Kestrel Surgical is a separate product: new repo, new app

**Status:** Accepted 2026-10-13 · **Deciders:** Operator (direction), lead engineer (implementation)
**Supersedes:** ADR-001's placement decision (in-tree `Sources/Surgical/` on the
Kestrel Engineer `surgical-mvp` branch). ADR-002's licensing split is unchanged
and now simpler to honor.

## Context

ADR-001 chose an in-tree module on a branch as the MVP home, deferring the
product split to E8.1. The operator has now decided the separation is
foundational, not a cleanup: the users are medics and plastic surgeons; the
engineer product and the surgeon product must never be entangled — different
apps, different repos, distinct brand surfaces — even where code is reused.

## Decision

1. **New repository** (this one): `kestrel-surgical`. The deterministic core
   (`SurgeonKit`) is ported here under Northlatch's dual-license rights.
   ADR-002's headers are preserved per file: commercial for product code,
   Apache-2.0 for the MedKit-bound de-identifier.
2. **No GPL crosses the boundary.** The engine's check harness is GPL; this
   repo therefore carries its own clean-room, zero-dependency check runner
   (`surgeon-checks`), implemented from the observed contract
   (ok/FAIL lines, executed/failure count, non-zero exit), not from the
   engine's source.
3. **Kestrel Engineer stays engineer-only.** Its `surgical-mvp` branch remains
   as the historical record of sprint 1; new surgical work happens here. The
   branch's disposition (archive/merge-to-main-then-delete) is the operator's
   call; nothing is deleted by this decision.
4. **Runtime independence by protocol, not product.** If the surgeon app later
   consumes LLM inference, it does so as a client of a locally configured
   OpenAI-compatible endpoint (which may happen to be a Kestrel engine,
   llama-box, or any other server). No build-time, bundle, or process
   dependency on the engineer product is permitted.
5. **Brand:** working product name "Kestrel Surgical"; final surgeon-facing
   brand is an explicit operator decision recorded in a future ADR.

## Consequences

- CI, release pipeline, signing identity, and distribution are owned here from
  day one (`.github/workflows/ci.yml`).
- The port is verified independently: 62 checks green in this repo with zero
  dependencies, mutation-proven (wrong-site hazard caught, exit 1).
- Sprint numbering continues from the mission backlog (`backlog/EPICS.md`):
  Sprint 2 (Scribe UX) is built on `SurgeonKit`, not on the engine.
- Provenance: files in `Sources/SurgeonKit/` originated in
  `Kestrel-AIEngine/Sources/Surgical/` (same copyright holder, Northlatch
  Labs; license headers carried per file).

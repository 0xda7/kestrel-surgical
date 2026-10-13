# ADR-002 — Three-tier licensing: GPL engine · commercial product · Apache-2.0 MedKit

**Status:** Accepted 2026-10-13 · **Deciders:** Lead engineer (ZCode), operator

## Context
Northlatch Labs owns the full copyright to Kestrel (clean-room rebrand from
ToshLLM, 2026-10-01; vendored llama.cpp/whisper.cpp/stable-diffusion.cpp carry
their own permissive licenses). We need: a sustainable business model, an
OpenMed-style community pull channel, and the ability to sell to enterprises
that refuse GPL in mission-critical tooling.

## Decision
1. **Kestrel engine** stays GPL-3.0 (local LLM runtime, unchanged).
2. **Kestrel Surgical product** (`Sources/Surgical/` + workspace UX) ships under
   a commercial EULA: per-surgeon subscription, offline license key, 30-day
   trial. As sole copyright holder, Northlatch dual-licenses: GPL for the
   engine, commercial for the product — no CLA gymnastics needed.
3. **MedKit** (the de-ID/NER surgical pack: rule engine, identifier catalogs,
   eval fixtures, later the fine-tuned NER models) is extracted as
   `kestrel-medkit`, **Apache-2.0**, versioned independently. This is the
   community magnet aimed squarely at OpenMed's audience — but product-grade,
   Swift-native, and surgery-specialized.

## Why this beats OpenMed's model
OpenMed gives away everything and monetizes nothing (AWS Marketplace support is
the only visible revenue). We give away the **commodity** (de-ID) and sell the
**scarcity** (the integrated specialty product on a private local runtime).
MedKit's Apache-2.0 is unconditional (no per-model license zoo → no procurement
friction, one of OpenMed's documented weaknesses).

## Consequences
- Engine contributions from outside remain GPL; product-area contributions
  require the Northlatch CLA (published at 1.0).
- MedKit must never import product code — dependency direction: product →
  MedKit, engine → nothing new.
- Legal review of EULA + license-key terms before 1.0-rc1 (E8.1 ticket).

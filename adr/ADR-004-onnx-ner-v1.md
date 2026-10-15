# ADR-004 — ONNX NER v1: first external dependency, operator-owned artifact, model behind the seam

**Status:** Accepted 2026-10-15 · **Deciders:** Lead engineer (ZCode);
implements docs/inference-plan.md §3 (v1 NER row) under evals/eval-strategy.md §4.

## Context

The NER seam (commit `a652b14`) has been the plug point for neural PII
detection since Sprint 3: `NERProvider` proposals merge into the
deterministic detectors with the rules floor always winning. The v1 mission
was to actually occupy it — OpenMed's ONNX token-classification artifact
via ONNX Runtime on this Intel Mac — under two hard budget lines: at most
ONE new package dependency, and no vendored binaries in the repo.

Verified facts that shaped the decision (researched 2026-10-15):

- Microsoft's official `onnxruntime-swift-package-manager` requires
  **macOS 14** (this package declares macOS 13) and targets the
  Objective-C bindings built for iOS-first delivery.
- `readdle/swift-onnxruntime` (MIT) wraps the same official ONNX Runtime
  releases as a universal **macos-arm64_x86_64** xcframework, macOS 11+,
  exposing the C API as the `CONNXRuntime` module — verified on this
  machine: session creation, Run, and output decode all work under Swift
  language mode 6 on x86_64.
- OpenMed publishes no ONNX export of the 33M English PII model; the
  official ONNX exports that exist for small English models are the
  `-onnx-android` repos. `OpenMed/OpenMed-PII-LiteClinical-Small-66M-v1-onnx-android`
  (Apache-2.0) carries fp32 `model.onnx` (opset 18), `tokenizer.json`,
  `id2label.json` (106 BIO labels over 53 PII types), and a machine-readable
  `openmed-onnx.json` input/output contract — every op in the standard CPU
  set; the "unsupported ops" warnings in its metadata concern only the
  Android NNAPI/XNNPACK mobile profiles.

## Decision

1. **The one dependency is `readdle/swift-onnxruntime` pinned exact at
   1.20.1.** Exact pin, because the artifact's hashes are pinned against a
   known-good runtime pairing — floating either would break the pin.
2. **The provider lives in a new module, `Sources/MedKitNER/`** (Swift
   language mode 6, strict concurrency; Apache-2.0, MedKit-bound), not in
   SurgeonKit. The deterministic core keeps its Foundation/CryptoKit-only
   property and the app keeps a model-free link surface: the product still
   runs rules-only. Only `surgeon-checks` links MedKitNER, where the model
   is exercised behind the seam. The seam itself (`NERProvider`,
   `NERSpan`, `DeIdKind`) became `public` — that module boundary is what
   `kestrel-medkit` will export on extraction (ADR-002).
3. **The artifact is operator-owned, never vendored.** Model bytes live at
   `~/KimiK3_Nvidia/models/OpenMed-PII-LiteClinical-Small-66M-v1-onnx-android/`
   (outside the repo), fetched by the recipe in OPERATOR-MANUAL §7.
   surgeon-checks pins the SHA-256 of all three files; a present artifact
   with a wrong hash fails the gate, an absent one degrades loudly with an
   explicit SKIP line (CI has no model) — there is no silent fourth state.
4. **The tokenizer is in-repo, not a second dependency.**
   `BertWordPieceTokenizer` reproduces exactly the artifact's
   `tokenizer.json` pipeline (BertNormalizer lowercase+accent-strip,
   BertPreTokenizer, WordPiece, [CLS]/[SEP], 512-windowing) while tracking
   each token's span in the ORIGINAL text — the UTF-8 coordinate system the
   seam demands. A tokenizer.json this implementation does not reproduce
   refuses at load rather than guessing.
5. **OpenMed label → `DeIdKind` mapping fails closed.** 17 entity families
   map onto the rules vocabulary; everything else (blood type, biometrics,
   credentials, …) maps to review candidates — human sign-off, never
   silent scrubbing.
6. **The primary de-identification path is NOT switched** (this mission
   could not and did not): `DeIdentifier.process` gained an
   `augmenting:` parameter that defaults to nil and is byte-for-byte
   today's behavior (proven by the parity checks), and no product call
   site passes a provider. Measured on the full G2 corpus (2026-10-15,
   this machine): rules alone 0.949, shipped engine (rules+roster) 1.000,
   model-augmented 1.000, residual leaks 0. The model cannot BEAT 1.000 on
   a corpus the shipped engine already saturates — the future switch
   decision (inference-plan §4) needs a harder corpus before it can even
   be posed. The model's demonstrated value today is exactly the planned
   gap: unlabeled person names the rules do not own ("Vargas tolerated…"
   → personName 0.64; "Íñigo Ojeda" → 0.89/0.97 with correct multibyte
   offsets).

## Consequences

- The repo's zero-dependency era ends deliberately and narrowly: one
  package, one module, exact-pinned, exercised only by the check gate.
  README's "Foundation/CryptoKit only" claim now scopes to SurgeonKit,
  which remains true.
- `swift-tools-version` moved 5.9 → 6.0 with package-wide language mode
  pinned to `.v5` (the pre-existing code was not written for v6);
  MedKitNER opts into `.v6`. Migrating the rest is its own mission.
- Inference runs CPU-only with 2 intra-op threads — the operator resource
  ceiling applies to models too. Measured: ~62 ms/passage median (G2-size
  passages), budgeted at 1000/3000 ms in the gate.
- Backup/restore of the models directory is now part of the operator
  manual's backup recipe (§7); the artifact is re-fetchable by recipe even
  if lost.

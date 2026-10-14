# Mission journal — NER provider seam (2026-10-13)

Executor: atomic agent · Mode: inline (the plan is the execution graph; gate =
`swift build` + `swift run surgeon-checks`, all green at 103). NO commit, per
the mission contract.

Assistant-workflow: inline
Assistant-duration: ~15m converged, estimated 45m (02:24 → 02:39)
Assistant-verification: swift build passed: zero errors; full-forced-recompile warnings are exactly the 10 documented pre-existing CheckRunner.swift ones (reproduce at HEAD per the G2 mission journal); zero warnings in the three touched files
Assistant-verification: swift run surgeon-checks terminal passed: Executed 103 checks, 0 failures (98 existing untouched and green + the 5 mandated seam checks, all registered in __checkSet, each individually ok)
Assistant-verification: parity exact: nil-provider and rules-self-augmented output byte-for-byte equal to the rules pipeline over the entire in-tree G2 corpus (120 passages, ≥700 findings asserted) plus a fixed 10-passage synthetic set (dense multibyte Spanish, labeled check-digit IDs, all-lowercase runs, repeated tokens)

## What was built

**`Sources/SurgeonKit/NERProvider.swift`** (new, Apache-2.0, MedKit-bound,
Foundation-only) — the plan's API verbatim:
- `NERSpan` (text + kind + UTF-8 byte lowerBound/upperBound + confidence),
- `protocol NERProvider: Sendable` (`name` + `findPII(_:) -> [NERSpan]`),
- `RulesNERProvider` — the deterministic floor wrapped as a provider at
  confidence 1.0 (parity testing + the identity default),
- `DeIdentifier.detect(text:augmenting:)` — nil returns the rules pipeline
  verbatim; otherwise model spans convert to findings ONLY where rules found
  nothing (RULES WIN at every overlap, partial edge-touches included, and
  against rules review candidates too); surviving model spans pre-resolve
  among themselves with the SAME `resolveOverlaps` the rules use; confidence
  < 0.5 routes the span to `.reviewCandidate` (original kept, reported — the
  DNI-typo doctrine applied to models); the finding's `original` is the text
  AT the span, never the model's claim about it.

**`Sources/SurgeonKit/DeIdentifier.swift`** — two words changed: `private`
dropped on `detect(text:)` and `resolveOverlaps` so the seam (its own file)
REUSES them instead of duplicating resolver semantics. Zero behavior change;
`process` and all 98 existing checks untouched.

**`Sources/surgeon-checks/SurgeonChecks.swift`** — `// MARK: - NER provider
seam` with the 5 mandated checks (all registered), a deterministic
`ScriptedNERProvider` defined inside the checks, a shared byte-for-byte
`assertFindingsMatch` (count, order, kind, span, original), and a fixed
10-passage synthetic parity set covering shapes the corpus plants sparsely:
1. nil parity over the ENTIRE in-tree G2 corpus + the fixed 10 — plus the
   identity property that augmenting with `RulesNERProvider` itself changes
   nothing (every proposed span overlaps its own rule finding and loses —
   the floor invariant proven through the merge path, not just the nil
   shortcut);
2. rules win: model proposes the SSN digits as `.date` (0.99) and a second
   span merely touching their edge — both discarded, rules findings intact;
3. confidence 0.3 on an unclaimed token → exactly one `.reviewCandidate`,
   original kept, span verbatim;
4. hostile spans (far out of bounds, negative, inverted, mid-scalar inside a
   multibyte letter, empty, near-`Int.max`) → no crash (completing the check
   is the proof), rules findings byte-identical;
5. confidence 0.9 on sentence-initial "Vargas" (a shape v0 rules do not own)
   → accepted as `.personName` at the exact proposed span.

## Decisions taken (and why)

- **Reuse over duplicate.** The seam calls the real `detect(text:)` and the
  real `resolveOverlaps` rather than re-implementing them; the only
  alternative was copying the resolver and letting the two drift. Cost: the
  two-word visibility change in DeIdentifier.swift.
- **UTF-8 offsets validated at scalar boundaries.** Verified empirically on
  Swift 6.3.2 (`String.UTF8View.Index` is an alias of `String.Index`):
  subscripting with a mid-scalar byte offset does NOT trap — it silently
  returns a SHIFTED substring. Hostile offsets therefore never crash the
  pipeline, but would corrupt spans invisibly; both bounds must pass
  `samePosition(in: unicodeScalars)` or the span is dropped. Non-finite
  confidence and empty/inverted spans drop too.
- **Kind routing happens at span→finding conversion**, before the overlap
  filter — the filter is kind-agnostic (RULES WIN regardless of confidence),
  so routing order cannot change survival, only the discarded span's label.
- **Parity base is the whole corpus.** The mission's rule: use the G2 corpus
  if in-tree (it is — 120 passages), else author 10. Both ran; the fixed set
  earns its keep for multibyte-heavy Spanish the corpus plants sparsely.

## What the ONNX mission must know about this seam

- **Your provider contract:** conform to `NERProvider`, emit UTF-8 BYTE
  offsets that land on scalar boundaries, confidence in 0...1. Anything else
  (out of bounds, inverted, mid-scalar, NaN confidence) is silently dropped —
  your eval must not assume spans survived; assert counts.
- **Your recall only counts where rules found nothing.** Every span touching
  ANY rules finding — including rules review candidates — is discarded. G2
  for the model must therefore measure ADDED recall (merged minus baseline),
  never model-only recall; the rules floor stays primary until the model
  beats it per eval-strategy §4.
- **Low-confidence spans become review candidates, not replacements** — under
  0.5 you are routing to humans. Pick your threshold deliberately; 0.5 is
  wired into the seam, and it is a policy constant, not a law of nature.
- **`process` does not call the seam yet.** Wiring it in (e.g. a
  `process(_:augmenting:)`) is deliberately left to your mission so this
  mission's parity claim stays trivially auditable. When you wire it: merge
  against `detect(text:)` + `detectKnownNames(text:)` COMBINED — today the
  seam sees rules findings only, because `process`'s knownNames additions
  happen later. Wire the seam after both, or the parity contract shifts.
- **The demonstrated recall gap is bare sentence-initial names** (no
  honorific, not on the roster) — the test-5 fixture. That is the first
  thing your model should beat; OpenMed's `pii_superclinical`-class NAME
  coverage maps to exactly this hole.
- The merge is sequential and synchronous; a provider that runs a model
  should do so inside `findPII` and stay off the network (doctrine §1). A
  33M-parameter CPU model fits that budget; the 434M INT8 recall-max option
  is the stretch.

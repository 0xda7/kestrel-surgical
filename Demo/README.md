# Demo kit — five synthetic cases

The same five cases the in-app **Load Demo…** menu serves, as plain text files. Synthetic by construction (the fictional "Dr. Synth" universe: the 555-01xx phone block, a 555-01-style SSN, reserved-style lot numbers). **No real patient or identifier appears in any file.**

| File | What the case demonstrates |
|---|---|
| `augmentation-bilateral.txt` | Implants + lot numbers; CPT suggestion with the bilateral modifier (50) |
| `carpal-tunnel-left.txt` | Required laterality + the tourniquet-time field; LT modifier |
| `septorhinoplasty.txt` | Midline procedure; component-coded CPT **refusal** by design |
| `diep-flap-left.txt` | Microsurgical narrative; laterality-modified code (19364-LT) |
| `skin-lesion-right.txt` | Quick local case; laterality required, coding refused as component-coded |

Each file is byte-identical to its `DemoCases` entry in `Sources/SurgeonKit/DemoCases.swift` — the check gate fails if the folder and the code ever drift apart (`testDemoFolderMatchesTheCoreCases`), and each case is verified to parse to its intended procedure and build a clean note (`testDemoCasesParseAndBuildCleanly`).

To use one: open the app → **Load Demo…** → the matching menu item (or just paste a file's contents into the dictation field — same behavior, the pipeline is deterministic). The walk-through: `docs/DESIGN-PARTNER-DEMO.md`.

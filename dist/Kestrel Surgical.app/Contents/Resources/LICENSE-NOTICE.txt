# Kestrel Surgical — License Notice

© 2026 Northlatch Labs. All rights reserved.

**Kestrel Surgical is commercial, proprietary software.** No license to
use, copy, distribute, or sublicense it is granted by possession of the
application, this repository, or this file. Use is granted only under a
separate written agreement with Northlatch Labs (a pilot/evaluation
agreement today; the full commercial EULA — per-surgeon subscription,
offline license key, 30-day trial — is drafted for legal review before
1.0-rc1, per ADR-002 and the E8.1 ticket). Until the EULA ships,
evaluation and pilot deployments run on the terms of that written
agreement, and this notice marks the bundle so no copy is mistaken for
unlicensed freeware.

Source files carry their license in the header:

| Code | License |
|---|---|
| Product code (`Sources/KestrelSurgicalApp/`, core `Sources/SurgeonKit/` minus the de-identifier) | `LicenseRef-Commercial` — this notice |
| The de-identifier and NER seam (de-ID portions of `Sources/SurgeonKit/`, `Sources/MedKitNER/`) | Apache-2.0 — staged for extraction as the open-source `kestrel-medkit` package |
| Vendored dependency `readdle/swift-onnxruntime` | MIT (consumed only by `MedKitNER`) |

The app currently runs trial-equivalent regardless of a license file —
the entitlement surface is future work (OPERATOR-MANUAL §3).

Contact: opensource@northlatchlabs.com

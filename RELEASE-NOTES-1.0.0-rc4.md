# Kestrel Surgical 1.0.0-rc4 — Release Notes

**2026-10-16 · Northlatch Labs · macOS 13 or later (universal: Apple
Silicon + Intel)**

Release candidate 4: Waves 3, 4, and 5 complete — safety interlocks,
coding workbench, procedure/corpus managers, practice settings, admin
console, sealed data lifecycle, offline licensing with first-use EULA,
the PHI Guardian scrub workspace, complete PHI-exit audit coverage, and
hostile-input hardening (fuzz batteries, 1,000-op soak, supply-chain
scan) with every open red-team finding closed. Verified at assembly
time on the build machine: **446 checks, 0 failures**
(`swift run surgeon-checks`).

## Install

1. Download `Kestrel-Surgical-1.0.0-rc4.dmg` and `SHA256SUMS.txt`.
2. Verify: `shasum -a 256 -c SHA256SUMS.txt`.
3. Mount the DMG and drag **Kestrel Surgical** to Applications.
4. First launch: right-click → Open (or `xattr -cr "/Applications/Kestrel Surgical.app"`)
   — the app ships ad-hoc signed until Developer ID notarization is
   armed; checksum verification is the trust anchor for this channel.
5. On first run you will be asked to accept the EULA; licensing is
   offline — import a two-line license file if you have one, or run in
   trial. Nothing phones home; there is no network path in the product.

## What to verify in 60 seconds

- Dictate or paste a note → generate → the note, codes, and patient
  letter come from the deterministic core (no model needed, ever).
- Open the PHI Guardian → walk the document candidate-by-candidate →
  reject one → the original bytes return and the decision is recorded.
- Settings → License → import a license file → the entitlement line
  says which key anchor vouched.
- Admin console → audit chain: every action above is in the log; export
  is itself audited.

Full changelog: `CHANGELOG.md`. Legal: `LICENSE-NOTICE.md`,
`docs/LEGAL/`.

#!/bin/bash
# Kestrel Surgical — supply-chain security scan (2026-10-16 hardening mission).
#
# Local-only, deterministic, exit-code contract: 0 = clean, 1 = findings
# (each printed as a sentence). Wired into the check gate by
# HardeningChecks (the ReleaseChecks extension): once that suite is
# registered, a release cannot pass its gate with dependency drift,
# a leaked secret, or artifact-checksum drift — the gate IS the release
# check (ADR-003: no network here, ever; the scan reads files only).
#
# Three sections, all mandatory:
#   1. PINS     — Package.resolved vs tools/security-scan-known-good.json
#   2. SECRETS  — credential/private-key patterns over the tracked tree
#   3. CHECKSUMS— the ONNX Runtime NER artifact: the pinned SHA-256 must
#                 agree across all three independent in-repo witnesses
#                 (ModelCatalog, NERArtifact, NERModelChecks) and the
#                 snapshot; when the artifact is present on this machine
#                 its bytes are hashed against the pin too (a missing
#                 artifact is an honest SKIP, never a fetch).
#
# Usage: tools/security-scan.sh [--root <dir>]
#   --root overrides the tree scanned (the gate's self-test points it at
#   a drifted copy to prove the scan refuses, not silently passes).
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$SCRIPT_DIR/.."
if [ "${1:-}" = "--root" ] && [ -n "${2:-}" ]; then
  ROOT="$2"
fi
ROOT="$(cd "$ROOT" && pwd)"

FINDINGS=0
finding() {
  echo "FINDING: $1"
  FINDINGS=$((FINDINGS + 1))
}

echo "== 1/3 Package.resolved pins vs known-good snapshot"
RESOLVED="$ROOT/Package.resolved"
SNAPSHOT="$ROOT/tools/security-scan-known-good.json"
for f in "$RESOLVED" "$SNAPSHOT"; do
  if [ ! -f "$f" ]; then
    finding "supply-chain input '$f' is missing — the scan refuses to run blind."
  fi
done
if python3 - "$RESOLVED" "$SNAPSHOT" <<'PYEOF'
import json, sys
resolved_path, snapshot_path = sys.argv[1], sys.argv[2]
try:
    resolved = json.load(open(resolved_path))
    snapshot = json.load(open(snapshot_path))
except Exception as e:
    print(f"FINDING: a supply-chain input is not readable JSON ({e}).")
    sys.exit(1)
got = {}
for pin in resolved.get("pins", []):
    got[pin.get("identity", "?")] = (pin.get("kind"), pin.get("location"),
                                     pin.get("state", {}).get("revision"),
                                     pin.get("state", {}).get("version"))
want = {}
for pin in snapshot.get("packages", []):
    want[pin.get("identity", "?")] = (pin.get("kind"), pin.get("location"),
                                      pin.get("revision"), pin.get("version"))
bad = False
for ident in sorted(set(got) | set(want)):
    if ident not in want:
        print(f"FINDING: dependency '{ident}' is resolved but absent from the known-good snapshot — an unreviewed dependency joined the build.")
        bad = True
    elif ident not in got:
        print(f"FINDING: dependency '{ident}' is in the known-good snapshot but missing from Package.resolved — a pin was dropped.")
        bad = True
    elif got[ident] != want[ident]:
        print(f"FINDING: dependency '{ident}' drifted: resolved {got[ident]} vs known-good {want[ident]}. Re-pin deliberately, with the reason in the commit, or refuse.")
        bad = True
sys.exit(1 if bad else 0)
PYEOF
then
  echo "pins: every Package.resolved pin matches the known-good snapshot."
else
  FINDINGS=$((FINDINGS + 1))
fi

echo "== 2/3 secrets scan over the tracked tree"
# Patterns that have exactly one honest meaning in this repository: a
# leaked credential. The license keys baked into License.swift are
# PUBLIC Ed25519 halves (documented, deliberate); the patterns below
# match private-key headers and live-credential shapes, not public keys.
SECRETS=(
  '-----BEGIN (RSA |EC |DSA |OPENSSH |PGP |ENCRYPTED )?PRIVATE KEY-----'
  'AKIA[0-9A-Z]{16}'
  'ghp_[A-Za-z0-9]{36}'
  'github_pat_[A-Za-z0-9_]{22,}'
  'sk-[A-Za-z0-9]{32,}'
  'xox[baprs]-[A-Za-z0-9-]{10,}'
  'AIza[0-9A-Za-z_-]{35}'
)
SECRETS_HIT=0
while IFS= read -r -d '' file; do
  for pat in "${SECRETS[@]}"; do
    hits=$(grep -InE -e "$pat" -- "$file" 2>/dev/null || true)
    if [ -n "$hits" ]; then
      finding "possible leaked secret in '$file' matching '$pat': $hits"
      SECRETS_HIT=$((SECRETS_HIT + 1))
    fi
  done
done < <(find "$ROOT/Sources" "$ROOT/tools" -type f \( -name '*.swift' -o -name '*.sh' -o -name '*.json' \) -print0 2>/dev/null)
for extra in "$ROOT/Package.swift" "$ROOT/make-app.sh"; do
  if [ -f "$extra" ]; then
    for pat in "${SECRETS[@]}"; do
      hits=$(grep -InE -e "$pat" -- "$extra" 2>/dev/null || true)
      if [ -n "$hits" ]; then
        finding "possible leaked secret in '$extra' matching '$pat': $hits"
        SECRETS_HIT=$((SECRETS_HIT + 1))
      fi
    done
  fi
done
if [ "$SECRETS_HIT" -eq 0 ]; then
  echo "secrets: no credential or private-key pattern anywhere in the scanned tree."
fi

echo "== 3/3 ONNX Runtime NER artifact checksum verification"
if python3 - "$SNAPSHOT" "$ROOT" <<'PYEOF'
import hashlib, json, os, re, sys
snapshot_path, root = sys.argv[1], sys.argv[2]
try:
    pins = json.load(open(snapshot_path))["nerArtifactSHA256"]
except Exception as e:
    print(f"FINDING: the known-good snapshot's nerArtifactSHA256 is unreadable ({e}).")
    sys.exit(1)
witnesses = {
    "ModelCatalog.swift": "Sources/SurgeonKit/ModelCatalog.swift",
    "NERArtifact.swift": "Sources/MedKitNER/NERArtifact.swift",
    "NERModelChecks.swift": "Sources/surgeon-checks/NERModelChecks.swift",
    "ModelManagerChecks.swift": "Sources/surgeon-checks/ModelManagerChecks.swift",
}
bad = False
for name, rel in witnesses.items():
    path = os.path.join(root, rel)
    if not os.path.isfile(path):
        print(f"FINDING: pin witness '{rel}' is missing — the checksum consensus cannot be proven.")
        bad = True
        continue
    text = open(path, encoding="utf-8", errors="replace").read()
    for fname, sha in sorted(pins.items()):
        if sha not in text:
            print(f"FINDING: witness '{name}' no longer carries the pinned sha256 {sha[:12]}… for {fname} — the artifact checksum consensus is broken.")
            bad = True
if bad:
    sys.exit(1)
print(f"checksums: all {len(pins)} pinned SHA-256 values agree across {len(witnesses)} independent witnesses and the snapshot.")
# Hash the real artifact when it is present (operator machines); absent is SKIP.
model_dir = os.path.expanduser("~/Library/Application Support/Kestrel Surgical/MedKitNER/openmed-pii-liteclinical-small-66m-v1-onnx")
if not os.path.isdir(model_dir):
    print("checksums: SKIP on-disk artifact hashing — not installed on this machine (local-only: the scan never fetches).")
    sys.exit(0)
for fname, sha in sorted(pins.items()):
    path = os.path.join(model_dir, fname)
    if not os.path.isfile(path):
        print(f"FINDING: present-but-incomplete artifact: {path} is missing — an absent artifact is honest, a half-present one is drift.")
        bad = True
        continue
    h = hashlib.sha256(open(path, "rb").read()).hexdigest()
    if h != sha:
        print(f"FINDING: on-disk artifact drift: {path} hashes to {h}, the pin is {sha}. The model must not load (the app probes state first); re-fetch per OPERATOR-MANUAL §7.")
        bad = True
if not bad:
    print(f"checksums: the installed on-disk artifact hashes to its pin for all {len(pins)} files.")
sys.exit(1 if bad else 0)
PYEOF
then
  :
else
  FINDINGS=$((FINDINGS + 1))
fi

echo "== security-scan: $FINDINGS finding(s)"
[ "$FINDINGS" -eq 0 ] || exit 1
echo "supply chain clean: pins pinned, no secrets, checksums consensus holds."
exit 0

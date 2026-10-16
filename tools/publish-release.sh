#!/bin/bash
# Kestrel Surgical — release publisher.
# Builds the universal .app under the operator ceiling, wraps it in a DMG,
# publishes SHA-256 checksums, and cuts a GitHub release from the private repo.
# Notarization is INCLUDED and self-guarding: the moment a "Developer ID
# Application" identity exists in the login keychain, the same script signs,
# submits, and staples — no script change needed. Until then it states plainly
# that the artifact ships ad-hoc with checksum verification.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="$(cat VERSION)"
TAG="v${VERSION}"
APP="dist/Kestrel Surgical.app"
DMG="dist/Kestrel-Surgical-${VERSION}.dmg"
SUMS="dist/SHA256SUMS.txt"

[ "$(git status --porcelain | wc -l | tr -d ' ')" -eq 0 ] || { echo "REFUSING: worktree not clean"; exit 1; }
git rev-parse -q --verify "refs/tags/${TAG}" >/dev/null || { echo "REFUSING: tag ${TAG} does not exist — tag the release first"; exit 1; }

echo "== Building ${VERSION} (operator ceiling: nice, -j2 via make-app.sh)"
./make-app.sh

echo "== Notarization gate"
IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 "Developer ID Application" | sed -E 's/.*"(.*)"/\1/' || true)"
if [ -n "$IDENTITY" ]; then
  echo "Developer ID found (${IDENTITY}): signing, notarizing, stapling."
  codesign --force --deep --options runtime --sign "$IDENTITY" "$APP"
  zip -qry dist/submit.zip "$APP" -x '*.DS_Store*'
  xcrun notarytool submit dist/submit.zip --keychain-profile notary-profile --wait
  xcrun stapler staple "$APP"
  rm dist/submit.zip
else
  echo "No Developer ID identity in keychain — shipping AD-HOC + SHA-256 verification."
  echo "  (Pilot-grade channel: partners verify SHA256SUMS.txt against the release page.)"
fi

echo "== DMG"
rm -f "$DMG"
hdiutil create -volname "Kestrel Surgical" -srcfolder "$APP" -ov -format UDZO "$DMG" >/dev/null

echo "== Checksums"
{ shasum -a 256 "$DMG" | sed "s|dist/||"; } > "$SUMS"
cat "$SUMS"

echo "== Release ${TAG}"
NOTES="RELEASE-NOTES-${VERSION}.md"
[ -f "$NOTES" ] || NOTES="$(ls RELEASE-NOTES-*.md 2>/dev/null | head -1 || true)"
ASSETS=("$DMG" "$SUMS" dist/INSTALL.txt)
if [ -n "$NOTES" ]; then ASSETS+=("$NOTES"); fi
gh release create "$TAG" "${ASSETS[@]}" \
  --title "Kestrel Surgical ${VERSION}" \
  --notes-file "${NOTES:-/dev/stdin}" <<'EOF' 2>/dev/null || \
gh release create "$TAG" "${ASSETS[@]}" --title "Kestrel Surgical ${VERSION}" \
  --notes "Universal (arm64 + x86_64) build. Verify the DMG against SHA256SUMS.txt before installing. See INSTALL.txt for the two-step Gatekeeper override (xattr -cr)."
EOF

echo "== Post-verify (download back and re-checksum)"
DL="$(mktemp -d)"
gh release download "$TAG" -D "$DL" --clobber >/dev/null
(cd "$DL" && shasum -a 256 -c SHA256SUMS.txt)
rm -rf "$DL"
echo "RELEASE ${TAG} PUBLISHED AND VERIFIED."

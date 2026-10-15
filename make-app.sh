#!/bin/zsh
# Packages Kestrel Surgical as a native .app bundle.
#
# A bare SwiftPM executable has no bundle, and the microphone/speech
# permission prompts (NSSpeechRecognitionUsageDescription,
# NSMicrophoneUsageDescription) require one — no bundle, no dictation.
# VERSION at the repo root is the single source of truth for the bundle
# version; ad-hoc codesign (Developer ID acquisition is a separate
# operator track).
set -e
cd "$(dirname "$0")"

VERSION=$(<VERSION)
# Optional pre-release suffix (e.g. 1.0.0-rc1) so release candidates can be
# packaged; the release checks pin that this rule accepts the checked-in VERSION.
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?(-[0-9A-Za-z.-]+)?$ ]]; then
    echo "ERROR: VERSION file contents '$VERSION' are not a valid version" >&2
    exit 1
fi
echo "version: $VERSION"

# Only the app is packaged; surgeon-checks stays a developer gate.
# Universal (arm64 + x86_64): every new practice Mac is Apple Silicon, the
# build machine is Intel — one fat binary serves both natively, no Rosetta
# disclosure needed on either.
# -j2 under nice: the operator resource ceiling (STATUS.md) applies to
# release builds too — the operator's foreground work always wins the CPU.
nice -n 10 swift build -c release --product KestrelSurgicalApp --arch arm64 --arch x86_64 --jobs 2
SWIFT_BIN=".build/apple/Products/Release/KestrelSurgicalApp"
if [ ! -x "$SWIFT_BIN" ]; then
    echo "ERROR: release binary not found at $SWIFT_BIN" >&2
    exit 1
fi
if ! lipo -info "$SWIFT_BIN" | grep -q arm64 || ! lipo -info "$SWIFT_BIN" | grep -q x86_64; then
    echo "ERROR: $SWIFT_BIN is not universal (arm64+x86_64) — refusing to package" >&2
    exit 1
fi

APP="dist/Kestrel Surgical.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$SWIFT_BIN" "$APP/Contents/MacOS/KestrelSurgicalApp"
# The licensing notice ships inside the bundle: a buyer who opens the .app
# finds the commercial terms state next to the binary (LICENSE-NOTICE.md
# at the repo root is the source of truth; make-app.sh keeps them in sync).
cp LICENSE-NOTICE.md "$APP/Contents/Resources/LICENSE-NOTICE.txt"

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>            <string>Kestrel Surgical</string>
    <key>CFBundleDisplayName</key>     <string>Kestrel Surgical</string>
    <key>CFBundleIdentifier</key>      <string>com.northlatch.kestrel-surgical</string>
    <key>CFBundleExecutable</key>      <string>KestrelSurgicalApp</string>
    <key>CFBundlePackageType</key>     <string>APPL</string>
    <key>CFBundleVersion</key>         <string>$VERSION</string>
    <key>CFBundleShortVersionString</key> <string>$VERSION</string>
    <key>LSMinimumSystemVersion</key>  <string>13.0</string>
    <key>LSApplicationCategoryType</key> <string>public.app-category.medical</string>
    <key>NSHighResolutionCapable</key> <true/>
    <key>NSMicrophoneUsageDescription</key>
    <string>Kestrel Surgical uses the microphone only for on-device dictation of operative notes. Audio never leaves this Mac.</string>
    <key>NSSpeechRecognitionUsageDescription</key>
    <string>Speech recognition runs exclusively on this Mac to transcribe your dictation. Nothing is sent to any server.</string>
</dict>
</plist>
EOF

codesign --force --deep -s - "$APP"

BUNDLE="$PWD/$APP"
echo "Bundle: $BUNDLE"


# Distribution posture (no Developer ID account): ad-hoc signing only.
# The quarantine flag is cleared by the user with one xattr command,
# written beside the app so it is never a mystery.
cat > "dist/INSTALL.txt" <<'INSTALL'
Kestrel Surgical — install (no Developer ID, ad-hoc signed)

1. Move "Kestrel Surgical.app" to /Applications (or keep it here).
2. Run once in Terminal:
   xattr -cr "/path/to/Kestrel Surgical.app"
3. Open the app. First launch shows a 3-step setup.

Nothing phones home. All processing is local.

The app is universal (Apple Silicon and Intel Macs, macOS 13 or later —
no Rosetta required). Licensing: this copy is commercial software by
Northlatch Labs — see LICENSE-NOTICE.txt inside the app bundle
(Contents/Resources) for the terms state.
INSTALL
echo "Install step: xattr -cr \"$(pwd)/dist/Kestrel Surgical.app\"  (see dist/INSTALL.txt)"

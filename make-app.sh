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
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]]; then
    echo "ERROR: VERSION file contents '$VERSION' are not a valid version" >&2
    exit 1
fi
echo "version: $VERSION"

# Only the app is packaged; surgeon-checks stays a developer gate.
swift build -c release --product KestrelSurgicalApp
SWIFT_BIN=".build/release/KestrelSurgicalApp"
if [ ! -x "$SWIFT_BIN" ]; then
    echo "ERROR: release binary not found at $SWIFT_BIN" >&2
    exit 1
fi

APP="dist/Kestrel Surgical.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$SWIFT_BIN" "$APP/Contents/MacOS/KestrelSurgicalApp"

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

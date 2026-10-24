#!/bin/bash
# Build / run / install NotchPilot.
#
#   ./build.sh           build only
#   ./build.sh run       build, then launch from the build dir (dev)
#   ./build.sh install   build, then copy to /Applications and launch (recommended for daily use;
#                        login-at-launch via SMAppService needs a stable location)
#
# NOTE: this project lives under ~/Desktop which is iCloud-synced. The iCloud file provider stamps
# com.apple.FinderInfo / fileprovider xattrs onto build products, which makes `codesign` fail with
# "resource fork, Finder information, or similar detritus not allowed". So we always build to a
# derived-data path in /tmp (outside iCloud's reach).
set -e
cd "$(dirname "$0")"

DD=${NOTCHPILOT_DERIVED_DATA:-/tmp/NotchPilot-dd}
APP="$DD/Build/Products/Debug/NotchPilot.app"
REVISION=$(git rev-parse --short=12 HEAD 2>/dev/null || printf 'unrecorded')
if [ -n "$(git status --porcelain 2>/dev/null)" ]; then
    REVISION="$REVISION-dirty"
fi

xattr -cr Sources Resources NotchPilot 2>/dev/null || true

xcodegen generate >/dev/null
BUILD_LOG=$(mktemp /tmp/notchpilot-build.XXXXXX)
set +e
# Xcode's Swift macro server creates its own sandbox. When this script is run from
# an already-sandboxed host (for example Codex), that nested sandbox is rejected
# before SwiftUI's built-in macros can respond. The app is intentionally unsandboxed
# and this flag only affects the local compiler invocation.
SWIFT_BUILD_FLAGS='$(inherited) -disable-sandbox'
xcodebuild -project NotchPilot.xcodeproj -scheme NotchPilot -configuration Debug \
    -derivedDataPath "$DD" OTHER_SWIFT_FLAGS="$SWIFT_BUILD_FLAGS" \
    NOTCHPILOT_SOURCE_REVISION="$REVISION" build 2>&1 | tee "$BUILD_LOG" | \
    grep -iE "error:|BUILD SUCCEEDED|BUILD FAILED"
BUILD_RC=${PIPESTATUS[0]}
set -e
if [ "$BUILD_RC" -ne 0 ]; then
    echo "Build failed. Full log: $BUILD_LOG" >&2
    exit "$BUILD_RC"
fi
rm -f "$BUILD_LOG"

echo "App: $APP"

# Sign with a STABLE self-signed identity so the Accessibility (TCC) grant survives rebuilds.
# Ad-hoc signing changes the cdhash every build → macOS treats it as a new app and re-prompts
# for Accessibility (and the old toggle goes stale). A fixed cert keeps the Designated Requirement
# constant, so the grant sticks. Create the cert once (login keychain, code-signing):
#   openssl req -x509 -newkey rsa:2048 -keyout k.pem -out c.pem -days 3650 -nodes \
#     -subj "/CN=NotchPilot Local" -addext "extendedKeyUsage=critical,codeSigning"
#   openssl pkcs12 -export -legacy -inkey k.pem -in c.pem -out np.p12 -passout pass:np -name "NotchPilot Local"
#   security import np.p12 -k ~/Library/Keychains/login.keychain-db -P np -A -T /usr/bin/codesign
#   # then `codesign -s "NotchPilot Local" <app>` once and click "Always Allow" on the keychain prompt.
SIGN_ID="NotchPilot Local"
if security find-certificate -c "$SIGN_ID" >/dev/null 2>&1; then
    codesign --force --deep --sign "$SIGN_ID" "$APP" 2>/dev/null \
        && echo "Signed with stable identity: $SIGN_ID" \
        || echo "WARN: stable signing failed; left as built (adhoc) — Accessibility grant may reset."
else
    echo "NOTE: no '$SIGN_ID' cert in keychain → adhoc signing; Accessibility grant resets on rebuild."
fi

case "$1" in
  run)
    pkill -x NotchPilot 2>/dev/null || true
    sleep 0.3
    open "$APP"
    echo "Launched (dev)."
    ;;
  install)
    pkill -x NotchPilot 2>/dev/null || true
    sleep 0.3
    rm -rf /Applications/NotchPilot.app
    cp -R "$APP" /Applications/NotchPilot.app
    xattr -cr /Applications/NotchPilot.app 2>/dev/null || true
    open /Applications/NotchPilot.app
    echo "Installed to /Applications and launched."
    ;;
esac

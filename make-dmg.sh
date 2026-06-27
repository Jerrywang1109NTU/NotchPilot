#!/bin/bash
# Package NotchPilot into a drag-to-install .dmg.
#
#   ./make-dmg.sh        -> dist/NotchPilot-<ver>-arm64.dmg
#
# Builds the RELEASE configuration (Release does NOT define DEBUG, so all the
# #if DEBUG breadcrumbs — /tmp/notchpilot_drop.log, the force-open env hooks,
# the /tmp/notchpilot_m2.txt geometry dump — are compiled OUT for distribution).
#
# DISTRIBUTION REALITY (read before sharing the DMG): the app is ad-hoc / self-
# signed (TeamIdentifier not set) and NOT notarized. A copy downloaded from the
# internet is quarantined by Gatekeeper; on Apple Silicon that shows up as
# "NotchPilot is damaged and can't be opened." The reliable user-side fix is:
#     xattr -dr com.apple.quarantine /Applications/NotchPilot.app
# Proper notarization needs an Apple Developer ID ($99/yr) — see README.
#
# Requirements to RUN: Apple Silicon (arm64) + macOS 26+ (deploymentTarget 26.0).
set -e
cd "$(dirname "$0")"

VER="$(grep -E 'MARKETING_VERSION' project.yml | head -1 | sed -E 's/.*"([^"]+)".*/\1/')"
[ -n "$VER" ] || VER="0.1"
ARCH="arm64"
DD="/tmp/NotchPilot-dd-rel"
APP="$DD/Build/Products/Release/NotchPilot.app"
STAGE="/tmp/NotchPilot-dmg-stage"
OUT_DIR="dist"
DMG="$OUT_DIR/NotchPilot-$VER-$ARCH.dmg"
VOL="NotchPilot $VER"
SIGN_ID="NotchPilot Local"

echo "==> [1/5] Clean iCloud xattr detritus"
xattr -cr Sources Resources NotchPilot 2>/dev/null || true

echo "==> [2/5] xcodegen + RELEASE build"
xcodegen generate >/dev/null
xcodebuild -project NotchPilot.xcodeproj -scheme NotchPilot -configuration Release \
    -derivedDataPath "$DD" build 2>&1 | grep -iE "error:|BUILD SUCCEEDED|BUILD FAILED" || true
[ -d "$APP" ] || { echo "ERROR: no app produced at $APP"; exit 1; }

echo "==> [3/5] Sign + verify"
if security find-certificate -c "$SIGN_ID" >/dev/null 2>&1; then
    codesign --force --deep --sign "$SIGN_ID" "$APP" 2>/dev/null \
        && echo "    signed: $SIGN_ID" || echo "    WARN: stable sign failed (left as built)"
else
    echo "    no '$SIGN_ID' cert -> ad-hoc"
fi
codesign --verify --deep --strict "$APP" 2>&1 && echo "    codesign --verify OK" || echo "    codesign --verify FAILED"
echo "    arch: $(lipo -info "$APP/Contents/MacOS/NotchPilot" 2>/dev/null | sed 's/.*: //')"

echo "==> [4/5] Stage (app + /Applications symlink)"
rm -rf "$STAGE"; mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/NotchPilot.app"
xattr -cr "$STAGE/NotchPilot.app" 2>/dev/null || true
ln -s /Applications "$STAGE/Applications"

echo "==> [5/5] hdiutil create (compressed UDZO)"
mkdir -p "$OUT_DIR"; rm -f "$DMG"
hdiutil create -volname "$VOL" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
rm -rf "$STAGE"

echo ""
echo "==> Done: $DMG"
ls -lh "$DMG"

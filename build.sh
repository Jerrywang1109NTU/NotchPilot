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

DD=/tmp/NotchPilot-dd
APP="$DD/Build/Products/Debug/NotchPilot.app"

xattr -cr Sources Resources NotchPilot 2>/dev/null || true

xcodegen generate >/dev/null
xcodebuild -project NotchPilot.xcodeproj -scheme NotchPilot -configuration Debug \
    -derivedDataPath "$DD" build 2>&1 | \
    grep -iE "error:|BUILD SUCCEEDED|BUILD FAILED" || true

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

#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
TMP=$(mktemp -d /tmp/notchpilot-regression.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

xcrun swiftc -swift-version 5 -parse-as-library Tests/FakeGenerator.swift -o "$TMP/fake-generator"
xcrun swiftc -swift-version 5 -parse-as-library -disable-sandbox \
    Sources/NotchPilot/Data/Automation.swift \
    Sources/NotchPilot/Data/Config/AppConfig.swift \
    Sources/NotchPilot/Views/Components/NotchShape.swift \
    Sources/NotchPilot/Util/AutomationCenter.swift \
    Sources/NotchPilot/Localization/Localization.swift \
    Sources/NotchPilot/Localization/LocalizedStrings.swift \
    Tests/TestSupport.swift Tests/AutomationRegressionTests.swift \
    -o "$TMP/regression-tests"
"$TMP/regression-tests" "$TMP/fake-generator"

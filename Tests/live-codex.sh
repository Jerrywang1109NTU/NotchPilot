#!/bin/bash
# Opt-in network test using your Codex login/quota. Never executes the generated script.
set -euo pipefail
cd "$(dirname "$0")/.."
TMP=$(mktemp -d /tmp/notchpilot-live-codex.XXXXXX)
trap 'rm -rf "$TMP"' EXIT
mkdir -p .build/verification
xcrun swiftc -swift-version 5 -parse-as-library -disable-sandbox \
    Sources/NotchPilot/Data/Automation.swift \
    Sources/NotchPilot/Util/AutomationCenter.swift \
    Sources/NotchPilot/Util/ClaudeCLI.swift Sources/NotchPilot/Util/CodexCLI.swift \
    Sources/NotchPilot/Localization/Localization.swift \
    Sources/NotchPilot/Localization/LocalizedStrings.swift \
    Tests/LiveCodexSmoke.swift -o "$TMP/live-codex-smoke"
"$TMP/live-codex-smoke" "$PWD/.build/verification/live-codex-result.json"

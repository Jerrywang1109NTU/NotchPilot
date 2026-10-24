# NotchPilot Source Recovery - 2026-10-24

## Working Copy and Installed App

- Persistent source checkout: `~/Developer/NotchPilot`.
- Recovery baseline: upstream `main`, `a0a100b7a587ec06a535c175060e50ba0fce3783`.
- The running `/Applications/NotchPilot.app` is separate from this checkout. It was not stopped,
  replaced, re-signed, or restarted during recovery. Its `0.1 (1)` label alone does not identify a commit.
- The installed bundle, exported preferences, and Application Support directory were backed up to
  `~/NotchPilot-Backups/2026-10-24-before-source-sync/`, outside this public repository.
- Backup validation checked all 16 regular-file/symlink entries, including SHA-256 for every regular
  file and the exact symlink destinations. The backup's code signature also verified successfully.

## Recovery Evidence and UI Scope

The old original checkout and the temporary development checkout were no longer present.
The recovery therefore uses upstream Git history plus retained source-readback and edit records,
not decompilation or a claim that the old working directory was recovered intact.

All 38 complete Swift files read in the original review matched the upstream baseline byte for byte.
The nine successful patches that added/fixed Codex generation before the installed app's July build
were recovered and reapplied. The installed binary also contains `generatorPicker`,
`selectGenerator`, and `CodexCLI`, confirming that Codex support belongs in the recovered feature set.

The Automation view was restored from those original patches: header switch, small provider dots,
font sizes, spacing, borders, Claude orange/Codex purple, and provider-colored chat controls.
It was not redesigned. No other view or window source changed relative to the verified baseline.
Usage rings/reset times, media playback, file shelf, sessions, settings, and notch geometry retain
their existing implementations. No new providers or account-login UI were added.

This is a source-level recovery, not a byte-identical reproduction of an app built with an older
Xcode. No fresh interactive/full-screen UI pass was performed, to avoid disturbing the running app.

## Restored Behavior and Internal Fixes

- Claude/Codex creation switch, remembered selection, installed-provider fallback, and disabled
  unavailable choices. Existing draft refinement, save-as-button, and transcript cleanup remain.
- Codex structured draft generation, 180-second timeout, per-run output files, cleanup, and warnings
  kept out of the chat. Structured failure events now provide meaningful errors.
- Standalone CLI locations plus the current nested ChatGPT/Codex app-bundle executable paths.
- Request IDs prevent cancelled generations from changing a newer chat, including late Claude deltas.
- Nonzero exits and Claude `is_error` results cannot become usable drafts. Claude's final JSON event
  is parsed even without a trailing newline. Prompt writes no longer block the main UI thread.
- Build failures propagate their real exit status. The compiler macro sandbox workaround is retained.
- Script-built apps embed `NotchPilotSourceRevision` in Info.plist so later source/app comparisons
  can distinguish commits and dirty builds without changing the UI.

## Verification

- `git diff --check`: passed.
- `bash Tests/run.sh`: 39 checks passed using fake CLI subprocesses, a private defaults suite,
  and temporary scratch data. No real account login or installed-app preferences are touched.
- `./build.sh`: full macOS Debug build passed with Xcode 27.1. The unrelated iOS simulator
  version warning did not prevent the macOS build. No `run` or `install` mode was invoked.
- `bash Tests/live-codex.sh`: passed with the locally installed Codex CLI
  `0.163.0-alpha.11.1`. The actual production AutomationCenter generated a harmless `zsh` draft,
  and its saved-button JSON round-trip succeeded. The generated script was not executed.
- Local live-test output: `.build/verification/live-codex-result.json` (ignored by Git).
- Claude behavior was exercised with fake CLI events, not a billed live Claude request.

## Safe Continuation

Use this persistent checkout for future changes. Keep backups, credentials, preferences, shelf
contents, and generated outputs out of Git. `./build.sh` only builds; `./build.sh run` and
`./build.sh install` explicitly stop the current app, so do not use either during a non-disruptive
review. Installing the recovered build is a separate user decision.

For future version checks, compare `git rev-parse --short=12 HEAD` with the built bundle's
`NotchPilotSourceRevision`. A `-dirty` suffix denotes uncommitted changes; direct Xcode builds
without a supplied revision are marked `unrecorded`.

The script danger check is intentionally still a heuristic. Review generated scripts before saving;
read-only generation does not sandbox the later execution of a saved automation.

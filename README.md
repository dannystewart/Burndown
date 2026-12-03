# Burndown

A macOS menu bar app that tracks how much of your Claude, Codex, Cursor, OpenCode Go, and Ollama Cloud subscription quota you have left.

Every provider exposes your current usage but no history, so Burndown polls every few minutes, records what it sees, and draws the burndown chart none of them give you: how fast you're going through a window, and whether you're on pace to run out before it resets.

This is a personal project, not supported but shared (unlicensed) in case it's useful. Requires macOS 27, Xcode 27, and Swift 6.

## What It Shows

- **Menu bar:** used or remaining percentage for the window expanded in the popover, for one provider or a row each for two. A two-part format stacks its percentage and reset time under a single icon when only one provider is shown. Configurable to show time remaining, reset time, or a combination, with color that either stays on, appears only when a window gets low, or stays off entirely.
- **Popover:** every provider's windows — five-hour, weekly, and monthly, depending on which a provider reports. Click a window to expand its full card while the others collapse, with an animated transition. The expanded window also drives that provider's menu bar percentage, countdown, and warning color. Each provider's selection is remembered between launches, including when hidden and shown again.

Expanded cards show a chart of the selected window built from recorded history, or a recording-history note until enough samples exist.

Claude polls every five minutes in the background and can still refresh when you open the popover. If a provider throttles Burndown, the popover keeps showing its last reading and how old it is while requests are paused.

In **Preferred Providers**, pin a provider or choose **Last Used** to follow recent usage or **Fastest Burn** to follow the provider whose selected window has the shortest projected time to empty. Automatic choices skip pinned providers and providers already shown, so choosing the same automatic option for both rows shows the top two distinct providers. Hidden providers aren't offered in these menus, but hiding a pinned provider doesn't clear the saved preference.

Warning colors reflect forecast risk: below 90% used, orange appears only when the observed pace predicts exhaustion before reset. At 90% used and above, orange stays on, turning red only when exhaustion is forecast. Exhausted windows stay red in the popover, but their menu bar row becomes subdued and shows “Resets in …” instead of a percentage. Menu bar color preferences still apply.

Drag provider sections in the popover to arrange them. The manual order is saved between launches, retains hidden providers' positions, and never changes when usage updates or a different timeframe is expanded.

## Startup

Enable **Launch at Login** at the top of **Settings → General** to open Burndown in the menu bar when you log in. This is optional and separate from the background recorder, which continues collecting history even when the menu bar app is closed. If macOS requires approval, Settings provides a shortcut to Login Items in System Settings.

## Credentials and Privacy

Burndown reads the credentials the provider apps and CLIs already store on your machine:

- **Claude:** the `Claude Code-credentials` entry in your login Keychain, read through macOS's
  Apple-signed `security` tool so Claude's token rotations do not cause recurring permission prompts
- **Codex:** `~/.codex/auth.json`
- **Cursor:** the `cursorAuth/accessToken` row of Cursor's own state database, at
  `~/Library/Application Support/Cursor/User/globalStorage/state.vscdb`, read with `sqlite3`. Cursor
  ships no CLI, so this is where its session lives; the same read picks up the plan name
- **OpenCode Go:** the `opencode-go` key in `~/.local/share/opencode/auth.json`
- **Ollama Cloud:** an API key created at [ollama.com/settings/keys](https://ollama.com/settings/keys) and pasted into Burndown's Providers settings. Burndown reads the official [`/api/balance`](https://docs.ollama.com/api/balance) endpoint for monthly included credits and the exact billing period, or session and weekly limits on legacy plans. Monthly usage is the fraction of the included allowance consumed; separately purchased credits are excluded because they do not reset with the subscription. This is the one credential Burndown stores itself — in its own defaults plist, not in or next to any provider's store — and it is sent only to ollama.com. If you previously supplied a session cookie, replace it with an API key; saving the key removes the old cookie.

A provider you haven't signed into is left out of the popover entirely rather than shown as an error, with a line in the footer noting its absence, so the window only lists what you actually use.

Burndown never writes, refreshes, or rotates credentials in a provider's store. If your Claude or Codex sign-in expires, click the command in the popover to run the installed CLI in the background. The CLI opens your browser and saves its own credentials when you finish signing in; Burndown then updates usage. If Burndown can't find the CLI, you can still run the displayed command in Terminal.

The access tokens go to the providers' own usage endpoints and nowhere else. There is no server, no telemetry, no analytics. What's stored locally, in `~/Library/Application Support/Burndown/`, is quota percentages and timestamps. The one credential Burndown persists itself is the Ollama API key, which lives in its own defaults plist under `~/Library/Preferences/`; nothing else stores credentials:

- `usage-state.json` — the last reading from each provider, so a cold start has something to show, together with the usage history behind the charts, kept for 8 days

Versions before the recorder became a separate process split this across `snapshots.json` and `samples.json`. Both are still read once and migrated if they're present.

The app is not sandboxed, because reading `~/.codex/auth.json`, another app's Keychain item, and Cursor's state database is exactly what the sandbox exists to prevent. If that trade isn't one you want to make, the code is here to read — `Burndown/Credentials/` is about 350 lines and is the whole of the credential handling.

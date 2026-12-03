# Burndown Agent Guide

## Project Overview

Burndown is a macOS menu bar app that tracks Claude, Codex, Cursor, and OpenCode Go subscription quota windows. It is a Swift 6 and SwiftUI project requiring macOS 27 and Xcode 27.

The providers expose only their current quota state. Burndown creates its own history by polling, persisting samples, and using those observations for charts and forecasts.

## Repository Map

- `Burndown/App/`: app entry point and shared preferences.
- `Burndown/Credentials/`: read-only access to credentials already stored by Claude Code, Codex, Cursor (its `state.vscdb`), and OpenCode.
- `Burndown/Model/`: provider, snapshot, quota-window, and error value types.
- `Burndown/Services/`: provider clients, polling, caching, and sample persistence.
- `Burndown/Analytics/`: burn-rate and exhaustion forecasting.
- `Burndown/Views/`: menu bar, popover, charts, cards, settings, and formatting.
- `BurndownTests/`: focused behavioral and regression tests.
- `README.md`: user-facing product, privacy, and credential documentation.

## Architecture and Invariants

- `UsageRecorder` owns provider polling and persistence inside the launchd-managed agent process. `UsageMonitor` only mirrors that state into the menu bar app over XPC; it never polls or writes, so closing the UI has no effect on history collection. Provider clients and model value types remain nonisolated and sendable where possible.
- `LoginItem` manages the optional main-app login item through `SMAppService.mainApp`, using system registration as the source of truth. Background recorder registration must leave that selection unchanged.
- Provider clients are dispatched through `UsageProviderRegistry`, not a switch. Adding a provider is a `Provider` case plus a registry entry; leave the poll loop alone.
- Provider APIs report snapshots, not history. Do not imply that historical data can be recovered when Burndown was not running.
- `SampleStore` records changed readings and periodic keyframes, retains eight days, and separates periods by reset time. Reset timestamps may jitter; comparisons intentionally tolerate 120 seconds.
- Quota window kind comes from actual duration. Do not assume Codex's primary and secondary response positions correspond to five-hour and weekly windows.
- Forecasts use consumption observed after the first real reading in a period. The first request may create a rolling window and consume quota simultaneously, so extrapolating that opening charge from the window start produces false exhaustion warnings. Synthetic zero reset anchors are chart history, not evidence of an observed burn rate. Early weekly observations are adjusted from an eight-hour active day toward the measured wall-clock rate as their span approaches 24 hours. High sub-day rates are also regularized toward an even seven-day pace until enough evidence accumulates, so a short coding burst is not treated as a workload that repeats all week.
- Credentials are read from the stores used by the provider CLIs, except for the user-supplied Ollama API key stored in Burndown's provider defaults suite. Never write to a provider's credential store, refresh or rotate credentials, or log access tokens. On a user click, the menu bar app can launch Claude or Codex's own browser sign-in command with its output discarded; the CLI owns the sign-in and credential writes. After the CLI succeeds, the app requests a refresh from the recorder. Usage history stores quota percentages and timestamps only.
- Ollama uses the official `/api/balance` endpoint. New plans report remaining included dollars, their allowance, and the exact monthly period; legacy plans report remaining session and weekly percentages. Convert remaining values to consumed percentages and keep purchased credits out of the monthly window because they have no shared allowance or reset. The API does not report a plan name.
- Claude polls every five minutes in the background; opening the popover uses the same one-minute freshness check as the other providers. All refresh paths honor a provider's `Retry-After` on HTTP 429, with a five-minute fallback. Keep the latest saved snapshot visible with its age during throttling, even beyond the usual transient-error grace period. Credential failures are surfaced immediately.
- Keep user-facing behavior consistent between the popover, warning color, and menu-bar limit selection by routing all pace decisions through `BurnAnalysis`.
- `Preferences` saves each provider's selected window by its stable `QuotaWindow.id`, independently of provider visibility. `UsageMonitor.featuredWindow(for:)` resolves that selection for both the expanded popover card and menu bar, falling back to the shortest visible window without erasing a temporarily unavailable selection.
- Menu bar rows reserve pinned providers before resolving automatic choices in row order. Automatic choices only use providers with a featured window and never repeat a provider. Fastest Burn ranks the window that the menu bar would actually show, using `BurnAnalysis.soonest`.
- Popover provider order is manual, persisted by `Preferences.providerOrder`, including hidden and unsigned-in providers. Apply drag moves to that full order rather than replacing it with the visible subset; usage and timeframe changes must never reorder provider sections.

## Implementation Style

- Keep provider-specific response decoding inside its usage client and normalize into shared model types before data reaches the monitor or UI.
- Explain non-obvious provider behavior, persistence rules, and forecasting assumptions with concise comments. Do not comment straightforward code.
- Update `README.md` when user-facing setup, privacy, credential, storage, or platform requirements change. Update this file when architecture, verification, or agent workflow changes.

The forecast regression tests exist to prevent an opening request from being mistaken for sustained consumption while ensuring later observed consumption can still produce an exhaustion warning. Keep those behavioral contracts; do not pin the tests to a particular rate formula or UI presentation.

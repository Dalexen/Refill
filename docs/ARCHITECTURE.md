# How Refill works

Refill is a Swift package with two targets and no dependencies.

- **RefillCore** finds Claude Code, runs it and decodes the reply. It has no UI, so tests cover it directly.
- **Refill** is the menu bar app: AppKit for the menu bar item and window, SwiftUI for what's inside.

## A refresh, step by step

1. `UsageStore.refresh()` starts on launch, on a timer, on wake, or when the panel opens with old numbers.
2. `ClaudeLocator` finds the `claude` command: the path you chose, then the usual install folders,
   then the copy inside the Claude desktop app, then your login shell.
3. `ClaudeClient` checks the version. Versions before 2.1.273 don't return a structured report, so they're refused.
4. It runs Claude Code in print mode with `stream-json` input and output, and sends one message: `/usage`.
   The flags turn off settings, hooks, MCP servers, tools and session saving.
5. `UsageReportParser` looks through the output lines for an `assistant` message with a `usage_report`
   and turns its `rate_limits` into a `UsageSnapshot`.
6. If there's no report, `claude auth status` tells whether you're signed out or using an API key.
   Each `ClaudeError` case has its own message in the panel.
7. `UsageStore` publishes the result, and schedules the next refresh for the chosen interval
   or 5 seconds after the next reset, whichever comes first.

A failed refresh keeps the last numbers on screen and says they're old. Being signed out clears them.

## Files

| File | Job |
| --- | --- |
| `RefillCore/UsageModels.swift` | `UsageLimit`, `UsageCredits`, `UsageSnapshot` |
| `RefillCore/UsageReportParser.swift` | JSON lines to `UsageSnapshot` |
| `RefillCore/ClaudeLocator.swift` | Finding the `claude` command |
| `RefillCore/ClaudeClient.swift` | Fetching usage and signing in |
| `RefillCore/ProcessRunner.swift` | Async process launching with timeout and cancellation |
| `RefillCore/ResetText.swift` | "2h 14m" and "Tue 3:00 PM" |
| `Refill/main.swift`, `AppDelegate.swift` | Startup |
| `Refill/AppSettings.swift` | Preferences and the login item |
| `Refill/UsageStore.swift` | Current state and refresh timing |
| `Refill/StatusItemController.swift` | The menu bar item |
| `Refill/MenuBarImage.swift` | Drawing the bar |
| `Refill/PanelController.swift` | Placing, showing and dismissing the panel |
| `Refill/PanelView.swift` | Everything inside the panel |
| `Refill/GlassSurface.swift` | Liquid Glass and its fallback |

## Decisions worth knowing

**No tokens.** Reading Claude Code's token from the Keychain and calling the usage endpoint directly would be
faster, but Anthropic doesn't let third-party apps handle those credentials. Running the unmodified
command keeps sign-in entirely on Anthropic's side.

**Environment.** Refill removes `ANTHROPIC_*` and `CLAUDE_CODE_*` variables before running Claude Code.
Otherwise an API key in the environment would take the place of your plan, and there would be no limits to show.

**Liquid Glass in one place.** `GlassSurface` is the only code that checks for macOS 26. The limits and the
controls sit on two separate pieces of glass in one `GlassEffectContainer`, because glass
shouldn't be stacked on glass.

**A panel, not a popover.** `NSPopover` draws its own background behind the content, which would show through the glass.

**The SDK version stamp.** Swift Package Manager records the deployment target (13.0) as the SDK version.
macOS uses that value to decide which behaviors an app gets, so `scripts/build.sh` writes the real one with `vtool`.

**`ObservableObject`.** `@Observable` needs macOS 14.

## Testing

`swift test` runs the real client against small shell scripts that stand in for Claude Code, so tests need
no account or network. Use `--demo`, `--demo --classic` and `--open` to check the look by eye.

## Releasing

1. Update `VERSION` and run `scripts/build.sh`.
2. Create a GitHub release tagged `v<version>` with both files from `dist/`. Keep the file names:
   the website links to the latest release by name.

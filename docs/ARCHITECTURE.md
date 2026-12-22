# How Refill works

Refill is a Swift package with two targets and no dependencies.

- **RefillCore** finds each service's command line tool, runs it and decodes the reply. It has no UI, so tests cover it directly.
- **Refill** is the menu bar app: AppKit for the menu bar item and window, SwiftUI for what's inside.

## A refresh, step by step

1. `UsageStore.refresh()` starts on launch, on a timer, on wake, or when the panel opens with old numbers.
   It asks each `ServiceStore` that's turned on, and they run independently.
2. `CommandLocator` finds the tool: the path you chose, then the usual install folders, then (for Claude) the copy
   inside the Claude desktop app, then your login shell.
3. `ProviderCommand` checks the version and refuses tools too old to give a structured report.
4. The provider runs its usage command:
   - `ClaudeClient` runs Claude Code in print mode with `stream-json` input and output and sends one message, `/usage`.
     The flags turn off settings, hooks, MCP servers, tools and session saving.
   - `AntigravityClient` runs `agy usage --json`.
5. `ClaudeReportParser` or `AntigravityReportParser` turns the reply into the same `UsageLimit` values, so nothing
   after this point cares which service they came from.
6. If there's no report, the provider asks the tool whether you're signed in. Each `ProviderError` case has its own
   message in the panel.
7. `UsageStore` schedules the next refresh for the chosen interval or 5 seconds after the next reset, whichever
   comes first.

A failed refresh keeps the last numbers on screen and says they're old. Being signed out clears them.

## Files

| File | Job |
| --- | --- |
| `RefillCore/UsageModels.swift` | `UsageLimit`, `UsageCredits`, `UsageSnapshot` |
| `RefillCore/UsageProvider.swift` | The `UsageProvider` protocol, its errors, and running a tool |
| `RefillCore/ClaudeClient.swift`, `ClaudeReportParser.swift` | Claude |
| `RefillCore/AntigravityClient.swift`, `AntigravityReportParser.swift` | Antigravity |
| `RefillCore/CommandLocator.swift` | Finding `claude` and `agy` |
| `RefillCore/ProcessRunner.swift` | Async process launching with timeout and cancellation |
| `RefillCore/ResetText.swift` | "2h 14m" and "Tue 3:00 PM" |
| `Refill/main.swift`, `AppDelegate.swift` | Startup |
| `Refill/Service.swift` | Names, links and defaults for each service |
| `Refill/AppSettings.swift` | Preferences and the login item |
| `Refill/ServiceStore.swift` | One service's numbers, errors and sign-in |
| `Refill/UsageStore.swift` | All services, refresh timing, and what the menu bar shows |
| `Refill/StatusItemController.swift` | The menu bar item |
| `Refill/MenuBarImage.swift` | Drawing the bar or ring |
| `Refill/PanelController.swift` | Placing, showing and dismissing the panel |
| `Refill/PanelView.swift` | Everything inside the panel |
| `Refill/GlassSurface.swift` | Liquid Glass and its fallback |
| `Refill/DemoData.swift` | Sample numbers for `--demo` |

## Adding a service

1. Write a type that conforms to `UsageProvider`, with a parser that produces `UsageLimit` values.
2. Add a case to `Service` and fill in what the compiler asks for, then check the two-way choices beside it.
3. Add a case to `MenuBarSource` and `DemoData`.

Only add services whose terms allow it, through an official tool or API.

## Decisions worth knowing

**No tokens.** Reading the tools' saved tokens and calling the usage endpoints directly would be faster, but
Anthropic's and Google's terms both forbid it, and people have reported losing Antigravity access over tools that do.
Running the unmodified tool keeps sign-in entirely on the vendor's side, which Google's FAQ explicitly permits.

**Output goes to a file, not a pipe.** A tool can leave a helper running in the background. The helper would keep a
pipe open, and reading it would never finish.

**Colors.** Claude's report includes a severity for each limit. Antigravity's doesn't, so Refill uses orange from 80%
and red from 95%.

**Environment.** Refill removes `ANTHROPIC_*` and `CLAUDE_CODE_*` variables before running Claude Code.
Otherwise an API key in the environment would take the place of your plan, and there would be no limits to show.

**Liquid Glass in one place.** `GlassSurface` is the only code that checks for macOS 26. Each service and
the controls sit on separate pieces of glass in one `GlassEffectContainer`, because glass
shouldn't be stacked on glass.

**A panel, not a popover.** `NSPopover` draws its own background behind the content, which would show through the glass.

**The SDK version stamp.** Swift Package Manager records the deployment target (13.0) as the SDK version.
macOS uses that value to decide which behaviors an app gets, so `scripts/build.sh` writes the real one with `vtool`.

**`ObservableObject`.** `@Observable` needs macOS 14.

## Testing

`swift test` runs the real client against small shell scripts that stand in for `claude` and `agy`, so tests need
no account or network. Use `--demo`, `--demo --classic` and `--open` to check the look by eye.

## Releasing

1. Update `VERSION` and run `scripts/build.sh`.
2. Create a GitHub release tagged `v<version>` with both files from `dist/`. Keep the file names:
   the website links to the latest release by name.

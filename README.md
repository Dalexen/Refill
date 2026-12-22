# Refill

A macOS menu bar app that shows how much of your Claude and Google Antigravity limits you've used,
and when they reset.

**[refill.noahwilliams.cc](https://refill.noahwilliams.cc)**

![Refill's panel showing session and weekly usage](site/img/hero.jpg)

- A bar or ring in the menu bar, with the percentage and reset time if you want them
- Claude, Antigravity, whichever is fuller, or both side by side
- A panel with every limit, its countdown, and Claude usage credits
- Liquid Glass on macOS 26 and later, the classic blurred material on macOS 13 to 15
- Separate native builds for Apple silicon and Intel
- No analytics, no server, no dependencies

Refill is an independent project. It isn't made, endorsed or supported by Anthropic or Google.

## Install

You need macOS 13 or later, and the official tool for each service you want to follow:

| Service | Needs |
| --- | --- |
| Claude | A plan with usage limits and [Claude Code](https://code.claude.com/docs/en/setup) 2.1.273 or later. The copy inside the Claude desktop app works too. |
| Antigravity | The [Antigravity CLI](https://antigravity.google/docs/cli/getting-started/) (`agy`) 1.5.22 or later. The desktop app alone doesn't include it. |

1. Download the build for your Mac:
   [Apple silicon](https://github.com/Dalexen/Refill/releases/latest/download/Refill-Apple-silicon.dmg) or
   [Intel](https://github.com/Dalexen/Refill/releases/latest/download/Refill-Intel.dmg).
2. Open the disk image and drag Refill to Applications.
3. Open Refill. The builds aren't notarized by Apple, so macOS blocks the first launch. Go to
   **System Settings > Privacy & Security**, scroll down, and click **Open Anyway**.
4. Click the bar in the menu bar and sign in where it asks you to. If you already use the tool, you're
   probably signed in.

## How it connects

Refill runs the vendor's own, unmodified command line tool and reads what it prints. The tool signs in, holds
the credentials and makes the network request. Refill never reads your passwords, cookies, Keychain or tokens.

| | Claude | Antigravity |
| --- | --- | --- |
| Usage | `/usage` in Claude Code | `agy usage --json` |
| Sign-in | `claude auth login` | `agy login` |
| Format | [`usage_report`](https://code.claude.com/docs/en/agent-sdk/typescript#sdkusagereport), marked experimental | Not documented by Google |
| Terms | [Anthropic](https://code.claude.com/docs/en/legal-and-compliance) | [Google](https://antigravity.google/docs/faq/) |

Neither command calls a model, so checking doesn't use up your limits. Both companies forbid third-party apps from
using their login tokens directly, which is why Refill doesn't, even though it would be faster.

Either format could change, and Refill may then need an update.

## Settings

Click the gear in the panel.

| Setting | What it does |
| --- | --- |
| Shape | Bar or ring, in the menu bar and the panel |
| Show Percentage in Menu Bar | Turns the number on or off |
| Show Reset Time in Menu Bar | Adds the countdown |
| Menu Bar Shows | Whichever service is fuller, Claude, Antigravity, or both side by side |
| Follow | The most pressing limit, the current session, or this week |
| Refresh | Every 2, 5, 15 or 30 minutes. It also refreshes on wake and just after a reset |
| Claude, Antigravity | Turns each service on or off |
| Tool Locations | For installs Refill can't find by itself |
| Open at Login | On or off |

The gauge turns orange, then red, as a limit runs low. To sign out, run `claude auth logout` in Terminal, or
`/logout` inside `agy`. That signs out the tool as well.

## Build it yourself

You need Xcode 26 or later, for the Liquid Glass APIs. The result still runs on macOS 13.

```bash
git clone https://github.com/Dalexen/Refill.git
cd Refill
scripts/build.sh          # both architectures, or: scripts/build.sh arm64
swift test
```

Apps land in `build/<arch>/Refill.app` and disk images in `dist/`. Builds are ad-hoc signed unless you
set `SIGN_IDENTITY` to a Developer ID certificate.

Launch flags for development:

| Flag | Effect |
| --- | --- |
| `--demo` | Shows sample numbers without running any tool |
| `--classic` | Uses the macOS 13 to 15 look on a newer Mac |
| `--open` | Opens the panel at launch |

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains how the code fits together.

## Website

The site is plain HTML and CSS in [`site/`](site). Cloudflare Pages publishes it on every push to `main`.

## License

[MIT](LICENSE)

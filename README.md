# Refill

A macOS menu bar app that shows how much of your Claude limits you've used and when they reset.

**[refill.noahwilliams.cc](https://refill.noahwilliams.cc)**

![Refill's panel showing session and weekly usage](site/img/hero.jpg)

- A bar in the menu bar, with the percentage and reset time if you want them
- A panel with every limit on your plan, its countdown, and usage credits
- Liquid Glass on macOS 26 and later, the classic blurred material on macOS 13 to 15
- Separate native builds for Apple silicon and Intel
- No analytics, no server, no dependencies

Refill is an independent project. It isn't made, endorsed or supported by Anthropic.

## Install

You need macOS 13 or later, a Claude plan with usage limits, and
[Claude Code](https://code.claude.com/docs/en/setup) 2.1.273 or later.
The copy that comes with the Claude desktop app works too.

1. Download the build for your Mac:
   [Apple silicon](https://github.com/Dalexen/Refill/releases/latest/download/Refill-Apple-silicon.dmg) or
   [Intel](https://github.com/Dalexen/Refill/releases/latest/download/Refill-Intel.dmg).
2. Open the disk image and drag Refill to Applications.
3. Open Refill. The builds aren't notarized by Apple, so macOS blocks the first launch. Go to
   **System Settings > Privacy & Security**, scroll down, and click **Open Anyway**.
4. Click the bar in the menu bar and choose **Sign in with Claude Code**, unless you're already signed in.

## How it connects to Claude

Refill runs your own copy of Claude Code and asks it for `/usage`. Claude Code signs in, holds the
credentials and makes the network request. Refill never reads your password, cookies, Keychain or tokens,
which is also what [Anthropic's terms](https://code.claude.com/docs/en/legal-and-compliance) require of
third-party apps.

`/usage` is a local command: nothing is sent to a model, so checking doesn't use up your limits.

Refill reads the structured
[`usage_report`](https://code.claude.com/docs/en/agent-sdk/typescript#sdkusagereport) in the reply.
Anthropic marks that format as experimental. If it changes, Refill may need an update.

## Settings

Click the gear in the panel.

| Setting | Choices |
| --- | --- |
| Menu Bar Shows | Bar only; bar and percentage; bar, percentage and reset time |
| Follow | The most pressing limit, the current session, or this week |
| Refresh | Every 2, 5, 15 or 30 minutes. It also refreshes on wake and just after a reset |
| Open at Login | On or off |
| Choose Claude Code… | For installs Refill can't find by itself |

To sign out, run `claude auth logout` in Terminal. That signs out Claude Code as well.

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
| `--demo` | Shows sample numbers without running Claude Code |
| `--classic` | Uses the macOS 13 to 15 look on a newer Mac |
| `--open` | Opens the panel at launch |

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains how the code fits together.

## Website

The site is plain HTML and CSS in [`site/`](site). Cloudflare Pages publishes it on every push to `main`.

## License

[MIT](LICENSE)

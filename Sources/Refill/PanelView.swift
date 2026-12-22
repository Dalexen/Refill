import RefillCore
import SwiftUI

/// The whole panel: limits (or a message) on one piece of glass, controls on another.
struct PanelView: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var settings: AppSettings
    /// Reports the natural size so the window can match it.
    let onResize: (CGSize) -> Void

    var body: some View {
        GlassGroup {
            VStack(spacing: 8) {
                Group {
                    if let snapshot = store.snapshot {
                        LimitsView(limits: snapshot.limits, credits: snapshot.credits)
                    } else {
                        MessageView(store: store)
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassSurface(cornerRadius: 24)

                FooterView(store: store, settings: settings)
                    .padding(.leading, 16)
                    .padding(.trailing, 8)
                    .frame(height: 38)
                    .glassSurface(cornerRadius: 19)
            }
        }
        .frame(width: 300)
        // Room for the shadow, which the window would otherwise clip.
        .padding(.horizontal, 20)
        .padding(.top, 6)
        .padding(.bottom, 24)
        .fixedSize()
        .background(GeometryReader { proxy in
            Color.clear
                .onAppear { onResize(proxy.size) }
                .onChange(of: proxy.size) { onResize($0) }
        })
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

// MARK: - Limits

private struct LimitsView: View {
    let limits: [UsageLimit]
    let credits: UsageCredits?

    var body: some View {
        // Redraws on its own so the countdowns stay right while the panel is open.
        TimelineView(.periodic(from: .now, by: 15)) { timeline in
            VStack(alignment: .leading, spacing: 18) {
                if limits.isEmpty {
                    Text("Your plan has no limits to show right now.")
                        .foregroundStyle(.secondary)
                }
                ForEach(limits) { limit in
                    LimitRow(limit: limit, now: timeline.date)
                }
                if let credits {
                    HStack {
                        Text("Usage credits")
                        Spacer()
                        Text(credits.summary).monospacedDigit().foregroundStyle(.primary.opacity(0.75))
                    }
                    .font(.system(size: 12))
                }
            }
        }
    }
}

private struct LimitRow: View {
    let limit: UsageLimit
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(limit.title).font(.system(size: 13, weight: .semibold))
                Spacer()
                Text("\(Int(limit.percent.rounded()))%")
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
            }
            UsageBar(fraction: limit.percent / 100, severity: limit.severity)
            if let reset = limit.resetsAt {
                HStack {
                    Text(reset > now ? "Resets in \(ResetText.countdown(to: reset, from: now))" : "Resetting now")
                    Spacer()
                    Text(ResetText.clock(reset, now: now))
                }
                .font(.system(size: 11).monospacedDigit())
                // A little stronger than .secondary, which gets hard to read on glass over bright windows.
                .foregroundStyle(.primary.opacity(0.75))
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct UsageBar: View {
    let fraction: Double
    let severity: LimitSeverity
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.18))
                Capsule()
                    .fill(color)
                    // Never narrower than it is tall, so small values stay a round dot.
                    .frame(width: fraction > 0 ? max(proxy.size.height, proxy.size.width * fraction) : 0)
            }
        }
        .frame(height: 8)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: fraction)
        .accessibilityHidden(true)
    }

    private var color: Color {
        switch severity {
        case .normal: return .accentColor
        case .warning: return .orange
        case .critical: return .red
        }
    }
}

// MARK: - Messages

/// Shown when there are no numbers: first launch, signed out, or something went wrong.
private struct MessageView: View {
    @ObservedObject var store: UsageStore
    @Environment(\.openURL) private var openURL

    private static let setupGuide = URL(string: "https://code.claude.com/docs/en/setup")!

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if store.isSigningIn {
                Text("Finish signing in").font(.headline)
                detail("Your browser has Anthropic's sign-in page open. This updates by itself when you're done.")
                Button("Cancel") { store.cancelSignIn() }
            } else if let error = store.error {
                content(for: error)
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Reading your usage…").foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private func content(for error: ClaudeError) -> some View {
        switch error {
        case .notInstalled:
            Text("Install Claude Code").font(.headline)
            detail("Refill reads your usage through Claude Code, which isn't on this Mac yet.")
            HStack {
                Button("Open setup guide") { openURL(Self.setupGuide) }.keyboardShortcut(.defaultAction)
                Button("Choose…") { store.chooseClaude() }
            }
        case .outdated(let found):
            Text("Update Claude Code").font(.headline)
            detail("You have \(found). Refill needs \(ClaudeClient.minimumVersion) or later. Run “claude update” in Terminal, then try again.")
            tryAgain
        case .signedOut:
            Text("Connect to Claude").font(.headline)
            detail("Sign in on Anthropic's website. Refill never sees your password or token.")
            Button("Sign in with Claude Code") { store.signIn() }.keyboardShortcut(.defaultAction)
        case .noPlan:
            Text("No plan limits").font(.headline)
            detail("Claude Code is using an API key or cloud provider, which has no session or weekly limits. Sign in with a Claude plan to see them.")
            Button("Sign in with Claude Code") { store.signIn() }
        case .temporarilyUnavailable:
            Text("Usage isn't available right now").font(.headline)
            detail("Claude Code couldn't get your limits. Refill will keep trying.")
            tryAgain
        case .failed:
            Text("Claude Code didn't respond").font(.headline)
            detail("Check that “claude” runs in Terminal, then try again.")
            tryAgain
        }
    }

    private var tryAgain: some View {
        Button("Try again") { store.refresh() }.disabled(store.isRefreshing)
    }

    private func detail(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(.primary.opacity(0.75))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 4)
    }
}

// MARK: - Footer

private struct FooterView: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var settings: AppSettings

    var body: some View {
        HStack(spacing: 4) {
            TimelineView(.periodic(from: .now, by: 15)) { timeline in
                Text(status(at: timeline.date))
                    .font(.system(size: 11))
                    .foregroundStyle(.primary.opacity(0.75))
                    .lineLimit(1)
            }
            Spacer()
            Button { store.refresh() } label: {
                Image(systemName: "arrow.clockwise").frame(width: 26, height: 26).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(store.isRefreshing)
            .keyboardShortcut("r")
            .help("Refresh")
            .accessibilityLabel("Refresh")

            SettingsMenu(store: store, settings: settings)
        }
    }

    private func status(at now: Date) -> String {
        if store.isRefreshing { return "Updating…" }
        guard let snapshot = store.snapshot else { return "Refill" }
        let minutes = Int(now.timeIntervalSince(snapshot.fetchedAt) / 60)
        let age = minutes < 1 ? "just now" : minutes < 60 ? "\(minutes) min ago" : "\(minutes / 60) hr ago"
        return store.error == nil ? "Updated \(age)" : "Couldn't update. Last read \(age)"
    }
}

private struct SettingsMenu: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var settings: AppSettings
    @Environment(\.openURL) private var openURL

    var body: some View {
        Menu {
            Picker("Menu Bar Shows", selection: $settings.style) {
                ForEach(MenuBarStyle.allCases) { Text($0.title).tag($0) }
            }
            Picker("Follow", selection: $settings.tracked) {
                ForEach(TrackedLimit.allCases) { Text($0.title).tag($0) }
            }
            Picker("Refresh", selection: $settings.refreshMinutes) {
                ForEach(AppSettings.refreshChoices, id: \.self) { Text("Every \($0) minutes").tag($0) }
            }
            Toggle("Open at Login", isOn: $settings.opensAtLogin)
            Divider()
            Button("Choose Claude Code…") { store.chooseClaude() }
            if settings.claudePath != nil {
                Button("Find Claude Code Automatically") {
                    settings.claudePath = nil
                    store.refresh()
                }
            }
            Button("Open Usage on claude.ai") { openURL(URL(string: "https://claude.ai/settings/usage")!) }
            Divider()
            Button("Quit Refill") { NSApp.terminate(nil) }.keyboardShortcut("q")
        } label: {
            Image(systemName: "gearshape")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 26, height: 26)
        .accessibilityLabel("Settings")
    }
}

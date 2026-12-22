import RefillCore
import SwiftUI

/// The whole panel: a piece of glass for each service, and one for the controls.
struct PanelView: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var settings: AppSettings
    /// Reports the natural size so the window can match it.
    let onResize: (CGSize) -> Void

    var body: some View {
        GlassGroup {
            VStack(spacing: 8) {
                let active = store.active
                ForEach(active) { service in
                    ServiceView(store: service, showsName: active.count > 1, shape: settings.shape)
                }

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

// MARK: - Service

private struct ServiceView: View {
    @ObservedObject var store: ServiceStore
    /// Only needed when there's more than one service to tell apart.
    let showsName: Bool
    let shape: GaugeShape

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if showsName {
                Text(store.service.name)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.75))
                    .accessibilityAddTraits(.isHeader)
            }
            if let snapshot = store.snapshot {
                LimitsView(limits: snapshot.limits, credits: snapshot.credits, shape: shape)
            } else {
                MessageView(store: store)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(cornerRadius: 24)
    }
}

// MARK: - Limits

private struct LimitsView: View {
    let limits: [UsageLimit]
    let credits: UsageCredits?
    let shape: GaugeShape

    var body: some View {
        // Redraws on its own so the countdowns stay right while the panel is open.
        TimelineView(.periodic(from: .now, by: 15)) { timeline in
            VStack(alignment: .leading, spacing: shape == .bar ? 18 : 14) {
                if limits.isEmpty {
                    Text("Your plan has no limits to show right now.")
                        .foregroundStyle(.secondary)
                }
                ForEach(limits) { limit in
                    LimitRow(limit: limit, now: timeline.date, shape: shape)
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
    let shape: GaugeShape

    var body: some View {
        Group {
            switch shape {
            case .bar:
                VStack(alignment: .leading, spacing: 7) {
                    heading
                    UsageBar(fraction: limit.percent / 100, severity: limit.severity)
                    reset
                }
            case .ring:
                HStack(spacing: 14) {
                    UsageRing(fraction: limit.percent / 100, severity: limit.severity)
                    VStack(alignment: .leading, spacing: 4) {
                        heading
                        reset
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var heading: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(limit.title)
            Spacer()
            Text("\(Int(limit.percent.rounded()))%").monospacedDigit()
        }
        .font(.system(size: 13, weight: .semibold))
    }

    @ViewBuilder
    private var reset: some View {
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
                    .fill(severity.color)
                    // Never narrower than it is tall, so small values stay a round dot.
                    .frame(width: fraction > 0 ? max(proxy.size.height, proxy.size.width * fraction) : 0)
            }
        }
        .frame(height: 12)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: fraction)
        .accessibilityHidden(true)
    }
}

private struct UsageRing: View {
    let fraction: Double
    let severity: LimitSeverity
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().stroke(.primary.opacity(0.18), lineWidth: 6)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(severity.color, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                // Trim starts at three o'clock; turn it to start at the top.
                .rotationEffect(.degrees(-90))
        }
        .padding(3)
        .frame(width: 38, height: 38)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: fraction)
        .accessibilityHidden(true)
    }
}

private extension LimitSeverity {
    var color: Color {
        switch self {
        case .normal: return .accentColor
        case .warning: return .orange
        case .critical: return .red
        }
    }
}

// MARK: - Messages

/// Shown when there are no numbers: first launch, signed out, or something went wrong.
private struct MessageView: View {
    @ObservedObject var store: ServiceStore
    @Environment(\.openURL) private var openURL

    private var service: Service { store.service }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if store.isSigningIn {
                Text("Finish signing in").font(.headline)
                detail("Your browser has \(service.vendor)'s sign-in page open. This updates by itself when you're done.")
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
    private func content(for error: ProviderError) -> some View {
        switch error {
        case .notInstalled:
            Text("Install \(service.toolName)").font(.headline)
            detail("Refill reads your \(service.name) usage through it, and couldn't find it on this Mac.")
            HStack {
                Button("Setup Guide") { openURL(service.setupGuide) }
                Button("Choose…") { store.chooseTool() }
                Button("Retry") { store.refresh() }.disabled(store.isRefreshing)
            }
        case .outdated(let found):
            Text("Update \(service.toolName)").font(.headline)
            detail("You have \(found). Refill needs \(service.minimumVersion) or later. Run “\(service.command) update” in Terminal, then try again.")
            tryAgain
        case .signedOut:
            Text("Connect to \(service.name)").font(.headline)
            detail("Sign in on \(service.vendor)'s website. Refill never sees your password or token.")
            signIn
        case .noPlan:
            Text("No plan limits").font(.headline)
            detail("\(service.toolName) is using an API key or cloud provider, which has no session or weekly limits. Sign in with a plan to see them.")
            signIn
        case .temporarilyUnavailable:
            Text("Usage isn't available right now").font(.headline)
            detail("\(service.toolName) couldn't get your limits. Refill will keep trying.")
            tryAgain
        case .failed:
            Text("\(service.toolName) didn't respond").font(.headline)
            detail("Check that “\(service.command)” runs in Terminal, then try again.")
            tryAgain
        }
    }

    private var signIn: some View {
        Button("Sign In with \(service.toolName)") { store.signIn() }
    }

    private var tryAgain: some View {
        Button("Try Again") { store.refresh() }.disabled(store.isRefreshing)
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
        guard let reading = store.oldestReading else { return "Refill" }
        let minutes = Int(now.timeIntervalSince(reading) / 60)
        let age = minutes < 1 ? "just now" : minutes < 60 ? "\(minutes) min ago" : "\(minutes / 60) hr ago"
        return store.hasStaleNumbers ? "Couldn't update. Last read \(age)" : "Updated \(age)"
    }
}

private struct SettingsMenu: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var settings: AppSettings

    var body: some View {
        Menu {
            Picker("Shape", selection: $settings.shape) {
                ForEach(GaugeShape.allCases) { Text($0.title).tag($0) }
            }
            Toggle("Show Percentage in Menu Bar", isOn: $settings.showsPercent)
            Toggle("Show Reset Time in Menu Bar", isOn: $settings.showsReset)
            Divider()
            let enabled = settings.enabledServices
            if enabled.count > 1 {
                Picker("Menu Bar Shows", selection: $settings.source) {
                    ForEach(MenuBarSource.allCases) { Text($0.title).tag($0) }
                }
            }
            Picker("Follow", selection: $settings.tracked) {
                ForEach(TrackedLimit.allCases) { Text($0.title).tag($0) }
            }
            Picker("Refresh", selection: $settings.refreshMinutes) {
                ForEach(AppSettings.refreshChoices, id: \.self) { Text("Every \($0) Minutes").tag($0) }
            }
            Divider()
            ForEach(Service.allCases) { service in
                Toggle(service.name, isOn: Binding(
                    get: { settings.enabledServices.contains(service) },
                    set: { store.setEnabled(service, $0) }
                ))
                // One service always stays on.
                .disabled(enabled == [service])
            }
            Menu("Tool Locations") {
                ForEach(store.active) { service in
                    Button("Choose \(service.service.toolName)…") { service.chooseTool() }
                    if settings.path(for: service.service) != nil {
                        Button("Find \(service.service.toolName) Automatically") { service.findToolAutomatically() }
                    }
                }
            }
            Divider()
            Toggle("Open at Login", isOn: $settings.opensAtLogin)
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

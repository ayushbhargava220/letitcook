import SwiftUI

/// The panel that drops down from the menu bar icon.
@MainActor
struct MenuView: View {
    @EnvironmentObject var cook: CookController
    @EnvironmentObject var helper: HelperClient
    @ObservedObject private var log = ActivityLog.shared
    @ObservedObject private var updates = UpdateChecker.shared
    @AppStorage(Prefs.Key.enabled) private var enabled = true
    @Environment(\.openSettings) private var openSettings
    @State private var hooksInstalled = HookInstaller.isInstalled
    @State private var pulse = false

    private let accent = Color(red: 1.0, green: 0.48, blue: 0.27)   // #FF7A45, matches the website

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 12)

            VStack(alignment: .leading, spacing: 14) {
                if helper.installState != .ready {
                    setupCard
                } else {
                    statusCard
                    agentsSection
                    safetyTiles
                    activitySection
                    if !hooksInstalled { hookTip }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 14)

            Divider()
            footer.padding(.horizontal, 10).padding(.vertical, 6)
        }
        .frame(width: 340)
        .onAppear {
            hooksInstalled = HookInstaller.isInstalled
            pulse = true
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 7).fill(accent.gradient).frame(width: 28, height: 28)
                Image(systemName: cook.holding ? "flame.fill" : "laptopcomputer")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("letitcook").font(.system(size: 14, weight: .semibold))
                Text(headerSubtitle).font(.system(size: 11)).foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if let update = updates.available {
                Button { updates.openDownload() } label: {
                    Label("Update", systemImage: "arrow.down.circle.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .foregroundStyle(.white)
                        .background(accent, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(UpdateChecker.installedWithHomebrew
                      ? "letitcook \(update.version) is out. Run: brew upgrade --cask letitcook"
                      : "letitcook \(update.version) is out. Click to download it.")
            }
            Toggle("", isOn: $enabled)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .tint(accent)
                .help(enabled ? "Turn letitcook off" : "Turn letitcook on")
                .accessibilityLabel("letitcook on")
        }
    }

    private var headerSubtitle: String {
        if !enabled { return "Off" }
        if helper.installState != .ready { return "Setup needed" }
        if cook.coolingDown { return "Done" }
        return cook.holding ? "Cooking" : "Watching for agents"
    }

    // MARK: - Status

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ZStack {
                    if cook.holding {
                        Circle().fill(statusColor.opacity(0.35))
                            .frame(width: 16, height: 16)
                            .scaleEffect(pulse ? 1.0 : 0.5)
                            .opacity(pulse ? 0 : 1)
                            .animation(.easeOut(duration: 1.4).repeatForever(autoreverses: false), value: pulse)
                    }
                    Circle().fill(statusColor).frame(width: 8, height: 8)
                }
                .frame(width: 16, height: 16)
                Text(statusTitle).font(.system(size: 13, weight: .semibold))
                Spacer()
                if cook.system.lidClosed || cook.holding {
                    chip(cook.system.lidClosed ? "Lid closed" : "Lid open",
                         icon: cook.system.lidClosed ? "laptopcomputer.slash" : "laptopcomputer")
                }
            }

            if cook.holding, let since = cook.holdingSince {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(clock(context.date.timeIntervalSince(since)))
                        .font(.system(size: 30, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
                Text(cook.coolingDown
                     ? "Staying awake \(Prefs.cooldownMinutes) min for a follow-up. Close the lid to sleep now."
                     : "Close the lid any time. Your Mac sleeps when the agent finishes.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            } else {
                Text(statusDetail)
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let error = cook.lastError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11)).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(cook.holding ? accent.opacity(0.10) : Color.primary.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(cook.holding ? accent.opacity(0.35) : Color.primary.opacity(0.08))
        )
    }

    // MARK: - Agents

    private var agentsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("Agents")
            if cook.agents.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "moon.zzz").foregroundStyle(.secondary)
                    Text("No agents running. Start Claude Code, Codex or Cursor.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
            ForEach(cook.agents) { agent in
                HStack(spacing: 10) {
                    Image(systemName: "terminal")
                        .font(.system(size: 11, weight: .medium))
                        .frame(width: 24, height: 24)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(agent.name).font(.system(size: 12, weight: .medium, design: .monospaced))
                        Text(agent.detail.isEmpty ? " " : agent.detail)
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    statePill(agent.state)
                }
            }
        }
    }

    // MARK: - Safety tiles

    private var safetyTiles: some View {
        HStack(spacing: 8) {
            tile(icon: batteryIcon, title: "Battery", value: batteryValue, sub: batterySub)
            tile(icon: "thermometer.medium", title: "Heat", value: cook.system.thermalLabel,
                 sub: "stops if hot", warn: cook.system.thermal == .serious || cook.system.thermal == .critical)
            tile(icon: "timer", title: "Limit", value: timeLeftValue, sub: "per session")
        }
    }

    private func tile(icon: String, title: String, value: String, sub: String, warn: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(title, systemImage: icon)
                .font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 13, weight: .semibold)).foregroundStyle(warn ? Color.red : Color.primary)
                .lineLimit(1).minimumScaleFactor(0.8)
            Text(sub).font(.system(size: 10)).foregroundStyle(.tertiary).lineLimit(1)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - Activity

    @ViewBuilder private var activitySection: some View {
        if !log.entries.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                sectionTitle("Recent")
                ForEach(log.entries.prefix(3)) { entry in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(ActivityLog.time(entry.date))
                            .font(.system(size: 10, design: .monospaced)).foregroundStyle(.tertiary)
                            .frame(width: 38, alignment: .leading)
                        Text(entry.text).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
        }
    }

    // MARK: - Setup and tips

    private var setupCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "hand.raised.fill").foregroundStyle(accent)
                Text("Finish setting up").font(.system(size: 13, weight: .semibold))
            }
            Text("letitcook needs one permission to keep your Mac awake with the lid closed. The setup guide shows exactly what it changes before asking.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if case .failed(let message) = helper.installState {
                Text(message).font(.system(size: 11)).foregroundStyle(.red)
            }
            Button {
                OnboardingWindow.show(helper: helper)
            } label: {
                Text("Open setup guide").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(accent)
            .controlSize(.large)
        }
        .padding(12)
        .background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }

    private var hookTip: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "bolt.fill").foregroundStyle(accent).font(.system(size: 12))
            VStack(alignment: .leading, spacing: 6) {
                Text("Connect Claude Code for exact start and finish detection.")
                    .font(.system(size: 11)).fixedSize(horizontal: false, vertical: true)
                Button("Connect") {
                    do { try HookInstaller.install(); hooksInstalled = true }
                    catch { cook.lastError = error.localizedDescription }
                }
                .controlSize(.small)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 2) {
            footerButton("Settings", icon: "gearshape") {
                NSApp.activate(ignoringOtherApps: true)
                openSettings()
            }
            footerButton("Guide", icon: "questionmark.circle") {
                OnboardingWindow.show(helper: helper)
            }
            Spacer()
            footerButton("Quit", icon: "power") { NSApp.terminate(nil) }
        }
    }

    private func footerButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.system(size: 12))
                .padding(.horizontal, 8).padding(.vertical, 5)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
    }

    // MARK: - Small pieces

    private func sectionTitle(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(.secondary)
    }

    private func chip(_ text: String, icon: String) -> some View {
        Label(text, systemImage: icon)
            .font(.system(size: 10, weight: .medium))
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(Color.primary.opacity(0.07), in: Capsule())
    }

    private func statePill(_ state: AgentActivity.State) -> some View {
        let (label, color): (String, Color) = {
            switch state {
            case .working: return ("Working", .green)
            case .waiting: return ("Needs input", .orange)
            case .idle: return ("Idle", .secondary)
            }
        }()
        return Text(label)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(color.opacity(0.14), in: Capsule())
    }

    private var statusColor: Color {
        if !enabled { return Color.secondary }
        if cook.stopReason != nil { return .red }
        return cook.holding ? .green : Color.secondary
    }

    private var statusTitle: String {
        if !enabled { return "Off" }
        if cook.stopReason != nil { return "Stopped for safety" }
        if cook.coolingDown { return "Done · staying awake briefly" }
        if cook.holding { return "Keeping your Mac awake" }
        if cook.isWorking, Prefs.chargerOnly, !cook.system.onAC { return "Waiting for charger" }
        return "Idle"
    }

    private var statusDetail: String {
        if !enabled { return "Turn letitcook on to keep your Mac awake while agents work." }
        if let reason = cook.stopReason { return reason }
        return "Your Mac sleeps normally. letitcook steps in only while an agent is working."
    }

    private func clock(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
    }

    private var batteryIcon: String {
        guard let pct = cook.system.batteryPercent else { return "powerplug" }
        if cook.system.onAC { return "battery.100.bolt" }
        switch pct {
        case ..<20: return "battery.0"
        case ..<45: return "battery.25"
        case ..<70: return "battery.50"
        case ..<90: return "battery.75"
        default: return "battery.100"
        }
    }

    private var batteryValue: String {
        guard let pct = cook.system.batteryPercent else { return "Plugged in" }
        return "\(pct)%"
    }

    private var batterySub: String {
        cook.system.onAC ? "charging" : "stops at \(Prefs.minBattery)%"
    }

    private var timeLeftValue: String {
        let limit = Double(Prefs.maxHours) * 3600
        guard let since = cook.holdingSince else { return "\(Prefs.maxHours)h" }
        return Notifier.duration(max(0, limit - Date().timeIntervalSince(since)))
    }
}

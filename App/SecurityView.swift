import SwiftUI

/// Settings › Privacy & Security: every change letitcook made to this Mac, with its exact
/// contents and status, plus the activity log and a one-click "Remove everything".
@MainActor
struct SecuritySection: View {
    @EnvironmentObject var helper: HelperClient
    @ObservedObject private var log = ActivityLog.shared

    @State private var lockScreen = SafetyChecks.LockScreen.unknown
    @State private var hooksInstalled = HookInstaller.isInstalled
    @State private var watchdogInstalled = SudoersHelper.isWatchdogInstalled
    @State private var confirmRemove = false
    @State private var message: String?

    var body: some View {
        Section("Privacy & Security") {
            Text("Everything letitcook changed on this Mac. No accounts, no analytics. It only goes online for a daily update check (General) and, if you turn them on, phone alerts (Phone). Both are optional.")
                .font(.caption).foregroundStyle(.secondary)

            component(
                "Keep-awake permission",
                installed: helper.installState == .ready,
                detail: HelperClient.mode == .sudoers
                    ? "/etc/sudoers.d/letitcook: \(SafetyChecks.sudoersRuleText)"
                    : "Signed helper (com.letitcook.helper). It can only turn lid-close sleep on and off."
            )
            if HelperClient.mode == .sudoers {
                component(
                    "Crash safety check",
                    installed: watchdogInstalled,
                    detail: "~/Library/LaunchAgents/\(SudoersHelper.agentLabel).plist restores sleep within 60 s if letitcook isn't running."
                )
            }
            component(
                "Claude Code hooks",
                installed: hooksInstalled,
                detail: "5 entries in ~/.claude/settings.json that run ~/.letitcook/letitcook-hook.sh (private to you)."
            )

            LabeledContent("Lock screen") {
                switch lockScreen {
                case .immediate: Text("Password required immediately").foregroundStyle(.green)
                case .delayed(let d): Button("Required \(d): fix") { SafetyChecks.openLockScreenSettings() }
                case .off: Button("No password: fix") { SafetyChecks.openLockScreenSettings() }.foregroundStyle(.red)
                case .unknown: Button("Check setting") { SafetyChecks.openLockScreenSettings() }
                }
            }

            HStack {
                Link("View source code", destination: SafetyChecks.sourceURL)
                Spacer()
                Button("Remove everything…", role: .destructive) { confirmRemove = true }
            }
            if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
        }
        .onAppear(perform: refresh)
        .confirmationDialog(
            "Remove everything letitcook installed?",
            isPresented: $confirmRemove
        ) {
            Button("Remove everything", role: .destructive) { removeEverything() }
        } message: {
            Text("This restores normal sleep and removes the keep-awake permission, the crash safety check and the Claude Code hooks. macOS will ask for your password once. You can then delete the app.")
        }

        Section("Recent activity") {
            if log.entries.isEmpty {
                Text("Nothing yet. Activity appears here when an agent starts working.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(log.entries.prefix(15)) { entry in
                HStack(alignment: .firstTextBaseline) {
                    Text(ActivityLog.time(entry.date))
                        .font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                        .frame(width: 80, alignment: .leading)
                    Text(entry.text).font(.callout)
                }
            }
            if !log.entries.isEmpty {
                Button("Clear activity") { log.clear() }
            }
        }
    }

    private func component(_ title: String, installed: Bool, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Label(installed ? "Installed" : "Not installed",
                      systemImage: installed ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(installed ? Color.green : Color.secondary)
                    .font(.caption)
            }
            Text(detail)
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func refresh() {
        lockScreen = SafetyChecks.lockScreen()
        hooksInstalled = HookInstaller.isInstalled
        watchdogInstalled = SudoersHelper.isWatchdogInstalled
        helper.refreshInstallState()
    }

    private func removeEverything() {
        Task {
            if HelperClient.mode == .sudoers {
                let result: String? = await Task.detached {
                    do { try SudoersHelper.removeEverything(); return nil }
                    catch { return error.localizedDescription }
                }.value
                message = result ?? "Removed. Normal sleep is restored. You can now move letitcook to the Trash."
            } else {
                try? HookInstaller.uninstall()
                await helper.uninstall()
                message = "Removed. Normal sleep is restored. You can now move letitcook to the Trash."
            }
            ActivityLog.shared.add("Removed all letitcook system changes")
            UserDefaults.standard.set(false, forKey: OnboardingWindow.doneKey)
            refresh()
        }
    }
}

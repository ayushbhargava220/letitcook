import ServiceManagement
import SwiftUI

/// Settings window: standard macOS tabbed preferences.
@MainActor
struct SettingsView: View {
    @EnvironmentObject var helper: HelperClient

    var body: some View {
        TabView {
            GeneralTab()
                .tabItem { Label("General", systemImage: "gearshape") }
            SafetyTab()
                .tabItem { Label("Safety", systemImage: "shield.lefthalf.filled") }
            AgentsTab()
                .tabItem { Label("Agents", systemImage: "terminal") }
            PhoneTab()
                .tabItem { Label("Phone", systemImage: "iphone") }
            Form { SecuritySection() }
                .formStyle(.grouped)
                .tabItem { Label("Privacy", systemImage: "lock.shield") }
        }
        .frame(width: 540, height: 520)
        .environmentObject(helper)
    }
}

// MARK: - General

@MainActor
private struct GeneralTab: View {
    @EnvironmentObject var helper: HelperClient
    @AppStorage(Prefs.Key.enabled) private var enabled = true
    @AppStorage(Prefs.Key.notifyDone) private var notifyDone = true
    @AppStorage(Prefs.Key.notifyWaiting) private var notifyWaiting = true
    @AppStorage(Prefs.Key.notifyStuck) private var notifyStuck = true
    @AppStorage(Prefs.Key.autoCheckUpdates) private var autoCheckUpdates = true
    @ObservedObject private var updates = UpdateChecker.shared
    @ObservedObject private var licenses = LicenseManager.shared
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var message: String?

    var body: some View {
        Form {
            Section {
                Toggle("Keep my Mac awake while agents work", isOn: $enabled)
                Toggle("Open letitcook at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            message = nil
                        } catch { message = error.localizedDescription }
                    }
            }
            Section("Notifications") {
                Toggle("When an agent finishes", isOn: $notifyDone)
                Toggle("When an agent needs my input", isOn: $notifyWaiting)
                Toggle("When an agent seems stuck (quiet for 30 min)", isOn: $notifyStuck)
                Button("Open Notification settings…") { SafetyChecks.openNotificationSettings() }
            }
            Section {
                Toggle(isOn: $autoCheckUpdates) {
                    settingLabel("Check for updates automatically",
                                 "Once a day letitcook asks GitHub if a newer version is out. Nothing about you or your Mac is sent.")
                }
                HStack {
                    Button(updates.checking ? "Checking…" : "Check now") {
                        Task { await updates.check(userInitiated: true) }
                    }
                    .disabled(updates.checking)
                    if let update = updates.available {
                        Button("Download \(update.version)") { updates.openDownload() }
                            .buttonStyle(.borderedProminent)
                    }
                    Spacer()
                    if let last = updates.lastChecked {
                        Text("Last checked \(last.formatted(.relative(presentation: .named)))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if let message = updates.message {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                Text("Updates")
            }
            Section {
                Button("Open setup guide…") { OnboardingWindow.show(helper: helper) }
            } footer: {
                Text("letitcook \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") · beta")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let message { Text(message).font(.caption).foregroundStyle(.red) }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Safety

@MainActor
private struct SafetyTab: View {
    @AppStorage(Prefs.Key.chargerOnly) private var chargerOnly = false
    @AppStorage(Prefs.Key.minBattery) private var minBattery = 20
    @AppStorage(Prefs.Key.maxHours) private var maxHours = 8
    @AppStorage(Prefs.Key.stopWhenHot) private var stopWhenHot = true
    @AppStorage(Prefs.Key.displayOffOnClose) private var displayOffOnClose = true

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    Stepper("\(minBattery)%", value: $minBattery, in: 5...50, step: 5)
                } label: {
                    settingLabel("Stop below battery", "On battery, your Mac sleeps when it reaches this level.")
                }
                LabeledContent {
                    Stepper("\(maxHours) h", value: $maxHours, in: 1...24)
                } label: {
                    settingLabel("Time limit per session", "A safety net in case an agent never finishes.")
                }
                Toggle(isOn: $stopWhenHot) {
                    settingLabel("Stop if the Mac gets hot", "Uses macOS's own thermal warnings.")
                }
                Toggle(isOn: $chargerOnly) {
                    settingLabel("Only when plugged in", "Never keep the Mac awake on battery.")
                }
            } header: {
                Text("Cutoffs")
            }
            Section("Lid closed") {
                Toggle(isOn: $displayOffOnClose) {
                    settingLabel("Turn the display off and lock", "Recommended. Saves battery and keeps your Mac locked.")
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Agents

@MainActor
private struct AgentsTab: View {
    @AppStorage(Prefs.Key.watchCodex) private var watchCodex = true
    @AppStorage(Prefs.Key.watchCursor) private var watchCursor = true
    @AppStorage(Prefs.Key.cooldownMinutes) private var cooldownMinutes = 5
    @State private var hooksInstalled = HookInstaller.isInstalled
    @State private var message: String?

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    if hooksInstalled {
                        Button("Disconnect") { run { try HookInstaller.uninstall() } }
                    } else {
                        Button("Connect") { run { try HookInstaller.install() } }
                            .buttonStyle(.borderedProminent)
                    }
                } label: {
                    HStack(spacing: 8) {
                        settingLabel("Claude Code", hooksInstalled
                                     ? "Connected. Claude reports exactly when it starts, waits and finishes."
                                     : "Adds 5 hooks to ~/.claude/settings.json (a backup is saved first).")
                        if hooksInstalled {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        }
                    }
                }
            } header: {
                Text("Exact detection")
            }
            Section {
                Toggle(isOn: $watchCodex) { settingLabel("Codex", "Detected from its process and CPU use.") }
                Toggle(isOn: $watchCursor) { settingLabel("Cursor agent", "Detected from its process and CPU use.") }
            } header: {
                Text("Automatic detection")
            } footer: {
                Text("An agent counts as working while it has used CPU in the last 5 minutes, so waiting on the model doesn't end a session early.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Picker(selection: $cooldownMinutes) {
                    Text("Off").tag(0)
                    Text("2 min").tag(2)
                    Text("5 min").tag(5)
                    Text("15 min").tag(15)
                } label: {
                    settingLabel("Stay awake after an agent finishes",
                                 "So a quick follow-up prompt doesn't land on a sleeping Mac. Only while the lid is open.")
                }
            } header: {
                Text("After a task")
            }
            if let message { Text(message).font(.caption).foregroundStyle(.red) }
        }
        .formStyle(.grouped)
    }

    private func run(_ action: () throws -> Void) {
        do { try action(); message = nil } catch { message = error.localizedDescription }
        hooksInstalled = HookInstaller.isInstalled
    }
}

// MARK: - Phone

@MainActor
private struct PhoneTab: View {
    @AppStorage(Prefs.Key.phoneEnabled) private var phoneEnabled = false
    @AppStorage(Prefs.Key.phoneIncludeFolder) private var includeFolder = false
    @AppStorage(Prefs.Key.ntfyServer) private var server = PhoneNotifier.defaultServer
    @ObservedObject private var phone = PhoneNotifier.shared
    @State private var topic = PhoneNotifier.ensureTopic()
    @State private var copied = false

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $phoneEnabled) {
                    settingLabel("Send alerts to my phone",
                                 "Get a buzz when an agent finishes, needs you, seems stuck, or a safety limit stops it. Uses ntfy, a free open-source app. No account needed.")
                }
            }
            if phoneEnabled {
                Section("1. Install ntfy on your phone") {
                    Text("Search for \"ntfy\" in the App Store or Google Play. It's free.")
                        .font(.callout)
                    Link("Setup help", destination: PhoneNotifier.setupGuide)
                }
                Section("2. Subscribe to your private channel") {
                    HStack(alignment: .top, spacing: 16) {
                        if let qr = PhoneNotifier.qrImage(for: PhoneNotifier.subscribeURL(topic: topic).absoluteString) {
                            Image(nsImage: qr)
                                .interpolation(.none)
                                .resizable()
                                .frame(width: 120, height: 120)
                                .padding(6)
                                .background(Color.white, in: RoundedRectangle(cornerRadius: 8))
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            Text("In ntfy, tap + and enter this topic name. Or scan the code with your phone's camera.")
                                .font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(topic)
                                .font(.system(.body, design: .monospaced))
                                .textSelection(.enabled)
                            HStack {
                                Button(copied ? "Copied" : "Copy topic") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(topic, forType: .string)
                                    copied = true
                                }
                                Button("New topic") {
                                    topic = PhoneNotifier.resetTopic()
                                    copied = false
                                }
                                .help("Makes a new private topic. You'll need to subscribe to it again on your phone.")
                            }
                        }
                    }
                    Text("Keep the topic private: anyone who knows it could read these alerts.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("3. Test it") {
                    HStack {
                        Button(phone.sending ? "Sending…" : "Send a test alert") {
                            Task { await phone.sendTest() }
                        }
                        .disabled(phone.sending)
                        if let result = phone.lastResult {
                            Text(result).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    Toggle(isOn: $includeFolder) {
                        settingLabel("Include the project folder",
                                     "Off by default, so your folder names never leave your Mac.")
                    }
                    LabeledContent("Server") {
                        TextField("", text: $server, prompt: Text(PhoneNotifier.defaultServer))
                            .multilineTextAlignment(.trailing)
                    }
                } header: {
                    Text("Privacy")
                } footer: {
                    Text("Phone alerts only say which agent, how long it ran, battery used and why it stopped. Never your code, prompts or files. Run your own ntfy server if you prefer.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Pro

@MainActor
private struct ProTab: View {
    @ObservedObject private var licenses = LicenseManager.shared
    @State private var input = ""
    @State private var message: String?

    var body: some View {
        Form {
            if let license = licenses.license {
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: "checkmark.seal.fill").font(.system(size: 28)).foregroundStyle(.green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("letitcook Pro").font(.headline)
                            Text("Licensed to \(license.e). Thank you for supporting an indie app.")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                    Button("Remove licence from this Mac") { licenses.deactivate() }
                }
            } else {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Unlock Pro").font(.headline)
                        Text("Needs-input alerts, phone notifications (coming soon) and every future update. One-time payment.")
                            .font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 4)
                    Link("Get Pro: $5, or ₹49 in India", destination: LicenseManager.buyURL)
                }
                Section("Already bought it?") {
                    TextField("Licence key", text: $input, prompt: Text("Paste your LIC-… key"))
                        .font(.system(.body, design: .monospaced))
                    HStack {
                        Spacer()
                        Button("Activate") {
                            message = licenses.activate(input)
                            if message == nil { input = "" }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if let message { Text(message).font(.caption).foregroundStyle(.red) }
                    Text("The key is checked on this Mac. Nothing is sent over the internet.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Shared bits

private func settingLabel(_ title: String, _ detail: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
        Text(title)
        Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

private struct ProBadge: View {
    var body: some View {
        Text("PRO")
            .font(.system(size: 9, weight: .bold))
            .padding(.horizontal, 5).padding(.vertical, 2)
            .foregroundStyle(.orange)
            .background(Color.orange.opacity(0.15), in: Capsule())
    }
}

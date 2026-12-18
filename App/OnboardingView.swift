import AppKit
import SwiftUI

/// First-launch guide: five short, friendly steps. Plain language up front;
/// the exact technical details are one click away ("Show the details").
@MainActor
struct OnboardingView: View {
    @EnvironmentObject var helper: HelperClient
    var onDone: @MainActor () -> Void

    @State private var step = 0
    @State private var hooksConnected = HookInstaller.isInstalled
    @State private var hookError: String?
    @State private var lockScreen = SafetyChecks.LockScreen.unknown
    @State private var notificationsAsked = false
    @State private var showRule = false
    @State private var showHookDetails = false

    private let accent = Color(red: 1.0, green: 0.48, blue: 0.27)
    private let stepCount = 5

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch step {
                    case 0: welcome
                    case 1: permission
                    case 2: claudeCode
                    case 3: safety
                    default: allSet
                    }
                }
                .padding(.horizontal, 36).padding(.top, 32).padding(.bottom, 20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .id(step)
                .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                        removal: .opacity))
            }
            footer
        }
        .frame(width: 540, height: 580)
        .animation(.easeInOut(duration: 0.25), value: step)
        .onAppear { lockScreen = SafetyChecks.lockScreen() }
        .onChange(of: helper.installState) { _, state in
            // Move on by itself once the permission is granted.
            if step == 1, state == .ready {
                Task {
                    try? await Task.sleep(nanoseconds: 800_000_000)
                    if step == 1 { step = 2 }
                }
            }
        }
    }

    // MARK: - 1. Welcome

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 18) {
            hero(icon: "laptopcomputer", title: "Close the lid.\nYour agent keeps working.",
                 subtitle: "letitcook keeps your Mac awake while Claude Code, Codex or Cursor is working, then lets it sleep when they're done.")
            VStack(spacing: 10) {
                benefit("bolt.fill", "Only while an agent works", "The rest of the time your Mac sleeps like normal.")
                benefit("bell.badge.fill", "Know when it's done", "A notification the moment your task finishes.")
                benefit("lock.shield.fill", "Private and safe", "Nothing leaves your Mac. Battery and heat limits built in.")
            }
            Text("Setup takes about a minute.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    // MARK: - 2. Permission

    private var permission: some View {
        VStack(alignment: .leading, spacing: 16) {
            hero(icon: "key.fill", title: "One quick permission",
                 subtitle: "To stay awake with the lid closed, macOS needs your OK once. You'll be asked for your Mac password.")

            HStack(alignment: .top, spacing: 12) {
                canCard(title: "letitcook can", color: .green, icon: "checkmark",
                        items: ["Keep your Mac awake", "Let it sleep again"])
                canCard(title: "It can never", color: .red, icon: "xmark",
                        items: ["See your files or code", "Change other settings"])
            }

            callout(icon: "info.circle",
                    text: "macOS may say \"Apple could not verify this app\". That's normal for independent apps that aren't on the App Store. Our code is public, so anyone can check it.")

            DisclosureGroup(isExpanded: $showRule) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("letitcook adds this one line to your Mac's sudo settings. It allows exactly two commands and nothing else:")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(SafetyChecks.sudoersRuleText)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                    Link("Read the source code", destination: SafetyChecks.sourceURL).font(.caption)
                }
                .padding(.top, 6)
            } label: {
                Text("Show the details").font(.callout)
            }

            permissionStatus
        }
    }

    @ViewBuilder private var permissionStatus: some View {
        switch helper.installState {
        case .ready:
            Label("All set. Permission granted.", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green).font(.callout.weight(.medium))
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red).font(.callout)
        case .needsApproval:
            Label("Approve letitcook in System Settings › General › Login Items", systemImage: "hand.raised.fill")
                .font(.callout)
        case .notInstalled:
            EmptyView()
        }
    }

    // MARK: - 3. Claude Code

    private var claudeCode: some View {
        VStack(alignment: .leading, spacing: 16) {
            hero(icon: "terminal.fill", title: "Using Claude Code?",
                 subtitle: "Connect it and Claude will tell letitcook exactly when it starts, needs you, and finishes. No guessing.")

            if hooksConnected {
                Label("Claude Code is connected", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green).font(.callout.weight(.medium))
            } else {
                Button {
                    do { try HookInstaller.install(); hooksConnected = true; hookError = nil }
                    catch { hookError = error.localizedDescription }
                } label: {
                    Label("Connect Claude Code", systemImage: "link").frame(maxWidth: 260)
                }
                .buttonStyle(.borderedProminent).tint(accent).controlSize(.large)
            }
            if let hookError { Text(hookError).font(.callout).foregroundStyle(.red) }

            DisclosureGroup(isExpanded: $showHookDetails) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("• Adds 5 small hooks to ~/.claude/settings.json and saves a backup first")
                    Text("• Each hook only records one word: working, waiting or idle")
                    Text("• Your other Claude settings stay exactly as they are")
                    Text("• Disconnect any time in Settings › Agents")
                }
                .font(.caption).foregroundStyle(.secondary)
                .padding(.top, 6)
            } label: {
                Text("What does this change?").font(.callout)
            }

            callout(icon: "sparkles",
                    text: "Codex and Cursor's agent work automatically. Nothing to connect.")
        }
    }

    // MARK: - 4. Safety

    private var safety: some View {
        VStack(alignment: .leading, spacing: 16) {
            hero(icon: "checkmark.shield.fill", title: "Two quick safety checks",
                 subtitle: "So your Mac stays locked and you hear about finished tasks.")

            checkRow(
                icon: "lock.fill",
                title: "Lock right away",
                detail: lockDetail,
                done: lockScreen == .immediate,
                buttonTitle: lockScreen == .immediate ? nil : "Fix"
            ) {
                SafetyChecks.openLockScreenSettings()
            }
            checkRow(
                icon: "bell.fill",
                title: "Notifications",
                detail: notificationsAsked ? "If you missed the prompt, turn them on in System Settings." : "Get a ping when your agent is done.",
                done: false,
                buttonTitle: notificationsAsked ? "Settings" : "Allow"
            ) {
                if notificationsAsked { SafetyChecks.openNotificationSettings() }
                else { Notifier.requestPermission(); notificationsAsked = true }
            }

            callout(icon: "battery.75",
                    text: "Built-in limits: letitcook stops at 20% battery, if your Mac gets hot, or after 8 hours. Change them in Settings.")
        }
    }

    private var lockDetail: String {
        switch lockScreen {
        case .immediate: return "Your Mac asks for a password as soon as the screen turns off."
        case .delayed(let d): return "Your Mac waits \(d) before asking for a password. Set it to Immediately."
        case .off: return "Your Mac doesn't ask for a password after sleep. Turn it on."
        case .unknown: return "Make sure \"Require password\" is set to Immediately in Lock Screen settings."
        }
    }

    // MARK: - 5. All set

    private var allSet: some View {
        VStack(alignment: .leading, spacing: 18) {
            hero(icon: "flame.fill", title: "You're all set",
                 subtitle: "letitcook lives in your menu bar. Here's how to use it:")
            VStack(alignment: .leading, spacing: 12) {
                howTo(1, "Start a task in Claude Code, Codex or Cursor")
                howTo(2, "Watch the menu bar icon turn into a flame 🔥")
                howTo(3, "Close the lid and walk away")
                howTo(4, "Get a notification when it's done. Your Mac then sleeps.")
            }
            .padding(14)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
            Text("You can reopen this guide any time from the menu bar.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack {
            HStack(spacing: 6) {
                ForEach(0..<stepCount, id: \.self) { i in
                    Capsule()
                        .fill(i == step ? accent : Color.secondary.opacity(i < step ? 0.6 : 0.25))
                        .frame(width: i == step ? 18 : 6, height: 6)
                }
            }
            .accessibilityLabel("Step \(step + 1) of \(stepCount)")
            Spacer()
            if step > 0 && step < stepCount - 1 {
                Button("Back") { step -= 1 }.buttonStyle(.borderless)
            }
            primaryButton
        }
        .padding(.horizontal, 24).padding(.vertical, 14)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    @ViewBuilder private var primaryButton: some View {
        switch step {
        case 0:
            Button("Get started") { step = 1 }
                .buttonStyle(.borderedProminent).tint(accent).keyboardShortcut(.defaultAction)
        case 1:
            if helper.installState == .ready {
                Button("Continue") { step = 2 }
                    .buttonStyle(.borderedProminent).tint(accent).keyboardShortcut(.defaultAction)
            } else {
                Button("Not now") { step = 2 }.buttonStyle(.borderless)
                Button("Allow…") { helper.install() }
                    .buttonStyle(.borderedProminent).tint(accent).keyboardShortcut(.defaultAction)
            }
        case 2:
            Button(hooksConnected ? "Continue" : "Skip") { step = 3 }
                .buttonStyle(.borderedProminent).tint(accent).keyboardShortcut(.defaultAction)
        case 3:
            Button("Continue") { step = 4 }
                .buttonStyle(.borderedProminent).tint(accent).keyboardShortcut(.defaultAction)
        default:
            Button("Start cooking") { onDone() }
                .buttonStyle(.borderedProminent).tint(accent).keyboardShortcut(.defaultAction)
        }
    }

    // MARK: - Building blocks

    private func hero(icon: String, title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 14).fill(accent.gradient).frame(width: 52, height: 52)
                Image(systemName: icon).font(.system(size: 22, weight: .semibold)).foregroundStyle(.white)
            }
            Text(title).font(.system(size: 24, weight: .bold)).fixedSize(horizontal: false, vertical: true)
            Text(subtitle).font(.system(size: 14)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func benefit(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).foregroundStyle(accent).frame(width: 22).padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
    }

    private func canCard(title: String, color: Color, icon: String, items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(color)
            ForEach(items, id: \.self) { item in
                HStack(spacing: 6) {
                    Image(systemName: icon).font(.system(size: 10, weight: .bold)).foregroundStyle(color)
                    Text(item).font(.system(size: 12))
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }

    private func callout(icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundStyle(.secondary).padding(.top, 1)
            Text(text).font(.system(size: 12)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
    }

    private func checkRow(icon: String, title: String, detail: String, done: Bool,
                          buttonTitle: String?, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : icon)
                .font(.system(size: 16))
                .foregroundStyle(done ? Color.green : accent)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if let buttonTitle {
                Button(buttonTitle, action: action)
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
    }

    private func howTo(_ n: Int, _ text: String) -> some View {
        HStack(spacing: 12) {
            Text("\(n)")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(accent, in: Circle())
            Text(text).font(.system(size: 13))
        }
    }
}

/// Hosts the welcome window. Shown on first launch, and from the menu ("Setup guide…").
@MainActor
enum OnboardingWindow {
    private static var window: NSWindow?
    static let doneKey = "onboardingDone"

    static func showIfNeeded(helper: HelperClient) {
        if !UserDefaults.standard.bool(forKey: doneKey) { show(helper: helper) }
    }

    static func show(helper: HelperClient) {
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let view = OnboardingView(onDone: {
            UserDefaults.standard.set(true, forKey: doneKey)
            window?.close()
        })
        .environmentObject(helper)

        let w = NSWindow(contentViewController: NSHostingController(rootView: view))
        w.title = "Welcome to letitcook"
        w.styleMask = [.titled, .closable]
        w.isReleasedWhenClosed = false
        w.center()
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window = w
    }
}

import AppKit
import Foundation

/// The brain: every few seconds, look at agents + battery/heat/lid and decide whether
/// the Mac should be held awake. All sleep changes go through the helper.
@MainActor
final class CookController: ObservableObject {
    @Published private(set) var agents: [AgentActivity] = []
    @Published private(set) var system = SystemMonitor.snapshot()
    @Published private(set) var holding = false          // we currently have sleep disabled
    @Published private(set) var stopReason: String?      // a safety cutoff fired
    @Published private(set) var holdingSince: Date?
    @Published var lastError: String?

    let helper: HelperClient
    private let monitor = AgentMonitor()

    private var timer: Timer?
    private var lastRenewal = Date.distantPast
    private var previousStates: [String: AgentActivity.State] = [:]
    private var workingSince: [String: Date] = [:]
    private var wasLidClosed = false
    private var appNapToken: NSObjectProtocol?
    private var applying = false                 // one helper call at a time

    private let tickInterval: TimeInterval = 5
    private let renewEvery: TimeInterval = 30   // lease is 90s, so two missed renewals still hold

    var isWorking: Bool { agents.contains { $0.state == .working } }

    init() {
        helper = HelperClient()
    }

    func start() {
        Prefs.registerDefaults()
        if UserDefaults.standard.bool(forKey: OnboardingWindow.doneKey) { Notifier.requestPermission() }
        // Keep our timer running on schedule while the lid is closed (no App Nap throttling).
        appNapToken = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep],
            reason: "Watching AI agents so the Mac can sleep when they finish"
        )
        // Never start with sleep left disabled by a previous run that crashed.
        helper.refreshInstallState()
        if helper.installState == .ready { Task { _ = await helper.release() } }
        tick()
        timer = Timer.scheduledTimer(withTimeInterval: tickInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    /// Called on quit: always give sleep back.
    func shutdown() async {
        timer?.invalidate()
        if holding {
            _ = await helper.release()
            ActivityLog.shared.add("Quit: normal sleep restored")
        }
        holding = false
    }

    func tick() {
        helper.refreshInstallState()

        var names: Set<String> = ["claude"]
        if Prefs.watchCodex { names.insert("codex") }
        if Prefs.watchCursor { names.insert("cursor-agent") }
        monitor.watchedNames = names

        let now = Date()
        agents = monitor.scan(now: now)
        system = SystemMonitor.snapshot()

        notifyTransitions(now: now)
        if !isWorking { stopReason = nil }        // a new task starts with a clean slate
        else if let reason = cutoffReason(now: now), stopReason == nil {
            stopReason = reason
            Notifier.send(title: "letitcook stopped keeping your Mac awake", body: reason)
            ActivityLog.shared.add("Safety stop: \(reason)")
        }

        let shouldHold = Prefs.enabled
            && isWorking
            && stopReason == nil
            && helper.installState == .ready
            && !(Prefs.chargerOnly && !system.onAC)

        Task { await apply(shouldHold: shouldHold, now: now) }
        handleLid()
    }

    // MARK: - Decisions

    private func cutoffReason(now: Date) -> String? {
        if !system.onAC, let pct = system.batteryPercent, pct <= Prefs.minBattery {
            return "Battery is at \(pct)%. Your Mac will sleep to protect it."
        }
        if Prefs.stopWhenHot, system.thermal == .serious || system.thermal == .critical {
            return "Your Mac is running hot. It will sleep to cool down."
        }
        if let since = holdingSince, now.timeIntervalSince(since) > Double(Prefs.maxHours) * 3600 {
            return "Reached your \(Prefs.maxHours)-hour limit."
        }
        return nil
    }

    private func apply(shouldHold: Bool, now: Date) async {
        guard !applying else { return }
        applying = true
        defer { applying = false }
        if shouldHold {
            guard !holding || now.timeIntervalSince(lastRenewal) >= renewEvery else { return }
            let ok = await helper.holdAwake()
            lastRenewal = now
            if ok {
                if !holding {
                    holdingSince = now
                    let names = Set(agents.filter { $0.state == .working }.map(\.name)).sorted().joined(separator: ", ")
                    ActivityLog.shared.add("Keeping Mac awake: \(names) working")
                }
                holding = true
                lastError = nil
            } else {
                if lastError == nil { ActivityLog.shared.add("Couldn't change sleep setting. Check setup in Settings.") }
                holding = false
                lastError = "Couldn't change the sleep setting. Open Settings › Privacy & Security."
            }
        } else if holding {
            _ = await helper.release()
            let took = holdingSince.map { " after " + Notifier.duration(now.timeIntervalSince($0)) } ?? ""
            ActivityLog.shared.add("Normal sleep restored\(took)")
            holding = false
            holdingSince = nil
        }
    }

    /// With sleep disabled, closing the lid may leave the internal display lit.
    /// Turn it off (which also locks the Mac when a password is required after sleep).
    private func handleLid() {
        let closed = system.lidClosed
        if closed && !wasLidClosed && holding && Prefs.displayOffOnClose {
            SystemMonitor.displaySleepNow()
            ActivityLog.shared.add("Lid closed: display off, Mac locked")
        }
        wasLidClosed = closed
    }

    private func notifyTransitions(now: Date) {
        var current: [String: AgentActivity.State] = [:]
        for agent in agents { current[agent.id] = agent.state }

        for (id, old) in previousStates {
            let new = current[id]
            let agent = agents.first { $0.id == id }
            let name = agent?.name ?? "Your agent"

            if old == .working, new != .working {
                if new == .waiting {
                    if Prefs.notifyWaiting && LicenseManager.shared.isPro {
                        Notifier.send(title: "\(name) needs your input", body: agent?.detail ?? "", id: id + ":waiting")
                    }
                } else if Prefs.notifyDone {
                    let took = workingSince[id].map { " · " + Notifier.duration(now.timeIntervalSince($0)) } ?? ""
                    Notifier.send(title: "\(name) finished\(took)", body: agent?.detail ?? "Your Mac can sleep now.", id: id + ":done")
                }
                ActivityLog.shared.add(new == .waiting ? "\(name) is waiting for your input" : "\(name) finished")
                workingSince[id] = nil
            }
        }
        for (id, state) in current where state == .working && workingSince[id] == nil {
            workingSince[id] = now
        }
        workingSince = workingSince.filter { current[$0.key] != nil }
        previousStates = current
    }
}

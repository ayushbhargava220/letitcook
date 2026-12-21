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
    /// The agent finished, but we stay awake a few minutes so a follow-up prompt lands on an awake Mac.
    @Published private(set) var coolingDown = false
    @Published var lastError: String?

    let helper: HelperClient
    private let monitor = AgentMonitor()

    private var timer: Timer?
    private var lastRenewal = Date.distantPast
    private var previousStates: [String: AgentActivity.State] = [:]
    private var workingSince: [String: Date] = [:]
    private var batteryAtStart: [String: Int] = [:]
    private var stuckNotified: [String: Date] = [:]   // agent id -> the `since` we alerted for
    private var lastWorkingAt: Date?
    private var wasLidClosed = false
    private var appNapToken: NSObjectProtocol?
    private var applying = false                 // one helper call at a time

    private let tickInterval: TimeInterval = 5
    private let renewEvery: TimeInterval = 30   // lease is 90s, so two missed renewals still hold
    private let stuckAfter: TimeInterval = 30 * 60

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

        // Cool-down: after the last agent stops, stay awake a few minutes (lid open only)
        // so a quick follow-up prompt doesn't land on a sleeping Mac.
        if isWorking { lastWorkingAt = now }
        let cooldown = TimeInterval(max(0, Prefs.cooldownMinutes)) * 60
        let inCooldown = !isWorking && holding && cooldown > 0 && !system.lidClosed
            && (lastWorkingAt.map { now.timeIntervalSince($0) < cooldown } ?? false)
        if inCooldown && !coolingDown {
            ActivityLog.shared.add("Agent done: staying awake \(Prefs.cooldownMinutes) min for follow-ups")
        }
        coolingDown = inCooldown
        let active = isWorking || inCooldown

        notifyTransitions(now: now)
        notifyStuck(now: now)
        if !active { stopReason = nil }           // a new task starts with a clean slate
        else if let reason = cutoffReason(now: now), stopReason == nil {
            stopReason = reason
            Alerts.send(title: "letitcook stopped keeping your Mac awake", body: reason, phoneBody: reason,
                        id: "safety-stop", tags: ["warning"], priority: 4)
            ActivityLog.shared.add("Safety stop: \(reason)")
        }

        let shouldHold = Prefs.enabled
            && active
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
            coolingDown = false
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
                let folder = agent?.detail ?? ""
                let phoneFolder = Prefs.phoneIncludeFolder && !folder.isEmpty ? folder : ""
                if new == .waiting {
                    if Prefs.notifyWaiting {
                        Alerts.send(title: "\(name) needs your input", body: folder,
                                    phoneBody: phoneFolder.isEmpty ? "Open your Mac to answer it." : phoneFolder,
                                    id: id + ":waiting", tags: ["raising_hand"], priority: 4)
                    }
                } else if Prefs.notifyDone {
                    let summary = sessionSummary(id: id, now: now)
                    let macBody = [folder, summary].filter { !$0.isEmpty }.joined(separator: "\n")
                    let phoneBody = [phoneFolder, summary].filter { !$0.isEmpty }.joined(separator: "\n")
                    Alerts.send(title: "\(name) finished",
                                body: macBody.isEmpty ? "Your Mac can sleep now." : macBody,
                                phoneBody: phoneBody.isEmpty ? "Your Mac can sleep now." : phoneBody,
                                id: id + ":done", tags: ["white_check_mark"])
                }
                ActivityLog.shared.add(new == .waiting ? "\(name) is waiting for your input" : "\(name) finished")
                workingSince[id] = nil
                batteryAtStart[id] = nil
            }
        }
        for (id, state) in current where state == .working && workingSince[id] == nil {
            workingSince[id] = now
            batteryAtStart[id] = system.batteryPercent
        }
        workingSince = workingSince.filter { current[$0.key] != nil }
        batteryAtStart = batteryAtStart.filter { current[$0.key] != nil }
        previousStates = current
    }

    /// "Ran 42m · battery 81% → 64%" for the "finished" alert.
    private func sessionSummary(id: String, now: Date) -> String {
        var parts: [String] = []
        if let start = workingSince[id] {
            parts.append("Ran " + Notifier.duration(now.timeIntervalSince(start)))
        }
        if let before = batteryAtStart[id], let after = system.batteryPercent, before != after || !system.onAC {
            parts.append("battery \(before)% → \(after)%")
        }
        return parts.joined(separator: " · ")
    }

    /// Claude reports through hooks while it works. If a "working" session goes quiet for
    /// a long time it may be stuck (or running one very long command), so say so once.
    private func notifyStuck(now: Date) {
        for agent in agents where agent.source == .hook && agent.state == .working {
            let quiet = now.timeIntervalSince(agent.since)
            guard quiet >= stuckAfter, stuckNotified[agent.id] != agent.since else { continue }
            stuckNotified[agent.id] = agent.since
            guard Prefs.notifyStuck else { continue }
            let minutes = Int(quiet / 60)
            Alerts.send(title: "\(agent.name) has been quiet for \(minutes) min",
                        body: "It may be stuck, or running one long command. \(agent.detail)",
                        phoneBody: "It may be stuck, or running one long command.",
                        id: agent.id + ":stuck", tags: ["hourglass"], priority: 4)
            ActivityLog.shared.add("\(agent.name) quiet for \(minutes) min")
        }
        let ids = Set(agents.map(\.id))
        stuckNotified = stuckNotified.filter { ids.contains($0.key) }
    }
}

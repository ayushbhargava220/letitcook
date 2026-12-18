import Foundation

/// One AI agent we can see, from either source.
struct AgentActivity: Identifiable, Equatable {
    enum State: String { case working, waiting, idle }
    enum Source { case hook, process }

    let id: String          // "hook:<session>" or "proc:<pid>"
    let name: String        // "claude", "codex", "cursor-agent"
    let detail: String      // working directory or command
    var state: State
    let source: Source
    var since: Date
}

/// Detects whether an agent is actively working, two ways:
///
/// 1. **Claude Code hooks (precise).** Our hook script writes one small file per session:
///    `working` on prompt/tool use, `waiting` when Claude needs input, `idle` when it stops.
/// 2. **Process watch (fallback)** for Codex, Cursor's agent, or Claude without hooks:
///    the process exists and has used CPU recently. Agents spend long stretches waiting on
///    the model API with ~0% CPU, so activity counts as "working" for a grace window.
final class AgentMonitor {
    static let sessionsDir: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("LetItCook/sessions", isDirectory: true)
    }()

    /// Process names we treat as agents. Matched against the executable name and the
    /// script name for node-launched CLIs (e.g. `node /…/bin/claude`).
    var watchedNames: Set<String> = ["claude", "codex", "cursor-agent"]

    /// A process counts as working this long after it last used CPU.
    var processGrace: TimeInterval = 5 * 60
    /// Hook sessions not updated for this long are treated as stale (closed terminal, crash).
    var hookStaleAfter: TimeInterval = 6 * 60 * 60

    private var lastActive: [Int32: Date] = [:]
    private var firstSeen: [Int32: Date] = [:]

    func scan(now: Date = Date()) -> [AgentActivity] {
        let hooks = scanHookSessions(now: now)
        var result = hooks
        // If Claude reports via hooks, its process-level signal adds nothing but noise.
        let hasClaudeHooks = !hooks.isEmpty
        for proc in scanProcesses(now: now) where !(hasClaudeHooks && proc.name == "claude") {
            result.append(proc)
        }
        return result
    }

    // MARK: - Hook sessions

    private func scanHookSessions(now: Date) -> [AgentActivity] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: Self.sessionsDir, includingPropertiesForKeys: nil) else {
            return []
        }
        var out: [AgentActivity] = []
        for file in files {
            // File format: "<state> <unix-time> <cwd…>"
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            let parts = text.trimmingCharacters(in: .whitespacesAndNewlines)
                .split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard parts.count >= 2, let ts = TimeInterval(parts[1]) else { continue }
            let updated = Date(timeIntervalSince1970: ts)
            if now.timeIntervalSince(updated) > hookStaleAfter {
                try? fm.removeItem(at: file)
                continue
            }
            let state: AgentActivity.State
            switch parts[0] {
            case "working": state = .working
            case "waiting": state = .waiting
            case "end":
                try? fm.removeItem(at: file)
                continue
            default: state = .idle
            }
            let cwd = parts.count > 2 ? String(parts[2]) : ""
            out.append(AgentActivity(
                id: "hook:" + file.lastPathComponent,
                name: "claude",
                detail: Self.shortPath(cwd),
                state: state,
                source: .hook,
                since: updated
            ))
        }
        return out
    }

    // MARK: - Processes

    private func scanProcesses(now: Date) -> [AgentActivity] {
        guard let output = Self.runPS() else { return [] }
        var seen = Set<Int32>()
        var out: [AgentActivity] = []

        for line in output.split(separator: "\n").dropFirst() {
            // columns: pid %cpu args…
            let cols = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard cols.count == 3, let pid = Int32(cols[0]), let cpu = Double(cols[1]) else { continue }
            let args = String(cols[2])
            guard let name = agentName(fromArgs: args) else { continue }

            seen.insert(pid)
            if firstSeen[pid] == nil { firstSeen[pid] = now }
            if cpu >= 1.0 { lastActive[pid] = now }

            let working = lastActive[pid].map { now.timeIntervalSince($0) <= processGrace } ?? false
            out.append(AgentActivity(
                id: "proc:\(pid)",
                name: name,
                detail: "pid \(pid)",
                state: working ? .working : .idle,
                source: .process,
                since: firstSeen[pid] ?? now
            ))
        }
        // Forget processes that have exited.
        lastActive = lastActive.filter { seen.contains($0.key) }
        firstSeen = firstSeen.filter { seen.contains($0.key) }
        return out
    }

    /// Looks at the executable and, for interpreters like node, the script after it.
    private func agentName(fromArgs args: String) -> String? {
        let tokens = args.split(separator: " ", maxSplits: 3).map { String($0) }
        for token in tokens.prefix(2) {
            let base = (token as NSString).lastPathComponent
            if watchedNames.contains(base) { return base }
            // Installers often run a versioned binary or a package path rather than the
            // bare name, e.g. ~/.local/share/claude/versions/2.1.0 or …/@openai/codex/bin/codex.js
            for (marker, name) in Self.pathMarkers where token.contains(marker) && watchedNames.contains(name) {
                return name
            }
        }
        return nil
    }

    private static let pathMarkers: [(String, String)] = [
        ("/claude/versions/", "claude"),
        ("/@anthropic-ai/claude-code/", "claude"),
        ("/@openai/codex/", "codex"),
        ("/cursor-agent/", "cursor-agent"),
    ]

    private static func runPS() -> String? {
        let p = Process()
        let pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        // -x includes processes without a controlling terminal; only the current user's.
        p.arguments = ["-x", "-o", "pid=,%cpu=,args=", "-U", NSUserName()]
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        // Header-less output; prepend a dummy header so `dropFirst()` above stays uniform.
        return "header\n" + (String(data: data, encoding: .utf8) ?? "")
    }

    static func shortPath(_ path: String) -> String {
        let home = NSHomeDirectory()
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }
}

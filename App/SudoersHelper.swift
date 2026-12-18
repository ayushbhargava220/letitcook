import Foundation

/// "No Developer ID" mode (beta builds without the $99 Apple programme).
///
/// Instead of a launchd daemon, setup asks for the admin password once and installs
/// /etc/sudoers.d/letitcook, allowing exactly two commands without a password:
///     /usr/bin/pmset -a disablesleep 0
///     /usr/bin/pmset -a disablesleep 1
/// sudoers matches arguments literally, so nothing else is allowed.
///
/// Crash safety: a user LaunchAgent checks every 60 s and restores sleep if the
/// letitcook app is no longer running (also runs at login, covering reboots).
enum SudoersHelper {
    static let sudoersPath = "/etc/sudoers.d/letitcook"
    static let agentLabel = "com.letitcook.watchdog"
    static var agentURL: URL {
        URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/LaunchAgents/\(agentLabel).plist")
    }

    enum SetupError: LocalizedError {
        case badUsername, cancelled, failed(String)
        var errorDescription: String? {
            switch self {
            case .badUsername: return "Unsupported macOS username."
            case .cancelled: return "Setup was cancelled."
            case .failed(let msg): return msg
            }
        }
    }

    /// True when the rule exists and lets us run pmset without a password.
    static func isInstalled() -> Bool {
        guard FileManager.default.fileExists(atPath: sudoersPath) else { return false }
        // `sudo -n -l <cmd>` exits 0 only if this exact command is allowed without a password.
        return run("/usr/bin/sudo", ["-n", "-l", "/usr/bin/pmset", "-a", "disablesleep", "1"]) == 0
    }

    /// Shows the standard macOS admin-password dialog. Call off the main thread.
    static func install() throws {
        let user = NSUserName()
        guard user.range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) != nil else {
            throw SetupError.badUsername
        }
        let rule = SafetyChecks.sudoersRuleText   // the exact line shown to the user beforehand
        // Validate with visudo before moving into place: a broken sudoers file can lock out sudo.
        let script = """
        set -e
        tmp=$(mktemp /tmp/letitcook-sudoers.XXXXXX)
        printf '%s\\n' '\(rule)' > "$tmp"
        /usr/sbin/chown root:wheel "$tmp"
        /bin/chmod 0440 "$tmp"
        /usr/sbin/visudo -cf "$tmp" || { rm -f "$tmp"; exit 1; }
        /bin/mv -f "$tmp" '\(sudoersPath)'
        """
        try runAsAdmin(script)
        try installWatchdog()
    }

    static var isWatchdogInstalled: Bool { FileManager.default.fileExists(atPath: agentURL.path) }

    /// Removes every system change letitcook made: sleep restored, sudoers rule, watchdog,
    /// Claude Code hooks, hook script and session files. One admin prompt.
    static func removeEverything() throws {
        try? HookInstaller.uninstall()
        let fm = FileManager.default
        try? fm.removeItem(at: HookInstaller.scriptURL.deletingLastPathComponent())   // ~/.letitcook
        try? fm.removeItem(at: AgentMonitor.sessionsDir.deletingLastPathComponent())  // ~/Library/Application Support/LetItCook
        try uninstall()
    }

    static func uninstall() throws {
        _ = run("/usr/bin/sudo", ["-n", "/usr/bin/pmset", "-a", "disablesleep", "0"])
        try? removeWatchdog()
        try runAsAdmin("/bin/rm -f '\(sudoersPath)'")
    }

    static func setSleepDisabled(_ disabled: Bool) -> Bool {
        run("/usr/bin/sudo", ["-n", "/usr/bin/pmset", "-a", "disablesleep", disabled ? "1" : "0"]) == 0
            && isSleepDisabled() == disabled
    }

    static func isSleepDisabled() -> Bool {
        guard let out = capture("/usr/bin/pmset", ["-g"]) else { return false }
        for line in out.split(separator: "\n") {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            if parts.count >= 2, parts[0] == "SleepDisabled" { return parts[1] == "1" }
        }
        return false
    }

    // MARK: - Watchdog LaunchAgent

    private static func installWatchdog() throws {
        let check = "/usr/bin/pgrep -x LetItCook >/dev/null || /usr/bin/sudo -n /usr/bin/pmset -a disablesleep 0"
        let plist: [String: Any] = [
            "Label": agentLabel,
            "ProgramArguments": ["/bin/sh", "-c", check],
            "StartInterval": 60,
            "RunAtLoad": true,
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try FileManager.default.createDirectory(at: agentURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: agentURL, options: .atomic)
        let domain = "gui/\(getuid())"
        _ = run("/bin/launchctl", ["bootout", domain, agentURL.path])
        _ = run("/bin/launchctl", ["bootstrap", domain, agentURL.path])
    }

    private static func removeWatchdog() throws {
        _ = run("/bin/launchctl", ["bootout", "gui/\(getuid())", agentURL.path])
        if FileManager.default.fileExists(atPath: agentURL.path) {
            try FileManager.default.removeItem(at: agentURL)
        }
    }

    // MARK: - Process helpers

    private static func runAsAdmin(_ shell: String) throws {
        // Escape for an AppleScript string literal.
        let escaped = shell.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let source = "do shell script \"\(escaped)\" with prompt \"letitcook needs to allow two power commands (keep awake on / off).\" with administrator privileges"
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error {
            if (error[NSAppleScript.errorNumber] as? Int) == -128 { throw SetupError.cancelled }
            throw SetupError.failed(error[NSAppleScript.errorMessage] as? String ?? "Setup failed.")
        }
    }

    @discardableResult
    private static func run(_ path: String, _ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }

    private static func capture(_ path: String, _ args: [String]) -> String? {
        let p = Process()
        let pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8)
    }
}

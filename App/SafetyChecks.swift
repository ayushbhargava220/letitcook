import AppKit
import Foundation

/// Checks that make lid-closed use safe, shown in the welcome window and in Settings.
enum SafetyChecks {
    enum LockScreen: Equatable {
        case immediate          // password required as soon as the display sleeps
        case delayed(String)    // e.g. "after 5 minutes"
        case off
        case unknown
    }

    /// Reads the "require password after display sleep" setting.
    /// `sysadminctl -screenLock status` prints to stderr, e.g. "screenLock delay is immediate".
    /// On some macOS versions it needs admin rights; then we report `.unknown` and ask the user to check.
    static func lockScreen() -> LockScreen {
        let p = Process()
        let pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/sysadminctl")
        p.arguments = ["-screenLock", "status"]
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return .unknown }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let text = (String(data: data, encoding: .utf8) ?? "").lowercased()

        if text.contains("immediate") { return .immediate }
        if text.contains("screenlock is off") { return .off }
        if let range = text.range(of: #"delay is (\d+) seconds"#, options: .regularExpression) {
            let digits = text[range].filter(\.isNumber)
            if let secs = Int(digits) {
                return .delayed(secs >= 60 ? "after \(secs / 60) min" : "after \(secs) s")
            }
        }
        return .unknown
    }

    static func openLockScreenSettings() {
        let urls = [
            "x-apple.systempreferences:com.apple.Lock-Screen-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.security",
        ]
        for s in urls {
            if let url = URL(string: s), NSWorkspace.shared.open(url) { return }
        }
    }

    static func openNotificationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    /// The exact sudoers line letitcook installs, shown to the user before they enter a password.
    static var sudoersRuleText: String {
        "\(NSUserName()) ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1"
    }

    static let sourceURL = URL(string: "https://github.com/ayushbhargava220/letitcook-app")!
}

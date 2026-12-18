import Foundation

/// Adds letitcook's hooks to ~/.claude/settings.json (with a backup), and removes them.
/// Only touches entries whose command points at our script; everything else is preserved.
enum HookInstaller {
    static let scriptURL = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent(".letitcook/letitcook-hook.sh")
    static let settingsURL = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent(".claude/settings.json")

    /// Claude Code hook event -> state we record.
    private static let events: [(event: String, state: String, matcher: String?)] = [
        ("UserPromptSubmit", "working", nil),
        ("PreToolUse", "working", "*"),
        ("Notification", "waiting", nil),
        ("Stop", "idle", nil),
        ("SessionEnd", "end", nil),
    ]

    enum HookError: LocalizedError {
        case missingBundledScript, unreadableSettings
        var errorDescription: String? {
            switch self {
            case .missingBundledScript: return "The hook script is missing from the app bundle."
            case .unreadableSettings: return "~/.claude/settings.json isn't valid JSON, so it was left untouched."
            }
        }
    }

    static var isInstalled: Bool {
        guard let root = try? readSettings(), let hooks = root["hooks"] as? [String: Any] else { return false }
        return hooks.values.contains { entryContainsOurScript($0) }
    }

    static func install() throws {
        try installScript()
        var root = try readSettings()
        try backupSettings()

        var hooks = root["hooks"] as? [String: Any] ?? [:]
        for (event, state, matcher) in events {
            var groups = removingOurs(from: hooks[event] as? [[String: Any]] ?? [])
            var group: [String: Any] = [
                "hooks": [["type": "command", "command": "\"\(scriptURL.path)\" \(state)"]],
            ]
            if let matcher { group["matcher"] = matcher }
            groups.append(group)
            hooks[event] = groups
        }
        root["hooks"] = hooks
        try writeSettings(root)
    }

    static func uninstall() throws {
        var root = try readSettings()
        guard var hooks = root["hooks"] as? [String: Any] else { return }
        try backupSettings()
        for key in hooks.keys {
            let cleaned = removingOurs(from: hooks[key] as? [[String: Any]] ?? [])
            hooks[key] = cleaned.isEmpty ? nil : cleaned
        }
        root["hooks"] = hooks.isEmpty ? nil : hooks
        try writeSettings(root)
    }

    // MARK: - Private

    private static func installScript() throws {
        guard let bundled = Bundle.main.url(forResource: "letitcook-hook", withExtension: "sh") else {
            throw HookError.missingBundledScript
        }
        let fm = FileManager.default
        // Private folder: only this user can read or change the hook script.
        try fm.createDirectory(at: scriptURL.deletingLastPathComponent(), withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scriptURL.deletingLastPathComponent().path)
        if fm.fileExists(atPath: scriptURL.path) { try fm.removeItem(at: scriptURL) }
        try fm.copyItem(at: bundled, to: scriptURL)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scriptURL.path)
    }

    private static func readSettings() throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: settingsURL.path) else { return [:] }
        let data = try Data(contentsOf: settingsURL)
        if data.isEmpty { return [:] }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw HookError.unreadableSettings
        }
        return obj
    }

    private static func writeSettings(_ root: [String: Any]) throws {
        try FileManager.default.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: settingsURL, options: .atomic)
    }

    private static func backupSettings() throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: settingsURL.path) else { return }
        let backup = settingsURL.deletingPathExtension().appendingPathExtension("letitcook-backup.json")
        if fm.fileExists(atPath: backup.path) { try fm.removeItem(at: backup) }
        try fm.copyItem(at: settingsURL, to: backup)
    }

    private static func removingOurs(from groups: [[String: Any]]) -> [[String: Any]] {
        groups.compactMap { group in
            var g = group
            let inner = (g["hooks"] as? [[String: Any]] ?? []).filter {
                !(($0["command"] as? String)?.contains("letitcook-hook.sh") ?? false)
            }
            if inner.isEmpty { return nil }
            g["hooks"] = inner
            return g
        }
    }

    private static func entryContainsOurScript(_ value: Any) -> Bool {
        guard let groups = value as? [[String: Any]] else { return false }
        return groups.contains { group in
            (group["hooks"] as? [[String: Any]] ?? []).contains {
                ($0["command"] as? String)?.contains("letitcook-hook.sh") ?? false
            }
        }
    }
}

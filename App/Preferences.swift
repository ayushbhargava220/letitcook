import Foundation

/// User settings, stored in UserDefaults. Defaults are the safe choice.
enum Prefs {
    enum Key {
        static let enabled = "enabled"
        static let chargerOnly = "chargerOnly"
        static let minBattery = "minBattery"
        static let maxHours = "maxHours"
        static let stopWhenHot = "stopWhenHot"
        static let notifyDone = "notifyDone"
        static let notifyWaiting = "notifyWaiting"
        static let displayOffOnClose = "displayOffOnClose"
        static let watchCodex = "watchCodex"
        static let watchCursor = "watchCursor"
        static let autoCheckUpdates = "autoCheckUpdates"
        static let lastUpdateCheck = "lastUpdateCheck"
        static let lastNotifiedUpdate = "lastNotifiedUpdate"
        static let cooldownMinutes = "cooldownMinutes"
        static let notifyStuck = "notifyStuck"
        static let phoneEnabled = "phoneEnabled"
        static let phoneIncludeFolder = "phoneIncludeFolder"
        static let ntfyServer = "ntfyServer"
        static let ntfyTopic = "ntfyTopic"
    }

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            Key.enabled: true,
            Key.chargerOnly: false,
            Key.minBattery: 20,
            Key.maxHours: 8,
            Key.stopWhenHot: true,
            Key.notifyDone: true,
            Key.notifyWaiting: true,
            Key.displayOffOnClose: true,
            Key.watchCodex: true,
            Key.watchCursor: true,
            Key.autoCheckUpdates: true,
            Key.cooldownMinutes: 5,
            Key.notifyStuck: true,
            Key.phoneEnabled: false,
            Key.phoneIncludeFolder: false,
            Key.ntfyServer: "https://ntfy.sh",
        ])
    }

    private static var d: UserDefaults { .standard }
    static var enabled: Bool { d.bool(forKey: Key.enabled) }
    static var chargerOnly: Bool { d.bool(forKey: Key.chargerOnly) }
    static var minBattery: Int { d.integer(forKey: Key.minBattery) }
    static var maxHours: Int { d.integer(forKey: Key.maxHours) }
    static var stopWhenHot: Bool { d.bool(forKey: Key.stopWhenHot) }
    static var notifyDone: Bool { d.bool(forKey: Key.notifyDone) }
    static var notifyWaiting: Bool { d.bool(forKey: Key.notifyWaiting) }
    static var displayOffOnClose: Bool { d.bool(forKey: Key.displayOffOnClose) }
    static var watchCodex: Bool { d.bool(forKey: Key.watchCodex) }
    static var watchCursor: Bool { d.bool(forKey: Key.watchCursor) }
    static var autoCheckUpdates: Bool { d.bool(forKey: Key.autoCheckUpdates) }
    static var cooldownMinutes: Int { d.integer(forKey: Key.cooldownMinutes) }
    static var notifyStuck: Bool { d.bool(forKey: Key.notifyStuck) }
    static var phoneEnabled: Bool { d.bool(forKey: Key.phoneEnabled) }
    static var phoneIncludeFolder: Bool { d.bool(forKey: Key.phoneIncludeFolder) }
}

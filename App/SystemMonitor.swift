import Foundation
import IOKit
import IOKit.ps

/// Reads battery, power source, thermal state and lid (clamshell) state.
struct SystemSnapshot: Equatable {
    var batteryPercent: Int?        // nil on Macs without a battery
    var onAC: Bool
    var thermal: ProcessInfo.ThermalState
    var lidClosed: Bool

    var thermalLabel: String {
        switch thermal {
        case .nominal: return "Nominal"
        case .fair: return "Warm"
        case .serious: return "Hot"
        case .critical: return "Critical"
        @unknown default: return "Unknown"
        }
    }
}

enum SystemMonitor {
    static func snapshot() -> SystemSnapshot {
        let (percent, onAC) = battery()
        return SystemSnapshot(
            batteryPercent: percent,
            onAC: onAC,
            thermal: ProcessInfo.processInfo.thermalState,
            lidClosed: isLidClosed()
        )
    }

    private static func battery() -> (Int?, Bool) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return (nil, true) }

        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  (desc[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType
            else { continue }
            let current = desc[kIOPSCurrentCapacityKey] as? Int ?? 0
            let max = desc[kIOPSMaxCapacityKey] as? Int ?? 100
            let state = desc[kIOPSPowerSourceStateKey] as? String
            let percent = max > 0 ? Int((Double(current) / Double(max) * 100).rounded()) : nil
            return (percent, state == kIOPSACPowerValue)
        }
        return (nil, true) // desktop Mac
    }

    /// `AppleClamshellState` on IOPMrootDomain is true while the lid is closed.
    static func isLidClosed() -> Bool {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return false }
        defer { IOObjectRelease(root) }
        let value = IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue()
        return (value as? Bool) ?? false
    }

    /// Turns the display off now. With "Require password immediately" (the macOS default
    /// on recent versions) this also locks the Mac. Needs no admin rights.
    static func displaySleepNow() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        p.arguments = ["displaysleepnow"]
        try? p.run()
    }
}

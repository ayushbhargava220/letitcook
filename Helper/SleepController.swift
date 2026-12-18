import Foundation

/// Runs exactly two fixed pmset commands. Nothing user-supplied ever reaches Process.
final class SleepController {
    private let pmset = URL(fileURLWithPath: "/usr/bin/pmset")
    private let queue = DispatchQueue(label: "com.letitcook.helper.sleep")
    private var leaseTimer: DispatchSourceTimer?

    /// Disable sleep and (re)arm the lease. When the lease runs out, sleep is restored.
    func holdAwake(leaseSeconds: Int) -> Bool {
        let lease = min(max(leaseSeconds, 10), 600) // clamp: never trust the caller blindly
        return queue.sync {
            let ok = setSleepDisabled(true)
            armLease(seconds: lease)
            return ok
        }
    }

    func release() -> Bool {
        queue.sync {
            leaseTimer?.cancel()
            leaseTimer = nil
            return setSleepDisabled(false)
        }
    }

    func isSleepDisabled() -> Bool {
        queue.sync { readSleepDisabled() }
    }

    // MARK: - Private (always called on `queue`)

    private func armLease(seconds: Int) {
        leaseTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + .seconds(seconds))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            NSLog("letitcook-helper: lease expired, restoring sleep")
            _ = self.setSleepDisabled(false)
            self.leaseTimer = nil
        }
        timer.resume()
        leaseTimer = timer
    }

    @discardableResult
    private func setSleepDisabled(_ disabled: Bool) -> Bool {
        let status = run(["-a", "disablesleep", disabled ? "1" : "0"])
        return status == 0 && readSleepDisabled() == disabled
    }

    private func readSleepDisabled() -> Bool {
        // `pmset -g` prints a line like " SleepDisabled		1"
        guard let out = runCapturing(["-g"]) else { return false }
        for line in out.split(separator: "\n") {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            if parts.count >= 2, parts[0] == "SleepDisabled" {
                return parts[1] == "1"
            }
        }
        return false
    }

    private func run(_ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = pmset
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }

    private func runCapturing(_ args: [String]) -> String? {
        let p = Process()
        let pipe = Pipe()
        p.executableURL = pmset
        p.arguments = args
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8)
    }
}

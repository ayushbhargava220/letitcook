import Foundation

/// letitcook privileged helper (launchd daemon, runs as root).
///
/// Security model:
///  - Only accepts XPC connections from the letitcook app signed by our Team ID.
///  - Exposes four fixed operations (see HelperProtocol). No arguments are strings or paths.
///  - Every "keep awake" is a lease. If the app crashes or is force-quit, the lease expires
///    and normal sleep comes back without the app's help.
///  - On start (including every boot), sleep is reset to normal.

let helperVersion = "0.1.0"
let sleepController = SleepController()

final class HelperService: NSObject, HelperProtocol {
    func holdAwake(leaseSeconds: Int, reply: @escaping (Bool) -> Void) {
        reply(sleepController.holdAwake(leaseSeconds: leaseSeconds))
    }
    func release(reply: @escaping (Bool) -> Void) {
        reply(sleepController.release())
    }
    func status(reply: @escaping (Bool) -> Void) {
        reply(sleepController.isSleepDisabled())
    }
    func version(reply: @escaping (String) -> Void) {
        reply(helperVersion)
    }
}

final class ListenerDelegate: NSObject, NSXPCListenerDelegate {
    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: HelperProtocol.self)
        connection.exportedObject = HelperService()
        connection.resume()
        return true
    }
}

// Clean slate: never start life with sleep disabled (covers crashes and reboots).
_ = sleepController.release()

let listener = NSXPCListener(machServiceName: HelperConfig.machServiceName)
// The OS rejects any client whose signature doesn't match, using the audit token (not the PID).
listener.setConnectionCodeSigningRequirement(HelperConfig.requirement(forIdentifier: HelperConfig.appBundleID))
let delegate = ListenerDelegate()
listener.delegate = delegate
listener.resume()

// Restore sleep if launchd asks us to stop.
signal(SIGTERM, SIG_IGN)
let term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
term.setEventHandler {
    _ = sleepController.release()
    exit(0)
}
term.resume()

RunLoop.main.run()

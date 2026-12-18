import Foundation
import ServiceManagement

/// Controls lid-sleep through one of two backends:
///  - `.daemon`  (Developer ID builds): SMAppService launchd helper over XPC.
///  - `.sudoers` (beta builds without the $99 Apple programme): narrow sudoers rule.
/// Build with SWIFT_ACTIVE_COMPILATION_CONDITIONS = LETITCOOK_DEVELOPER_ID for `.daemon`.
@MainActor
final class HelperClient: ObservableObject {
    enum Mode { case daemon, sudoers }
    #if LETITCOOK_DEVELOPER_ID
    static let mode: Mode = .daemon
    #else
    static let mode: Mode = .sudoers
    #endif

    enum InstallState: Equatable {
        case notInstalled, needsApproval, ready, failed(String)
    }

    @Published private(set) var installState: InstallState = .notInstalled

    private let service = SMAppService.daemon(plistName: HelperConfig.daemonPlistName)
    private var connection: NSXPCConnection?

    init() { refreshInstallState() }

    func refreshInstallState() {
        if Self.mode == .sudoers {
            if case .failed = installState { return }   // keep the error visible until retry
            // Cheap path on every tick; the full `sudo -n -l` check only while not ready.
            if installState == .ready, FileManager.default.fileExists(atPath: SudoersHelper.sudoersPath) { return }
            installState = SudoersHelper.isInstalled() ? .ready : .notInstalled
            return
        }
        switch service.status {
        case .enabled: installState = .ready
        case .requiresApproval: installState = .needsApproval
        case .notRegistered, .notFound: installState = .notInstalled
        @unknown default: installState = .notInstalled
        }
    }

    /// Registers the launchd daemon. macOS then asks the user to approve it in
    /// System Settings › General › Login Items.
    func install() {
        if Self.mode == .sudoers {
            installState = .notInstalled
            Task.detached {
                do {
                    try SudoersHelper.install()
                    await MainActor.run { self.installState = .notInstalled; self.refreshInstallState() }
                } catch SudoersHelper.SetupError.cancelled {
                    // user closed the password dialog; nothing to show
                } catch {
                    await MainActor.run { self.installState = .failed(error.localizedDescription) }
                }
            }
            return
        }
        do {
            try service.register()
        } catch {
            // `register` throws when approval is pending; status tells us which case we're in.
            if service.status != .requiresApproval {
                installState = .failed(error.localizedDescription)
                return
            }
        }
        refreshInstallState()
        if installState == .needsApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    func uninstall() async {
        if Self.mode == .sudoers {
            await Task.detached { try? SudoersHelper.uninstall() }.value
            installState = .notInstalled
            refreshInstallState()
            return
        }
        _ = await release()
        connection?.invalidate()
        connection = nil
        try? await service.unregister()
        refreshInstallState()
    }

    func openApprovalSettings() { SMAppService.openSystemSettingsLoginItems() }

    // MARK: - XPC calls

    func holdAwake() async -> Bool {
        if Self.mode == .sudoers {
            return await Task.detached { SudoersHelper.setSleepDisabled(true) }.value
        }
        let ok: Bool? = await call { proxy, done in
            proxy.holdAwake(leaseSeconds: HelperConfig.leaseSeconds, reply: done)
        }
        return ok ?? false
    }

    func release() async -> Bool {
        if Self.mode == .sudoers {
            return await Task.detached { SudoersHelper.setSleepDisabled(false) }.value
        }
        let ok: Bool? = await call { proxy, done in proxy.release(reply: done) }
        return ok ?? false
    }

    func isSleepDisabled() async -> Bool {
        if Self.mode == .sudoers {
            return await Task.detached { SudoersHelper.isSleepDisabled() }.value
        }
        let on: Bool? = await call { proxy, done in proxy.status(reply: done) }
        return on ?? false
    }

    private func proxyConnection() -> NSXPCConnection {
        if let connection { return connection }
        let c = NSXPCConnection(machServiceName: HelperConfig.machServiceName, options: .privileged)
        c.remoteObjectInterface = NSXPCInterface(with: HelperProtocol.self)
        // Refuse to talk to anything that isn't *our* signed helper.
        c.setCodeSigningRequirement(HelperConfig.requirement(forIdentifier: HelperConfig.helperBundleID))
        c.invalidationHandler = { [weak self] in
            Task { @MainActor in self?.connection = nil }
        }
        c.resume()
        connection = c
        return c
    }

    /// Wraps a reply-based XPC call in async/await. Returns nil on any connection error.
    private func call<T>(_ body: @escaping (HelperProtocol, @escaping (T) -> Void) -> Void) async -> T? {
        guard installState == .ready else { return nil }
        let c = proxyConnection()
        return await withCheckedContinuation { (cont: CheckedContinuation<T?, Never>) in
            let once = ResumeOnce(cont)
            let proxy = c.remoteObjectProxyWithErrorHandler { error in
                NSLog("letitcook: helper XPC error: \(error.localizedDescription)")
                once.resume(nil)
            }
            guard let helper = proxy as? HelperProtocol else { once.resume(nil); return }
            body(helper) { value in once.resume(value) }
        }
    }
}

/// XPC can call both the error handler and the reply; make sure we resume exactly once.
private final class ResumeOnce<T>: @unchecked Sendable {
    private var cont: CheckedContinuation<T?, Never>?
    private let lock = NSLock()
    init(_ cont: CheckedContinuation<T?, Never>) { self.cont = cont }
    func resume(_ value: T?) {
        lock.lock(); defer { lock.unlock() }
        cont?.resume(returning: value)
        cont = nil
    }
}

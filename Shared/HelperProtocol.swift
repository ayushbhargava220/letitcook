import Foundation

/// Fixed identifiers shared by the app and the privileged helper.
enum HelperConfig {
    static let machServiceName = "com.letitcook.helper"
    static let daemonPlistName = "com.letitcook.helper.plist"
    static let appBundleID = "com.letitcook.app"
    static let helperBundleID = "com.letitcook.helper"

    /// >>> Replace with your Apple Developer Team ID (same as DEVELOPMENT_TEAM in project.yml). <<<
    static let teamID = "YOURTEAMID"

    /// Only a binary signed by *your* team with *this* identifier may talk to the other side.
    static func requirement(forIdentifier id: String) -> String {
        "identifier \"\(id)\" and anchor apple generic and certificate leaf[subject.OU] = \"\(teamID)\""
    }

    /// How long one "keep awake" request lasts. The app renews well before expiry;
    /// if the app dies, the helper restores normal sleep on its own.
    static let leaseSeconds: Int = 90
}

/// The *only* things the helper can do. No strings, paths or commands cross this boundary.
@objc protocol HelperProtocol {
    /// Disable lid/system sleep for `leaseSeconds`. Calling again renews the lease.
    func holdAwake(leaseSeconds: Int, reply: @escaping (Bool) -> Void)
    /// Restore normal sleep immediately.
    func release(reply: @escaping (Bool) -> Void)
    /// Whether SleepDisabled is currently set (read back from pmset, not cached).
    func status(reply: @escaping (Bool) -> Void)
    /// Helper build version, for update mismatch checks.
    func version(reply: @escaping (String) -> Void)
}

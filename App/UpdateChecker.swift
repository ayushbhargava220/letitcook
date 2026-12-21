import AppKit
import Foundation

/// Tells the user when a newer letitcook is out.
///
/// Once a day (and when you press "Check now") it asks GitHub for the latest release of
/// ayushbhargava220/letitcook. That is the only network request letitcook makes, it sends
/// nothing about you or your Mac (just the app version in the User-Agent), and you can turn
/// it off in Settings › General.
@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    struct Release: Equatable {
        let version: String
        let url: URL
        let notes: String
    }

    @Published private(set) var available: Release?
    @Published private(set) var lastChecked: Date?
    @Published private(set) var checking = false
    @Published private(set) var message: String?

    static let latestReleaseAPI = URL(string: "https://api.github.com/repos/ayushbhargava220/letitcook/releases/latest")!
    static let releasesPage = URL(string: "https://github.com/ayushbhargava220/letitcook/releases/latest")!

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    /// True when the app was installed with `brew install --cask`, so we can show the brew command.
    static var installedWithHomebrew: Bool {
        ["/opt/homebrew/Caskroom/letitcook", "/usr/local/Caskroom/letitcook"]
            .contains { FileManager.default.fileExists(atPath: $0) }
    }

    private let checkEvery: TimeInterval = 24 * 3600
    private var timer: Timer?

    private init() {}

    func start() {
        lastChecked = UserDefaults.standard.object(forKey: Prefs.Key.lastUpdateCheck) as? Date
        // Check once shortly after every launch (so the update pill is back after a restart),
        // then look every hour whether the daily check is due.
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            guard Prefs.autoCheckUpdates else { return }
            await self?.check(userInitiated: false)
        }
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkIfDue() }
        }
    }

    func checkIfDue() {
        guard Prefs.autoCheckUpdates else { return }
        if let last = lastChecked, Date().timeIntervalSince(last) < checkEvery { return }
        Task { await check(userInitiated: false) }
    }

    func check(userInitiated: Bool) async {
        guard !checking else { return }
        checking = true
        defer { checking = false }
        if userInitiated { message = nil }

        var request = URLRequest(url: Self.latestReleaseAPI,
                                 cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("letitcook/\(Self.currentVersion)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw URLError(.badServerResponse)
            }
            let release = try JSONDecoder().decode(GitHubRelease.self, from: data)

            let now = Date()
            lastChecked = now
            UserDefaults.standard.set(now, forKey: Prefs.Key.lastUpdateCheck)

            let latest = Self.clean(release.tag_name)
            if !release.draft, !release.prerelease, Self.isNewer(latest, than: Self.currentVersion) {
                let found = Release(version: latest,
                                    url: URL(string: release.html_url) ?? Self.releasesPage,
                                    notes: Self.shortNotes(release.body))
                available = found
                notifyOnce(found)
                if userInitiated { message = "letitcook \(latest) is available." }
            } else {
                available = nil
                if userInitiated { message = "You're on the latest version (\(Self.currentVersion))." }
            }
        } catch {
            // Stay quiet on automatic checks (offline, GitHub rate limit, etc.). We try again later.
            if userInitiated { message = "Couldn't check for updates. Check your internet connection and try again." }
        }
    }

    /// Opens the release page so the user can download the new version.
    func openDownload() {
        NSWorkspace.shared.open(available?.url ?? Self.releasesPage)
    }

    // MARK: - Helpers

    private struct GitHubRelease: Decodable {
        let tag_name: String
        let html_url: String
        let body: String?
        let draft: Bool
        let prerelease: Bool
    }

    /// One macOS notification per new version, never repeated.
    private func notifyOnce(_ release: Release) {
        let key = Prefs.Key.lastNotifiedUpdate
        guard UserDefaults.standard.string(forKey: key) != release.version else { return }
        UserDefaults.standard.set(release.version, forKey: key)
        let how = Self.installedWithHomebrew
            ? "Run: brew upgrade --cask letitcook"
            : "Open the letitcook menu to download it."
        Notifier.send(title: "letitcook \(release.version) is available", body: how, id: "update-\(release.version)")
    }

    /// "v0.2.0" -> "0.2.0", "0.3.0-beta.1" -> "0.3.0"
    nonisolated static func clean(_ tag: String) -> String {
        var s = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") { s.removeFirst() }
        if let dash = s.firstIndex(of: "-") { s = String(s[..<dash]) }
        return s
    }

    /// Compares dotted version numbers: 0.10.0 is newer than 0.9.2.
    nonisolated static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = clean(candidate).split(separator: ".").map { Int($0) ?? 0 }
        let b = clean(current).split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    /// First few non-empty lines of the release notes, for the menu.
    nonisolated static func shortNotes(_ body: String?) -> String {
        guard let body else { return "" }
        let lines = body
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            .prefix(3)
        return lines.joined(separator: "\n")
    }
}

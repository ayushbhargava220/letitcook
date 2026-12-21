import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

/// Optional phone notifications through ntfy (https://ntfy.sh), a free, open-source push app.
///
/// Off by default. When on, letitcook posts short status messages ("claude finished · 42m")
/// to a random, private ntfy topic that only this Mac and your phone know. Messages never
/// contain code, prompts or file contents, and the project folder only if you allow it.
@MainActor
final class PhoneNotifier: ObservableObject {
    static let shared = PhoneNotifier()

    @Published private(set) var sending = false
    @Published private(set) var lastResult: String?

    nonisolated static let defaultServer = "https://ntfy.sh"
    nonisolated static let setupGuide = URL(string: "https://docs.ntfy.sh/subscribe/phone/")!

    private init() {}

    // MARK: - Topic and server

    /// The private topic name, created once per Mac.
    nonisolated static func ensureTopic() -> String {
        if let t = UserDefaults.standard.string(forKey: Prefs.Key.ntfyTopic), !t.isEmpty { return t }
        return resetTopic()
    }

    /// Makes a new random topic (old subscriptions stop receiving alerts).
    @discardableResult
    nonisolated static func resetTopic() -> String {
        let alphabet = Array("abcdefghijkmnpqrstuvwxyz23456789")
        var rng = SystemRandomNumberGenerator()
        let suffix = String((0..<20).map { _ in alphabet[Int(rng.next() % UInt64(alphabet.count))] })
        let topic = "letitcook-" + suffix
        UserDefaults.standard.set(topic, forKey: Prefs.Key.ntfyTopic)
        return topic
    }

    nonisolated static var server: URL {
        let raw = (UserDefaults.standard.string(forKey: Prefs.Key.ntfyServer) ?? defaultServer)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: raw), let scheme = url.scheme?.lowercased(),
           scheme == "https" || scheme == "http", url.host != nil {
            return url
        }
        return URL(string: defaultServer)!
    }

    nonisolated static func subscribeURL(topic: String) -> URL {
        server.appendingPathComponent(topic)
    }

    // MARK: - Sending

    /// Sends one message. Returns true if the server accepted it.
    @discardableResult
    func send(title: String, message: String, tags: [String] = [], priority: Int = 3) async -> Bool {
        let topic = Self.ensureTopic()
        var payload: [String: Any] = [
            "topic": topic,
            "title": title,
            "message": message.isEmpty ? title : message,
            "priority": min(max(priority, 1), 5),
        ]
        if !tags.isEmpty { payload["tags"] = tags }

        var request = URLRequest(url: Self.server, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("letitcook/\(UpdateChecker.currentVersion)", forHTTPHeaderField: "User-Agent")
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            return (200..<300).contains(code)
        } catch {
            return false
        }
    }

    func sendTest() async {
        guard !sending else { return }
        sending = true
        defer { sending = false }
        let ok = await send(title: "letitcook is connected",
                            message: "You'll get a message here when an agent finishes or needs you.",
                            tags: ["white_check_mark"])
        lastResult = ok
            ? "Sent. Check your phone."
            : "Couldn't send. Check your internet connection and the server address."
    }

    // MARK: - QR code

    /// A crisp QR code image for the subscribe link.
    nonisolated static func qrImage(for text: String, size: CGFloat = 240) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scale = size / output.extent.width
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let rep = NSCIImageRep(ciImage: scaled)
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        return image
    }
}

/// Sends an alert to the Mac's Notification Center and, if turned on, to the phone.
@MainActor
enum Alerts {
    /// - Parameters:
    ///   - body: shown on the Mac (may include the project folder).
    ///   - phoneBody: shown on the phone (never includes the folder unless the user allowed it).
    static func send(title: String, body: String, phoneBody: String, id: String,
                     tags: [String] = [], priority: Int = 3) {
        Notifier.send(title: title, body: body, id: id)
        guard Prefs.phoneEnabled else { return }
        Task { await PhoneNotifier.shared.send(title: title, message: phoneBody, tags: tags, priority: priority) }
    }
}

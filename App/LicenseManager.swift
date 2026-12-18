import CryptoKit
import Foundation

/// Offline licence check. Keys are Ed25519-signed by the website's payment webhook
/// (see letitcook-site/api/_lib/license.js); the app only needs the public key.
///
/// Key format: LIC-<base64url(JSON payload)>.<base64url(signature)>
@MainActor
final class LicenseManager: ObservableObject {
    static let shared = LicenseManager()

    /// >>> Paste the public key printed by `npm run keys` in letitcook-site. <<<
    nonisolated static let publicKeyBase64 = "PASTE_PUBLIC_KEY_HERE"

    nonisolated static let buyURL = URL(string: "https://letitcook.app/#pricing")!

    struct License: Decodable, Equatable {
        let v: Int
        let p: String       // plan: "pro"
        let e: String       // buyer email
        let o: String       // order id
        let s: String       // "razorpay" | "paddle"
        let t: Int          // issued at (unix seconds)
    }

    @Published private(set) var license: License?
    var isPro: Bool { license?.p == "pro" }

    private let storageKey = "licenseKey"

    private init() {
        if let saved = UserDefaults.standard.string(forKey: storageKey) {
            license = Self.verify(saved)
        }
    }

    /// Returns nil on success, or a message to show the user.
    func activate(_ input: String) -> String? {
        let key = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let verified = Self.verify(key) else {
            return "That key isn't valid. Copy the whole key from your email, starting with LIC-."
        }
        UserDefaults.standard.set(key, forKey: storageKey)
        license = verified
        return nil
    }

    func deactivate() {
        UserDefaults.standard.removeObject(forKey: storageKey)
        license = nil
    }

    nonisolated static func verify(_ key: String) -> License? {
        guard key.hasPrefix("LIC-") else { return nil }
        let parts = key.dropFirst(4).split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let payload = Data(base64URL: String(parts[0])),
              let signature = Data(base64URL: String(parts[1])),
              let rawKey = Data(base64Encoded: publicKeyBase64),
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: rawKey),
              publicKey.isValidSignature(signature, for: payload),
              let license = try? JSONDecoder().decode(License.self, from: payload)
        else { return nil }
        return license
    }
}

extension Data {
    /// Decodes base64url (RFC 4648 §5) without padding.
    init?(base64URL string: String) {
        var s = string.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s.append("=") }
        self.init(base64Encoded: s)
    }
}

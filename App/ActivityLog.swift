import Foundation

/// A short, local-only record of what letitcook did, so users can see exactly when it
/// held the Mac awake and why it let go. Kept in memory and in UserDefaults (last 100 entries).
/// Never contains code, prompts or terminal output.
@MainActor
final class ActivityLog: ObservableObject {
    static let shared = ActivityLog()

    struct Entry: Identifiable, Codable, Equatable {
        let id: UUID
        let date: Date
        let text: String
    }

    @Published private(set) var entries: [Entry] = []

    private let key = "activityLog"
    private let maxEntries = 100

    private init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([Entry].self, from: data) {
            entries = saved
        }
    }

    func add(_ text: String) {
        entries.insert(Entry(id: UUID(), date: Date(), text: text), at: 0)
        if entries.count > maxEntries { entries.removeLast(entries.count - maxEntries) }
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    func clear() {
        entries = []
        UserDefaults.standard.removeObject(forKey: key)
    }

    static func time(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = Calendar.current.isDateInToday(date) ? "HH:mm" : "d MMM HH:mm"
        return f.string(from: date)
    }
}

import Foundation

/// The lot-mode shortlist: plates scanned one after another at a dealer or a
/// car market, newest first. Same value-type pattern as `SearchHistoryStore`
/// (mutators return a new value; the caller saves).
struct LotStore: Codable, Equatable {
    private static let key = "il.misparrechev.lot"
    static let maxEntries = 30

    struct Entry: Codable, Identifiable, Equatable {
        let plate: Int
        let addedAt: Date
        var id: Int { plate }
    }

    private(set) var entries: [Entry] = []

    static func load(defaults: UserDefaults = .standard) -> LotStore {
        guard let data = defaults.data(forKey: key),
              let store = try? JSONDecoder().decode(LotStore.self, from: data)
        else { return LotStore() }
        return store
    }

    func save(defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.key)
        }
    }

    func contains(_ plate: Int) -> Bool { entries.contains { $0.plate == plate } }

    /// Adds a plate to the top. A plate already in the list keeps its place.
    func adding(plate: Int, at date: Date = .now) -> LotStore {
        guard !contains(plate) else { return self }
        var next = self
        next.entries.insert(Entry(plate: plate, addedAt: date), at: 0)
        if next.entries.count > Self.maxEntries {
            next.entries = Array(next.entries.prefix(Self.maxEntries))
        }
        return next
    }

    func removing(plate: Int) -> LotStore {
        var next = self
        next.entries.removeAll { $0.plate == plate }
        return next
    }

    func clearing() -> LotStore {
        var next = self
        next.entries = []
        return next
    }
}

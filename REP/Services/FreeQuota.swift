import Foundation

/// The free plan's allowance: 2 new videos each calendar month, challenges
/// included. Answering a friend's challenge is always free (that's how REP
/// spreads), and publishing the same video again after an edit counts once.
enum FreeQuota {
    static let perMonth = 2
    private static let key = "rep.freeVideos"

    /// Is the allowance in force? Only when Pro is for sale and you're not Pro.
    @MainActor static var applies: Bool { Pro.shared.isAvailable && !Pro.shared.isPro }

    static func month(_ date: Date = .now) -> String {
        let c = Calendar.current.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
    }

    /// Video IDs counted this month.
    static func counted(_ date: Date = .now, defaults: UserDefaults = .standard) -> [String] {
        let all = defaults.dictionary(forKey: key) as? [String: [String]] ?? [:]
        return all[month(date)] ?? []
    }

    static func remaining(_ date: Date = .now, defaults: UserDefaults = .standard) -> Int {
        max(0, perMonth - counted(date, defaults: defaults).count)
    }

    /// May this video be published? Replies and already-counted videos always may.
    static func allows(_ id: UUID, isReply: Bool, date: Date = .now, defaults: UserDefaults = .standard) -> Bool {
        if isReply { return true }
        return counted(date, defaults: defaults).contains(id.uuidString) || remaining(date, defaults: defaults) > 0
    }

    /// Counts a published video. Keeps only the current month.
    static func record(_ id: UUID, isReply: Bool, date: Date = .now, defaults: UserDefaults = .standard) {
        guard !isReply else { return }
        var list = counted(date, defaults: defaults)
        guard !list.contains(id.uuidString) else { return }
        list.append(id.uuidString)
        defaults.set([month(date): list], forKey: key)
    }

    /// "Your free videos come back on January 1."
    static var resetLine: String {
        let cal = Calendar.current
        let start = cal.date(from: cal.dateComponents([.year, .month], from: .now)) ?? .now
        let next = cal.date(byAdding: .month, value: 1, to: start) ?? .now
        return "Your free videos come back on " + next.formatted(.dateTime.month(.wide).day()) + "."
    }
}

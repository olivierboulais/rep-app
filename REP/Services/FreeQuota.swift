import Foundation

/// The free version: 2 videos in all, challenges included. The first one gets
/// everything in Pro (no REP mark, every style) so people see what they'd pay
/// for. Answering a friend's challenge is always free and carries the REP mark,
/// since that's how REP spreads. Publishing the same video again counts once.
enum FreeQuota {
    static let allowance = 2
    private static let key = "rep.freeVideosAll"

    /// Is the allowance in force? Only when Pro is for sale and you're not Pro.
    @MainActor static var applies: Bool { Pro.shared.isAvailable && !Pro.shared.isPro }

    /// Video IDs counted so far.
    static func counted(defaults: UserDefaults = .standard) -> [String] {
        defaults.stringArray(forKey: key) ?? []
    }

    static func remaining(defaults: UserDefaults = .standard) -> Int {
        max(0, allowance - counted(defaults: defaults).count)
    }

    /// May this video be published? Replies and already-counted videos always may.
    static func allows(_ id: UUID, isReply: Bool, defaults: UserDefaults = .standard) -> Bool {
        if isReply { return true }
        return counted(defaults: defaults).contains(id.uuidString) || remaining(defaults: defaults) > 0
    }

    /// Is this the free first video that gets everything in Pro?
    static func isFirstVideo(_ id: UUID?, isReply: Bool = false, defaults: UserDefaults = .standard) -> Bool {
        guard !isReply else { return false }
        let list = counted(defaults: defaults)
        return list.isEmpty || (id != nil && list == [id!.uuidString])
    }

    /// Counts a published video.
    static func record(_ id: UUID, isReply: Bool, defaults: UserDefaults = .standard) {
        guard !isReply else { return }
        var list = counted(defaults: defaults)
        guard !list.contains(id.uuidString) else { return }
        list.append(id.uuidString)
        defaults.set(list, forKey: key)
    }
}

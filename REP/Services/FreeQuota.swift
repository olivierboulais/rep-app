import Foundation

/// The free version: unlimited videos with the REP mark, up to 20 seconds each.
/// The first video gets everything in Pro, full length and clean, so people see
/// what they'd pay for. Answering a friend's challenge is free like any other
/// video, with the same 20-second limit.
enum FreeQuota {
    static let maxSeconds: Double = 20
    private static let key = "rep.freeVideosAll"

    /// Are the free limits in force? Only when Pro is for sale and you're not Pro.
    @MainActor static var applies: Bool { Pro.shared.isAvailable && !Pro.shared.isPro }

    /// Video IDs published so far (used to find the first one).
    static func counted(defaults: UserDefaults = .standard) -> [String] {
        defaults.stringArray(forKey: key) ?? []
    }

    /// Is this the first video, the one that gets everything in Pro?
    /// Publishing it again after an edit keeps it first. Replies never are.
    static func isFirstVideo(_ id: UUID?, isReply: Bool = false, defaults: UserDefaults = .standard) -> Bool {
        guard !isReply else { return false }
        let list = counted(defaults: defaults)
        return list.isEmpty || (id != nil && list == [id!.uuidString])
    }

    /// Remembers a published video. Replies don't use up the first video.
    static func record(_ id: UUID, isReply: Bool, defaults: UserDefaults = .standard) {
        guard !isReply else { return }
        var list = counted(defaults: defaults)
        guard !list.contains(id.uuidString) else { return }
        list.append(id.uuidString)
        defaults.set(list, forKey: key)
    }

    /// Is this clip too long for the free version?
    static func isTooLong(_ duration: Double) -> Bool { duration > maxSeconds + 0.25 }

    /// The 20 seconds a free video keeps. It ends just after the last rep (or
    /// when a timed effort ends) so the video finishes on the final number;
    /// with nothing detected it's the first 20 seconds.
    static func window(for result: RepResult?, duration: Double) -> (start: Double, length: Double) {
        let len = min(maxSeconds, duration)
        var end = len
        if let r = result {
            if let last = r.repTimes.max() { end = last + 0.8 }
            else if let e = r.activeEnd { end = e + 0.5 }
        }
        end = min(duration, max(len, end))
        return (max(0, end - len), len)
    }

    /// "Keep the last 20 s" or "Keep the first 20 s".
    static func keepLabel(for result: RepResult?, duration: Double) -> String {
        window(for: result, duration: duration).start > 0.5 ? "Keep the last 20 s (the finish)" : "Keep the first 20 s"
    }
}

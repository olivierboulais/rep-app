import XCTest
@testable import REP

@MainActor
final class FreeQuotaTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() {
        defaults = UserDefaults(suiteName: "FreeQuotaTests")
        defaults.removePersistentDomain(forName: "FreeQuotaTests")
    }

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: y, month: m, day: d))!
    }

    func testTwoVideosAMonth() {
        let now = date(2026, 12, 9)
        let a = UUID(), b = UUID(), c = UUID()
        XCTAssertEqual(FreeQuota.remaining(now, defaults: defaults), 2)
        FreeQuota.record(a, isReply: false, date: now, defaults: defaults)
        FreeQuota.record(b, isReply: false, date: now, defaults: defaults)
        XCTAssertEqual(FreeQuota.remaining(now, defaults: defaults), 0)
        XCTAssertFalse(FreeQuota.allows(c, isReply: false, date: now, defaults: defaults))
    }

    func testRepublishingCountsOnce() {
        let now = date(2026, 12, 9), a = UUID()
        FreeQuota.record(a, isReply: false, date: now, defaults: defaults)
        FreeQuota.record(a, isReply: false, date: now, defaults: defaults)
        XCTAssertEqual(FreeQuota.remaining(now, defaults: defaults), 1)
        FreeQuota.record(UUID(), isReply: false, date: now, defaults: defaults)
        XCTAssertTrue(FreeQuota.allows(a, isReply: false, date: now, defaults: defaults))
    }

    func testRepliesAreFree() {
        let now = date(2026, 12, 9)
        FreeQuota.record(UUID(), isReply: false, date: now, defaults: defaults)
        FreeQuota.record(UUID(), isReply: false, date: now, defaults: defaults)
        let reply = UUID()
        XCTAssertTrue(FreeQuota.allows(reply, isReply: true, date: now, defaults: defaults))
        FreeQuota.record(reply, isReply: true, date: now, defaults: defaults)
        XCTAssertEqual(FreeQuota.counted(now, defaults: defaults).count, 2)
    }

    func testResetsNextMonth() {
        FreeQuota.record(UUID(), isReply: false, date: date(2026, 12, 30), defaults: defaults)
        FreeQuota.record(UUID(), isReply: false, date: date(2026, 12, 31), defaults: defaults)
        XCTAssertEqual(FreeQuota.remaining(date(2027, 1, 1), defaults: defaults), 2)
    }
}

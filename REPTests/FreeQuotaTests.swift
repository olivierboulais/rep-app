import XCTest
@testable import REP

final class FreeQuotaTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() {
        defaults = UserDefaults(suiteName: "FreeQuotaTests")
        defaults.removePersistentDomain(forName: "FreeQuotaTests")
    }

    func testTwoVideosInAll() {
        let a = UUID(), b = UUID(), c = UUID()
        XCTAssertEqual(FreeQuota.remaining(defaults: defaults), 2)
        FreeQuota.record(a, isReply: false, defaults: defaults)
        FreeQuota.record(b, isReply: false, defaults: defaults)
        XCTAssertEqual(FreeQuota.remaining(defaults: defaults), 0)
        XCTAssertFalse(FreeQuota.allows(c, isReply: false, defaults: defaults))
    }

    func testRepublishingCountsOnce() {
        let a = UUID()
        FreeQuota.record(a, isReply: false, defaults: defaults)
        FreeQuota.record(a, isReply: false, defaults: defaults)
        XCTAssertEqual(FreeQuota.remaining(defaults: defaults), 1)
        FreeQuota.record(UUID(), isReply: false, defaults: defaults)
        XCTAssertTrue(FreeQuota.allows(a, isReply: false, defaults: defaults))
    }

    func testRepliesAreFreeAndNeverTheProFirstVideo() {
        FreeQuota.record(UUID(), isReply: false, defaults: defaults)
        FreeQuota.record(UUID(), isReply: false, defaults: defaults)
        let reply = UUID()
        XCTAssertTrue(FreeQuota.allows(reply, isReply: true, defaults: defaults))
        FreeQuota.record(reply, isReply: true, defaults: defaults)
        XCTAssertEqual(FreeQuota.counted(defaults: defaults).count, 2)
        defaults.removePersistentDomain(forName: "FreeQuotaTests")
        XCTAssertFalse(FreeQuota.isFirstVideo(reply, isReply: true, defaults: defaults))
    }

    func testFirstVideoStaysFirstWhenRepublished() {
        let a = UUID()
        XCTAssertTrue(FreeQuota.isFirstVideo(a, defaults: defaults))
        FreeQuota.record(a, isReply: false, defaults: defaults)
        XCTAssertTrue(FreeQuota.isFirstVideo(a, defaults: defaults))
        XCTAssertFalse(FreeQuota.isFirstVideo(UUID(), defaults: defaults))
    }
}

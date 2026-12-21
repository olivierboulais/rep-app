import XCTest
@testable import REP

final class FreeQuotaTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() {
        defaults = UserDefaults(suiteName: "FreeQuotaTests")
        defaults.removePersistentDomain(forName: "FreeQuotaTests")
    }

    func testFirstVideoStaysFirstWhenRepublished() {
        let a = UUID()
        XCTAssertTrue(FreeQuota.isFirstVideo(a, defaults: defaults))
        FreeQuota.record(a, isReply: false, defaults: defaults)
        FreeQuota.record(a, isReply: false, defaults: defaults)
        XCTAssertTrue(FreeQuota.isFirstVideo(a, defaults: defaults))
        XCTAssertFalse(FreeQuota.isFirstVideo(UUID(), defaults: defaults))
    }

    func testRepliesAreNeverTheFirstVideoAndDontUseItUp() {
        let reply = UUID()
        XCTAssertFalse(FreeQuota.isFirstVideo(reply, isReply: true, defaults: defaults))
        FreeQuota.record(reply, isReply: true, defaults: defaults)
        XCTAssertTrue(FreeQuota.isFirstVideo(UUID(), defaults: defaults))
    }

    func testShortClipsAreFine() {
        XCTAssertFalse(FreeQuota.isTooLong(20))
        XCTAssertFalse(FreeQuota.isTooLong(20.2))
        XCTAssertTrue(FreeQuota.isTooLong(34))
    }

    func testWindowEndsOnTheLastRep() {
        var r = RepResult(); r.unit = .reps
        r.repTimes = [3, 6, 9, 12, 15, 18, 21, 24, 27, 30]
        let w = FreeQuota.window(for: r, duration: 40)
        XCTAssertEqual(w.length, 20)
        XCTAssertEqual(w.start + w.length, 30.8, accuracy: 0.01)
        XCTAssertTrue(FreeQuota.keepLabel(for: r, duration: 40).contains("last"))
    }

    func testWindowWithoutRepsKeepsTheStart() {
        let w = FreeQuota.window(for: RepResult(), duration: 45)
        XCTAssertEqual(w.start, 0)
        XCTAssertEqual(w.length, 20)
    }

    func testWindowStaysInsideTheClip() {
        var r = RepResult(); r.repTimes = [5, 10]
        let w = FreeQuota.window(for: r, duration: 30)
        XCTAssertEqual(w.start, 0)
        XCTAssertEqual(w.length, 20)
    }
}

import XCTest
@testable import HRBridge

final class HeartbeatUploaderTests: XCTestCase {
    func testPlaceholdersReplaced() {
        let u = HeartbeatUploader.buildURL(template: "https://example.test/webhook/abc?t=TOKEN&n={n}&m={m}", n: 7, m: 0)
        XCTAssertEqual(u?.absoluteString, "https://example.test/webhook/abc?t=TOKEN&n=7&m=0&src=hrbridge")
    }

    func testQueryAppendedWhenNoPlaceholders() {
        let u = HeartbeatUploader.buildURL(template: "https://example.test/webhook/abc?t=TOKEN", n: 3, m: 12)
        XCTAssertEqual(u?.absoluteString, "https://example.test/webhook/abc?t=TOKEN&n=3&m=12&src=hrbridge")
    }

    func testExistingNAndMReplaced() {
        let u = HeartbeatUploader.buildURL(template: "https://example.test/h?n=1&t=X&m=99", n: 5, m: 2)
        XCTAssertEqual(u?.absoluteString, "https://example.test/h?t=X&n=5&m=2&src=hrbridge")
    }

    func testExistingSrcOverwritten() {
        let u = HeartbeatUploader.buildURL(template: "https://example.test/h?t=X&src=shortcut&n={n}&m={m}", n: 1, m: 0)
        XCTAssertEqual(u?.absoluteString, "https://example.test/h?t=X&n=1&m=0&src=hrbridge")
    }

    func testRejectsHttpAndEmpty() {
        XCTAssertNil(HeartbeatUploader.buildURL(template: "http://example.test/h?t=X", n: 1, m: 0))
        XCTAssertNil(HeartbeatUploader.buildURL(template: "   ", n: 1, m: 0))
        XCTAssertNil(HeartbeatUploader.buildURL(template: "bukan url", n: 1, m: 0))
    }

    func testHostDoesNotExposeQuery() {
        XCTAssertEqual(HeartbeatUploader.host(of: "https://example.test/w?t=SECRET&n={n}"), "example.test")
    }
}

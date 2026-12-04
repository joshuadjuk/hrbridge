import XCTest
@testable import HRBridge

final class HeartRateParserTests: XCTestCase {
    private func hex(_ s: String) -> Data {
        Data(s.split(separator: " ").map { UInt8($0, radix: 16)! })
    }

    func testRealWatchData90() {
        let m = HeartRateParser.parse(hex("06 5A"))
        XCTAssertEqual(m?.bpm, 90)
        XCTAssertEqual(m?.contactSupported, true)
        XCTAssertEqual(m?.contactDetected, true)
        XCTAssertEqual(m?.contact, true)
        XCTAssertNil(m?.energyExpended)
        XCTAssertEqual(m?.rrIntervalsMs, [])
    }

    func testRealWatchData88() {
        let m = HeartRateParser.parse(hex("06 58"))
        XCTAssertEqual(m?.bpm, 88)
        XCTAssertEqual(m?.contactDetected, true)
    }

    func testContactSupportedNoContact() {
        let m = HeartRateParser.parse(hex("04 48"))
        XCTAssertEqual(m?.bpm, 72)
        XCTAssertEqual(m?.contactSupported, true)
        XCTAssertEqual(m?.contactDetected, false)
        XCTAssertEqual(m?.contact, false)
    }

    func testContactNotSupported() {
        let m = HeartRateParser.parse(hex("00 48"))
        XCTAssertEqual(m?.bpm, 72)
        XCTAssertEqual(m?.contactSupported, false)
        XCTAssertEqual(m?.contactDetected, false)
        XCTAssertNil(m?.contact)
    }

    func testContactBit1OnlyMeansNotSupported() {
        let m = HeartRateParser.parse(hex("02 48"))
        XCTAssertEqual(m?.contactSupported, false)
        XCTAssertEqual(m?.contactDetected, false)
    }

    func testUInt16Format() {
        let m = HeartRateParser.parse(hex("01 2C 01"))
        XCTAssertEqual(m?.bpm, 300)
        XCTAssertEqual(m?.contactDetected, false)
    }

    func testUInt16TooShort() {
        XCTAssertNil(HeartRateParser.parse(hex("01 2C")))
    }

    func testRRInterval() {
        let m = HeartRateParser.parse(hex("16 50 00 04"))
        XCTAssertEqual(m?.bpm, 80)
        XCTAssertEqual(m?.contactDetected, true)
        XCTAssertEqual(m?.rrIntervalsMs, [1000.0])
    }

    func testEnergyAndMultipleRR() {
        // flags 0x18: energy + RR, UINT8. energy 0x0102 = 258 kJ, RR 512 -> 500 ms, 1024 -> 1000 ms
        let m = HeartRateParser.parse(hex("18 46 02 01 00 02 00 04"))
        XCTAssertEqual(m?.bpm, 70)
        XCTAssertEqual(m?.energyExpended, 258)
        XCTAssertEqual(m?.rrIntervalsMs, [500.0, 1000.0])
    }

    func testTooShort() {
        XCTAssertNil(HeartRateParser.parse(hex("06")))
        XCTAssertNil(HeartRateParser.parse(Data()))
    }

    func testHex() {
        XCTAssertEqual(HeartRateParser.hex(hex("06 5A")), "06 5A")
    }
}

final class SampleStoreTests: XCTestCase {
    private var dir: URL!
    private var defaults: UserDefaults!
    private var suite: String!
    private let tz = TimeZone(secondsFromGMT: 7 * 3600)!

    override func setUp() {
        super.setUp()
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        suite = "test-" + UUID().uuidString
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    /// 2026-12-04T23:44:05.250+07:00
    private func sampleDate() -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let base = cal.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 16, minute: 44, second: 5))!
        return base.addingTimeInterval(0.25)
    }

    private func m(_ bpm: Int, contactSupported: Bool = true) -> HRMeasurement {
        HRMeasurement(bpm: bpm, contactSupported: contactSupported, contactDetected: contactSupported,
                      energyExpended: nil, rrIntervalsMs: [])
    }

    private func lines(_ url: URL) throws -> [String] {
        try String(contentsOf: url, encoding: .utf8).split(separator: "\n").map(String.init)
    }

    func testTimestampFormat() {
        XCTAssertEqual(TimeFormat.iso8601(sampleDate(), timeZone: tz), "2026-12-04T23:44:05.250+07:00")
        XCTAssertEqual(TimeFormat.dayKey(sampleDate(), timeZone: tz), "2026-12-04")
        XCTAssertEqual(TimeFormat.dayKey(sampleDate(), timeZone: TimeZone(secondsFromGMT: 0)!), "2026-12-04")
        XCTAssertEqual(TimeFormat.dayKey(sampleDate().addingTimeInterval(3600), timeZone: tz), "2026-12-05")
    }

    func testAppendWritesJSONLines() throws {
        let store = SampleStore(baseDir: dir, defaults: defaults, timeZone: tz)
        let d = sampleDate()
        let r1 = try store.append(m(90), at: d)
        let r2 = try store.append(m(72, contactSupported: false), at: d.addingTimeInterval(2))
        XCTAssertEqual(r1.sample.seq, 1)
        XCTAssertEqual(r2.sample.seq, 2)
        XCTAssertEqual(r2.todayCount, 2)

        let url = dir.appendingPathComponent("data/hr-2026-12-04.jsonl")
        let l = try lines(url)
        XCTAssertEqual(l.count, 2)
        XCTAssertEqual(l[0], #"{"bpm":90,"contact":true,"rr":[],"seq":1,"ts":"2026-12-04T23:44:05.250+07:00"}"#)
        XCTAssertTrue(l[1].contains(#""contact":null"#))

        let decoded = try JSONDecoder().decode(Sample.self, from: Data(l[1].utf8))
        XCTAssertNil(decoded.contact)
        XCTAssertEqual(decoded.bpm, 72)
        XCTAssertEqual(store.todayCount(now: d), 2)
    }

    func testSeqContinuesFromDiskWhenDefaultsLost() throws {
        let d = sampleDate()
        do {
            let store = SampleStore(baseDir: dir, defaults: defaults, timeZone: tz)
            try store.append(m(90), at: d)
            try store.append(m(91), at: d)
            try store.append(m(92), at: d)
            store.flush()
        }
        let freshSuite = "test-" + UUID().uuidString
        let fresh = UserDefaults(suiteName: freshSuite)!
        defer { fresh.removePersistentDomain(forName: freshSuite) }
        let store2 = SampleStore(baseDir: dir, defaults: fresh, timeZone: tz)
        let r = try store2.append(m(93), at: d)
        XCTAssertEqual(r.sample.seq, 4)
        XCTAssertEqual(r.todayCount, 4)
    }

    func testRecoversFromTruncatedLine() throws {
        let d = sampleDate()
        let dataDir = dir.appendingPathComponent("data", isDirectory: true)
        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        let url = dataDir.appendingPathComponent("hr-2026-12-04.jsonl")
        let existing = #"{"bpm":80,"contact":true,"rr":[],"seq":7,"ts":"x"}"# + "\n" + #"{"bpm":8"#
        try existing.write(to: url, atomically: true, encoding: .utf8)

        let store = SampleStore(baseDir: dir, defaults: defaults, timeZone: tz)
        let r = try store.append(m(90), at: d)
        XCTAssertEqual(r.sample.seq, 8)
        let l = try lines(url)
        XCTAssertEqual(l.count, 3)
        XCTAssertEqual(l[1], #"{"bpm":8"#)
        XCTAssertTrue(l[2].hasPrefix(#"{"bpm":90"#))
    }

    func testDayRollover() throws {
        let store = SampleStore(baseDir: dir, defaults: defaults, timeZone: tz)
        let d = sampleDate()
        try store.append(m(90), at: d)
        let r = try store.append(m(91), at: d.addingTimeInterval(3600))
        XCTAssertEqual(r.todayCount, 1)
        XCTAssertEqual(r.sample.seq, 2)
        XCTAssertEqual(store.listFiles().map { $0.lastPathComponent },
                       ["hr-2026-12-04.jsonl", "hr-2026-12-05.jsonl"])
    }
}

import Foundation

/// Format waktu yang dipakai di seluruh app.
/// Timestamp selalu ISO 8601 dengan offset zona waktu, mis. 2026-12-04T23:44:05.185+07:00.
enum TimeFormat {
    private static let lock = NSLock()
    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    static func iso8601(_ date: Date, timeZone: TimeZone = .autoupdatingCurrent) -> String {
        lock.lock()
        defer { lock.unlock() }
        iso.timeZone = timeZone
        return iso.string(from: date)
    }

    /// Kunci hari lokal "YYYY-MM-DD" untuk nama file.
    static func dayKey(_ date: Date, timeZone: TimeZone = .autoupdatingCurrent) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    private static let clockFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    /// Jam untuk tampilan UI (dipanggil di main thread).
    static func clock(_ date: Date) -> String {
        clockFormatter.string(from: date)
    }
}

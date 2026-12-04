import Foundation

/// Menyimpan sampel ke `Documents/data/hr-YYYY-MM-DD.jsonl` (satu baris per sampel).
///
/// - Setiap sampel langsung di-`write` ke file (tidak di-buffer di memori), jadi
///   tidak hilang bila app dimatikan sistem. `synchronize()` dipanggil berkala.
/// - File memakai proteksi `.completeUntilFirstUserAuthentication` agar tetap bisa
///   ditulis saat layar terkunci (setelah unlock pertama sejak boot).
/// - Thread-safe: semua akses lewat serial queue internal.
final class SampleStore {
    static let shared = SampleStore()

    static var documentsDir: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private static let seqKey = "sampleSeq"
    private static let syncEvery = 15

    let dataDir: URL
    private let defaults: UserDefaults
    private let timeZone: TimeZone
    private let queue = DispatchQueue(label: "hrbridge.store")
    private let encoder: JSONEncoder

    private var handle: FileHandle?
    private var currentDay: String?
    private var count = 0
    private var seq = 0
    private var writesSinceSync = 0

    init(baseDir: URL = SampleStore.documentsDir,
         defaults: UserDefaults = .standard,
         timeZone: TimeZone = .autoupdatingCurrent) {
        self.dataDir = baseDir.appendingPathComponent("data", isDirectory: true)
        self.defaults = defaults
        self.timeZone = timeZone
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        self.encoder = enc
        try? Self.ensureDir(dataDir)
        // seq di UserDefaults bisa tertinggal bila app dimatikan; ambil maksimum dengan isi file.
        self.seq = max(defaults.integer(forKey: Self.seqKey), Self.lastSeqOnDisk(in: dataDir))
    }

    // MARK: - API

    /// Tulis satu sampel ke disk (sinkron). Mengembalikan sampel dan jumlah sampel hari ini.
    @discardableResult
    func append(_ m: HRMeasurement, at date: Date = Date()) throws -> (sample: Sample, todayCount: Int) {
        try queue.sync { try appendLocked(m, date: date) }
    }

    /// Jumlah sampel di file hari ini.
    func todayCount(now: Date = Date()) -> Int {
        queue.sync {
            let day = TimeFormat.dayKey(now, timeZone: timeZone)
            if day == currentDay { return count }
            return Self.countLines(fileURL(forDay: day))
        }
    }

    var lastSeq: Int { queue.sync { seq } }

    func fileURL(forDay day: String) -> URL {
        dataDir.appendingPathComponent("hr-\(day).jsonl")
    }

    func todayFileURL(now: Date = Date()) -> URL {
        fileURL(forDay: TimeFormat.dayKey(now, timeZone: timeZone))
    }

    /// Semua file data, urut nama (= urut tanggal).
    func listFiles() -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: dataDir, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.lastPathComponent.hasPrefix("hr-") && $0.pathExtension == "jsonl" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Paksa data ke disk (mis. saat app masuk background).
    func flush() {
        queue.sync {
            try? handle?.synchronize()
            writesSinceSync = 0
        }
    }

    // MARK: - Internal

    private func appendLocked(_ m: HRMeasurement, date: Date) throws -> (sample: Sample, todayCount: Int) {
        let day = TimeFormat.dayKey(date, timeZone: timeZone)
        if handle == nil || day != currentDay {
            try openFile(day: day)
        }
        guard let h = handle else { throw CocoaError(.fileWriteUnknown) }

        let next = seq + 1
        let sample = Sample(ts: TimeFormat.iso8601(date, timeZone: timeZone),
                            bpm: m.bpm,
                            contact: m.contact,
                            rr: m.rrIntervalsMs,
                            seq: next)
        var line = try encoder.encode(sample)
        line.append(0x0A)
        do {
            try h.write(contentsOf: line)
        } catch {
            closeHandle()
            throw error
        }
        seq = next
        count += 1
        defaults.set(seq, forKey: Self.seqKey)

        writesSinceSync += 1
        if writesSinceSync >= Self.syncEvery {
            try? h.synchronize()
            writesSinceSync = 0
        }
        return (sample, count)
    }

    private func openFile(day: String) throws {
        closeHandle()
        try Self.ensureDir(dataDir)
        let url = fileURL(forDay: day)
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            fm.createFile(atPath: url.path, contents: nil,
                          attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        }
        let h = try FileHandle(forUpdating: url)
        let end = try h.seekToEnd()
        if end > 0 {
            // Bila app mati di tengah penulisan, baris terakhir bisa terpotong:
            // tambahkan newline agar sampel berikutnya tetap di baris sendiri.
            try h.seek(toOffset: end - 1)
            let last = try h.read(upToCount: 1)
            _ = try h.seekToEnd()
            if last != Data([0x0A]) {
                try h.write(contentsOf: Data([0x0A]))
            }
        }
        handle = h
        currentDay = day
        count = Self.countLines(url)
        writesSinceSync = 0
    }

    private func closeHandle() {
        if let h = handle {
            try? h.synchronize()
            try? h.close()
        }
        handle = nil
    }

    private static func ensureDir(_ dir: URL) throws {
        try FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
    }

    /// Jumlah baris lengkap (berakhir newline) di file.
    static func countLines(_ url: URL) -> Int {
        guard let data = try? Data(contentsOf: url) else { return 0 }
        return data.withUnsafeBytes { raw -> Int in
            var n = 0
            for byte in raw where byte == 0x0A { n += 1 }
            return n
        }
    }

    /// seq terbesar dari baris terakhir yang valid di file terbaru.
    static func lastSeqOnDisk(in dir: URL) -> Int {
        let fm = FileManager.default
        let files = ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("hr-") && $0.pathExtension == "jsonl" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        let decoder = JSONDecoder()
        for url in files {
            guard let h = try? FileHandle(forReadingFrom: url) else { continue }
            defer { try? h.close() }
            guard let size = try? h.seekToEnd() else { continue }
            let tail: UInt64 = 8192
            let start = size > tail ? size - tail : 0
            guard (try? h.seek(toOffset: start)) != nil,
                  let data = try? h.readToEnd() else { continue }
            let lines = data.split(separator: 0x0A)
            for line in lines.reversed() {
                if let s = try? decoder.decode(Sample.self, from: Data(line)) {
                    return s.seq
                }
            }
        }
        return 0
    }
}

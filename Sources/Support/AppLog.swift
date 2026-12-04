import Foundation

/// Logger sederhana: 500 baris terakhir di memori (untuk UI) + append ke
/// `Documents/logs/app-YYYY-MM-DD.log`. Supaya user bisa mengirim log saat
/// debugging tanpa Xcode.
final class AppLog: ObservableObject {
    static let shared = AppLog()

    @Published private(set) var lines: [String] = []

    let logDir: URL
    private let maxLines = 500
    private let queue = DispatchQueue(label: "hrbridge.log")

    init(baseDir: URL = SampleStore.documentsDir) {
        logDir = baseDir.appendingPathComponent("logs", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: logDir, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        // Muat ekor log hari ini supaya riwayat terlihat setelah app dihidupkan ulang.
        if let text = try? String(contentsOf: fileURL(for: Date()), encoding: .utf8) {
            lines = Array(text.split(separator: "\n").suffix(maxLines).map(String.init))
        }
    }

    func log(_ message: String) {
        let now = Date()
        let line = "\(TimeFormat.iso8601(now)) \(message)"
        #if DEBUG
        print(line)
        #endif
        queue.async { [weak self] in
            self?.write(line, date: now)
        }
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.lines.append(line)
            if self.lines.count > self.maxLines {
                self.lines.removeFirst(self.lines.count - self.maxLines)
            }
        }
    }

    func fileURL(for date: Date) -> URL {
        logDir.appendingPathComponent("app-\(TimeFormat.dayKey(date)).log")
    }

    func listFiles() -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: logDir, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.pathExtension == "log" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func write(_ line: String, date: Date) {
        let url = fileURL(for: date)
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            fm.createFile(atPath: url.path, contents: nil,
                          attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        }
        guard let h = try? FileHandle(forWritingTo: url) else { return }
        defer { try? h.close() }
        _ = try? h.seekToEnd()
        try? h.write(contentsOf: Data((line + "\n").utf8))
    }
}

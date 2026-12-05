import Foundation
import UIKit

/// Mengirim heartbeat ke webhook dead man's switch (n8n), menggantikan Shortcut iPhone "xwatch".
///
/// Format sama dengan Shortcut: request GET dengan
/// - `n` = jumlah sampel HR valid dalam `windowMinutes` terakhir,
/// - `m` = umur sampel HR valid terakhir dalam menit (99999 bila belum pernah ada),
/// - token validasi: sudah ada di URL yang ditempel user.
///
/// URL (termasuk token) TIDAK disimpan di kode/repo; user menempelkannya di layar pengaturan.
/// Placeholder `{n}` dan `{m}` di URL diganti nilai; bila tidak ada, `n` & `m` ditambahkan
/// sebagai query parameter.
///
/// Sampel dianggap "valid" (tanda hidup) bila bpm > 0 dan sensor contact tidak `false`.
/// Lihat docs/07-deadman-heartbeat.md.
final class HeartbeatUploader: ObservableObject, Uploader {
    static let shared = HeartbeatUploader()

    static let windowMinutes: Double = 180
    /// Jarak minimum antar-heartbeat. Jam mengukur tiap 5 menit; satu burst = satu heartbeat.
    static let minInterval: TimeInterval = 4 * 60
    /// Setelah gagal, coba lagi paling cepat setelah ini (pada sampel berikutnya).
    static let retryInterval: TimeInterval = 60

    private static let urlKey = "heartbeatURL"
    private static let enabledKey = "heartbeatEnabled"
    private static let lastAliveKey = "heartbeatLastAlive"

    // MARK: State untuk UI (main thread)
    @Published private(set) var urlString: String
    @Published private(set) var enabled: Bool
    @Published private(set) var lastSentAt: Date?
    @Published private(set) var lastResult: String?

    // MARK: State internal (queue)
    private let queue = DispatchQueue(label: "hrbridge.heartbeat")
    private let defaults: UserDefaults
    private let session: URLSession
    private let log = AppLog.shared
    private var aliveTimes: [Date] = []
    private var lastAlive: Date?
    private var lastAttempt: Date?
    private var lastSuccess: Date?
    private var inFlight = false
    private var cfgURL: String
    private var cfgEnabled: Bool

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let url = defaults.string(forKey: Self.urlKey) ?? ""
        let on = defaults.bool(forKey: Self.enabledKey)
        urlString = url
        enabled = on
        cfgURL = url
        cfgEnabled = on
        lastAlive = defaults.object(forKey: Self.lastAliveKey) as? Date
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 20
        cfg.timeoutIntervalForResource = 30
        cfg.waitsForConnectivity = false
        session = URLSession(configuration: cfg)
    }

    // MARK: - Pengaturan (main thread)

    func configure(url: String, enabled: Bool) {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        defaults.set(trimmed, forKey: Self.urlKey)
        defaults.set(enabled, forKey: Self.enabledKey)
        urlString = trimmed
        self.enabled = enabled
        queue.async {
            self.cfgURL = trimmed
            self.cfgEnabled = enabled
            self.lastAttempt = nil
        }
        log.log("Heartbeat DMS \(enabled ? "aktif" : "nonaktif") (host: \(Self.host(of: trimmed) ?? "-"))")
    }

    /// Tombol "Kirim heartbeat tes": kirim sekarang dengan state saat ini, abaikan jeda minimum.
    func sendTest() {
        queue.async { self.send(reason: "tes manual", now: Date(), force: true) }
    }

    // MARK: - Uploader

    func enqueue(_ samples: [Sample]) {
        let now = Date()
        queue.async {
            for s in samples where s.bpm > 0 && s.contact != false {
                self.aliveTimes.append(now)
                self.lastAlive = now
                self.defaults.set(now, forKey: Self.lastAliveKey)
            }
            self.send(reason: "sampel baru", now: now, force: false)
        }
    }

    func flush() async {}

    // MARK: - Kirim (queue)

    private func send(reason: String, now: Date, force: Bool) {
        guard cfgEnabled || force else { return }
        guard !inFlight else { return }
        if !force {
            if let ok = lastSuccess, now.timeIntervalSince(ok) < Self.minInterval { return }
            if let at = lastAttempt, now.timeIntervalSince(at) < Self.retryInterval { return }
        }

        let cutoff = now.addingTimeInterval(-Self.windowMinutes * 60)
        aliveTimes.removeAll { $0 < cutoff }
        let n = aliveTimes.count
        let m = lastAlive.map { max(0, Int(now.timeIntervalSince($0) / 60)) } ?? 99999

        guard let url = Self.buildURL(template: cfgURL, n: n, m: m) else {
            if force { publish(result: "URL tidak valid (harus https://…)", sentAt: nil) }
            return
        }

        inFlight = true
        lastAttempt = now
        let host = url.host ?? "?"
        let bgTask = Self.beginBackgroundTask()
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        session.dataTask(with: request) { _, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode
            self.queue.async {
                self.inFlight = false
                let text: String
                if let status = status, (200..<300).contains(status) {
                    self.lastSuccess = now
                    text = "HTTP \(status), n=\(n), m=\(m)"
                } else if let status = status {
                    text = "Gagal: HTTP \(status)"
                } else {
                    text = "Gagal: \(error?.localizedDescription ?? "tanpa respons")"
                }
                self.log.log("Heartbeat DMS ke \(host) (\(reason)): \(text)")
                self.publish(result: text, sentAt: now)
                Self.endBackgroundTask(bgTask)
            }
        }.resume()
    }

    private func publish(result: String, sentAt: Date?) {
        DispatchQueue.main.async {
            self.lastResult = result
            if let t = sentAt { self.lastSentAt = t }
        }
    }

    // MARK: - Helper (pure, dites di HeartbeatUploaderTests)

    /// Nilai `src` supaya backend (/status) tahu heartbeat berasal dari HRBridge.
    static let source = "hrbridge"

    /// Ganti `{n}`/`{m}`; bila tidak ada placeholder, set query `n` & `m`.
    /// Selalu set `src=hrbridge` (menimpa `src` yang ada). Hanya https.
    static func buildURL(template: String, n: Int, m: Int) -> URL? {
        let t = template.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        let usesPlaceholders = t.contains("{n}") || t.contains("{m}")
        let filled = usesPlaceholders
            ? t.replacingOccurrences(of: "{n}", with: String(n)).replacingOccurrences(of: "{m}", with: String(m))
            : t
        guard var c = URLComponents(string: filled), c.scheme?.lowercased() == "https", c.host != nil else {
            return nil
        }
        var items = (c.queryItems ?? []).filter { $0.name != "src" }
        if !usesPlaceholders {
            items.removeAll { $0.name == "n" || $0.name == "m" }
            items.append(URLQueryItem(name: "n", value: String(n)))
            items.append(URLQueryItem(name: "m", value: String(m)))
        }
        items.append(URLQueryItem(name: "src", value: source))
        c.queryItems = items
        return c.url
    }

    static func host(of urlString: String) -> String? {
        URLComponents(string: urlString.replacingOccurrences(of: "{n}", with: "0")
            .replacingOccurrences(of: "{m}", with: "0"))?.host
    }

    private static func beginBackgroundTask() -> UIBackgroundTaskIdentifier {
        var id = UIBackgroundTaskIdentifier.invalid
        DispatchQueue.main.sync {
            id = UIApplication.shared.beginBackgroundTask(withName: "heartbeat") {
                UIApplication.shared.endBackgroundTask(id)
            }
        }
        return id
    }

    private static func endBackgroundTask(_ id: UIBackgroundTaskIdentifier) {
        guard id != .invalid else { return }
        DispatchQueue.main.async { UIApplication.shared.endBackgroundTask(id) }
    }
}

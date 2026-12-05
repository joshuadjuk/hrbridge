import CoreBluetooth
import UIKit

enum ConnectionState: Equatable {
    case idle
    case bluetoothOff
    case unauthorized
    case unsupported
    case searching
    case connecting
    case connected
    case disconnected

    var label: String {
        switch self {
        case .idle: return "Memulai…"
        case .bluetoothOff: return "Bluetooth mati"
        case .unauthorized: return "Izin Bluetooth ditolak"
        case .unsupported: return "Bluetooth LE tidak didukung"
        case .searching: return "Mencari jam…"
        case .connecting: return "Menghubungkan…"
        case .connected: return "Terhubung"
        case .disconnected: return "Terputus (menunggu jam)"
        }
    }
}

/// CBCentralManager + CBPeripheral delegate untuk XWatch H4.
///
/// Semua callback CoreBluetooth berjalan di `bleQueue`. Properti `@Published`
/// hanya diubah di main thread.
final class HRBridgeManager: NSObject, ObservableObject {
    static let shared = HRBridgeManager()

    static let restoreIdentifier = "com.hrbridge.central"
    private static let savedUUIDKey = "savedPeripheralUUID"

    private let hrServiceUUID = CBUUID(string: "180D")
    private let hrMeasurementUUID = CBUUID(string: "2A37")
    private let batteryServiceUUID = CBUUID(string: "180F")
    private let batteryLevelUUID = CBUUID(string: "2A19")
    /// Satu-satunya service yang diiklankan jam (custom Transsion).
    private let advertisedServiceUUID = CBUUID(string: "FD35")

    // MARK: State untuk UI (main thread)
    @Published private(set) var state: ConnectionState = .idle
    @Published private(set) var lastBPM: Int?
    @Published private(set) var lastSampleTime: Date?
    @Published private(set) var lastContact: Bool?
    @Published private(set) var contactSupported = false
    @Published private(set) var todayCount = 0
    @Published private(set) var battery: Int?
    @Published private(set) var deviceName: String?

    // MARK: State internal (bleQueue)
    private let bleQueue = DispatchQueue(label: "hrbridge.ble")
    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var appActive = false

    private let store: SampleStore
    private let uploader: Uploader
    private let log = AppLog.shared

    private var lastSampleDate: Date?
    private var minuteKey: Int?
    private var minuteCount = 0
    private var writeErrors = 0

    init(store: SampleStore = .shared, uploader: Uploader = HeartbeatUploader.shared) {
        self.store = store
        self.uploader = uploader
        super.init()
    }

    // MARK: - API publik (dipanggil dari main thread)

    /// Dipanggil sekali dari `application(_:didFinishLaunchingWithOptions:)`,
    /// supaya state restoration CoreBluetooth bekerja saat app dihidupkan ulang di background.
    func start() {
        guard central == nil else { return }
        todayCount = store.todayCount()

        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(appDidBecomeActive),
                       name: UIApplication.didBecomeActiveNotification, object: nil)
        nc.addObserver(self, selector: #selector(appDidEnterBackground),
                       name: UIApplication.didEnterBackgroundNotification, object: nil)

        bleQueue.sync {
            log.log("Membuat CBCentralManager (restore id \(Self.restoreIdentifier))")
            central = CBCentralManager(
                delegate: self, queue: bleQueue,
                options: [CBCentralManagerOptionRestoreIdentifierKey: Self.restoreIdentifier,
                          CBCentralManagerOptionShowPowerAlertKey: true])
        }
    }

    /// Tombol "Hubungkan ulang".
    func reconnect() {
        bleQueue.async {
            guard let central = self.central else { return }
            self.log.log("Hubungkan ulang (diminta user)")
            if let p = self.peripheral {
                switch p.state {
                case .connected, .disconnecting:
                    // didDisconnect akan otomatis memanggil connect() lagi.
                    central.cancelPeripheralConnection(p)
                case .connecting:
                    central.cancelPeripheralConnection(p)
                    self.connect(p, reason: "hubungkan ulang")
                default:
                    self.findAndConnect()
                }
            } else {
                self.findAndConnect()
            }
        }
    }

    /// Tombol "Lupakan perangkat": hapus UUID tersimpan lalu cari ulang.
    func forgetDevice() {
        bleQueue.async {
            UserDefaults.standard.removeObject(forKey: Self.savedUUIDKey)
            let old = self.peripheral
            self.peripheral = nil
            if let old = old, let central = self.central {
                central.cancelPeripheralConnection(old)
            }
            self.log.log("Perangkat dilupakan, mencari ulang")
            DispatchQueue.main.async {
                self.deviceName = nil
                self.battery = nil
            }
            self.findAndConnect()
        }
    }

    // MARK: - Lifecycle app

    @objc private func appDidBecomeActive() {
        bleQueue.async {
            self.appActive = true
            self.log.log("App aktif (foreground)")
            // Di foreground boleh scan tanpa filter; ulangi pencarian bila belum terhubung.
            if self.peripheral?.state != .connected {
                self.findAndConnect()
            }
        }
    }

    @objc private func appDidEnterBackground() {
        store.flush()
        bleQueue.async {
            self.appActive = false
            self.log.log("App masuk background")
            if let central = self.central, central.isScanning {
                // Scan di background wajib memakai filter service.
                self.startScan()
            }
        }
    }

    // MARK: - Mencari & menghubungkan (bleQueue)

    private var savedUUID: UUID? {
        UserDefaults.standard.string(forKey: Self.savedUUIDKey).flatMap(UUID.init(uuidString:))
    }

    static func describe(_ state: CBManagerState) -> String {
        switch state {
        case .unknown: return "unknown"
        case .resetting: return "resetting"
        case .unsupported: return "unsupported"
        case .unauthorized: return "unauthorized"
        case .poweredOff: return "poweredOff"
        case .poweredOn: return "poweredOn"
        @unknown default: return "state \(state.rawValue)"
        }
    }

    static func isWatch(_ name: String?) -> Bool {
        guard let name = name else { return false }
        return name.lowercased().contains("xwatch")
    }

    private func findAndConnect() {
        guard let central = central, central.state == .poweredOn else { return }

        // 0. Peripheral yang sudah dipegang (mis. dari restore state).
        if let p = peripheral {
            switch p.state {
            case .connected:
                setState(.connected)
                setupPeripheral(p)
            case .connecting:
                setState(.connecting)
                startScanIfForeground()
            default:
                connect(p, reason: "perangkat yang sudah dikenal")
                startScanIfForeground()
            }
            return
        }

        // 1. UUID yang tersimpan dari koneksi sebelumnya.
        if let id = savedUUID, let p = central.retrievePeripherals(withIdentifiers: [id]).first {
            connect(p, reason: "UUID tersimpan \(id.uuidString)")
            startScanIfForeground()
            return
        }

        // 2. Jam biasanya sudah terhubung ke iPhone lewat My Health.
        let connected = central.retrieveConnectedPeripherals(withServices: [hrServiceUUID])
        let connectedNames = connected.map { p -> String in p.name ?? "?" }
        log.log("Peripheral 180D yang terhubung ke iPhone: \(connectedNames)")
        if let p = connected.first(where: { Self.isWatch($0.name) }) {
            connect(p, reason: "sudah terhubung ke sistem")
            return
        }

        // 3. Scan.
        setState(.searching)
        startScan()
    }

    private func connect(_ p: CBPeripheral, reason: String) {
        guard let central = central else { return }
        peripheral = p
        p.delegate = self
        let name = p.name
        DispatchQueue.main.async { self.deviceName = name ?? self.deviceName }
        setState(.connecting)
        log.log("Connect ke \(p.name ?? "?") [\(p.identifier.uuidString)] (\(reason))")
        // connect() tidak punya timeout: menunggu sampai jam dalam jangkauan, juga di background.
        central.connect(p, options: nil)
    }

    private func startScanIfForeground() {
        if appActive { startScan() }
    }

    private func startScan() {
        guard let central = central, central.state == .poweredOn else { return }
        if central.isScanning { central.stopScan() }
        let services: [CBUUID]? = appActive ? nil : [advertisedServiceUUID]
        central.scanForPeripherals(withServices: services,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        log.log("Scan dimulai (\(appActive ? "foreground, tanpa filter" : "background, filter FD35"))")
    }

    private func stopScan() {
        guard let central = central, central.isScanning else { return }
        central.stopScan()
        log.log("Scan dihentikan")
    }

    private func setupPeripheral(_ p: CBPeripheral) {
        p.delegate = self
        let hrChar = p.services?
            .first(where: { $0.uuid == hrServiceUUID })?
            .characteristics?
            .first(where: { $0.uuid == hrMeasurementUUID })
        if let c = hrChar, c.isNotifying {
            log.log("Notify 2A37 sudah aktif")
            return
        }
        p.discoverServices([hrServiceUUID, batteryServiceUUID])
    }

    private func setState(_ s: ConnectionState) {
        DispatchQueue.main.async {
            if self.state != s { self.state = s }
        }
    }

    // MARK: - Data

    private func handleHeartRate(_ data: Data) {
        let now = Date()
        guard let m = HeartRateParser.parse(data) else {
            log.log("Payload 2A37 tidak valid: \(HeartRateParser.hex(data))")
            return
        }
        trackStats(now)

        var count: Int?
        do {
            let r = try store.append(m, at: now)
            count = r.todayCount
            uploader.enqueue([r.sample])
            if writeErrors > 0 {
                log.log("Penulisan sampel pulih setelah \(writeErrors) gagal")
                writeErrors = 0
            }
        } catch {
            writeErrors += 1
            if writeErrors == 1 || writeErrors % 100 == 0 {
                log.log("Gagal menulis sampel (\(writeErrors)x): \(error.localizedDescription)")
            }
        }

        DispatchQueue.main.async {
            self.lastBPM = m.bpm
            self.lastSampleTime = now
            self.lastContact = m.contactDetected
            self.contactSupported = m.contactSupported
            if let c = count { self.todayCount = c }
        }
    }

    private func trackStats(_ now: Date) {
        if let last = lastSampleDate {
            let gap = now.timeIntervalSince(last)
            if gap > 30 { log.log("Jeda data \(Int(gap)) detik") }
        } else {
            log.log("Sampel pertama diterima")
        }
        lastSampleDate = now

        let minute = Int(now.timeIntervalSince1970 / 60)
        if minuteKey != minute {
            if minuteKey != nil, minuteCount > 0 {
                log.log("Sampel per menit: \(minuteCount)")
            }
            minuteKey = minute
            minuteCount = 0
        }
        minuteCount += 1
    }
}

// MARK: - CBCentralManagerDelegate

extension HRBridgeManager: CBCentralManagerDelegate {
    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        let restored = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? []
        let desc = restored.map { p -> String in
            let name = p.name ?? "?"
            return name + " (state " + String(p.state.rawValue) + ")"
        }
        log.log("Restore state: \(desc)")
        let saved = savedUUID
        let pick = restored.first(where: { $0.identifier == saved })
            ?? restored.first(where: { Self.isWatch($0.name) })
            ?? restored.first
        if let p = pick {
            peripheral = p
            p.delegate = self
            let name = p.name
            DispatchQueue.main.async { self.deviceName = name }
        }
        // Lanjutan (discover/subscribe/connect) dilakukan di centralManagerDidUpdateState.
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        log.log("Bluetooth: " + Self.describe(central.state))
        switch central.state {
        case .poweredOn:
            findAndConnect()
        case .poweredOff:
            setState(.bluetoothOff)
        case .unauthorized:
            setState(.unauthorized)
        case .unsupported:
            setState(.unsupported)
        default:
            break
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover p: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let advName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        guard Self.isWatch(p.name) || Self.isWatch(advName) else { return }
        log.log("Ditemukan \(advName ?? p.name ?? "?") RSSI \(RSSI) [\(p.identifier.uuidString)]")
        stopScan()
        if let cur = peripheral {
            if cur.identifier == p.identifier {
                if cur.state == .disconnected { connect(cur, reason: "hasil scan") }
                return
            }
            // Koneksi tertunda ke UUID lama (mungkin sudah tidak valid): ganti.
            log.log("Mengganti perangkat lama [\(cur.identifier.uuidString)]")
            central.cancelPeripheralConnection(cur)
        }
        connect(p, reason: "hasil scan")
    }

    func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
        guard p === peripheral else {
            log.log("Terhubung ke perangkat lain [\(p.identifier.uuidString)], diabaikan")
            return
        }
        log.log("Terhubung ke \(p.name ?? "?")")
        stopScan()
        UserDefaults.standard.set(p.identifier.uuidString, forKey: Self.savedUUIDKey)
        let name = p.name
        DispatchQueue.main.async { self.deviceName = name ?? self.deviceName }
        setState(.connected)
        setupPeripheral(p)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        log.log("Gagal connect: \(error?.localizedDescription ?? "-")")
        guard p === peripheral else { return }
        setState(.disconnected)
        central.connect(p, options: nil)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        log.log("Terputus dari \(p.name ?? "?"): \(error?.localizedDescription ?? "tanpa error")")
        guard p === peripheral else { return }
        setState(.disconnected)
        // Reconnect utama: permintaan connect menunggu sampai jam kembali, juga di background.
        central.connect(p, options: nil)
        log.log("Menunggu jam kembali (reconnect otomatis)")
    }
}

// MARK: - CBPeripheralDelegate

extension HRBridgeManager: CBPeripheralDelegate {
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        if let error = error {
            log.log("Discover services gagal: \(error.localizedDescription)")
            return
        }
        let services = p.services ?? []
        let serviceIDs = services.map { s -> String in s.uuid.uuidString }
        log.log("Services: \(serviceIDs)")
        for s in services {
            if s.uuid == hrServiceUUID {
                p.discoverCharacteristics([hrMeasurementUUID], for: s)
            } else if s.uuid == batteryServiceUUID {
                p.discoverCharacteristics([batteryLevelUUID], for: s)
            }
        }
        if !services.contains(where: { $0.uuid == hrServiceUUID }) {
            log.log("Heart Rate Service 180D tidak ditemukan")
        }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        if let error = error {
            log.log("Discover characteristics \(service.uuid.uuidString) gagal: \(error.localizedDescription)")
            return
        }
        for c in service.characteristics ?? [] {
            if c.uuid == hrMeasurementUUID {
                log.log("Subscribe 2A37")
                p.setNotifyValue(true, for: c)
            } else if c.uuid == batteryLevelUUID {
                if c.properties.contains(.read) { p.readValue(for: c) }
                if c.properties.contains(.notify) { p.setNotifyValue(true, for: c) }
            }
        }
    }

    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        if let error = error {
            log.log("Notify \(c.uuid.uuidString) gagal: \(error.localizedDescription)")
            return
        }
        log.log("Notify \(c.uuid.uuidString) aktif: \(c.isNotifying)")
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        if let error = error {
            log.log("Update \(c.uuid.uuidString) gagal: \(error.localizedDescription)")
            return
        }
        guard let data = c.value else { return }
        if c.uuid == hrMeasurementUUID {
            handleHeartRate(data)
        } else if c.uuid == batteryLevelUUID, let level = data.first {
            let value = Int(level)
            log.log("Baterai jam: \(value)%")
            DispatchQueue.main.async { self.battery = value }
        }
    }
}

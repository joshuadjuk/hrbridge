# 03: Spesifikasi App iOS (HRBridge)

## Tujuan MVP

1. Terhubung otomatis ke XWatch H4 dan subscribe 0x2A37.
2. Tetap menerima data saat app di background / layar terkunci.
3. Menyimpan **setiap** sampel ke disk (tidak hilang walau app dimatikan sistem).
4. Menampilkan status + bpm terakhir + jumlah sampel hari ini.
5. File data bisa diambil lewat app **Files** (On My iPhone → HRBridge).
6. Upload: **belum**. Sediakan protocol `Uploader` dengan `NoopUploader`.

## Info.plist / project.yml

| Key | Nilai | Alasan |
|---|---|---|
| `UIBackgroundModes` | `[bluetooth-central]` | Terima notifikasi BLE di background |
| `NSBluetoothAlwaysUsageDescription` | "Membaca detak jantung dari XWatch H4" | Wajib untuk izin Bluetooth |
| `UIFileSharingEnabled` | `true` | Folder Documents terlihat di app Files / iTunes |
| `LSSupportsOpeningDocumentsInPlace` | `true` | Sama seperti di atas |
| `UILaunchScreen` | `{}` | Wajib agar app tampil full screen |

## Komponen

### `HeartRateParser`
- Pure function `parse(Data) -> HRMeasurement?`. Spesifikasi & kasus uji ada di `01-hardware-findings.md`.
- Wajib punya unit test.

### `HRBridgeManager` (CoreBluetooth)

**Inisialisasi**
```swift
central = CBCentralManager(delegate: self, queue: bleQueue,
    options: [CBCentralManagerOptionRestoreIdentifierKey: "com.hrbridge.central",
              CBCentralManagerOptionShowPowerAlertKey: true])
```
- Implementasikan `centralManager(_:willRestoreState:)`: ambil `CBCentralManagerRestoredStatePeripheralsKey`, set delegate lagi, lanjutkan discovery/subscribe bila perlu.

**Strategi menemukan jam (urutan prioritas) saat `.poweredOn`:**
1. `retrievePeripherals(withIdentifiers: [savedUUID])`: UUID disimpan di `UserDefaults` setelah koneksi pertama berhasil.
2. `retrieveConnectedPeripherals(withServices: [CBUUID("180D")])`: jam biasanya sudah terhubung ke iPhone lewat My Health. Pilih yang bernama `XWatch H4`.
3. **Foreground saja:** `scanForPeripherals(withServices: nil)` dan cocokkan `name == "XWatch H4"` (atau `kCBAdvDataLocalName`).
   - ⚠️ Scan di background **wajib** memakai filter service UUID, dan jam **hanya mengiklankan `FD35`** (bukan 180D). Jika ingin scan di background, filter dengan `CBUUID(string: "FD35")`. Tetap utamakan langkah 1–2.

**Reconnect**
- Di `didDisconnectPeripheral` dan `didFailToConnect`: langsung panggil `central.connect(peripheral)` lagi. Di iOS, `connect()` **tidak punya timeout**; permintaan menunggu sampai jam kembali dalam jangkauan, termasuk di background. Ini mekanisme reconnect utama.

**Setelah connect**
- `discoverServices([180D, 180F])` → `discoverCharacteristics([2A37], ...)` dan `[2A19]` → `setNotifyValue(true, ...)` untuk 2A37 (dan 2A19 untuk baterai, opsional).
- Simpan `peripheral.identifier` ke `UserDefaults`.

**Saat `didUpdateValueFor` 2A37**
- Parse → buat `Sample(ts: Date(), ...)` → `SampleStore.append` (sinkron ke disk) → update state UI (di main thread) → beri tahu `Uploader` (no-op untuk sekarang).

### `SampleStore`
- Folder: `Documents/data/`. File per hari lokal: `hr-YYYY-MM-DD.jsonl`.
- Append satu baris per sampel memakai `FileHandle` (buka, `seekToEndOfFile`, tulis, tutup atau `synchronize()` berkala). Volume kecil (~43k baris/hari, ±3–4 MB/hari), jadi append langsung aman.
- `seq` monoton disimpan di `UserDefaults` (atau dihitung ulang dari file terakhir saat start).
- Proteksi file: gunakan `.completeUntilFirstUserAuthentication` (default iOS untuk file app) agar tetap bisa ditulis saat layar terkunci setelah unlock pertama. **Jangan** pakai `.complete`.
- Sediakan fungsi `todayCount`, `listFiles()`, dan (opsional) ekspor CSV.

### `Uploader` (stub)
```swift
protocol Uploader {
    func enqueue(_ samples: [Sample])
    func flush() async
}
final class NoopUploader: Uploader { func enqueue(_ s: [Sample]) {}; func flush() async {} }
```
Desain nanti: membaca dari disk berdasarkan `lastUploadedSeq`, kirim batch, maju hanya setelah HTTP 2xx.

### `AppLog`
- Logger sederhana: simpan 500 baris terakhir di memori (untuk UI) + append ke `Documents/logs/app-YYYY-MM-DD.log`.
- Log event penting: state central, connect/disconnect, restore state, error, jumlah sampel per menit.
- Tujuannya agar user bisa mengirim log ke Claude saat debugging, karena tidak ada Xcode debugger.

## UI (SwiftUI, satu layar)

- **Status koneksi**: Bluetooth off / mencari / menghubungkan / terhubung / terputus (menunggu jam).
- **BPM terakhir** (besar) + waktu terima + indikator sensor contact.
- **Sampel hari ini** + baterai jam (jika 2A19 tersedia).
- Tombol: *Hubungkan ulang*, *Lupakan perangkat* (hapus UUID tersimpan).
- **Log viewer** (scroll, tombol share log).
- Teks peringatan: "Jangan tutup paksa app dari app switcher, karena logging akan berhenti."

## Kriteria selesai MVP

- [ ] App terpasang via sideload dan meminta izin Bluetooth.
- [ ] Terhubung ke jam dan bpm tampil berubah tiap ~2 detik.
- [ ] Kunci layar 30 menit → file JSONL tetap bertambah tanpa celah besar.
- [ ] Keluar jangkauan lalu kembali → reconnect otomatis tanpa membuka app.
- [ ] My Health masih bisa sync dan notifikasi ke jam masih jalan.
- [ ] File terlihat di app Files.

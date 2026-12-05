# CLAUDE.md: Instruksi untuk Claude Code

## Konteks singkat

Project ini membuat app iOS kecil (**HRBridge**) yang terhubung ke smartwatch Infinix XWatch H4 lewat Bluetooth LE, subscribe ke characteristic Heart Rate Measurement (0x2A37), lalu menyimpan setiap sampel detak jantung secara lokal. Upload ke server akan ditambahkan nanti.

Baca dulu `docs/01-hardware-findings.md` dan `docs/03-ios-app-spec.md` sebelum menulis kode.

## Batasan lingkungan (PENTING)

- **User tidak punya Mac.** Xcode tidak bisa dijalankan lokal. Jangan menyarankan langkah yang membutuhkan Xcode GUI.
- **Project Xcode TIDAK di-commit.** File `.xcodeproj` dibuat oleh **XcodeGen** dari `project.yml` (di CI). Tambahkan `*.xcodeproj` ke `.gitignore`.
- **Dua jalur build** (keduanya harus tetap jalan, jadi file baru di `Sources/` otomatis ikut di keduanya):
  1. **Lokal dengan xtool di WSL** (jalur utama untuk debug, lihat `docs/06-xtool-wsl.md`): `xtool dev` mem-build dari `Package.swift` + `xtool.yml` + `AppInfo.plist`, signing dengan Apple ID gratis, lalu install langsung ke iPhone. iPhone tersambung lewat Apple Mobile Device Service Windows + relay `socat` (`scripts/wsl-usbmuxd-relay.sh`). **Jangan menyarankan usbipd untuk iPhone**: transfer besar rusak dan install macet di `[Connecting]`.
  2. **GitHub Actions / Codemagic** (`runs-on: macos-latest`) via XcodeGen (`project.yml`), menghasilkan `.ipa` **tanpa signing** untuk di-sideload dengan Sideloadly/AltStore. Unit test (`xcodebuild test` di simulator) hanya jalan di jalur ini.
- Info.plist ada di dua tempat: `AppInfo.plist` (xtool) dan `info.properties` di `project.yml` (XcodeGen). **Ubah keduanya** bila menambah key Info.plist.
- Kalau `xtool dev` tidak bisa dijalankan dari sesi Claude, anggap siklus debug lambat, jadi **kode harus benar sejak awal**:
  - Hindari dependency eksternal (tanpa CocoaPods; SPM hanya kalau benar-benar perlu).
  - Pakai API Apple yang stabil (CoreBluetooth, Foundation, SwiftUI).
  - Tambahkan **logging ke layar & file** supaya user bisa melaporkan masalah tanpa debugger.
- Apple ID gratis: **tidak** bisa memakai entitlement berbayar (Push Notifications, HealthKit background delivery berbayar, dll.). `UIBackgroundModes: bluetooth-central` adalah key Info.plist biasa dan **boleh**.

## Target teknis

- iOS deployment target: **15.0**
- Bahasa: **Swift 5**, UI **SwiftUI**
- Bundle ID: `com.<namauser>.hrbridge` (prefix diatur di `project.yml`, user akan mengganti)

## Struktur repo yang diharapkan

```
.
├── CLAUDE.md
├── README.md
├── docs/
├── project.yml                 # XcodeGen spec (CI)
├── Package.swift, xtool.yml, AppInfo.plist   # build lokal xtool
├── scripts/                    # ci-*.sh, wsl-setup-xtool.sh, wsl-usbmuxd-relay.sh
├── Sources/
│   ├── HRBridgeApp.swift       # @main SwiftUI App
│   ├── BLE/
│   │   ├── HRBridgeManager.swift   # CBCentralManager + CBPeripheral delegate
│   │   └── HeartRateParser.swift   # parse payload 2A37 (pure function, mudah dites)
│   ├── Storage/
│   │   └── SampleStore.swift       # tulis JSONL per hari, aman dari crash
│   ├── Upload/
│   │   └── Uploader.swift          # protocol + NoopUploader (server nanti)
│   └── UI/
│       └── ContentView.swift
├── Tests/
│   └── HeartRateParserTests.swift
└── .github/workflows/build.yml
```

## Urutan kerja yang disarankan

1. `project.yml` + workflow CI + app "hello world" → pastikan `.ipa` berhasil dibuat dan bisa di-sideload.
2. `HeartRateParser` + unit test (bisa dijalankan di CI dengan `xcodebuild test` pada simulator).
3. `HRBridgeManager`: connect, subscribe, reconnect, state restoration.
4. `SampleStore`: persist ke disk + ekspor via app Files.
5. UI status sederhana + log viewer.
6. (Nanti) `Uploader` ke server.

## Konvensi

- Komentar dan teks UI boleh Bahasa Indonesia.
- Timestamp selalu **ISO 8601 dengan offset zona waktu** (contoh `2026-12-04T23:44:05.185+07:00`).
- Jangan pernah menghapus sampel dari disk sebelum terkonfirmasi terkirim (ketika uploader sudah ada).

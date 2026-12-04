# CLAUDE.md: Instruksi untuk Claude Code

## Konteks singkat

Project ini membuat app iOS kecil (**HRBridge**) yang terhubung ke smartwatch Infinix XWatch H4 lewat Bluetooth LE, subscribe ke characteristic Heart Rate Measurement (0x2A37), lalu menyimpan setiap sampel detak jantung secara lokal. Upload ke server akan ditambahkan nanti.

Baca dulu `docs/01-hardware-findings.md` dan `docs/03-ios-app-spec.md` sebelum menulis kode.

## Batasan lingkungan (PENTING)

- **User tidak punya Mac.** Xcode tidak bisa dijalankan lokal. Jangan menyarankan langkah yang membutuhkan Xcode GUI.
- **Project Xcode TIDAK di-commit.** File `.xcodeproj` dibuat oleh **XcodeGen** dari `project.yml` (di CI). Tambahkan `*.xcodeproj` ke `.gitignore`.
- **Build hanya lewat GitHub Actions** (`runs-on: macos-latest`), menghasilkan `.ipa` **tanpa signing**. Signing + install dilakukan user dengan Sideloadly/AltStore memakai Apple ID gratis.
- Karena siklus debug lambat (push → build CI → download → sideload), **kode harus benar sejak awal**:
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
├── project.yml                 # XcodeGen spec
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

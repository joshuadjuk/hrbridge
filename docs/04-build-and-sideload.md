# 04: Build Tanpa Mac & Sideload

> **Ada jalur yang lebih cepat:** build & install langsung dari WSL dengan xtool, tanpa CI dan tanpa
> Sideloadly. Lihat `docs/06-xtool-wsl.md`. Dokumen ini tetap berlaku untuk build CI (`.ipa` tanpa
> signing) dan unit test di simulator.

## Alur

```
Kode (ditulis di Windows/Linux) ──push──> GitHub Actions (macos-latest)
   └─ xcodegen generate → xcodebuild (tanpa signing) → HRBridge.ipa → artifact
Download .ipa ──> Sideloadly / AltStore di laptop ──> sign dengan Apple ID gratis ──> iPhone
```

## 1. `project.yml` (XcodeGen)

```yaml
name: HRBridge
options:
  bundleIdPrefix: com.namakamu        # GANTI
  deploymentTarget:
    iOS: "15.0"
settings:
  base:
    MARKETING_VERSION: "0.1.0"
    CURRENT_PROJECT_VERSION: "1"
    SWIFT_VERSION: "5.0"
targets:
  HRBridge:
    type: application
    platform: iOS
    sources: [Sources]
    info:
      path: Sources/Info.plist
      properties:
        CFBundleDisplayName: HRBridge
        UILaunchScreen: {}
        UIBackgroundModes: [bluetooth-central]
        NSBluetoothAlwaysUsageDescription: "Membaca detak jantung dari XWatch H4"
        UIFileSharingEnabled: true
        LSSupportsOpeningDocumentsInPlace: true
  HRBridgeTests:
    type: bundle.unit-test
    platform: iOS
    sources: [Tests]
    dependencies:
      - target: HRBridge
schemes:
  HRBridge:
    build:
      targets: { HRBridge: all }
    test:
      targets: [HRBridgeTests]
```

> `Sources/Info.plist` akan dibuat/ditimpa oleh XcodeGen dari `properties`.

## 2. `.github/workflows/build.yml`

```yaml
name: build-ipa
on:
  push:
    branches: [main]
  workflow_dispatch:

jobs:
  build:
    runs-on: macos-latest
    steps:
      - uses: actions/checkout@v4

      - name: Install XcodeGen
        run: brew install xcodegen

      - name: Generate project
        run: xcodegen generate

      - name: Unit tests (simulator)
        run: |
          xcodebuild test -project HRBridge.xcodeproj -scheme HRBridge \
            -destination 'platform=iOS Simulator,name=iPhone 15' \
            CODE_SIGNING_ALLOWED=NO | xcpretty || exit ${PIPESTATUS[0]}
        continue-on-error: false

      - name: Build unsigned .ipa
        run: |
          xcodebuild -project HRBridge.xcodeproj -scheme HRBridge \
            -configuration Release -sdk iphoneos -derivedDataPath build \
            CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build
          mkdir -p Payload
          cp -R build/Build/Products/Release-iphoneos/HRBridge.app Payload/
          zip -qry HRBridge.ipa Payload

      - uses: actions/upload-artifact@v4
        with:
          name: HRBridge-ipa
          path: HRBridge.ipa
```

Catatan:
- Nama simulator (`iPhone 15`) bisa berbeda tergantung versi Xcode di runner. Jika gagal, ganti ke simulator yang tersedia (`xcrun simctl list devices available`) atau pakai `-destination 'generic/platform=iOS Simulator'` untuk build-only.
- `xcpretty` biasanya sudah ada di runner; jika tidak, hapus pipe-nya.
- Repo **publik** = menit Actions gratis. Repo **privat** = kuota bulanan, dan menit macOS dihitung jauh lebih mahal daripada Linux.

## 3. Install ke iPhone dengan Sideloadly (Windows/macOS)

1. Windows: install **iTunes** dan **iCloud** versi dari website Apple (**bukan** Microsoft Store) agar driver iPhone tersedia.
2. Install Sideloadly → colok iPhone via USB → tap **Trust** di iPhone.
3. Drag `HRBridge.ipa` ke Sideloadly → masukkan Apple ID → **Start**.
4. Di iPhone:
   - **Settings → Privacy & Security → Developer Mode → On** (iOS 16+, iPhone restart, konfirmasi).
   - **Settings → General → VPN & Device Management →** Apple ID kamu **→ Trust**.
5. Buka HRBridge → izinkan Bluetooth.

## 4. Alternatif: AltStore (auto-refresh)

- Install **AltServer** di laptop, lalu pasang **AltStore** ke iPhone.
- Tambahkan `.ipa` lewat AltStore (tab My Apps → +).
- Selama AltServer berjalan dan iPhone di **WiFi yang sama**, AltStore bisa memperbarui masa berlaku app sebelum 7 hari habis.

## Batasan Apple ID gratis

| Batasan | Dampak |
|---|---|
| Sertifikat berlaku **7 hari** | App tidak bisa dibuka setelah kedaluwarsa → install ulang. Data aman selama app **tidak dihapus** dan bundle ID sama. |
| Maks **3 app** sideload aktif | Termasuk AltStore sendiri bila dipakai |
| Batas pembuatan App ID per minggu | Jangan sering ganti bundle ID |
| Entitlement berbayar tidak tersedia | Tidak masalah. `bluetooth-central` bukan entitlement berbayar |

## Siklus debug yang disarankan

1. Push → tunggu CI hijau → download artifact.
2. Sideload **menimpa** versi lama (bundle ID sama) → data & UUID tersimpan tetap ada.
3. Bila error: buka log viewer di app → share log → kirim ke Claude.

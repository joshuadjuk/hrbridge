# 06: Build & Install Lokal dengan xtool (Windows + WSL)

Alternatif dari jalur GitHub Actions + Sideloadly (`docs/04`). [xtool](https://github.com/xtool-org/xtool)
mem-build app iOS dari `Package.swift` memakai Swift toolchain Linux + Darwin SDK yang diekstrak dari
Xcode `.xip`, lalu signing dengan Apple ID gratis dan install langsung ke iPhone. **Tidak perlu Mac,
tidak perlu menunggu CI.** Siklus edit → install sekitar 1 menit.

Teruji: Windows 11, WSL2 Ubuntu 24.04, Swift 6.4.3, xtool 1.24.0, Xcode 27.2 (.xip), iPhone 11 iOS 26.5.

## Arsitektur koneksi

```
WSL (xtool) ──/var/run/usbmuxd──> socat (usbmuxd-relay.service)
   ──TCP 127.0.0.1:27015 (networkingMode=mirrored)──> Apple Mobile Device Service (Windows)
   ──USB──> iPhone
```

> **Jangan pakai usbipd-win untuk iPhone.** Pairing dan `ideviceinfo` memang jalan, tapi transfer besar
> rusak: usbmuxd mencatat `asyncReadComplete, message was too large (65536 bytes, max = 65535)`, dan
> `xtool dev` macet selamanya di `[Connecting] 100%`. usbmuxd versi terbaru dari source pun sama
> (lihat usbipd-win issue #867/#959, xtool issue #341).

## Setup sekali saja

### Windows (PowerShell)

1. Install WSL + Ubuntu (perlu Administrator, lalu **Restart**, bukan Shut down):
   `wsl --install -d Ubuntu-24.04`, lalu buka `wsl -d Ubuntu-24.04` untuk membuat user Linux.
2. Install app **Apple Devices** (Microsoft Store) atau iTunes. Cek service-nya listen:
   `Get-NetTCPConnection -LocalPort 27015 -State Listen`
3. Buat `%USERPROFILE%\.wslconfig`:
   ```ini
   [wsl2]
   networkingMode=mirrored
   ```
   lalu `wsl --shutdown`.
4. Download **Xcode `.xip`** (bukan `.aea`; pilih versi stabil) dari
   <https://developer.apple.com/download/all/>. Simpan di mana saja (mis. Downloads).
   `*.xip` sudah di-`.gitignore` kalau ditaruh di folder repo.

### WSL

```bash
cd /mnt/d/ProjectMe/hrbridge
bash scripts/wsl-setup-xtool.sh   # paket, Swift (swiftly), xtool, relay usbmuxd
xtool setup                       # pilih 1 (Password), login Apple ID + 2FA, path ke Xcode .xip
```

`xtool setup` mengekstrak SDK (10–30 menit). Skrip relay terpisah: `scripts/wsl-usbmuxd-relay.sh`
(memasang `socat`, mask `usbmuxd.service`, mengaktifkan `usbmuxd-relay.service`).

## Siklus harian

1. Colok iPhone ke laptop (tap **Trust** pertama kali), biarkan **unlocked**.
2. ```bash
   idevice_id -l                      # harus muncul UDID
   cd /mnt/d/ProjectMe/hrbridge && xtool dev
   ```
   Dari PowerShell sekali jalan:
   `wsl -d Ubuntu-24.04 --cd /mnt/d/ProjectMe/hrbridge -- bash -lc 'xtool dev'`
3. Pertama kali di iPhone: **Settings → General → VPN & Device Management → (Apple ID) → Trust**,
   dan **Developer Mode** harus On (iOS 16+).

## Catatan Apple ID gratis

- Sertifikat berlaku 7 hari: jalankan `xtool dev` lagi untuk memperpanjang (data app tetap, bundle ID sama).
- Satu Apple ID hanya boleh punya sedikit sertifikat development. Saat xtool bertanya
  "The following certificates must be revoked", menjawab `yes` membuat app yang di-sign dengan sertifikat
  lama (mis. dari Sideloadly/AltStore) berhenti bisa dibuka sampai di-install ulang.
- xtool login "Password" memakai API privat Apple (Anisette); pertimbangkan Apple ID sekunder.

## Troubleshooting

| Gejala | Penyebab / solusi |
|---|---|
| `WSL2 is unable to start since virtualization is not enabled` setelah install | Belum benar-benar restart. Pakai Start → Restart. |
| `idevice_id -l` kosong | Apple Devices belum jalan / port 27015 tidak listen; `.wslconfig` belum mirrored atau belum `wsl --shutdown`; iPhone masih di-bind usbipd (`usbipd unbind --busid <id>`). |
| `systemctl status usbmuxd-relay` gagal | Jalankan ulang `sudo bash scripts/wsl-usbmuxd-relay.sh`. |
| Macet di `[Connecting] 100%` | Hampir pasti masih lewat usbipd. Unbind, pakai relay. |
| `Pairing dialog response pending` | Tap Trust di iPhone dan masukkan passcode. |
| Warning `Invalid Exclude .../Sources/Info.plist` | Aman diabaikan: file itu hanya ada setelah XcodeGen (CI). |

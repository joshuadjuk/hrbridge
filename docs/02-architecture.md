# 02: Arsitektur & Keputusan Desain

## Arsitektur yang dipilih

```
┌─────────────┐   BLE notify 2A37    ┌──────────────────────────────┐   HTTPS (nanti)   ┌──────────┐
│  XWatch H4  │ ───────────────────> │  iPhone: app HRBridge        │ ────────────────> │  Server  │
│  (sensor)   │      ~2 detik        │  • CoreBluetooth central     │   batch JSON      │  (TBD)   │
└─────────────┘                      │  • parse → sampel            │                   └──────────┘
                                     │  • simpan JSONL per hari     │
                                     │  • Uploader (NoOp dulu)      │
                                     └──────────────────────────────┘
```

**Prinsip:** app harus **berguna tanpa server**. Data tersimpan lokal dan bisa diambil via app Files. Server tinggal "dicolokkan" lewat protocol `Uploader`.

## Kenapa iPhone sebagai bridge

User ingin memakai **iPhone saja**, tanpa perangkat tambahan. iOS mengizinkan app menerima notifikasi BLE di background dengan `UIBackgroundModes: bluetooth-central`; setiap notifikasi membangunkan app sebentar.

## Alternatif yang sudah dipertimbangkan

| Opsi | Kelebihan | Kekurangan | Status |
|---|---|---|---|
| My Health → Apple Health → Shortcuts | Tanpa coding | Tidak real-time; resolusi tergantung My Health; belum pasti My Health menulis HR ke Apple Health | Cadangan |
| App HR pihak ketiga (dukung sensor BLE) → Apple Health | Tanpa coding | Biasanya hanya saat sesi workout | Cadangan |
| Halaman web + browser **Bluefy** (Web Bluetooth) | Tanpa Mac, tanpa build | Harus foreground + layar menyala | Opsi cepat untuk eksperimen |
| Laptop + Python `bleak` | Paling cepat dibuat, bisa jadi server sekaligus | Laptop harus menyala & tidak sleep, jarak ~10 m | Cadangan |
| ESP32 / Raspberry Pi | Murah, hemat daya, 24 jam | Perlu beli hardware, WiFi/SD card | Opsi jangka panjang |
| **App iOS sendiri (sideload)** | Real-time, background, hanya iPhone | Butuh build via CI, Apple ID gratis = re-sign tiap 7 hari | ✅ **Dipilih** |

## Kontrak data (draft, boleh berubah saat server dirancang)

### Sampel (disimpan lokal, satu baris JSON per sampel, file `hr-YYYY-MM-DD.jsonl`)

```json
{"ts":"2026-12-04T23:44:05.185+07:00","bpm":90,"contact":true,"rr":[],"seq":12345}
```

| Field | Tipe | Keterangan |
|---|---|---|
| `ts` | string | Waktu **diterima iPhone**, ISO 8601 + offset |
| `bpm` | int | Detak jantung |
| `contact` | bool/null | `null` bila jam tidak mendukung sensor contact |
| `rr` | number[] | RR-interval dalam ms (kosong bila tidak ada) |
| `seq` | int | Nomor urut monoton, untuk deduplikasi saat upload |

### Payload upload (untuk tahap server nanti)

```json
{
  "device": {"name": "XWatch H4", "id": "<CBPeripheral.identifier UUID>"},
  "source": "hrbridge-ios",
  "app_version": "0.1.0",
  "samples": [ { "...sampel seperti di atas..." } ]
}
```

- Dikirim per batch (mis. tiap 30 detik / 15 sampel, atau saat app dibangunkan).
- Server diharapkan idempoten berdasarkan `(device.id, seq)` atau `(device.id, ts)`.

## Pertimbangan iOS background (ringkas; detail di 03)

- App dibangunkan saat ada notifikasi BLE → cukup waktu untuk parse + tulis ke disk + memulai upload kecil.
- **Jika user force-quit app dari app switcher, iOS tidak akan menghidupkannya lagi.** Ini harus dijelaskan di UI.
- State restoration (`CBCentralManagerOptionRestoreIdentifierKey`) membuat iOS bisa menghidupkan ulang app yang dihentikan sistem (bukan oleh user) ketika ada event BLE.

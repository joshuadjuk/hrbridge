# 01: Temuan Hardware (BLE)

Diperoleh dengan **nRF Connect for iOS**, 4 Desember 2026.

## Identitas perangkat

| Field | Nilai |
|---|---|
| Nama BLE | `XWatch H4` |
| Device Type (appearance) | Heart Monitor |
| Connectable | Yes |
| Manufacturer Data | TRANSSION HOLDINGS LIMITED `<0942>` `0004 1029 1000` |
| Advertised Service | `FD35` (custom Transsion) |
| Service Data | UUID `<F692>` → `4AAF 5533` |
| RSSI saat tes | ~-51 dBm (jarak dekat) |

> ⚠️ Jam **hanya mengiklankan `FD35`**, bukan `180D`. Artinya scan yang difilter `180D` **tidak akan menemukan jam**. Ini penting untuk scan di background (lihat `03-ios-app-spec.md`).

## GATT services (setelah connect)

| Service | UUID | Characteristic | Properti |
|---|---|---|---|
| Generic Access | 0x1800 | n/a | n/a |
| Generic Attribute | 0x1801 | n/a | n/a |
| **Heart Rate** | **0x180D** | **Heart Rate Measurement 0x2A37** | **Notify** (+ CCCD 0x2902) |
| | | Body Sensor Location 0x2A38 | Read |
| Battery Service | 0x180F | Battery Level 0x2A19 | Read, Notify |

UUID 128-bit lengkap:
- Heart Rate Service: `0000180D-0000-1000-8000-00805F9B34FB`
- Heart Rate Measurement: `00002A37-0000-1000-8000-00805F9B34FB`
- Battery Level: `00002A19-0000-1000-8000-00805F9B34FB`

## Data yang teramati (log nRF Connect)

| Waktu terima | Raw | Hasil decode |
|---|---|---|
| 23:44:05.185 | `06 5A` | 90 bpm, sensor contact detected |
| 23:44:07.195 | `06 59` | 89 bpm, sensor contact detected |
| 23:44:09.202 | `06 58` | 88 bpm, sensor contact detected |

- **Interval notifikasi ≈ 2 detik** (~43.000 sampel/hari bila terus-menerus).
- **Belum diverifikasi:** apakah notifikasi tetap mengalir saat jam tidak sedang mengukur manual / dalam keadaan idle lama. Uji ini masuk roadmap.

## Format payload 0x2A37 (Bluetooth Heart Rate Service spec)

Byte 0 = **flags**:

| Bit | Arti |
|---|---|
| 0 | Format nilai HR: `0` = UINT8, `1` = UINT16 (little-endian) |
| 1–2 | Sensor contact: `0b10` = didukung, tidak kontak; `0b11` = didukung, kontak terdeteksi; `0b00/0b01` = tidak didukung |
| 3 | Energy Expended ada (UINT16, kJ) |
| 4 | RR-Interval ada (satu atau lebih UINT16, satuan 1/1024 detik) |
| 5–7 | Reserved |

Urutan field setelah flags: `HR value` → `Energy Expended` (opsional) → `RR-Interval[]` (opsional, sisa byte).

Contoh `06 5A`: flags `0x06` = `0b0000_0110` → UINT8, contact didukung + terdeteksi, tanpa energy/RR. HR = `0x5A` = **90**.

### Pseudocode parser

```swift
struct HRMeasurement {
    let bpm: Int
    let contactSupported: Bool
    let contactDetected: Bool
    let energyExpended: Int?      // kJ
    let rrIntervalsMs: [Double]   // dikonversi dari 1/1024 s
}

func parse(_ d: Data) -> HRMeasurement? {
    let b = [UInt8](d); guard b.count >= 2 else { return nil }
    let flags = b[0]; var i = 1
    let bpm: Int
    if flags & 0x01 != 0 { guard b.count >= 3 else { return nil }; bpm = Int(b[1]) | Int(b[2]) << 8; i = 3 }
    else { bpm = Int(b[1]); i = 2 }
    let contactSupported = flags & 0x04 != 0
    let contactDetected  = flags & 0x02 != 0
    var energy: Int? = nil
    if flags & 0x08 != 0, i + 1 < b.count { energy = Int(b[i]) | Int(b[i+1]) << 8; i += 2 }
    var rr: [Double] = []
    if flags & 0x10 != 0 { while i + 1 < b.count { rr.append(Double(Int(b[i]) | Int(b[i+1]) << 8) * 1000.0 / 1024.0); i += 2 } }
    return HRMeasurement(bpm: bpm, contactSupported: contactSupported, contactDetected: contactDetected, energyExpended: energy, rrIntervalsMs: rr)
}
```

### Kasus uji minimal

| Input hex | bpm | contactDetected | catatan |
|---|---|---|---|
| `06 5A` | 90 | true | data nyata dari jam |
| `06 58` | 88 | true | data nyata dari jam |
| `04 48` | 72 | false | contact didukung tapi tidak kontak |
| `00 48` | 72 | false | contact tidak didukung |
| `01 2C 01` | 300 | false | format UINT16 |
| `16 50 00 04` | 80 | true | RR ada: 0x0400 = 1024 → 1000 ms |
| `06` | n/a | n/a | terlalu pendek → nil |

## Catatan perilaku koneksi

- Saat nRF Connect terhubung ke jam, **My Health tetap bisa berjalan** di iPhone yang sama. Di iOS, satu koneksi BLE ke peripheral dipakai bersama oleh sistem untuk semua app, sehingga app kita kemungkinan besar bisa hidup berdampingan dengan My Health. *(Perlu dikonfirmasi saat uji app.)*

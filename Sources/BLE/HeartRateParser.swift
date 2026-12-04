import Foundation

/// Hasil decode satu notifikasi Heart Rate Measurement (0x2A37).
struct HRMeasurement: Equatable {
    let bpm: Int
    let contactSupported: Bool
    let contactDetected: Bool
    /// Energy Expended dalam kJ, bila ada.
    let energyExpended: Int?
    /// RR-interval dalam milidetik (dikonversi dari satuan 1/1024 detik).
    let rrIntervalsMs: [Double]

    /// Nilai untuk disimpan: `nil` bila jam tidak mendukung sensor contact.
    var contact: Bool? { contactSupported ? contactDetected : nil }
}

/// Parser payload 0x2A37 sesuai Bluetooth Heart Rate Service spec.
/// Pure function supaya mudah dites (lihat docs/01-hardware-findings.md).
enum HeartRateParser {
    static func parse(_ data: Data) -> HRMeasurement? {
        let b = [UInt8](data)
        guard b.count >= 2 else { return nil }
        let flags = b[0]
        var i: Int
        let bpm: Int
        if flags & 0x01 != 0 {
            // Format UINT16 little-endian
            guard b.count >= 3 else { return nil }
            bpm = Int(b[1]) | (Int(b[2]) << 8)
            i = 3
        } else {
            bpm = Int(b[1])
            i = 2
        }
        // Bit 1-2: 0b11 = kontak terdeteksi, 0b10 = didukung tapi tidak kontak,
        // 0b00/0b01 = tidak didukung.
        let contactSupported = flags & 0x04 != 0
        let contactDetected = contactSupported && (flags & 0x02 != 0)

        var energy: Int? = nil
        if flags & 0x08 != 0, i + 1 < b.count {
            energy = Int(b[i]) | (Int(b[i + 1]) << 8)
            i += 2
        }

        var rr: [Double] = []
        if flags & 0x10 != 0 {
            while i + 1 < b.count {
                let raw = Int(b[i]) | (Int(b[i + 1]) << 8)
                rr.append(Double(raw) * 1000.0 / 1024.0)
                i += 2
            }
        }

        return HRMeasurement(bpm: bpm,
                             contactSupported: contactSupported,
                             contactDetected: contactDetected,
                             energyExpended: energy,
                             rrIntervalsMs: rr)
    }

    /// Representasi hex untuk log, mis. "06 5A".
    static func hex(_ data: Data) -> String {
        data.map { String(format: "%02X", $0) }.joined(separator: " ")
    }
}

import Foundation

/// Satu sampel detak jantung, disimpan sebagai satu baris JSON.
/// Kontrak data: lihat docs/02-architecture.md.
struct Sample: Codable, Equatable {
    /// Waktu diterima iPhone, ISO 8601 + offset.
    let ts: String
    let bpm: Int
    /// `nil` (ditulis sebagai `null`) bila jam tidak mendukung sensor contact.
    let contact: Bool?
    /// RR-interval dalam ms.
    let rr: [Double]
    /// Nomor urut monoton untuk deduplikasi saat upload.
    let seq: Int

    enum CodingKeys: String, CodingKey {
        case ts, bpm, contact, rr, seq
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(ts, forKey: .ts)
        try c.encode(bpm, forKey: .bpm)
        if let contact = contact {
            try c.encode(contact, forKey: .contact)
        } else {
            try c.encodeNil(forKey: .contact)
        }
        try c.encode(rr, forKey: .rr)
        try c.encode(seq, forKey: .seq)
    }
}

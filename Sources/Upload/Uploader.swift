import Foundation

/// Lapisan upload ke server (belum dipakai).
///
/// Desain nanti: baca dari disk berdasarkan `lastUploadedSeq`, kirim batch,
/// maju hanya setelah HTTP 2xx. Sampel di disk tidak boleh dihapus sebelum
/// terkonfirmasi terkirim.
protocol Uploader {
    func enqueue(_ samples: [Sample])
    func flush() async
}

final class NoopUploader: Uploader {
    func enqueue(_ samples: [Sample]) {}
    func flush() async {}
}

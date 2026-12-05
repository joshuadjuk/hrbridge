# 07: Heartbeat ke Dead Man's Switch (n8n)

HRBridge bisa menggantikan Shortcut iPhone **"xwatch"** sebagai pengirim heartbeat ke workflow n8n
"Dead Man's Switch (XWatch)". Dokumen untuk pengelola backend: `docs/backend-dms-hrbridge.md`.

## Perilaku app

- Setiap sampel 0x2A37 dari jam (jam mengukur otomatis tiap **5 menit**) → `HeartbeatUploader.enqueue`.
- Sampel dihitung sebagai **tanda hidup** bila `bpm > 0` dan sensor contact **bukan** `false`
  (jam dilepas = tidak dihitung).
- Heartbeat dikirim sebagai **GET** ke URL yang diatur user, paling sering tiap **4 menit**
  (≈ satu kali per pengukuran jam). Gagal → dicoba lagi pada sampel berikutnya (≥ 60 detik kemudian).
- Parameter, meniru Shortcut:
  - `n` = jumlah sampel valid dalam **180 menit** terakhir (dihitung sejak app terakhir dihidupkan;
    setelah app di-restart iOS, `n` mulai dari 0 lagi),
  - `m` = umur sampel valid terakhir dalam **menit** (tersimpan di UserDefaults; `99999` bila belum pernah),
  - `src=hrbridge` (selalu ditambahkan, menimpa `src` yang mungkin ada di URL) supaya `/status` di bot
    bisa menampilkan sumber heartbeat.
- Berjalan juga di background (dibangunkan iOS oleh notifikasi BLE; request dibungkus
  `beginBackgroundTask`). **Tidak** berjalan bila app di-force-quit atau setelah iPhone restart sampai
  app dibuka lagi.

## Pengaturan (di app)

**HRBridge → Dead man's switch → Pengaturan heartbeat**

1. Tempel URL webhook heartbeat dari Shortcut "xwatch" (termasuk token). Bentuk yang didukung:
   - dengan placeholder: `https://<host>/webhook/<path>?<token-param>=<token>&n={n}&m={m}`
   - tanpa placeholder: app menambahkan/mengganti `n` dan `m` di query.
2. Nyalakan **Kirim heartbeat**, **Simpan**, lalu **Kirim heartbeat tes**. Hasil (HTTP status) tampil
   di layar dan di log. Log hanya mencatat host, **bukan** URL lengkap/token.
3. Setelah heartbeat dari HRBridge terbukti masuk (`/status` di bot), Shortcut "xwatch" boleh dimatikan.

URL disimpan di UserDefaults app (sandbox iPhone), tidak pernah di repo.

## Batasan

- Hanya https. Webhook yang menolak token salah secara diam-diam tetap bisa membalas HTTP 200, jadi
  "HTTP 200" di app belum membuktikan token benar; cek `/status` di bot.
- Saat jam dilepas lama, sampel dengan contact `false` tetap memicu heartbeat dengan `n` yang turun dan
  `m` yang membesar, sehingga backend melihat "tidak ada detak jantung" setelah > 180 menit.
- Bila iPhone/BLE mati, tidak ada heartbeat sama sekali (sama seperti Shortcut).

# Untuk pengelola backend DMS: heartbeat dari HRBridge

**Ringkasnya: tidak ada perubahan backend yang wajib.** HRBridge (app iOS milik Joshua) mengirim
heartbeat ke webhook yang **sama** dan dengan **format yang sama** seperti Shortcut iPhone "xwatch".
Dokumen ini menjelaskan apa yang berubah dari sisi pengirim, dan beberapa perubahan opsional yang
disarankan. Sesuai aturan HomeLabJo, workflow DMS hanya diubah dengan persetujuan Joshua.

## 1. Kontrak request (sama seperti Shortcut)

| Item | Nilai |
|---|---|
| Endpoint | Node **Heartbeat (iPhone)**: webhook **GET**, URL & token sama dengan Shortcut (tidak dicantumkan di sini) |
| `n` | Jumlah sampel detak jantung **valid** dalam **180 menit** terakhir (integer ≥ 0) |
| `m` | Umur sampel valid terakhir dalam **menit** (integer ≥ 0; `99999` = belum pernah ada sampel) |
| token | Parameter token yang sama persis dengan Shortcut (ikut di URL yang ditempel user) |
| Parameter lain | Tidak ada. Nama parameter token mengikuti URL Shortcut apa adanya |

Definisi "valid" di sisi app: `bpm > 0` **dan** sensor contact jam tidak bernilai `false`
(jam yang dilepas tidak dihitung sebagai tanda hidup).

## 2. Apa yang berbeda dari Shortcut

| Aspek | Shortcut "xwatch" | HRBridge |
|---|---|---|
| Sumber data | Apple Health / Apple Watch | XWatch H4 langsung lewat Bluetooth (Heart Rate Measurement 0x2A37) |
| Pemicu kirim | Jadwal/otomasi Shortcut | Setiap jam selesai mengukur (otomatis **tiap 5 menit**), dibatasi maks. 1 heartbeat / 4 menit |
| Frekuensi | Tergantung otomasi | ≈ **12 per jam, ≈ 288 per hari** selama jam dipakai & dekat iPhone |
| Nilai `m` saat normal | Bervariasi | Hampir selalu **0–5** |
| Saat iPhone/BLE mati, app di-force-quit, atau iPhone restart | Tidak ada heartbeat | Tidak ada heartbeat (sama) |

Dampak: jumlah eksekusi workflow dari node Heartbeat naik ke ±288/hari, dan static data
(`lastAlive`, `beats`, …) ditulis sesering itu. Logika tahap (12 jam / 48 jam) **tidak terpengaruh**.

## 3. Kasus tepi yang perlu diketahui

1. **Jam dilepas tapi masih tersambung.** App tetap mengirim heartbeat tiap ada pengukuran, dengan `n`
   yang turun dan `m` yang terus membesar. Setelah > 180 menit, backend menganggapnya "tidak ada detak
   jantung", dan jalur pesan *"iPhone mengirim sinyal, tapi TIDAK ada detak jantung…"* berjalan seperti
   biasa.
2. **App baru dihidupkan ulang oleh iOS.** Penghitung `n` mulai dari 0 lagi (disimpan di memori),
   sedangkan `m` tetap benar (disimpan permanen). Jadi bisa muncul kombinasi `n` kecil + `m` kecil.
   Kalau backend menolak heartbeat dengan `n = 0` walau `m ≤ 180`, kasus ini hanya terjadi bila sampel
   pertama setelah restart berstatus "jam dilepas". Dampaknya kecil.
3. **HTTP 200 untuk token salah.** Webhook menolak token salah diam-diam. App menampilkan status HTTP,
   jadi Joshua memverifikasi lewat `/status` di bot.
4. **Shortcut dan HRBridge berjalan bersamaan** selama masa transisi. Keduanya valid; heartbeat mana pun
   me-reset timer. Tidak ada konflik.

## 4. Perubahan backend opsional (disarankan, tidak wajib)

Urut dari yang paling berguna:

1. **Catat sumber heartbeat.** Terima parameter opsional `src` (mis. `src=hrbridge` / `src=shortcut`) dan
   tampilkan di `/status` (contoh: "heartbeat terakhir: 14:35 via HRBridge, umur sampel 0 mnt"). App belum
   mengirim `src`; bisa ditambahkan di app dalam beberapa baris begitu backend siap. Parameter tak dikenal
   saat ini seharusnya diabaikan, tapi mohon dikonfirmasi bahwa validasi tidak menolak query tambahan.
2. **Kurangi tulis static data.** Bila 288 eksekusi/hari terasa berat: abaikan heartbeat yang datang
   < 10 menit sejak heartbeat valid terakhir **saat sudah tahap 0** (cukup perbarui `lastAlive` di memori
   eksekusi berikutnya), tapi tetap proses langsung bila tahap ≥ 1 agar recovery cepat.
3. **Opsional `bpm`.** Terima `bpm` (detak terakhir) untuk ditampilkan di `/status`/briefing pagi. Tidak
   dipakai untuk keputusan tahap.
4. **Jangka panjang:** pindah ke POST dengan token di header (bukan query) supaya token tidak tercatat di
   log akses/proxy. Butuh perubahan di app dan Shortcut sekaligus; tidak mendesak.

## 5. Uji yang disarankan setelah Joshua mengaktifkan HRBridge

1. Joshua menekan **Kirim heartbeat tes** di app → cek eksekusi node Heartbeat di n8n (nilai `n`, `m`,
   token valid).
2. `/status` di bot menunjukkan heartbeat baru.
3. Biarkan ±30 menit dengan jam dipakai → harus ada ±6 eksekusi heartbeat.
4. Catatan per 5 Des 2026: tunnel Cloudflare ke homelab sedang down sejak 11:23 WIB; uji end-to-end
   baru bisa dilakukan setelah tunnel pulih.

# 05: Roadmap

## Fase 0: Riset ✅
- [x] Identifikasi jam di nRF Connect
- [x] Temukan Heart Rate Service 0x180D / 0x2A37 (Notify)
- [x] Verifikasi data nyata: `06 5A` = 90 bpm, interval ~2 detik

## Fase 1: Pipeline build (sekarang)
- [ ] Buat repo GitHub (publik disarankan agar menit Actions gratis)
- [ ] `project.yml` + app SwiftUI "Hello HRBridge"
- [ ] Workflow `build.yml` menghasilkan `HRBridge.ipa`
- [ ] Sideload berhasil dan app terbuka di iPhone

## Fase 2: BLE + penyimpanan lokal (MVP)
- [ ] `HeartRateParser` + unit test hijau di CI
- [ ] `HRBridgeManager`: retrieve/connect/subscribe/reconnect + state restoration
- [ ] `SampleStore`: JSONL per hari di `Documents/data/`
- [ ] `AppLog` + log viewer
- [ ] UI status
- [ ] Lulus kriteria MVP di `03-ios-app-spec.md`

## Fase 3: Uji lapangan
- [ ] Apakah jam terus mengirim notifikasi saat idle (tidak sedang mengukur manual)?
- [ ] Layar terkunci 1 jam, lalu semalaman: berapa persen sampel yang tertangkap?
- [ ] Apakah My Health & notifikasi jam tetap normal?
- [ ] Dampak baterai iPhone & jam
- [ ] Perilaku saat app kedaluwarsa (7 hari)

## Fase 4: Server (ditunda)
- [ ] Pilih tempat: Google Sheets + Apps Script / VPS + FastAPI / Supabase / lainnya
- [ ] Finalisasi kontrak payload (draft di `02-architecture.md`)
- [ ] Implementasi `HTTPUploader` (batch, retry, `lastUploadedSeq`)
- [ ] Autentikasi sederhana (API key di header) + HTTPS
- [ ] Dashboard (mis. Grafana)

## Pertanyaan terbuka
1. Apakah jam memancarkan HR terus-menerus, atau hanya saat mode pengukuran/workout? Jika hanya saat mengukur, apakah ada perintah via service `FD35` untuk memicu pengukuran kontinu? (Reverse-engineering hanya bila perlu.)
2. Apakah resolusi 2 detik perlu disimpan penuh, atau cukup agregat per menit di server?
3. Retensi data lokal: berapa hari file JSONL disimpan di iPhone setelah upload tersedia?

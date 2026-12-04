# XWatch HR Bridge

Mencatat data detak jantung (heart rate) dari smartwatch **Infinix XWatch H4** secara terus-menerus, memakai **iPhone saja** sebagai bridge, lalu (nanti) mengirimnya ke server log.

## Status

| Lapisan | Status |
|---|---|
| Riset BLE jam | ✅ Selesai. Jam memakai Heart Rate Service standar (0x180D), notify tiap ~2 detik |
| App iOS (bridge) | 🚧 Tahap sekarang |
| Build tanpa Mac (GitHub Actions + sideload) | 🚧 Tahap sekarang |
| Server / database / dashboard | ⏸️ Ditunda. Dibahas setelah infra bawah jadi |

## Gambaran besar

```
XWatch H4 ──BLE notify (2A37, ~2 dtk)──> iPhone (app HRBridge) ──[nanti] HTTPS──> Server log
                                              │
                                              └─ simpan lokal (JSONL per hari), bisa diekspor via app Files
```

## Struktur dokumen

| File | Isi |
|---|---|
| `CLAUDE.md` | Instruksi kerja untuk Claude Code (baca ini dulu) |
| `docs/01-hardware-findings.md` | Hasil scan BLE jam dengan nRF Connect: service, characteristic, format data |
| `docs/02-architecture.md` | Arsitektur, keputusan desain, dan alternatif yang sudah dipertimbangkan |
| `docs/03-ios-app-spec.md` | Spesifikasi app iOS: perilaku BLE, background, penyimpanan, UI |
| `docs/04-build-and-sideload.md` | Build di GitHub Actions (macOS runner) + install via Sideloadly/AltStore |
| `docs/05-roadmap.md` | Tahapan kerja, checklist, dan pertanyaan terbuka |

## Batasan utama

- **Tidak ada Mac.** Semua build iOS dilakukan di GitHub Actions; project Xcode dibuat dengan XcodeGen.
- **Apple ID gratis.** App sideload kedaluwarsa tiap 7 hari, maksimal 3 app aktif.
- **Server belum ditentukan.** App harus berguna sendiri dulu (data tersimpan lokal), dengan lapisan upload yang bisa dipasang belakangan.

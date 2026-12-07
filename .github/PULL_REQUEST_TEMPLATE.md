<!-- Terima kasih sudah berkontribusi ke JosJob!
     Isi bagian di bawah ini agar PR mudah ditinjau.
     Baca CONTRIBUTING.md dan CODE_OF_CONDUCT.md bila belum.
     Jangan menempelkan secret, token, CV asli, atau data pribadi pengguna. -->

## Ringkasan

<!-- Apa yang diubah PR ini dan mengapa? Satu-dua kalimat. -->

## Issue terkait

<!-- Contoh: Closes #123. Tulis "Tidak ada" bila tidak terkait issue. -->

## Jenis perubahan

- [ ] Perbaikan bug
- [ ] Fitur baru
- [ ] Refactor (tanpa perubahan perilaku)
- [ ] Dokumentasi
- [ ] Migrasi database
- [ ] Perubahan konfigurasi / deployment
- [ ] Lainnya: <!-- sebutkan -->

## Area yang disentuh

<!-- Centang semua yang relevan. -->

- [ ] `apps/josjob` (akun, organisasi, RBAC, pembayaran, Repo)
- [ ] `apps/josjob_web` (API, LiveView admin, autentikasi, Channels)
- [ ] `apps/josjob_job` (lowongan)
- [ ] `apps/josjob_lrn` (pembelajaran)
- [ ] `apps/josjob_doc` (dokumen)
- [ ] `apps/josjob_ms` (media / storage)
- [ ] `apps/josjob_rag` / `apps/josjob_ai`
- [ ] `apps/josjob_fe` (Flutter)
- [ ] `config/`, `rel/`, `deployment/`, Docker
- [ ] `docs/`, `PRD/`, `e2e/`

## Cara menguji

<!-- Langkah yang bisa diikuti reviewer untuk memverifikasi perubahan ini,
     termasuk data uji yang dipakai. Gunakan data sintetis, bukan data asli. -->

1.
2.
3.

## Pemeriksaan yang dijalankan

<!-- Centang yang benar-benar kamu jalankan dan sebutkan hasilnya.
     Bila ada yang tidak bisa dijalankan, jelaskan alasannya. -->

- [ ] `mix precommit` dari root — hasil:
- [ ] `flutter analyze` dan `flutter test` dari `apps/josjob_fe` — hasil:
- [ ] E2E Playwright dari `e2e/` — hasil:
- [ ] Diuji manual di browser / perangkat — hasil:

## Dampak dan risiko

<!-- Jawab yang relevan, hapus yang tidak. -->

- **Breaking change:** <!-- API, skema, atau perilaku yang berubah untuk pengguna/klien lama -->
- **Migrasi:** <!-- migrasi baru, pengaruhnya ke data lama, dan rencana rollback -->
- **Variabel environment baru:** <!-- nama variabel dan contoh nilai palsu; perbarui README/docs bila perlu -->
- **Keamanan & privasi:** <!-- pengaruh ke autentikasi, izin organisasi, akses dokumen, atau data pribadi -->
- **Dokumentasi:** <!-- dokumen kontrak API / README yang diperbarui di PR ini -->

## Tangkapan layar / rekaman

<!-- Untuk perubahan UI Flutter atau LiveView: sebelum dan sesudah.
     Samarkan data pribadi. Hapus bagian ini bila tidak relevan. -->

## Checklist

- [ ] PR ini fokus pada satu tujuan dan branch dibuat dari `main` terkini
- [ ] Test ditambahkan atau diperbarui untuk perilaku yang berubah
- [ ] Tidak ada secret, token, isi `envs/`, CV asli, atau data pribadi dalam diff
- [ ] Pengguna tanpa organisasi/izin yang sesuai tetap ditolak (bila menyentuh otorisasi)
- [ ] Dokumentasi diperbarui bila perilaku, API, atau konfigurasi berubah
- [ ] Saya menyetujui kontribusi ini dilisensikan di bawah AGPL-3.0

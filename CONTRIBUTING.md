# Berkontribusi ke JosJob

Terima kasih sudah mau berkontribusi. JosJob menghubungkan pencarian kerja dan
pembelajaran dengan arah produk **Match → Gap → Learn → Re-match**: mencocokkan
CV dengan lowongan, mengenali kekurangan skill, merekomendasikan pembelajaran,
lalu mencocokkan ulang.

Panduan ini membantu kontribusi kamu mudah ditinjau dan aman bagi pengguna.
Baca juga [Code of Conduct](CODE_OF_CONDUCT.md) sebelum berpartisipasi, dan
[SECURITY.md](SECURITY.md) bila kamu menemukan kerentanan — kerentanan tidak
boleh dilaporkan lewat issue publik.

## Cara berkontribusi

- **Melaporkan bug** — gunakan template *Bug report*.
- **Mengusulkan fitur** — gunakan template *Feature request*. Jelaskan masalah
  yang ingin dipecahkan, bukan hanya solusi yang kamu inginkan.
- **Memperbaiki dokumentasi** — PR kecil untuk README dan `docs/` sangat
  diterima.
- **Menulis kode** — untuk perubahan besar, buka issue dulu dan tunggu
  tanggapan maintainer sebelum mulai, supaya pekerjaanmu tidak sia-sia bila
  arahnya ternyata berbeda.

## Struktur repositori

Backend adalah modular monolith: sepuluh aplikasi Elixir dalam satu umbrella,
satu release OTP `josjob`, satu endpoint Phoenix, dan database bersama melalui
`Josjob.Repo`. Frontend Flutter berada di repositori yang sama tetapi di luar
daftar app Mix.

| Direktori | Tanggung jawab |
| --- | --- |
| `apps/josjob` | Akun, organisasi, RBAC, pembayaran, Repo, migrasi dan seed |
| `apps/josjob_web` | HTTP/JSON API, LiveView admin, autentikasi web dan Phoenix Channels |
| `apps/josjob_job` | Resource lowongan, pencarian dan operasi employer |
| `apps/josjob_lrn` | Katalog, kelas, enrollment dan materi pembelajaran |
| `apps/josjob_doc` | Dokumen dan grant akses |
| `apps/josjob_ms` | Provider media Cloudflare dan storage kompatibel S3 |
| `apps/josjob_rag` | Ekstraksi dan ingestion dokumen |
| `apps/josjob_ai` | Kerangka agent Jido; analisis CV dan matching masih direncanakan |
| `apps/josjob_quiz`, `apps/josjob_rt` | App scaffold; signaling aktif berada di `josjob_web` |
| `apps/josjob_fe` | Flutter client, layanan API, session dan outbox onboarding |
| `config/`, `rel/`, `deployment/` | Konfigurasi, helper release dan berkas deployment |
| `docs/`, `PRD/`, `e2e/` | Dokumentasi teknis, spesifikasi produk dan Playwright |

Migrasi database berada di `apps/josjob/priv/repo/migrations`. Gunakan source
dan test terkini untuk memverifikasi perilaku; sebagian inventaris di
dokumentasi mendeskripsikan snapshot lama.

## Menyiapkan lingkungan lokal

Cara termudah adalah Docker, karena menghindari kendala build native Windows
pada dependensi Rust/NIF `xberg`. Langkah lengkapnya ada di
[README](README.md#menjalankan-stack-lokal-dengan-docker). Ringkasnya:

1. Buat `envs/.env` di root repositori sesuai contoh di README. Direktori
   `envs/` diabaikan Git — jangan pernah meng-commit isinya.
2. Jalankan stack:

   ```bash
   docker compose -f docker-compose.fullstack.yml --env-file envs/.env up -d --build
   ```

   Flutter web di <http://localhost:8081>, Phoenix API di
   <http://localhost:4000>, PostgreSQL di `localhost:5438`.

Untuk pengembangan backend di host, gunakan Linux/WSL. Versi tool dipatok di
`.tool-versions`: Elixir `1.19.5-otp-27`, Erlang `27.3.4.3`, Node `24.13.0`,
dan Rust `1.96.1`. Database harus mendukung PostgreSQL 16+.

```bash
docker compose --env-file envs/.env up -d paradedb
mix deps.get
mix ecto.setup
mix assets.setup
mix assets.build
iex -S mix phx.server
```

Untuk Flutter (Dart `^3.12.0`):

```bash
cd apps/josjob_fe
flutter pub get
flutter run -d chrome --web-port=8081 --dart-define=API_BASE_URL=http://localhost:4000
```

`API_BASE_URL` dan `GOOGLE_CLIENT_ID` adalah konfigurasi saat build; mengubah
environment backend saja tidak memperbarui bundle Flutter.

## Alur kerja

1. Fork repositori ini, lalu buat branch dari `main` dengan nama yang
   deskriptif, misalnya `fix/job-search-pagination` atau
   `feat/saved-jobs`.
2. Buat perubahan sekecil dan sefokus mungkin. Satu PR untuk satu tujuan.
3. Tambahkan atau perbarui test untuk perilaku yang kamu ubah.
4. Jalankan pemeriksaan di bawah ini.
5. Buka pull request ke `main` dan isi template-nya dengan lengkap.

Pesan commit mengikuti gaya
[Conventional Commits](https://www.conventionalcommits.org/id/v1.0.0/),
misalnya `fix(jobs): perbaiki pagination pencarian lowongan` atau
`docs: perjelas langkah setup Docker`.

## Pemeriksaan sebelum membuka PR

Dari root repositori, jalankan pemeriksaan backend yang diwajibkan:

```bash
mix precommit
```

Alias ini berjalan dalam environment test dan menjalankan compile dengan
warnings sebagai error, `deps.unlock --unused`, format dan test. Periksa diff
setelahnya karena alias dapat mengubah file. `mix test` dapat dipakai untuk
menjalankan suite secara terpisah.

Untuk perubahan Flutter, dari `apps/josjob_fe`:

```bash
flutter analyze
flutter test
```

Untuk perubahan yang menyentuh alur pengguna secara menyeluruh, jalankan E2E
Playwright dari direktori `e2e` setelah stack berjalan:

```bash
npm ci
npx playwright install chromium
npm test
```

Set `BASE_URL=http://localhost:8081`, `TEST_EMAIL` dan `TEST_PASSWORD` pada
shell atau `e2e/.env` sebelum test.

Sebutkan di PR pemeriksaan mana yang kamu jalankan dan hasilnya. Bila ada
pemeriksaan yang tidak bisa kamu jalankan, jelaskan alasannya — itu lebih baik
daripada diam.

## Aturan penting

- **Jangan commit secret.** Token, API key, kata sandi, dan isi `envs/` tidak
  boleh masuk Git. Gunakan nilai contoh yang jelas-jelas palsu di dokumentasi.
- **Jangan commit data pribadi.** CV asli, data lamaran, nomor telepon, dan
  dokumen pengguna tidak boleh masuk kode, test fixture, screenshot, atau
  issue. Gunakan data sintetis.
- **Hormati batas organisasi dan izin.** Lowongan dibatasi organisasi dan izin
  `jobs:read`, `jobs:post`, atau `jobs:manage`. Perubahan yang melonggarkan
  pemeriksaan membership/permission harus dijelaskan alasannya di PR dan
  disertai test yang membuktikan pengguna tanpa izin tetap ditolak.
- **Migrasi harus aman.** Migrasi baru tidak boleh menghapus atau mengubah
  makna data yang sudah ada tanpa penjelasan dan rencana rollback di PR.
- **Perubahan API adalah kontrak.** Bila kamu mengubah endpoint, perbarui
  dokumentasi kontraknya di `docs/` pada PR yang sama.
- **Jangan mengasumsikan CI/CD.** Checkout ini tidak menyertakan workflow
  CI/CD, jadi pemeriksaan lokal di atas adalah bukti utama bahwa perubahanmu
  bekerja.

## Lisensi kontribusi

JosJob dilisensikan di bawah
[GNU Affero General Public License v3.0](LICENSE). Dengan mengirimkan
kontribusi, kamu menyetujui kontribusimu dilisensikan di bawah lisensi yang
sama, dan kamu menyatakan berhak mengirimkan kontribusi tersebut.

## Pertanyaan

Bila ragu apakah suatu perubahan cocok, buka issue *Feature request* dan
tanyakan dulu. Untuk hal yang menyangkut keamanan atau data pengguna, ikuti
[SECURITY.md](SECURITY.md).

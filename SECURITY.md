# Security Policy

JosJob menangani akun pengguna, CV dan dokumen, lamaran kerja, chat, serta
pembayaran enrollment. Keamanan dan privasi data tersebut kami anggap serius.
Terima kasih sudah membantu menjaganya.

## Versi yang didukung

JosJob belum menerbitkan release. Hanya branch `main` terkini yang menerima
perbaikan keamanan.

| Versi | Didukung |
| --- | --- |
| `main` (terkini) | ✅ |
| Commit atau fork lama | ❌ |

Bila kamu menjalankan deployment sendiri, perbarui ke `main` terkini sebelum
melaporkan masalah, untuk memastikan masalahnya belum diperbaiki.

## Melaporkan kerentanan

**Jangan membuka issue publik untuk kerentanan keamanan.** Issue publik dapat
dimanfaatkan sebelum perbaikan tersedia, dan dapat membocorkan data pengguna.

Laporkan secara privat melalui GitHub Private Vulnerability Reporting:

<https://github.com/ZygmaCore/JosJob/security/advisories/new>

Bila tombol tersebut tidak tersedia, hubungi maintainer di
**[ISI EMAIL MAINTAINER DI SINI]** dengan subjek diawali `[SECURITY]`.

Sertakan sebisa mungkin:

- Deskripsi kerentanan dan dampaknya (siapa yang terdampak, data atau akses
  apa yang bisa diperoleh penyerang)
- Langkah reproduksi, idealnya dengan akun dan data uji milikmu sendiri
- Endpoint, file, atau commit yang terkait
- Bukti konsep seperlunya — berhenti pada bukti minimal, jangan mengakses,
  mengubah, atau mengunduh data pengguna lain
- Saran perbaikan bila kamu punya

Jangan melampirkan CV asli, dokumen pengguna, token yang masih berlaku, atau
secret apa pun dalam laporan. Samarkan nilai sensitif; kami tidak membutuhkannya
untuk memahami masalah.

## Apa yang terjadi setelah laporan

- Kami berusaha mengonfirmasi penerimaan laporan dalam **7 hari**.
- Kami akan menanyakan hal yang belum jelas dan memberi kabar perkembangan
  perbaikan. Waktu perbaikan bergantung pada tingkat keparahan dan kompleksitas;
  kami tidak menjanjikan tanggal tertentu.
- Kami memintamu tidak mengungkapkan kerentanan ke publik sampai perbaikan
  tersedia dan pengguna deployment punya kesempatan memperbarui. Bila kamu
  berencana mengungkapkan pada tanggal tertentu, sampaikan sejak awal agar
  bisa kita sepakati bersama.
- Dengan izinmu, kami akan mencantumkan namamu sebagai pelapor pada advisory
  atau catatan perbaikan.

## Ruang lingkup

Hal-hal berikut termasuk dalam ruang lingkup dan sangat kami hargai laporannya:

- Bypass autentikasi: login email/password, Google OAuth, JWT dan rotasi
  refresh token, serta login password CMS sementara (`CMS_PASSWORD_LOGIN`)
- Bypass otorisasi: akses lintas organisasi, pelanggaran izin seperti
  `jobs:read` / `jobs:post` / `jobs:manage`, dan akses admin LiveView tanpa
  membership/permission atau superuser yang sesuai
- Akses dokumen tanpa hak: URL bertanda tangan ke storage kompatibel S3,
  grant akses dokumen, dan kebocoran CV atau materi pembelajaran
- Kebocoran data lewat API, Phoenix Channels (notifikasi dan live room), chat
  lamaran/coaching, atau ingestion RAG
- Masalah pembayaran: verifikasi webhook Stripe dan manipulasi enrollment
  berbayar
- Injeksi (SQL, command, template), XSS, CSRF, SSRF, dan upload file berbahaya
  pada media Cloudflare Stream/Realtime maupun dokumen
- Secret yang ter-commit atau terekspos di konfigurasi, log, atau respons API

Di luar ruang lingkup:

- Serangan yang membutuhkan akses fisik atau perangkat korban yang sudah
  dikuasai
- Social engineering terhadap maintainer atau pengguna
- Laporan hasil pemindaian otomatis tanpa bukti dampak nyata
- Kerentanan pada layanan pihak ketiga (Google, Stripe, Cloudflare, Resend,
  Atomic Server) — laporkan ke penyedia masing-masing, kecuali bila kesalahan
  konfigurasi atau integrasi di JosJob yang menyebabkannya
- Denial of service volumetrik

## Pengujian yang bertanggung jawab

- Gunakan hanya akun, organisasi, dan data milikmu sendiri.
- Berhenti dan laporkan segera bila kamu tidak sengaja mengakses data orang
  lain; jangan menyalin atau menyebarkannya.
- Jangan mengganggu ketersediaan layanan dan jangan melakukan pengujian beban
  tanpa izin tertulis maintainer.

Kami tidak akan mengambil tindakan hukum terhadap peneliti yang melaporkan
dengan itikad baik dan mengikuti kebijakan ini.

## Praktik keamanan untuk kontributor dan operator

- Secret hanya hidup di `envs/.env` atau environment proses, tidak pernah di
  Git. Deployment wajib memakai `SECRET_KEY_BASE` dan `TOKEN_SIGNING_SECRET`
  sendiri, dibuat dengan `mix phx.gen.secret`.
- `CMS_PASSWORD_LOGIN` hanya untuk sementara selama Google OAuth belum jalan
  dan rute auth web belum memiliki rate limiting. Matikan dan hapus fiturnya
  setelah OAuth berfungsi.
- Rotasi kredensial integrasi (Stripe, Cloudflare, S3, Resend, Atomic Server)
  segera bila diduga bocor, dan laporkan kebocorannya melalui jalur privat di
  atas.

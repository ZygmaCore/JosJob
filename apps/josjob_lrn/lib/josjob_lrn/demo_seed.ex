defmodule JosjobLrn.DemoSeed do
  @moduledoc """
  Demo seed: 1759 baris data sintetis di SEMUA tabel yang bisa di-seed lewat Ash
  atau Ecto polos (33 tabel, termasuk `jobs` — tabel lowongan yang baru ada sejak
  `20261111151922_create_jobs` — plus tabel-tabel baru sejak Nov 2026: coaching,
  sertifikat learner, profil CV kandidat, lamaran + event-nya, chat, kurikulum
  mandiri (lesson/study/award), dan `skill_tags` di course).

  Cara pakai (dari root repo):

      mix run apps/josjob/priv/repo/demo_seeds.exs

  Atau dari `iex -S mix`:

      JosjobLrn.DemoSeed.seed()

  Prinsipnya — simple, reusable, no rocket science:

    * SATU modul, SATU fungsi utama (`seed/0`), tanpa dependency baru.
    * Deterministik: `:rand` di-seed tetap, jadi tiap run menghasilkan data yang
      sama (email `demo001@josjob.test`, dst.). Password semua user demo:
      `"demo1234"`.
    * Idempotent: tiap baris dicari dulu by natural key (email, nama, judul,
      atau upsert identity); run kedua tidak menduplikasi.
    * Total SELALU 1759: distribusi ada di `@counts`, dan `seed/0` raise bila
      jumlah baris yang di-ensure bukan 1759 (menangkap perubahan skema).
    * TIDAK dipanggil dari `Josjob.Release.seed/0` — data demo tidak boleh
      ikut ter-seed otomatis tiap deploy. Jalankan script ini hanya di dev/demo.

  Yang TIDAK masuk hitungan 1759 (sengaja, bukan kelupaan):

    * Master data (countries, industries, professions, skills) — sudah di-seed
      `Josjob.Release.seed/0` dari modul `*Data`; script ini HANYA memakainya
      sebagai lookup. `seed/0` memanggil `Josjob.Release.seed()` dulu supaya
      base data selalu ada.
    * RBAC (permissions, roles, role_permissions) — di-provision per org oleh
      `Josjob.Rbac.Provisioning`; script ini memanggilnya untuk tiap org demo
      (infra, bukan data demo).
    * `tokens`, `user_identities` — internal auth, jangan pernah di-seed.
    * `lectures`, `transcripts`, `video_checkpoints` — tabel ada di migrasi tapi
      TIDAK punya Ash resource, jadi tidak ada jalur seed lewat Ash.
    * `payment_webhook_events` — log webhook Stripe; tidak bermakna sebagai
      data demo.
    * RAG (`rag_embeddings`, `rag_cv_analyses`, `rag_job_matches`) — di-seed
      oleh `JosjobRag.DemoSeeds` (termasuk embedding deterministik lokal);
      runner `demo_seeds.exs` memanggil kedua seeder berurutan. Alasannya
      struktural: `:josjob_lrn` tidak depend ke `:josjob_rag` (dan `:josjob_rt`
      malah depend ke `:josjob_lrn`, jadi `JosjobRt.Message` tidak bisa
      direferensikan dari sini — `chat_messages` di-seed lewat
      `Repo.insert_all` schemaless, tanpa modul schema).

  Riwayat singkat: script ini pertama ditulis saat repo masih bernama lama,
  lalu ditulis ulang setelah `git pull` (12 Nov 2026) karena remote `dev`
  sudah rebrand total ke Josjob (path `apps/josjob*`, namespace `Josjob*`)
  plus tabel `jobs` baru. Versi lama (commit lokal yang tidak pernah di-push)
  dibuang — jangan dicari lagi.

  Catatan verifikasi: script ini ditulis dari definisi resource di repo
  (dicek satu per satu: atribut, action `accept`, dan identity — semua file
  resource yang dipakai terverifikasi rename-only dari versi lama, kecuali
  `JosjobJob.Job` yang baru). BELUM sempat dieksekusi terhadap DB apa pun
  (tidak ada Postgres di VM ini) — jalankan sekali di mesin dev
  (`mix ecto.reset` dulu bila DB sudah berisi data demo lama, atau biarkan
  idempotent-nya bekerja) dan laporkan error bila ada.
  """
  require Ash.Query

  alias Josjob.Accounts.{Profile, User, UserDetail}
  alias Josjob.Invitations.Invitation
  alias Josjob.Orgs.{Industry, Membership, Organization, Skill}
  alias Josjob.Payments.{Customer, Payment, Price, Product, Subscription}
  alias Josjob.Rbac.{Catalog, MembershipRole, Provisioning, Role}
  alias Josjob.Repo
  alias JosjobDoc.Documents.{Document, DocumentAccessGrant}
  alias JosjobJob.Application, as: JobApplication
  alias JosjobJob.{ApplicationEvent, CurriculumVitae, CvProfile, Job}

  alias JosjobLrn.Coaching.Booking, as: CoachBooking
  alias JosjobLrn.Coaching.Profile, as: CoachProfile
  alias JosjobLrn.Coaching.Slot, as: CoachSlot
  alias JosjobLrn.Certificates.Certificate
  alias JosjobLrn.CourseAwards

  alias JosjobLrn.Learning.{
    Class,
    Course,
    CourseIndustry,
    CourseLesson,
    CourseOrganization,
    CourseStudy,
    Enrollment,
    Section,
    SectionOrganization
  }

  @password "demo1234"
  @email_domain "josjob.test"
  @rand_seed {42, 7, 2026}

  # Distribusi 1759 baris. Ubah di sini (dan hanya di sini) bila perlu;
  # `seed/0` akan raise bila totalnya bukan 1759.
  @counts [
    organizations: 10,
    users: 160,
    memberships: 90,
    membership_roles: 90,
    profiles: 50,
    user_details: 40,
    sections: 7,
    courses: 91,
    classes: 182,
    enrollments: 120,
    jobs: 60,
    documents: 36,
    document_access_grants: 18,
    invitations: 24,
    payment_products: 6,
    payment_prices: 12,
    payment_customers: 18,
    payment_subscriptions: 10,
    payments: 10,
    section_organizations: 14,
    course_organizations: 91,
    course_industries: 130,
    coaching_profiles: 12,
    coaching_slots: 24,
    coaching_bookings: 12,
    learner_certificates: 24,
    candidate_cv_profiles: 50,
    job_applications: 30,
    job_application_events: 30,
    chat_messages: 24,
    course_lessons: 182,
    course_studies: 90,
    course_awards: 12
  ]

  @doc "Distribusi default (jumlah baris per tabel)."
  def counts, do: @counts

  @doc "Total baris yang di-seed (harus 1759)."
  def total, do: Enum.sum(Keyword.values(@counts))

  @doc """
  Seed 1759 baris data demo. Opts:

    * `:counts` — keyword override, mis. `seed(counts: [users: 50])`.
    * `:rand_seed` — tuple seed `:rand`, default `{42, 7, 2026}`.

  Mengembalikan map `%{tabel => jumlah}` bila sukses; raise bila total != 1759.
  """
  def seed(opts \\ []) do
    counts = Keyword.merge(@counts, Keyword.get(opts, :counts, []))
    :rand.seed(:exsss, Keyword.get(opts, :rand_seed, @rand_seed))
    {:ok, _} = Application.ensure_all_started(:josjob_lrn)

    # Base data dulu (superuser, org Atveti, RBAC, master data, katalog sampel).
    # Idempotent; wajib ada sebelum demo seed (dipakai sebagai owner/lookup).
    superuser = Josjob.Release.seed()

    users = seed_users(counts[:users])
    orgs = seed_organizations(counts[:organizations], superuser.id)
    provision_org_roles(orgs)
    memberships = seed_memberships(counts[:memberships], users, orgs)
    roles_count = seed_membership_roles(counts[:membership_roles], memberships)
    profiles_count = seed_profiles(counts[:profiles], users)
    details_count = seed_user_details(counts[:user_details], users)
    sections = seed_sections(counts[:sections])
    {courses, course_orgs} = seed_courses(counts[:courses], sections, orgs)
    classes = seed_classes(counts[:classes], courses, course_orgs, users)
    enrollments_count = seed_enrollments(counts[:enrollments], classes, users)
    jobs_count = seed_jobs(counts[:jobs], orgs, users)
    documents = seed_documents(counts[:documents], courses, course_orgs, users)
    grants_count = seed_grants(counts[:document_access_grants], documents, users, superuser.id)
    invitations_count = seed_invitations(counts[:invitations], orgs, superuser.id)
    products = seed_products(counts[:payment_products])
    prices = seed_prices(counts[:payment_prices], products)
    customers = seed_customers(counts[:payment_customers], users)
    subscriptions_count = seed_subscriptions(counts[:payment_subscriptions], customers, prices)
    payments_count = seed_payments(counts[:payments], customers, prices)
    section_orgs_count = seed_section_orgs(counts[:section_organizations], sections, orgs)
    course_orgs_count = seed_course_orgs(counts[:course_organizations], courses, course_orgs)
    course_industries_count = seed_course_industries(counts[:course_industries], courses)

    # Tabel baru (Nov 2026). Urutan penting: lessons sebelum studies, studies
    # sebelum awards (award hanya untuk study yang fully completed); cv_profiles
    # sebelum applications (snapshot lamaran dibaca dari CV); applications
    # sebelum events + chat.
    coaches = seed_coaching_profiles(counts[:coaching_profiles], users)
    slots = seed_coaching_slots(counts[:coaching_slots], coaches)
    bookings_count = seed_coaching_bookings(counts[:coaching_bookings], slots, users)
    certificates_count = seed_certificates(counts[:learner_certificates], users)
    cv_profiles = seed_cv_profiles(counts[:candidate_cv_profiles], users)
    lessons = seed_lessons(counts[:course_lessons], courses)
    studies = seed_studies(counts[:course_studies], courses, users, lessons)
    awards_count = seed_awards(counts[:course_awards], studies, users, courses)
    active_jobs = Job |> Ash.Query.filter(status == "active") |> Ash.read!(authorize?: false)
    applications = seed_applications(counts[:job_applications], users, active_jobs)

    events_count =
      seed_application_events(counts[:job_application_events], applications, active_jobs)

    chat_count = seed_chat_messages(counts[:chat_messages], applications, active_jobs)

    result = %{
      organizations: length(orgs),
      users: length(users),
      memberships: length(memberships),
      membership_roles: roles_count,
      profiles: profiles_count,
      user_details: details_count,
      sections: length(sections),
      courses: length(courses),
      classes: length(classes),
      enrollments: enrollments_count,
      jobs: jobs_count,
      documents: length(documents),
      document_access_grants: grants_count,
      invitations: invitations_count,
      payment_products: length(products),
      payment_prices: length(prices),
      payment_customers: length(customers),
      payment_subscriptions: subscriptions_count,
      payments: payments_count,
      section_organizations: section_orgs_count,
      course_organizations: course_orgs_count,
      course_industries: course_industries_count,
      coaching_profiles: length(coaches),
      coaching_slots: length(slots),
      coaching_bookings: bookings_count,
      learner_certificates: certificates_count,
      candidate_cv_profiles: length(cv_profiles),
      job_applications: length(applications),
      job_application_events: events_count,
      chat_messages: chat_count,
      course_lessons: length(lessons),
      course_studies: length(studies),
      course_awards: awards_count
    }

    total = Enum.sum(Map.values(result))

    if total != 1759 do
      raise "JosjobLrn.DemoSeed: total #{total}, harus 1759. Cek @counts."
    end

    IO.puts("""
    Demo seed selesai (total #{total} baris).
    #{Enum.map_join(result, "\n  ", fn {k, v} -> "#{k}: #{v}" end)}
      Login demo: email demo001@#{@email_domain} .. demo#{counts[:users]}@#{@email_domain}, password #{@password}
    """)

    result
  end

  # ---- helpers -----------------------------------------------------------

  # Baris pertama yang cocok (atau nil). Dipakai get-or-create; `read_one!`
  # akan RAISE bila ada duplikat, jadi jangan dipakai di sini.
  defp one(query), do: query |> Ash.read!(authorize?: false) |> List.first()

  defp create!(resource, action, attrs, opts \\ []) do
    resource
    |> Ash.Changeset.for_create(action, attrs)
    |> Ash.create!(Keyword.merge([authorize?: false], opts))
  end

  defp upsert!(resource, action, attrs, identity) do
    create!(resource, action, attrs, upsert?: true, upsert_identity: identity)
  end

  defp pick(list), do: Enum.random(list)
  defp pad(n), do: n |> Integer.to_string() |> String.pad_leading(3, "0")

  # ---- data nama (Indonesia) ----------------------------------------------

  @first_names ~w(Ayu Budi Citra Dewi Eko Fitri Gilang Hana Irfan Joko Kirana Lukman
    Maya Nanda Putri Rizky Sari Tono Utami Wahyu Yuni Agus Bella Dian Fajar Intan
    Kusuma Lestari Made Nina Raka Sinta Tegar Wulan Yoga Zahra Andi Ratna Dedi Lina)

  @last_names ~w(Santoso Wijaya Saputra Pratama Kusuma Hidayat Nugroho Rahmawati
    Setiawan Anggraini Puspita Gunawan Maharani Firmansyah Utama Lestari Pangestu
    Wulandari Hakim Nugraha Siregar Halim Kurniawan Sari Maulana Febrianti
    Ramadhan Permata Hartono Sulistyo)

  defp full_name do
    pick(@first_names) <> " " <> pick(@last_names)
  end

  @org_names [
    "PT Maju Bersama",
    "Yayasan Cendekia Nusantara",
    "PT Digital Kreasi Bangsa",
    "Kampus Vokasi Merdeka",
    "PT Solusi Talenta Indonesia",
    "LPK Bina Karier",
    "PT Nusantara Hospitality Group",
    "Yayasan Pendidikan Harapan Bangsa",
    "PT Konstruksi Andalan Jaya",
    "Studio Kreatif Arunika"
  ]

  @sections [
    {"Teknologi Informasi", "Kursus seputar pemrograman, data, dan infrastruktur IT."},
    {"Bisnis & Manajemen", "Kursus seputar manajemen, pemasaran, dan kewirausahaan."},
    {"Kesehatan", "Kursus seputar layanan kesehatan dan perawatan."},
    {"Hospitality & Pariwisata", "Kursus seputar layanan tamu, boga, dan wisata."},
    {"Konstruksi", "Kursus seputar keselamatan dan keterampilan konstruksi."},
    {"Kreatif & Desain", "Kursus seputar desain, konten, dan produksi kreatif."},
    {"Elektronika & Sistem Embedded",
     "Kursus seputar mikrokontroler, firmware, desain PCB, IoT, dan otomasi industri."}
  ]

  # 14 topik per section lama (7 lama + 7 baru) + 7 topik di section baru
  # = 91 course. Judul harus unik per section.
  @course_topics %{
    "Teknologi Informasi" => [
      "Dasar Pemrograman Python",
      "Pengembangan Web dengan Elixir",
      "Basis Data & SQL Praktis",
      "Jaringan Komputer untuk Pemula",
      "Keamanan Siber Dasar",
      "Analisis Data dengan Spreadsheet",
      "Pengenalan Kecerdasan Buatan",
      "Analisis Data dengan Python & Pandas",
      "Machine Learning Praktis",
      "Pengembangan Aplikasi Mobile dengan Flutter",
      "DevOps & CI/CD untuk Pemula",
      "Visualisasi Data dengan Power BI",
      "Pengembangan API & Microservices",
      "UI/UX Design dengan Figma"
    ],
    "Bisnis & Manajemen" => [
      "Dasar Manajemen Proyek",
      "Pemasaran Digital untuk UMKM",
      "Akuntansi Keuangan Dasar",
      "Kewirausahaan: Dari Ide ke Pasar",
      "Manajemen SDM untuk Pemula",
      "Negosiasi & Komunikasi Bisnis",
      "Perencanaan Bisnis Sederhana",
      "SEO & SEM untuk Pemula",
      "Email Marketing & Otomasi",
      "Analisis Keuangan dengan Excel",
      "Manajemen Operasional & Supply Chain",
      "E-commerce & Marketplace",
      "Social Media Management",
      "Manajemen Risiko Bisnis"
    ],
    "Kesehatan" => [
      "Pertolongan Pertama (P3K)",
      "Dasar Keperawatan Komunitas",
      "Gizi Seimbang & Pola Hidup Sehat",
      "Kesehatan Mental di Tempat Kerja",
      "Pencegahan & Pengendalian Infeksi",
      "Perawatan Lansia di Rumah",
      "Farmasi Dasar untuk Asisten Apoteker",
      "Asisten Perawat & Perawatan Dasar Pasien",
      "Rekam Medis & Administrasi Kesehatan",
      "Fisioterapi Dasar",
      "Kesehatan Ibu & Anak",
      "Laboratorium Klinik Dasar",
      "Psikologi & Konseling Dasar",
      "Manajemen Apotek & Distribusi Obat"
    ],
    "Hospitality & Pariwisata" => [
      "Layanan Tamu & Front Office",
      "Tata Boga Dasar",
      "Housekeeping Hotel",
      "Pemandu Wisata Lokal",
      "Manajemen Acara & MICE",
      "Barista & Layanan Minuman",
      "Etika Layanan Pelanggan",
      "Manajemen Hotel & Reservasi",
      "Kuliner & Pastry Dasar",
      "Bahasa Inggris untuk Hospitality",
      "Event Organizer & Wedding Planning",
      "Pariwisata Berkelanjutan",
      "Mixology & Bartending",
      "Pemasaran Digital untuk Hotel & Resto"
    ],
    "Konstruksi" => [
      "Keselamatan Kerja (K3) Dasar",
      "Membaca Gambar Teknik",
      "Tukang Bangunan: Fondasi & Dinding",
      "Instalasi Listrik Rumah Tangga",
      "Pengelasan Dasar",
      "Manajemen Proyek Konstruksi Kecil",
      "Survey & Pengukuran Lahan",
      "Teknik Sipil Dasar: Struktur Bangunan",
      "Plumbing & Sanitasi Bangunan",
      "Desain Interior & Renovasi",
      "Estimasi Biaya & RAB Konstruksi",
      "Operasi Alat Berat Dasar",
      "Energi Terbarukan: Instalasi Panel Surya",
      "BIM & Pemodelan 3D Konstruksi"
    ],
    "Kreatif & Desain" => [
      "Desain Grafis dengan Canva",
      "Fotografi Produk untuk UMKM",
      "Menulis Konten & Copywriting",
      "Video Editing untuk Pemula",
      "Ilustrasi Digital Dasar",
      "Branding untuk Bisnis Kecil",
      "Musik & Produksi Audio Rumahan",
      "Motion Graphics & Animasi",
      "Desain Kemasan Produk",
      "Fotografi & Videografi Pernikahan",
      "Menulis Naskah & Storytelling",
      "Social Media Content Creator",
      "Desain 3D & Rendering",
      "Podcast & Produksi Audio"
    ],
    "Elektronika & Sistem Embedded" => [
      "Dasar Sistem Embedded & Mikrokontroler",
      "Pemrograman Firmware dengan C/C++",
      "Desain PCB dengan KiCad & Altium",
      "RTOS & Sistem Real-Time",
      "IoT & Komunikasi Nirkabel",
      "Sensor & Perangkat Medis (Biosensor)",
      "Otomasi Industri & PLC"
    ]
  }

  # skill_tags per judul course (kolom `courses.skill_tags`, migrasi
  # 20261126135335). Pola yang sama dengan `JosjobLrn.Seeds.@skill_tags` —
  # bedanya judul di sini katalog demo berbahasa Indonesia, jadi map ini
  # milik DemoSeed sendiri (tidak ada judul yang tumpang tindih).
  @course_skill_tags %{
    "Dasar Pemrograman Python" => ["Python", "Pemrograman", "Algoritma"],
    "Pengembangan Web dengan Elixir" => ["Elixir", "Phoenix", "Pengembangan web"],
    "Basis Data & SQL Praktis" => ["SQL", "Basis data", "PostgreSQL"],
    "Jaringan Komputer untuk Pemula" => ["Jaringan komputer", "TCP/IP", "Keamanan jaringan"],
    "Keamanan Siber Dasar" => ["Keamanan siber", "Kriptografi", "Phishing"],
    "Analisis Data dengan Spreadsheet" => ["Analisis data", "Spreadsheet", "Visualisasi data"],
    "Pengenalan Kecerdasan Buatan" => [
      "Kecerdasan buatan",
      "Machine learning",
      "Prompt engineering"
    ],
    "Dasar Manajemen Proyek" => ["Manajemen proyek", "Perencanaan", "Agile"],
    "Pemasaran Digital untuk UMKM" => ["Pemasaran digital", "Media sosial", "SEO"],
    "Akuntansi Keuangan Dasar" => ["Akuntansi", "Laporan keuangan", "Pembukuan"],
    "Kewirausahaan: Dari Ide ke Pasar" => ["Kewirausahaan", "Model bisnis", "Validasi pasar"],
    "Manajemen SDM untuk Pemula" => ["Manajemen SDM", "Rekrutmen", "Kinerja karyawan"],
    "Negosiasi & Komunikasi Bisnis" => ["Negosiasi", "Komunikasi bisnis", "Presentasi"],
    "Perencanaan Bisnis Sederhana" => ["Perencanaan bisnis", "Anggaran", "Analisis pasar"],
    "Pertolongan Pertama (P3K)" => ["Pertolongan pertama", "P3K", "Penanganan darurat"],
    "Dasar Keperawatan Komunitas" => ["Keperawatan", "Kesehatan komunitas", "Perawatan pasien"],
    "Gizi Seimbang & Pola Hidup Sehat" => ["Gizi", "Pola hidup sehat", "Diet seimbang"],
    "Kesehatan Mental di Tempat Kerja" => ["Kesehatan mental", "Manajemen stres", "Wellbeing"],
    "Pencegahan & Pengendalian Infeksi" => ["Pengendalian infeksi", "Higiene", "Kesehatan"],
    "Perawatan Lansia di Rumah" => ["Perawatan lansia", "Home care", "Kesehatan"],
    "Farmasi Dasar untuk Asisten Apoteker" => ["Farmasi", "Obat-obatan", "Apotek"],
    "Layanan Tamu & Front Office" => ["Front office", "Layanan tamu", "Hospitality"],
    "Tata Boga Dasar" => ["Tata boga", "Memasak", "Keamanan pangan"],
    "Housekeeping Hotel" => ["Housekeeping", "Kebersihan hotel", "Hospitality"],
    "Pemandu Wisata Lokal" => ["Pemandu wisata", "Pariwisata", "Budaya lokal"],
    "Manajemen Acara & MICE" => ["Manajemen acara", "MICE", "Event planning"],
    "Barista & Layanan Minuman" => ["Barista", "Kopi", "Layanan minuman"],
    "Etika Layanan Pelanggan" => ["Layanan pelanggan", "Etika layanan", "Komunikasi"],
    "Keselamatan Kerja (K3) Dasar" => ["K3", "Keselamatan kerja", "APD"],
    "Membaca Gambar Teknik" => ["Gambar teknik", "AutoCAD", "Denah"],
    "Tukang Bangunan: Fondasi & Dinding" => ["Konstruksi", "Fondasi", "Bata & dinding"],
    "Instalasi Listrik Rumah Tangga" => [
      "Instalasi listrik",
      "Listrik rumah tangga",
      "Kelistrikan"
    ],
    "Pengelasan Dasar" => ["Pengelasan", "Las listrik", "Logam"],
    "Manajemen Proyek Konstruksi Kecil" => ["Manajemen proyek", "Konstruksi", "RAB"],
    "Survey & Pengukuran Lahan" => ["Survey lahan", "Pengukuran", "Pemetaan"],
    "Desain Grafis dengan Canva" => ["Desain grafis", "Canva", "Branding"],
    "Fotografi Produk untuk UMKM" => ["Fotografi produk", "Fotografi", "Pencahayaan"],
    "Menulis Konten & Copywriting" => ["Copywriting", "Menulis konten", "Content marketing"],
    "Video Editing untuk Pemula" => ["Video editing", "Editing video", "Konten video"],
    "Ilustrasi Digital Dasar" => ["Ilustrasi digital", "Desain", "Procreate"],
    "Branding untuk Bisnis Kecil" => ["Branding", "Identitas merek", "Pemasaran"],
    "Musik & Produksi Audio Rumahan" => ["Produksi audio", "Musik", "Recording"],
    # Pengayaan Nov 2026 (29 Nov): +49 kursus dari klaster skill CV nyata
    # (embedded/IoT dari CV Ibrar Ahmad + data analyst, UI/UX, digital
    # marketing, mechanical dari riset CV online). Nama tool ditulis persis
    # seperti di CV agar matching RAG ketemu.
    "Analisis Data dengan Python & Pandas" => ["Python", "Pandas", "Analisis data", "NumPy"],
    "Machine Learning Praktis" => ["Machine learning", "Python", "Scikit-learn", "Model ML"],
    "Pengembangan Aplikasi Mobile dengan Flutter" => [
      "Flutter",
      "Dart",
      "Pengembangan mobile",
      "UI"
    ],
    "DevOps & CI/CD untuk Pemula" => ["DevOps", "Docker", "CI/CD", "Git"],
    "Visualisasi Data dengan Power BI" => [
      "Power BI",
      "Visualisasi data",
      "Dashboard",
      "Analisis data"
    ],
    "Pengembangan API & Microservices" => ["API", "REST", "Microservices", "Backend"],
    "UI/UX Design dengan Figma" => ["UI/UX", "Figma", "Prototyping", "Wireframing"],
    "SEO & SEM untuk Pemula" => ["SEO", "SEM", "Google Ads", "Pemasaran digital"],
    "Email Marketing & Otomasi" => ["Email marketing", "Marketing automation", "Mailchimp"],
    "Analisis Keuangan dengan Excel" => [
      "Analisis keuangan",
      "Excel",
      "Laporan keuangan",
      "Akuntansi"
    ],
    "Manajemen Operasional & Supply Chain" => [
      "Supply chain",
      "Logistik",
      "Manajemen operasional",
      "Inventaris"
    ],
    "E-commerce & Marketplace" => ["E-commerce", "Marketplace", "Toko online", "Shopee"],
    "Social Media Management" => ["Media sosial", "Content planning", "Instagram", "TikTok"],
    "Manajemen Risiko Bisnis" => ["Manajemen risiko", "Analisis risiko", "Kepatuhan", "Audit"],
    "Asisten Perawat & Perawatan Dasar Pasien" => [
      "Perawatan pasien",
      "Keperawatan",
      "Asisten perawat",
      "Tanda vital"
    ],
    "Rekam Medis & Administrasi Kesehatan" => [
      "Rekam medis",
      "Administrasi kesehatan",
      "BPJS",
      "Data pasien"
    ],
    "Fisioterapi Dasar" => ["Fisioterapi", "Rehabilitasi", "Terapi gerak", "Anatomi"],
    "Kesehatan Ibu & Anak" => ["Kesehatan ibu", "Kesehatan anak", "Kebidanan", "Imunisasi"],
    "Laboratorium Klinik Dasar" => [
      "Laboratorium",
      "Analisis laboratorium",
      "Sampel darah",
      "Mikrobiologi"
    ],
    "Psikologi & Konseling Dasar" => ["Psikologi", "Konseling", "Kesehatan mental", "Terapi"],
    "Manajemen Apotek & Distribusi Obat" => [
      "Apotek",
      "Distribusi obat",
      "Farmasi",
      "Inventaris obat"
    ],
    "Manajemen Hotel & Reservasi" => ["Manajemen hotel", "Reservasi", "Front office"],
    "Kuliner & Pastry Dasar" => ["Pastry", "Kuliner", "Baking", "Tata boga"],
    "Bahasa Inggris untuk Hospitality" => [
      "Bahasa Inggris",
      "Hospitality",
      "Komunikasi",
      "Layanan tamu"
    ],
    "Event Organizer & Wedding Planning" => [
      "Event organizer",
      "Wedding planning",
      "Manajemen acara",
      "Dekorasi"
    ],
    "Pariwisata Berkelanjutan" => [
      "Pariwisata berkelanjutan",
      "Ekowisata",
      "Destinasi wisata",
      "Budaya lokal"
    ],
    "Mixology & Bartending" => ["Bartending", "Mixology", "Minuman", "Barista"],
    "Pemasaran Digital untuk Hotel & Resto" => [
      "Pemasaran digital",
      "Hotel",
      "Media sosial",
      "Google Bisnisku"
    ],
    "Teknik Sipil Dasar: Struktur Bangunan" => [
      "Teknik sipil",
      "Struktur bangunan",
      "Beton",
      "Baja"
    ],
    "Plumbing & Sanitasi Bangunan" => ["Plumbing", "Sanitasi", "Pipa", "Instalasi air"],
    "Desain Interior & Renovasi" => ["Desain interior", "Renovasi", "Dekorasi", "Furnitur"],
    "Estimasi Biaya & RAB Konstruksi" => [
      "RAB",
      "Estimasi biaya",
      "Anggaran konstruksi",
      "Konstruksi"
    ],
    "Operasi Alat Berat Dasar" => ["Alat berat", "Excavator", "Operator alat berat", "K3"],
    "Energi Terbarukan: Instalasi Panel Surya" => [
      "Panel surya",
      "Energi terbarukan",
      "Instalasi listrik",
      "Inverter"
    ],
    "BIM & Pemodelan 3D Konstruksi" => ["BIM", "Pemodelan 3D", "AutoCAD", "Revit"],
    "Motion Graphics & Animasi" => ["Motion graphics", "Animasi", "After Effects", "Video"],
    "Desain Kemasan Produk" => ["Desain kemasan", "Packaging", "Branding", "Desain grafis"],
    "Fotografi & Videografi Pernikahan" => [
      "Fotografi",
      "Videografi",
      "Pernikahan",
      "Editing foto"
    ],
    "Menulis Naskah & Storytelling" => ["Storytelling", "Menulis naskah", "Copywriting"],
    "Social Media Content Creator" => [
      "Content creator",
      "Media sosial",
      "Konten video",
      "TikTok"
    ],
    "Desain 3D & Rendering" => ["Desain 3D", "Blender", "Rendering", "Pemodelan 3D"],
    "Podcast & Produksi Audio" => ["Podcast", "Produksi audio", "Editing audio", "Recording"],
    "Dasar Sistem Embedded & Mikrokontroler" => [
      "ESP32",
      "STM32",
      "Mikrokontroler",
      "ARM Cortex"
    ],
    "Pemrograman Firmware dengan C/C++" => ["C", "C++", "Firmware", "Embedded C", "Bootloader"],
    "Desain PCB dengan KiCad & Altium" => ["KiCad", "Altium Designer", "Desain PCB", "DFM"],
    "RTOS & Sistem Real-Time" => [
      "FreeRTOS",
      "Zephyr RTOS",
      "Sistem real-time",
      "nRF Connect SDK"
    ],
    "IoT & Komunikasi Nirkabel" => ["IoT", "BLE", "LoRa", "Wi-Fi", "MQTT"],
    "Sensor & Perangkat Medis (Biosensor)" => [
      "Biosensor",
      "EEG",
      "ECG",
      "AFE",
      "Perangkat medis"
    ],
    "Otomasi Industri & PLC" => ["PLC", "Siemens S7", "SCADA", "TIA Portal", "Otomasi industri"]
  }

  @paid_prices [4900, 9900, 19_900]
  # Harga IDR (rupiah) untuk Midtrans Snap — BUKAN konversi dari @paid_prices
  # (di-set eksplisit, sejajar per indeks: 4900 -> 799_000 dst.).
  @paid_prices_idr [799_000, 1_599_000, 3_199_000]
  @role_keys ["graduate", "worker", "teacher", "employer", "coordinator"]
  @goals ["Dapat kerja pertama", "Naik jabatan", "Pindah industri", "Belajar skill baru"]
  @locations ["Jakarta", "Bandung", "Surabaya", "Yogyakarta", "Remote"]
  @hobbies ["Membaca", "Olahraga", "Musik", "Memasak", "Fotografi", "Gaming"]

  # ---- users ---------------------------------------------------------------

  defp seed_users(count) do
    for i <- 1..count do
      email = "demo#{pad(i)}@#{@email_domain}"
      get_or_create_user(email)
    end
  end

  defp get_or_create_user(email) do
    User |> Ash.Query.filter(email == ^email) |> one() ||
      create!(User, :register_with_email, %{
        email: email,
        full_name: full_name(),
        password: @password,
        account_type: :personal
      })
  end

  # ---- organizations + RBAC -------------------------------------------------

  defp seed_organizations(count, owner_id) do
    industries = Industry |> Ash.read!(authorize?: false)

    @org_names
    |> Enum.take(count)
    |> Enum.map(fn name ->
      get_or_create_org(name, owner_id, pick(industries).id)
    end)
  end

  defp get_or_create_org(name, owner_id, industry_id) do
    Organization |> Ash.Query.filter(name == ^name) |> one() ||
      create!(Organization, :create, %{
        name: name,
        user_id: owner_id,
        industry_id: industry_id,
        additional_info: "Org demo (sintetis) — JosjobLrn.DemoSeed."
      })
  end

  # Role sistem per org demo (infra; tidak masuk hitungan 1000).
  defp provision_org_roles(orgs) do
    for org <- orgs, key <- Map.keys(Catalog.roles()) do
      Provisioning.ensure_org_role!(org.id, key)
    end

    :ok
  end

  defp seed_memberships(count, users, orgs) do
    users
    |> Enum.take(count)
    |> Enum.with_index()
    |> Enum.map(fn {user, i} ->
      org = Enum.at(orgs, rem(i, length(orgs)))

      upsert!(
        Membership,
        :create,
        %{user_id: user.id, organization_id: org.id, status: pick_status()},
        :unique_user_org
      )
    end)
  end

  defp pick_status do
    case :rand.uniform(10) do
      n when n <= 8 -> :active
      9 -> :invited
      _ -> :suspended
    end
  end

  defp seed_membership_roles(count, memberships) do
    memberships
    |> Enum.take(count)
    |> Enum.map(fn membership ->
      role_key = pick(@role_keys)

      role =
        Role
        |> Ash.Query.filter(organization_id == ^membership.organization_id and key == ^role_key)
        |> one()

      upsert!(
        MembershipRole,
        :create,
        %{membership_id: membership.id, role_id: role.id},
        :unique_membership_role
      )
    end)
    |> length()
  end

  # ---- profile + user_detail -------------------------------------------------

  defp seed_profiles(count, users) do
    skills = Skill |> Ash.read!(authorize?: false) |> Enum.map(& &1.name)

    users
    |> Enum.take(count)
    |> Enum.map(fn user ->
      create!(Profile, :upsert_answers, %{
        user_id: user.id,
        answers: %{
          "goal" => pick(@goals),
          "location_preference" => pick(@locations),
          "skills" => Enum.take_random(skills, 3),
          "experience_years" => :rand.uniform(6) - 1
        },
        answers_updated_at: DateTime.utc_now()
      })
    end)
    |> length()
  end

  defp seed_user_details(count, users) do
    skills = Skill |> Ash.read!(authorize?: false)
    industries = Industry |> Ash.read!(authorize?: false)

    users
    |> Enum.drop(50)
    |> Enum.take(count)
    |> Enum.map(fn user ->
      chosen_skills = Enum.take_random(skills, 3)

      create!(UserDetail, :upsert_details, %{
        user_id: user.id,
        resume: %{
          skills: Enum.map(chosen_skills, & &1.name),
          skill_ids: Enum.map(chosen_skills, & &1.id),
          employments: [
            %{
              name: pick(@org_names),
              position: "Staff",
              industry: pick(industries).name,
              from: %{month: 1, year: 2022},
              to: %{month: 12, year: 2023}
            }
          ]
        },
        education: %{
          formal: [
            %{
              degree: "S1",
              major: pick(["Informatika", "Manajemen", "Akuntansi", "Keperawatan"]),
              name:
                pick([
                  "Universitas Gadjah Mada",
                  "Institut Teknologi Bandung",
                  "Universitas Indonesia"
                ]),
              type: "university",
              from: %{month: 8, year: 2019},
              to: %{month: 7, year: 2023}
            }
          ],
          achievements: []
        },
        interest: %{
          hobbies: Enum.take_random(@hobbies, 2),
          industry_ids: industries |> Enum.take_random(2) |> Enum.map(& &1.id)
        }
      })
    end)
    |> length()
  end

  # ---- learning: sections, courses, classes, enrollments --------------------

  defp seed_sections(count) do
    @sections
    |> Enum.take(count)
    |> Enum.map(fn {name, description} ->
      Section |> Ash.Query.filter(name == ^name) |> one() ||
        create!(Section, :create, %{name: name, description: description, is_active: true})
    end)
  end

  # Mengembalikan {courses, course_orgs}: course_orgs[i] = org untuk course ke-i,
  # dipakai lagi oleh classes + course_organizations supaya konsisten.
  defp seed_courses(count, sections, orgs) do
    wanted =
      for section <- sections,
          topic <- Map.fetch!(@course_topics, section.name),
          do: {section, topic}

    courses =
      wanted
      |> Enum.take(count)
      |> Enum.with_index()
      |> Enum.map(fn {{section, topic}, i} ->
        get_or_create_course(topic, section, i)
      end)

    course_orgs =
      Enum.map(Enum.with_index(courses), fn {_c, i} -> Enum.at(orgs, rem(i, length(orgs))) end)

    {courses, course_orgs}
  end

  defp get_or_create_course(title, section, i) do
    tags = Map.get(@course_skill_tags, title, [])

    case Course |> Ash.Query.filter(title == ^title and section_id == ^section.id) |> one() do
      nil ->
        create!(Course, :create, %{
          title: title,
          description: "Kursus demo: #{title}. Data sintetis (JosjobLrn.DemoSeed).",
          skill_tags: tags,
          is_active: true,
          is_public: rem(i, 2) == 0,
          price_cents: course_price(i),
          price_cents_idr: course_price_idr(i),
          currency: "usd",
          section_id: section.id
        })

      # Backfill: course yang di-seed sebelum kolom skill_tags / harga IDR ada.
      %Course{skill_tags: []} = course ->
        course
        |> Ash.Changeset.for_update(:update, %{skill_tags: tags})
        |> Ash.update!(authorize?: false)

      # Backfill harga IDR untuk course demo lama yang belum punya.
      %Course{price_cents_idr: nil} = course ->
        course
        |> Ash.Changeset.for_update(:update, %{price_cents_idr: course_price_idr(i)})
        |> Ash.update!(authorize?: false)

      course ->
        course
    end
  end

  defp course_price(i) do
    if rem(i, 3) == 0, do: nil, else: Enum.at(@paid_prices, rem(i, length(@paid_prices)))
  end

  defp course_price_idr(i) do
    if rem(i, 3) == 0,
      do: nil,
      else: Enum.at(@paid_prices_idr, rem(i, length(@paid_prices_idr)))
  end

  defp seed_classes(count, courses, course_orgs, users) do
    wanted =
      for {course, ci} <- Enum.with_index(courses),
          n <- [1, 2],
          do: {course, ci, n}

    wanted
    |> Enum.take(count)
    |> Enum.map(fn {course, ci, n} ->
      title = "#{course.title} — Kelas #{n}"
      org = Enum.at(course_orgs, ci)
      instructor = Enum.at(users, rem(ci * 2 + n, length(users)))

      Class |> Ash.Query.filter(title == ^title and course_id == ^course.id) |> one() ||
        create!(Class, :create, %{
          title: title,
          schedule: [
            %{"date" => "2026-11-20", "start" => "09:00", "end" => "11:00"},
            %{"date" => "2026-11-27", "start" => "09:00", "end" => "11:00"}
          ],
          capacity: 50,
          course_id: course.id,
          organization_id: org.id,
          instructor_id: instructor.id
        })
    end)
  end

  defp seed_enrollments(count, classes, users) do
    # Pasangan (class, student) unik: periode lcm(182, 160) = 14560 > 120.
    for i <- 0..(count - 1) do
      class = Enum.at(classes, rem(i, length(classes)))
      student = Enum.at(users, rem(i * 7, length(users)))
      status = if rem(i, 7) == 0, do: :completed, else: :active

      upsert!(
        Enrollment,
        :create,
        %{class_id: class.id, student_id: student.id, status: status},
        :unique_class_student
      )
    end
    |> length()
  end

  # ---- jobs --------------------------------------------------------------------

  # 20 judul dasar x 3 level = 60 judul unik (lcm(3, 20) = 60). Get-or-create
  # by (title, organization_id); Job tidak punya unique identity.
  @job_titles [
    "Backend Developer",
    "Frontend Developer",
    "Data Analyst",
    "UI/UX Designer",
    "Digital Marketing Staff",
    "Customer Service",
    "Akuntan Junior",
    "Perawat",
    "Chef de Partie",
    "Teknisi Listrik",
    "Admin Gudang",
    "Sales Executive",
    "Content Writer",
    "QA Engineer",
    "Barista",
    "Housekeeping Staff",
    "Project Coordinator",
    "Guru Les Privat",
    "Desainer Grafis",
    "Operator Produksi"
  ]

  @job_levels ["Junior", "Mid-Level", "Senior"]

  # Setiap judul dipetakan ke industri yang masuk akal, sehingga requirement job
  # diambil dari skill industri tersebut (bukan acak dari seluruh katalog).
  # `nil` = tidak ada industri yang cocok; pakai skill umum.
  @job_title_industries %{
    "Backend Developer" => "Software & IT",
    "Frontend Developer" => "Software & IT",
    "Data Analyst" => "Software & IT",
    "UI/UX Designer" => "Software & IT",
    "Digital Marketing Staff" => "Retail & Sales",
    "Customer Service" => "Retail & Sales",
    "Akuntan Junior" => "Finance",
    "Perawat" => "Healthcare",
    "Chef de Partie" => "Hospitality & Tourism",
    "Teknisi Listrik" => "Construction & Trades",
    "Admin Gudang" => "Logistics & Transport",
    "Sales Executive" => "Retail & Sales",
    "Content Writer" => "Retail & Sales",
    "QA Engineer" => "Software & IT",
    "Barista" => "Hospitality & Tourism",
    "Housekeeping Staff" => "Hospitality & Tourism",
    "Project Coordinator" => "Manufacturing",
    "Guru Les Privat" => nil,
    "Desainer Grafis" => "Software & IT",
    "Operator Produksi" => "Manufacturing"
  }
  @job_locations [
    "Jakarta",
    "Bandung",
    "Surabaya",
    "Yogyakarta",
    "Medan",
    "Makassar",
    "Semarang",
    "Remote"
  ]
  @job_types ["full-time", "part-time", "internship", "contract", "freelance"]
  @job_modes ["remote", "hybrid", "onsite"]
  @salary_mins [4_000_000, 5_000_000, 6_000_000, 8_000_000, 10_000_000, 12_000_000]
  @salary_bumps [1_000_000, 2_000_000, 3_000_000, 5_000_000]
  @job_highlights [
    "Gaji kompetitif",
    "BPJS Kesehatan & Ketenagakerjaan",
    "Kerja remote/hybrid",
    "Jenjang karier jelas",
    "Pelatihan & sertifikasi",
    "Tunjangan makan & transport"
  ]

  defp seed_jobs(count, orgs, users) do
    skills = Skill |> Ash.read!(authorize?: false)
    industries = Industry |> Ash.read!(authorize?: false)
    industry_names = Map.new(industries, &{&1.id, &1.name})

    skills_by_industry =
      skills
      |> Enum.filter(& &1.industry_id)
      |> Enum.group_by(&Map.get(industry_names, &1.industry_id), & &1.name)

    general_skills = skills |> Enum.reject(& &1.industry_id) |> Enum.map(& &1.name)

    for i <- 0..(count - 1) do
      org = Enum.at(orgs, rem(i, length(orgs)))
      base_title = Enum.at(@job_titles, rem(i, length(@job_titles)))
      title = "#{Enum.at(@job_levels, rem(i, 3))} #{base_title}"
      status = job_status(i)
      industry_name = Map.get(@job_title_industries, base_title)

      get_or_create_job(%{
        title: title,
        description:
          "Lowongan demo: #{title} di #{org.name}. Data sintetis (JosjobLrn.DemoSeed).",
        location: pick(@job_locations),
        # Untuk judul tanpa industri yang cocok, industri tetap dipilih acak
        # seperti sebelumnya (requirement-nya memakai skill umum).
        industry: industry_name || pick(industries).name,
        employment_type: Enum.at(@job_types, rem(i, length(@job_types))),
        work_mode: Enum.at(@job_modes, rem(i, length(@job_modes))),
        requirements: job_requirements(industry_name, skills_by_industry, general_skills, i),
        highlights: Enum.take_random(@job_highlights, 2),
        salary_min: job_salary_min(i),
        salary_max: job_salary_max(i),
        currency: "IDR",
        status: status,
        organization_id: org.id,
        created_by: Enum.at(users, rem(i, length(users))).id,
        synthetic: true,
        posted_at: job_posted_at(i, status)
      })
    end
    |> length()
  end

  # 3 requirement yang konsisten dengan industri judul. Offset memakai indeks
  # job supaya tiap level (Junior/Mid/Senior) dapat kombinasi skill berbeda.
  defp job_requirements(industry_name, skills_by_industry, general_skills, i) do
    pool =
      case industry_name && Map.get(skills_by_industry, industry_name) do
        nil -> general_skills
        [] -> general_skills
        skills -> skills
      end

    rotate(pool, i, 3)
  end

  defp rotate([], _offset, _take), do: []

  defp rotate(list, offset, take) do
    list
    |> Stream.cycle()
    |> Stream.drop(rem(offset, length(list)))
    |> Enum.take(take)
    |> Enum.uniq()
  end

  # 7 dari 10 aktif, 2 draft, 1 expired.
  defp job_status(i) do
    case rem(i, 10) do
      n when n in [7, 8] -> "draft"
      9 -> "expired"
      _ -> "active"
    end
  end

  # 1 dari 6 lowongan tanpa info gaji (min & max nil).
  defp job_salary_min(i) do
    if rem(i, 6) == 0, do: nil, else: Enum.at(@salary_mins, rem(i, length(@salary_mins)))
  end

  defp job_salary_max(i) do
    case job_salary_min(i) do
      nil -> nil
      min -> min + Enum.at(@salary_bumps, rem(i, length(@salary_bumps)))
    end
  end

  defp job_posted_at(i, "active"),
    do: DateTime.add(DateTime.utc_now(), -rem(i, 30) * 86_400, :second)

  defp job_posted_at(_i, "expired"), do: DateTime.add(DateTime.utc_now(), -60 * 86_400, :second)
  defp job_posted_at(_i, _status), do: nil

  defp get_or_create_job(attrs) do
    %{title: title, organization_id: org_id} = attrs

    Job |> Ash.Query.filter(title == ^title and organization_id == ^org_id) |> one() ||
      Job
      |> Ash.Changeset.for_create(
        :create,
        Map.drop(attrs, [:organization_id, :created_by, :synthetic, :posted_at])
      )
      # Pola yang sama dipakai JosjobJob.Listings.create/3: organization_id,
      # created_by, synthetic, dan posted_at TIDAK ada di default_accept,
      # jadi di-set paksa setelah for_create.
      |> Ash.Changeset.force_change_attribute(:organization_id, attrs.organization_id)
      |> Ash.Changeset.force_change_attribute(:created_by, attrs.created_by)
      |> Ash.Changeset.force_change_attribute(:synthetic, true)
      |> maybe_stamp_posted_at(attrs.posted_at)
      |> Ash.create!(authorize?: false)
  end

  defp maybe_stamp_posted_at(changeset, nil), do: changeset

  defp maybe_stamp_posted_at(changeset, posted_at),
    do: Ash.Changeset.force_change_attribute(changeset, :posted_at, posted_at)

  # ---- documents + grants -----------------------------------------------------

  defp seed_documents(count, courses, course_orgs, users) do
    course_docs = div(count * 2, 3)
    user_docs = count - course_docs

    docs =
      for i <- 1..course_docs do
        ci = rem(i - 1, length(courses))
        course = Enum.at(courses, ci)
        org = Enum.at(course_orgs, ci)

        get_or_create_document(
          "Materi: #{course.title} — Modul #{rem(i - 1, 3) + 1}",
          "https://demo.#{@email_domain}/materi/#{course.id}/modul-#{rem(i - 1, 3) + 1}.pdf",
          course.id,
          Enum.at(users, rem(i, length(users))).id,
          org.id
        )
      end

    docs ++
      for i <- 1..user_docs do
        user = Enum.at(users, rem(i * 3, length(users)))

        get_or_create_document(
          "Dokumen #{user.id |> to_string() |> String.slice(0, 8)} — CV",
          "https://demo.#{@email_domain}/cv/#{user.id}.pdf",
          nil,
          user.id,
          Enum.at(course_orgs, rem(i, length(course_orgs))).id
        )
      end
  end

  defp get_or_create_document(title, url, course_id, user_id, org_id) do
    Document |> Ash.Query.filter(title == ^title and user_id == ^user_id) |> one() ||
      create!(Document, :create, %{
        title: title,
        url: url,
        mime_type: "application/pdf",
        description: "Dokumen demo (sintetis).",
        course_id: course_id,
        user_id: user_id,
        organization_id: org_id
      })
  end

  defp seed_grants(count, documents, users, granted_by_id) do
    for i <- 0..(count - 1) do
      doc = Enum.at(documents, rem(i, length(documents)))
      user = Enum.at(users, rem(i * 5, length(users)))

      upsert!(
        DocumentAccessGrant,
        :upsert,
        %{
          document_id: doc.id,
          user_id: user.id,
          allow: true,
          granted_by_id: granted_by_id,
          valid_from: DateTime.utc_now(),
          valid_until: DateTime.add(DateTime.utc_now(), 90 * 86_400, :second)
        },
        :unique_document_user
      )
    end
    |> length()
  end

  # ---- invitations ------------------------------------------------------------

  defp seed_invitations(count, orgs, invited_by_id) do
    for i <- 1..count do
      email = "invite#{pad(i)}@#{@email_domain}"
      org = Enum.at(orgs, rem(i - 1, length(orgs)))

      Invitation |> Ash.Query.filter(email == ^email) |> one() ||
        create!(Invitation, :create, %{
          email: email,
          role_key: Enum.at(@role_keys, rem(i - 1, length(@role_keys))),
          organization_id: org.id,
          invited_by_id: invited_by_id
        })
    end
    |> length()
  end

  # ---- payments (mirror Stripe — TIDAK ada panggilan API) ----------------------

  defp seed_products(count) do
    names = [
      "Paket Belajar Starter",
      "Paket Belajar Pro",
      "Paket Karier Plus",
      "Paket Kursus Tim",
      "Paket Sertifikasi",
      "Paket Belajar Tahunan"
    ]

    names
    |> Enum.take(count)
    |> Enum.with_index(1)
    |> Enum.map(fn {name, i} ->
      upsert!(
        Product,
        :upsert,
        %{
          stripe_product_id: "prod_demo_#{pad(i)}",
          name: name,
          description: "Produk demo (sintetis) — bukan objek Stripe asli.",
          active: true
        },
        :unique_stripe_product_id
      )
    end)
  end

  defp seed_prices(count, products) do
    amounts = [0, 4900, 9900, 19_900, 49_900]

    for i <- 1..count do
      product = Enum.at(products, div(i - 1, 2))

      upsert!(
        Price,
        :upsert,
        %{
          stripe_price_id: "price_demo_#{pad(i)}",
          unit_amount: Enum.at(amounts, rem(i, length(amounts))),
          currency: "usd",
          recurring_interval: if(rem(i, 2) == 0, do: "month", else: nil),
          active: true,
          product_id: product.id
        },
        :unique_stripe_price_id
      )
    end
  end

  defp seed_customers(count, users) do
    users
    |> Enum.take(count)
    |> Enum.with_index(1)
    |> Enum.map(fn {user, i} ->
      upsert!(
        Customer,
        :upsert,
        %{
          stripe_customer_id: "cus_demo_#{pad(i)}",
          user_id: user.id,
          # User.email adalah :ci_string — ambil string mentahnya (lihat
          # Josjob.Accounts.Validations.WorkEmailForOrganization).
          email: Ash.CiString.value(user.email)
        },
        :unique_stripe_customer_id
      )
    end)
  end

  defp seed_subscriptions(count, customers, prices) do
    for i <- 1..count do
      customer = Enum.at(customers, rem(i - 1, length(customers)))
      price = Enum.at(prices, rem(i - 1, length(prices)))

      upsert!(
        Subscription,
        :upsert,
        %{
          stripe_subscription_id: "sub_demo_#{pad(i)}",
          status: if(rem(i, 10) == 0, do: "past_due", else: "active"),
          stripe_price_id: price.stripe_price_id,
          current_period_end: DateTime.add(DateTime.utc_now(), 30 * 86_400, :second),
          cancel_at_period_end: false,
          customer_id: customer.id
        },
        :unique_stripe_subscription_id
      )
    end
    |> length()
  end

  defp seed_payments(count, customers, prices) do
    for i <- 1..count do
      customer = Enum.at(customers, rem(i - 1, length(customers)))
      price = Enum.at(prices, rem(i - 1, length(prices)))

      upsert!(
        Payment,
        :upsert,
        %{
          stripe_payment_intent_id: "pi_demo_#{pad(i)}",
          amount: price.unit_amount,
          currency: "usd",
          status: "succeeded",
          description: "Pembayaran demo (sintetis).",
          metadata: %{"demo" => true},
          customer_id: customer.id
        },
        :unique_stripe_payment_intent_id
      )
    end
    |> length()
  end

  # ---- joins -------------------------------------------------------------------

  defp seed_section_orgs(count, sections, orgs) do
    wanted =
      for {section, si} <- Enum.with_index(sections),
          k <- [0, 1],
          do: {section, Enum.at(orgs, rem(si + k * 5, length(orgs)))}

    wanted
    |> Enum.take(count)
    |> Enum.map(fn {section, org} ->
      upsert!(
        SectionOrganization,
        :create,
        %{section_id: section.id, organization_id: org.id},
        :unique_section_organization
      )
    end)
    |> length()
  end

  defp seed_course_orgs(count, courses, course_orgs) do
    courses
    |> Enum.zip(course_orgs)
    |> Enum.take(count)
    |> Enum.map(fn {course, org} ->
      upsert!(
        CourseOrganization,
        :create,
        %{course_id: course.id, organization_id: org.id},
        :unique_course_organization
      )
    end)
    |> length()
  end

  defp seed_course_industries(count, courses) do
    industries = Industry |> Ash.read!(authorize?: false)
    per_course = div(count, length(courses))
    extra = rem(count, length(courses))

    courses
    |> Enum.with_index()
    |> Enum.flat_map(fn {course, ci} ->
      n = per_course + if ci < extra, do: 1, else: 0

      for k <- 0..(n - 1) do
        industry = Enum.at(industries, rem(ci + k * 3, length(industries)))

        upsert!(
          CourseIndustry,
          :create,
          %{course_id: course.id, industry_id: industry.id},
          :unique_course_industry
        )
      end
    end)
    |> length()
  end

  # ---- coaching: profil, slot, booking ---------------------------------------

  @coach_headlines [
    "Pelatih Karier & Pengembangan Diri",
    "Mentor Teknologi Informasi",
    "Pelatih Bisnis & Kewirausahaan",
    "Mentor Kesehatan & Keperawatan",
    "Pelatih Hospitality & Pariwisata",
    "Mentor Desain & Kreatif",
    "Mentor Elektronika & Embedded Systems"
  ]

  @coach_expertise [
    ["Pengembangan karier", "Persiapan wawancara", "CV & portofolio"],
    ["Elixir", "Phoenix", "Pengembangan web"],
    ["Manajemen proyek", "Kewirausahaan", "Pemasaran digital"],
    ["Keperawatan", "Kesehatan komunitas", "P3K"],
    ["Hospitality", "Layanan tamu", "Barista"],
    ["Desain grafis", "Branding", "Copywriting"],
    ["ESP32", "STM32", "Desain PCB"]
  ]

  defp seed_coaching_profiles(count, users) do
    users
    |> Enum.take(count)
    |> Enum.with_index(1)
    |> Enum.map(fn {user, i} -> get_or_create_coach(user, i) end)
  end

  # Status dibiarkan default `:pending` (TIDAK di-approve) — sesuai
  # `JosjobLrn.Coaching.Profile` (`status` default `:pending`).
  defp get_or_create_coach(user, i) do
    CoachProfile
    |> Ash.Query.filter(user_id == ^user.id)
    |> one() ||
      CoachProfile
      |> Ash.Changeset.for_create(:create, %{
        display_name: user.full_name,
        headline: Enum.at(@coach_headlines, rem(i - 1, length(@coach_headlines))),
        bio:
          "Pelatih demo (sintetis) di JosJob — sesi 1-on-1 seputar karier, keterampilan, dan persiapan kerja.",
        expertise: Enum.at(@coach_expertise, rem(i - 1, length(@coach_expertise))),
        session_minutes: Enum.at([30, 45, 60], rem(i - 1, 3))
      })
      |> Ash.Changeset.force_change_attribute(:user_id, user.id)
      |> Ash.create!(authorize?: false)
  end

  # Slot demo mulai 7 Des 2026 09:00 UTC; tiap coach 2 slot, tiap slot 3 jam
  # setelah slot sebelumnya (coach yang sama tidak pernah bentrok `starts_at`).
  @slot_base ~U[2026-12-07 09:00:00Z]

  defp seed_coaching_slots(count, coaches) do
    wanted =
      for {coach, ci} <- Enum.with_index(coaches),
          n <- [1, 2],
          do: {coach, ci, n}

    wanted
    |> Enum.take(count)
    |> Enum.map(fn {coach, ci, n} ->
      starts_at = DateTime.add(@slot_base, (ci * 2 + (n - 1)) * 3 * 3600, :second)
      get_or_create_slot(coach, starts_at)
    end)
  end

  # `:create` accept `[]` — coach_id/starts_at/ends_at di-force (pola yang
  # sama dipakai `JosjobJob.Listings.create/3` untuk atribut non-accept).
  defp get_or_create_slot(coach, starts_at) do
    CoachSlot
    |> Ash.Query.filter(coach_id == ^coach.id and starts_at == ^starts_at)
    |> one() ||
      CoachSlot
      |> Ash.Changeset.for_create(:create, %{})
      |> Ash.Changeset.force_change_attributes(%{
        coach_id: coach.id,
        starts_at: starts_at,
        ends_at: DateTime.add(starts_at, coach.session_minutes * 60, :second)
      })
      |> Ash.create!(authorize?: false)
  end

  defp seed_coaching_bookings(count, slots, users) do
    learners = users |> Enum.drop(12) |> Enum.take(12)

    slots
    |> Enum.take(count)
    |> Enum.with_index()
    |> Enum.map(fn {slot, i} ->
      get_or_create_booking(slot, Enum.at(learners, rem(i, length(learners))), i)
    end)
    |> length()
  end

  # Get-or-create by slot_id: tiap slot demo hanya punya satu booking, dan
  # partial unique index `one_confirmed_coaching_booking` melarang dua
  # booking `:confirmed` di slot yang sama.
  defp get_or_create_booking(slot, learner, i) do
    CoachBooking
    |> Ash.Query.filter(slot_id == ^slot.id)
    |> one() ||
      CoachBooking
      |> Ash.Changeset.for_create(:create, %{})
      |> Ash.Changeset.force_change_attributes(%{
        slot_id: slot.id,
        coach_id: slot.coach_id,
        learner_id: learner.id,
        starts_at: slot.starts_at,
        ends_at: slot.ends_at,
        status: booking_status(i)
      })
      |> Ash.create!(authorize?: false)
  end

  # 4 dari 6 confirmed, 1 completed, 1 cancelled. Status TIDAK di-accept
  # action `:create` — di-force seperti `JosjobJob.CurriculumVitae.do_save/3`.
  defp booking_status(i) do
    case rem(i, 6) do
      4 -> :completed
      5 -> :cancelled
      _ -> :confirmed
    end
  end

  # ---- sertifikat learner ------------------------------------------------------

  @certificate_titles [
    "Sertifikat Kompetensi Kerja",
    "Sertifikat Pelatihan Vokasi",
    "Sertifikat Keahlian Digital",
    "Sertifikat Manajemen Proyek",
    "Sertifikat Bahasa Inggris Bisnis",
    "Sertifikat Keselamatan Kerja (K3)",
    "Sertifikat Desain Grafis",
    "Sertifikat Tata Boga"
  ]

  @certificate_issuers [
    "Badan Nasional Sertifikasi Profesi",
    "Lembaga Pelatihan Kerja Nusantara",
    "JosJob Learning Center",
    "Kementerian Ketenagakerjaan"
  ]

  defp seed_certificates(count, users) do
    users
    |> Enum.drop(24)
    |> Enum.take(count)
    |> Enum.with_index(1)
    |> Enum.map(fn {user, i} -> get_or_create_certificate(user, i) end)
    |> length()
  end

  defp get_or_create_certificate(user, i) do
    title = Enum.at(@certificate_titles, rem(i - 1, length(@certificate_titles)))
    issued_on = Date.add(~D[2026-01-15], (i - 1) * 7)

    Certificate
    |> Ash.Query.filter(user_id == ^user.id and title == ^title)
    |> one() ||
      Certificate
      |> Ash.Changeset.for_create(:create, %{
        title: title,
        issuer: Enum.at(@certificate_issuers, rem(i - 1, length(@certificate_issuers))),
        issued_on: issued_on,
        expires_on: certificate_expires_on(i, issued_on),
        credential_id: "CERT-DEMO-#{pad(i)}",
        credential_url: "https://demo.#{@email_domain}/sertifikat/#{pad(i)}"
      })
      |> Ash.Changeset.force_change_attribute(:user_id, user.id)
      |> Ash.create!(authorize?: false)
  end

  # 1 dari 3 tanpa tanggal kedaluwarsa (check `certificate_dates`:
  # expires_on >= issued_on atau salah satunya null).
  defp certificate_expires_on(i, issued_on) do
    if rem(i, 3) == 0, do: nil, else: Date.add(issued_on, 3 * 365)
  end

  # ---- profil CV kandidat ------------------------------------------------------

  @cv_headlines [
    "Backend Developer",
    "Frontend Developer",
    "Data Analyst",
    "Desainer Grafis",
    "Digital Marketer",
    "Customer Service",
    "Akuntan",
    "Perawat",
    "Chef",
    "Teknisi Listrik"
  ]

  defp seed_cv_profiles(count, users) do
    skills = Skill |> Ash.read!(authorize?: false) |> Enum.map(& &1.name)

    users
    |> Enum.drop(90)
    |> Enum.take(count)
    |> Enum.with_index(1)
    |> Enum.map(fn {user, i} -> get_or_create_cv_profile(user, i, skills) end)
  end

  defp get_or_create_cv_profile(user, i, skills) do
    CvProfile
    |> Ash.Query.filter(user_id == ^user.id)
    |> one() ||
      CvProfile
      |> Ash.Changeset.for_create(:create, %{
        full_name: user.full_name,
        headline: Enum.at(@cv_headlines, rem(i - 1, length(@cv_headlines))),
        summary:
          "Profil CV demo (sintetis) untuk #{user.full_name} — kandidat JosJob dengan pengalaman kerja dan pendidikan formal."
      })
      |> Ash.Changeset.force_change_attribute(:user_id, user.id)
      |> Ash.Changeset.force_change_attribute(:cv_facts, cv_facts(i, skills))
      |> Ash.create!(authorize?: false)
  end

  # Bentuk yang sama dipakai `JosjobRag.DemoSeeds` (dan dibaca
  # `JosjobJob.CurriculumVitae.get_for/1`): cv_id + skills + experience +
  # education + extraction. `cv_facts` TIDAK di-accept action `:create` —
  # di-force seperti `JosjobJob.CurriculumVitae.do_save/3`.
  defp cv_facts(i, skills) do
    %{
      "cv_id" => "cv_demo_#{pad(i)}",
      "skills" => Enum.take_random(skills, 3),
      "experience" => [
        %{
          "company" => Enum.at(@org_names, rem(i - 1, length(@org_names))),
          "title" => "Staff",
          "country" => "Indonesia",
          "start_date" => "2022-01",
          "end_date" => "2023-12"
        }
      ],
      "education" => [
        %{
          "institution" => "Universitas Gadjah Mada",
          "degree" => "S1",
          "field" =>
            Enum.at(["Informatika", "Manajemen", "Akuntansi", "Keperawatan"], rem(i - 1, 4)),
          "country" => "Indonesia",
          "start_date" => "2019",
          "end_date" => "2023"
        }
      ],
      "extraction" => %{
        "status" => "done",
        "provider" => "synthetic_demo",
        "warnings" => ["Fictional seeded CV facts; no AI extraction was performed."]
      }
    }
  end

  # ---- kurikulum mandiri: lessons, studies, awards ------------------------------

  defp seed_lessons(count, courses) do
    wanted =
      for {course, ci} <- Enum.with_index(courses),
          n <- [1, 2],
          do: {course, ci, n}

    wanted
    |> Enum.take(count)
    |> Enum.map(fn {course, _ci, n} -> get_or_create_lesson(course, n) end)
  end

  defp get_or_create_lesson(course, 1) do
    Repo.get_by(CourseLesson, course_id: course.id, position: 1) ||
      Repo.insert!(%CourseLesson{
        course_id: course.id,
        module_title: "Modul 1 — Dasar",
        title: "Pengenalan #{course.title}",
        position: 1,
        kind: "reading",
        body: "Materi bacaan demo untuk #{course.title}. Data sintetis (JosjobLrn.DemoSeed)."
      })
  end

  defp get_or_create_lesson(course, 2) do
    Repo.get_by(CourseLesson, course_id: course.id, position: 2) ||
      Repo.insert!(%CourseLesson{
        course_id: course.id,
        module_title: "Modul 2 — Latihan",
        title: "Kuis #{course.title}",
        position: 2,
        kind: "quiz",
        body: "",
        questions: [
          %{
            "id" => "q1",
            "prompt" => "Apa tujuan utama dari #{course.title}?",
            "options" => [
              "Memahami dasar-dasarnya",
              "Menghafal semua istilah",
              "Menghindari praktik langsung",
              "Mengganti seluruh proses kerja"
            ],
            "correct_index" => 0
          },
          %{
            "id" => "q2",
            "prompt" => "Langkah apa yang paling tepat setelah mempelajari #{course.title}?",
            "options" => [
              "Langsung melamar tanpa latihan",
              "Berlatih lewat studi kasus nyata",
              "Mengabaikan materi lanjutan",
              "Menghapus catatan belajar"
            ],
            "correct_index" => 1
          }
        ]
      })
  end

  defp seed_studies(count, courses, users, lessons) do
    lessons_by_course =
      lessons
      |> Enum.group_by(& &1.course_id)
      |> Map.new(fn {course_id, ls} ->
        {course_id, ls |> Enum.sort_by(& &1.position) |> Enum.map(& &1.id)}
      end)

    study_courses = Enum.take(courses, 45)

    for i <- 0..(count - 1) do
      course = Enum.at(study_courses, rem(i, length(study_courses)))
      user = Enum.at(users, rem(i * 7, length(users)))
      lesson_ids = Map.fetch!(lessons_by_course, course.id)
      # 12 study pertama fully completed (semua lesson) -> dapat award;
      # sisanya baru menyelesaikan lesson pertama. Pasangan (user, course)
      # unik: periode lcm(45, 160) = 1440 > 90.
      completed = if i < 12, do: lesson_ids, else: Enum.take(lesson_ids, 1)
      get_or_create_study(user, course, completed)
    end
  end

  defp get_or_create_study(user, course, completed_lesson_ids) do
    Repo.get_by(CourseStudy, user_id: user.id, course_id: course.id) ||
      Repo.insert!(%CourseStudy{
        user_id: user.id,
        course_id: course.id,
        completed_lesson_ids: completed_lesson_ids
      })
  end

  defp seed_awards(count, studies, users, courses) do
    users_by_id = Map.new(users, &{&1.id, &1})
    courses_by_id = Map.new(courses, &{&1.id, &1})

    studies
    |> Enum.take(count)
    |> Enum.map(fn study ->
      # Unlocked: recipient_name + name_confirmed_at keduanya nil (check
      # `certificate_name_confirmation`). Insert final lewat
      # `JosjobLrn.CourseAwards.ensure/2` — snapshot skill_tags diambil dari
      # course, dan trigger `protect_course_award` melarang update sesudahnya.
      CourseAwards.ensure(
        Map.fetch!(users_by_id, study.user_id),
        Map.fetch!(courses_by_id, study.course_id)
      )
    end)
    |> length()
  end

  # ---- lamaran, event lamaran, chat ----------------------------------------------

  @application_statuses [
    "applied",
    "applied",
    "applied",
    "reviewing",
    "interview",
    "offer",
    "hired",
    "rejected",
    "withdrawn",
    "applied"
  ]

  defp seed_applications(count, users, active_jobs) do
    # Kandidat = user demo091..demo120: mereka TIDAK punya membership
    # (membership hanya demo001..demo090), jadi tidak mungkin jadi
    # `created_by` job (demo001..demo060) atau pemegang `jobs:manage` —
    # persis syarat `JosjobJob.Applications.submit/3` (job aktif, bukan
    # lamaran sendiri). Pasangan (job, kandidat) unik: lcm(42, 30) = 210 > 30.
    candidates = users |> Enum.drop(90) |> Enum.take(30)

    for i <- 0..(count - 1) do
      job = Enum.at(active_jobs, rem(i, length(active_jobs)))
      candidate = Enum.at(candidates, rem(i, length(candidates)))
      get_or_create_application(job, candidate, i)
    end
  end

  defp get_or_create_application(job, candidate, i) do
    status = Enum.at(@application_statuses, rem(i, length(@application_statuses)))

    Repo.get_by(JobApplication, job_id: job.id, candidate_id: candidate.id) ||
      Repo.insert!(%JobApplication{
        job_id: job.id,
        candidate_id: candidate.id,
        status: status,
        cover_letter:
          "Saya tertarik melamar posisi #{job.title} karena latar belakang dan keterampilan saya sesuai dengan kebutuhan tim. Saya siap belajar dan berkontribusi. Terima kasih atas pertimbangannya.",
        profile_snapshot: application_snapshot(candidate),
        interview_at: application_interview_at(status)
      })
  end

  # Snapshot yang sama dibuat `JosjobJob.Applications.submit/3`:
  # `CurriculumVitae.get_for/1` tanpa `pdf_documents`, round-trip JSON.
  defp application_snapshot(candidate) do
    candidate
    |> CurriculumVitae.get_for()
    |> Map.drop([:pdf_documents])
    |> Jason.encode!()
    |> Jason.decode!()
  end

  # Produksi mengisi interview_at saat status pindah ke interview; offer/hired
  # mempertahankannya. Tanggal 7 hari ke depan (syarat `advance/3`: harus
  # di masa depan saat transisi).
  defp application_interview_at(status) when status in ["interview", "offer", "hired"],
    do: DateTime.add(DateTime.utc_now(), 7 * 86_400, :second)

  defp application_interview_at(_status), do: nil

  @application_event_notes %{
    "applied" => "Lamaran diterima sistem.",
    "reviewing" => "Lamaran sedang ditinjau tim rekrutmen.",
    "interview" => "Jadwal wawancara ditentukan.",
    "offer" => "Penawaran kerja dikirim ke kandidat.",
    "hired" => "Kandidat diterima.",
    "rejected" => "Lamaran tidak dilanjutkan.",
    "withdrawn" => "Lamaran ditarik kandidat."
  }

  defp seed_application_events(count, applications, active_jobs) do
    jobs_by_id = Map.new(active_jobs, &{&1.id, &1})

    applications
    |> Enum.take(count)
    |> Enum.map(fn application ->
      get_or_create_event(application, Map.fetch!(jobs_by_id, application.job_id))
    end)
    |> length()
  end

  # Satu event per lamaran, di status akhirnya (produksi menambah satu event
  # tiap transisi; seed menyederhanakan jadi satu baris supaya hitungan
  # tetap 30). Actor: kandidat untuk "applied", pembuat job untuk sisanya.
  defp get_or_create_event(application, job) do
    Repo.get_by(ApplicationEvent, application_id: application.id, status: application.status) ||
      Repo.insert!(%ApplicationEvent{
        application_id: application.id,
        actor_id:
          if(application.status == "applied",
            do: application.candidate_id,
            else: job.created_by
          ),
        status: application.status,
        note: Map.fetch!(@application_event_notes, application.status),
        scheduled_at: application.interview_at
      })
  end

  @chat_bodies_candidate [
    "Selamat pagi, saya ingin bertanya tentang tahapan seleksi lowongan ini.",
    "Terima kasih atas kabar baiknya. Apakah ada dokumen tambahan yang perlu saya siapkan?",
    "Apakah jadwal wawancara masih bisa digeser ke minggu depan?"
  ]

  @chat_bodies_employer [
    "Selamat pagi, terima kasih sudah melamar. Tim kami sedang meninjau lamaran Anda.",
    "Berkas Anda sudah lengkap. Kami akan menghubungi Anda untuk jadwal wawancara.",
    "Baik, kami catat. Ada pertanyaan lain seputar lowongan ini?"
  ]

  defp seed_chat_messages(count, applications, active_jobs) do
    rows = build_chat_message_rows(count, applications, active_jobs)

    # `JosjobRt.Message` TIDAK bisa dipakai di sini: `:josjob_rt` depend ke
    # `:josjob_lrn` (siklus dep), jadi schema-nya tidak tersedia saat modul ini
    # dikompilasi. `insert_all` schemaless + `on_conflict: :nothing` pada
    # unique (sender_id, client_id) menjaga idempotency.
    Repo.insert_all("chat_messages", rows,
      on_conflict: :nothing,
      conflict_target: [:sender_id, :client_id]
    )

    count
  end

  # Baris untuk `insert_all` schemaless di atas. `insert_all` schemaless TIDAK
  # men-cast nilai per tipe field, jadi nilai harus sudah dalam bentuk yang
  # diharapkan encoder Postgrex:
  #   * kolom uuid (`application_id`, `sender_id`) harus binary 16 byte
  #     (`Ecto.UUID.dump!/1`) — string UUID 36 karakter membuat
  #     `DBConnection.EncodeError` (gagal seed-demo 2026-11-29);
  #   * `inserted_at` (`:utc_datetime_usec` = timestamptz) harus `DateTime`
  #     UTC — `NaiveDateTime` ditolak encoder timestamptz.
  # `booking_id: nil` aman (NULL untuk tipe apa pun). `id` tidak dikirim:
  # kolom `id` chat_messages memakai default sequence (bigserial, default
  # migrasi Ecto).
  defp build_chat_message_rows(count, applications, active_jobs) do
    jobs_by_id = Map.new(active_jobs, &{&1.id, &1})
    threads = Enum.take(applications, 12)

    for i <- 1..count do
      application = Enum.at(threads, rem(i - 1, length(threads)))
      job = Map.fetch!(jobs_by_id, application.job_id)

      {sender_id, body} =
        if rem(i, 2) == 1 do
          {application.candidate_id, Enum.at(@chat_bodies_candidate, rem(div(i - 1, 2), 3))}
        else
          {job.created_by, Enum.at(@chat_bodies_employer, rem(div(i - 1, 2), 3))}
        end

      %{
        application_id: Ecto.UUID.dump!(application.id),
        booking_id: nil,
        sender_id: Ecto.UUID.dump!(sender_id),
        client_id: "demo_chat_#{pad(i)}",
        body: body,
        inserted_at: DateTime.utc_now() |> DateTime.truncate(:microsecond)
      }
    end
  end
end

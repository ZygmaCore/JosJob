# Demo seed runner — 1362 baris data sintetis di semua tabel yang bisa di-seed,
# plus data demo RAG (akun/jobs/analisis CV + embedding lokal deterministik).
#
# Jalankan dari ROOT repo:
#
#     mix run apps/josjob/priv/repo/demo_seeds.exs
#
# Logika ada di `JosjobLrn.DemoSeed` (app :josjob_lrn, yang boleh depend
# :josjob) dan `JosjobRag.DemoSeeds` (app :josjob_rag, yang boleh depend
# :josjob_lrn). Dipanggil via `apply/3` — bukan modul langsung — supaya
# script ini tetap jalan walau app-nya belum ter-load saat script dievaluasi
# (pola yang sama dipakai `Josjob.Release.seed/0` untuk katalog).
#
# Urutan penting: DemoSeed dulu (42 course + 60 job demo), baru RAG — seeder
# RAG meng-index embedding untuk semua course aktif yang ada di DB, jadi
# course demo ikut ter-embed bila runner ini yang dipakai. Seeder RAG butuh
# fixture PDF demo di `apps/josjob_web/priv/static/assets/demo-cvs/`; bila
# fixture tidak ada, langkah RAG akan raise (bukan skip diam-diam).
#
# BEDA dengan `seeds.exs`: script ini TIDAK dipanggil otomatis oleh
# `mix ecto.setup` dan TIDAK dipanggil dari `Josjob.Release.seed/0`.
# Data demo hanya dibuat bila seseorang menjalankan script ini secara eksplisit.
# Aman di-run ulang (idempotent, deterministik).
if Code.ensure_loaded?(JosjobLrn.DemoSeed) and
     function_exported?(JosjobLrn.DemoSeed, :seed, 0) do
  apply(JosjobLrn.DemoSeed, :seed, [])
else
  raise """
  JosjobLrn.DemoSeed belum ter-load. Jalankan dari root repo (umbrella),
  bukan dari dalam apps/josjob:

      mix run apps/josjob/priv/repo/demo_seeds.exs
  """
end

if Code.ensure_loaded?(JosjobRag.DemoSeeds) and
     function_exported?(JosjobRag.DemoSeeds, :seed, 0) do
  apply(JosjobRag.DemoSeeds, :seed, [])
else
  raise """
  JosjobRag.DemoSeeds belum ter-load. Jalankan dari root repo (umbrella),
  bukan dari dalam apps/josjob:

      mix run apps/josjob/priv/repo/demo_seeds.exs
  """
end

-- =====================================================================
-- ganti_kode_surat.sql  -  Mengganti kode klasifikasi Surat Tugas SETELAH aplikasi berjalan.
-- Kode surat tugas dipilih otomatis: peserta urutan 1 = pimpinan unit -> kode "atasan", selain itu -> kode "unit".
-- Cara pakai: ubah dua nilai di bagian "ISI DI SINI" (kode LAMA persis seperti sekarang, kode BARU), lalu jalankan di SQL Editor Supabase.
-- Berlaku untuk perhitungan berikutnya; kegiatan lama dihitung ulang saat disimpan lagi di aplikasi.
-- =====================================================================
do $$
declare
  -- ===== ISI DI SINI =====
  lama_atasan text := 'KODE-ATASAN-SEKARANG';   -- kode atasan yang berlaku sekarang (lihat konfigurasi.json: KODE_ST_ATASAN)
  baru_atasan text := 'GANTI-KODE-ATASAN';
  lama_unit   text := 'KODE-UNIT-SEKARANG';     -- kode unit yang berlaku sekarang (lihat konfigurasi.json: KODE_ST_UNIT)
  baru_unit   text := 'GANTI-KODE-UNIT';
  -- =======================
  v text;
begin
  if baru_atasan like 'GANTI%' or baru_unit like 'GANTI%' or lama_atasan like 'KODE-%' or lama_unit like 'KODE-%' then
    raise exception 'Isi dulu keempat nilai di bagian ISI DI SINI.';
  end if;
  select pg_get_functiondef('public.hitung_kegiatan(bigint)'::regprocedure) into v;
  if position('''' || lama_atasan || '''' in v) = 0 or position('''' || lama_unit || '''' in v) = 0 then
    raise exception 'Kode lama tidak ditemukan di fungsi hitung_kegiatan. Periksa penulisannya.';
  end if;
  v := replace(replace(v, '''' || lama_atasan || '''', '''' || baru_atasan || ''''), '''' || lama_unit || '''', '''' || baru_unit || '''');
  execute v;
  raise notice 'Kode surat tugas diganti: % -> %, % -> %', lama_atasan, baru_atasan, lama_unit, baru_unit;
end $$;

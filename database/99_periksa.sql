-- =====================================================================
-- 99_periksa.sql  -  Pemeriksaan pemasangan. Hanya membaca; tidak mengubah apa pun. Semua baris harus berstatus OK.
-- =====================================================================
select urutan, pemeriksaan, case when lulus then 'OK' else 'PERIKSA' end as status, keterangan from (
  select 1 as urutan, 'Tabel aplikasi (43)' as pemeriksaan,
         (select count(*) from pg_tables where schemaname = 'public') >= 43 as lulus,
         (select count(*) from pg_tables where schemaname = 'public')::text || ' tabel' as keterangan
  union all select 2, 'Row Level Security aktif di semua tabel',
         (select count(*) from pg_tables where schemaname = 'public' and not rowsecurity) = 0,
         coalesce((select string_agg(tablename, ', ') from pg_tables where schemaname = 'public' and not rowsecurity), 'semua aktif')
  union all select 3, 'Fungsi aplikasi (100 atau lebih)',
         (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')) >= 100,
         (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e'))::text || ' fungsi'
  union all select 4, 'Akun Admin terdaftar dan aktif',
         exists (select 1 from pengguna where peran = 'ADMIN' and aktif),
         case when exists (select 1 from pengguna where peran = 'ADMIN' and aktif) then 'ada' else 'belum: buat akun di Supabase lalu jalankan 07_admin.sql' end
  union all select 5, 'Pengaturan tarif dasar (5 baris)',
         (select count(*) from pengaturan_tarif) >= 5, (select count(*) from pengaturan_tarif)::text || ' baris'
  union all select 6, 'Tarif uang makan lembur (6 kelompok)',
         (select count(distinct kelompok) from lembur_tarif) = 6, (select count(*) from lembur_tarif)::text || ' baris'
  union all select 7, 'Templat dasar penugasan Surat Tugas (2 baris)',
         (select count(*) from templat_dokumen where kunci = 'dasar_penugasan') >= 2, (select count(*) from templat_dokumen where kunci = 'dasar_penugasan')::text || ' baris'
  union all select 8, 'Kop surat awal',
         exists (select 1 from identitas_instansi where id = 1),
         case when exists (select 1 from identitas_instansi where id = 1) then 'ada' else 'belum: jalankan 04_data_dasar.sql' end
  union all select 9, 'Tujuan dan tarif uang harian terisi',
         (select count(*) from tujuan) > 0 and (select count(*) from tarif_harian) > 0,
         (select count(*) from tujuan)::text || ' tujuan, ' || (select count(*) from tarif_harian)::text || ' tarif'
  union all select 10, 'Pengguna anonim tidak dapat menulis data',
         not exists (select 1 from information_schema.role_table_grants where table_schema = 'public' and grantee = 'anon' and privilege_type in ('INSERT', 'UPDATE', 'DELETE')),
         'anon hanya boleh membaca nama aplikasi untuk halaman masuk'
  union all select 11, 'Fungsi SECURITY DEFINER tidak terbuka untuk pengguna anonim',
         not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prosecdef and p.prorettype <> 'trigger'::regtype and has_function_privilege('anon', p.oid, 'EXECUTE')),
         coalesce((select string_agg(p.proname, ', ') from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prosecdef and p.prorettype <> 'trigger'::regtype and has_function_privilege('anon', p.oid, 'EXECUTE')), 'tidak ada')
  union all select 12, 'A2 oleh PPTK dengan pemeriksaan Bendahara (03b_a2_pptk_periksa.sql)',
         exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'a2' and column_name = 'status_periksa')
           and to_regprocedure('public.periksa_a2(bigint,text,text)') is not null,
         case when exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'a2' and column_name = 'status_periksa')
                   and to_regprocedure('public.periksa_a2(bigint,text,text)') is not null then 'terpasang' else 'belum: jalankan 03b_a2_pptk_periksa.sql' end
  union all select 13, 'Klasifikasi anggaran dan pagu satu sumber (03c_klasifikasi_pagu_satu_sumber.sql)',
         to_regclass('public.klasifikasi_subbagian') is not null and to_regclass('public.rekening_pemetaan') is not null
           and to_regclass('public.rekening_master') is not null and to_regprocedure('public.norm_rekening(text)') is not null
           and to_regprocedure('public.salin_klasifikasi(integer,integer)') is not null,
         case when to_regclass('public.klasifikasi_subbagian') is not null and to_regclass('public.rekening_pemetaan') is not null
                   and to_regclass('public.rekening_master') is not null and to_regprocedure('public.norm_rekening(text)') is not null
                   and to_regprocedure('public.salin_klasifikasi(integer,integer)') is not null then 'terpasang' else 'belum: jalankan 03c_klasifikasi_pagu_satu_sumber.sql (sesudah 03b)' end
  union all select 14, 'Pemeriksaan PPTK dibatasi pada subbagiannya (03d_periksa_pptk_subbagian.sql)',
         to_regprocedure('public.sub_periksa_boleh(bigint)') is not null and to_regprocedure('public.sub_catatan_periksa(text,bigint)') is not null,
         case when to_regprocedure('public.sub_periksa_boleh(bigint)') is not null and to_regprocedure('public.sub_catatan_periksa(text,bigint)') is not null
              then 'terpasang' else 'belum: jalankan 03d_periksa_pptk_subbagian.sql (sesudah 03c)' end
  union all select 15, 'Ganti nama organisasi oleh Admin (03e_ganti_nama_organisasi.sql)',
         to_regprocedure('public.ganti_nama_organisasi(jsonb,jsonb,jsonb,jsonb,jsonb,text[],boolean)') is not null and to_regprocedure('public.ganti_frasa(text,jsonb)') is not null,
         case when to_regprocedure('public.ganti_nama_organisasi(jsonb,jsonb,jsonb,jsonb,jsonb,text[],boolean)') is not null and to_regprocedure('public.ganti_frasa(text,jsonb)') is not null
              then 'terpasang' else 'belum: jalankan 03e_ganti_nama_organisasi.sql (sesudah 03d)' end
  union all select 16, 'Upload RKA per subbagian (03f_upload_rka.sql)',
         to_regclass('public.rka_dokumen') is not null and to_regprocedure('public.impor_rka(jsonb)') is not null,
         case when to_regclass('public.rka_dokumen') is not null and to_regprocedure('public.impor_rka(jsonb)') is not null
              then 'terpasang' else 'belum: jalankan 03f_upload_rka.sql (sesudah 03e)' end
) h order by urutan;

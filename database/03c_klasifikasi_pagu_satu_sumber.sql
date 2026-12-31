-- 03c_klasifikasi_pagu_satu_sumber.sql
-- Klasifikasi anggaran per subbagian (Urusan sampai Sub Kegiatan), master kode rekening, dan SATU SUMBER pagu.
--  1. Pagu perjalanan dinas dalam daerah (5.1.02.04.001.00003), luar daerah (5.1.02.04.001.00001), dan lembur (5.1.02.02.001.00071)
--     kini diambil dari menu Pagu rekening (tabel pagu_rekening), sama seperti A2.
--  2. Penjaga pagu (SPPD diajukan, lembur disimpan, A2 disimpan, pagu diubah) menghitung A2 + perjalanan dinas + lembur per subbagian dan kode.
--  3. Pagu lama yang tidak berkode (pagu_dipa dan pagu_lembur) dipindahkan ke kode di atas lalu dihapus. Data SPPD, lembur, dan A2 tidak diubah.
--  4. Tabel klasifikasi_subbagian (Urusan, Bidang, Unit, Program, Kegiatan, Sub Kegiatan), rekening_master (kode dan nama),
--     rekening_pemetaan (kode untuk SPPD dalam/luar daerah dan lembur).
-- Daftar kode rekening dan tiga kode otomatis di bawah adalah CONTOH berdasarkan kode standar belanja daerah; ubah di Master data > Kode rekening belanja.
-- Klasifikasi per subbagian diisi di Master data > Klasifikasi anggaran (salin dari cetakan RKA/DPA).
-- Syarat: 01_skema.sql, 02_fungsi.sql, 03_keamanan.sql, dan 03b_a2_pptk_periksa.sql sudah dijalankan. Jalankan SESUDAH 03b dan SEBELUM 04_data_dasar.sql.
-- Aman dijalankan berulang. JANGAN menjalankan ulang 01_skema.sql.

do $$
begin
  if to_regclass('public.pagu_rekening') is null or to_regclass('public.pagu_dipa') is null or to_regclass('public.pagu_lembur') is null
     or to_regprocedure('public.simpan_lembur(jsonb)') is null or to_regprocedure('public.cek_pagu_saat_ajukan()') is null then
    raise exception 'Jalankan 01_skema.sql, 02_fungsi.sql, 03_keamanan.sql, dan 03b_a2_pptk_periksa.sql terlebih dahulu, baru berkas ini.';
  end if;
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'a2' and column_name = 'status_periksa') then
    raise exception 'Jalankan 03b_a2_pptk_periksa.sql terlebih dahulu, baru berkas ini.';
  end if;
end $$;

-- ============ 1. Fungsi bantu ============
-- Bentuk ringkas kode rekening: 4.01.01.2.14.0001.5.1.02.04.001.00003 menjadi 5.1.02.04.001.00003
create or replace function norm_rekening(p text) returns text
language sql immutable set search_path = public as $$
  select coalesce((regexp_match(btrim(coalesce(p, '')), '(5\.[1-3]\.[0-9]{2}(?:\.[0-9]+)*)$'))[1], btrim(coalesce(p, '')))
$$;

-- ============ 2. Tabel baru ============
create table if not exists rekening_master (
  id           bigint generated always as identity primary key,
  kode         text not null unique check (length(btrim(kode)) > 0),     -- bentuk ringkas, mis. 5.1.02.01.001.00024
  nama         text not null check (length(btrim(nama)) > 0),
  dicatat_oleh uuid references pengguna(id) on delete set null,
  dicatat_pada timestamptz not null default now()
);
create table if not exists rekening_pemetaan (
  id             bigint generated always as identity primary key,
  jenis          text not null unique check (jenis in ('SPPD_DALAM', 'SPPD_LUAR', 'LEMBUR')),
  kode_rekening  text not null check (length(btrim(kode_rekening)) > 0),
  dicatat_oleh   uuid references pengguna(id) on delete set null,
  dicatat_pada   timestamptz not null default now()
);
create table if not exists klasifikasi_subbagian (
  id              bigint generated always as identity primary key,
  tahun           int    not null check (tahun between 2000 and 2100),
  sub_bagian_id   bigint not null references sub_bagian(id) on delete cascade,
  urusan_kode     text not null default '', urusan_nama     text not null default '',
  bidang_kode     text not null default '', bidang_nama     text not null default '',
  unit_kode       text not null default '', unit_nama       text not null default '',
  subunit_kode    text not null default '', subunit_nama    text not null default '',
  program_kode    text not null default '', program_nama    text not null default '',
  kegiatan_kode   text not null default '', kegiatan_nama   text not null default '',
  subkeg_kode     text not null default '', subkeg_nama     text not null default '',
  sumber_dana     text not null default '',
  dicatat_oleh    uuid references pengguna(id) on delete set null,
  dicatat_pada    timestamptz not null default now(),
  constraint klasifikasi_unik unique (tahun, sub_bagian_id)
);

do $$
declare t text;
begin
  foreach t in array array['rekening_master', 'rekening_pemetaan', 'klasifikasi_subbagian'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists "baca" on %I', t);
    execute format('create policy "baca" on %I as permissive for select to authenticated using (peran_saya() is not null)', t);
    execute format('drop policy if exists "tulis_admin" on %I', t);
    execute format('create policy "tulis_admin" on %I as permissive for all to authenticated using (peran_saya() = ''ADMIN''::peran_pengguna) with check (peran_saya() = ''ADMIN''::peran_pengguna)', t);
    execute format('drop policy if exists "tulis_bendahara" on %I', t);
    execute format('create policy "tulis_bendahara" on %I as permissive for all to authenticated using (peran_saya() = ''BENDAHARA''::peran_pengguna) with check (peran_saya() = ''BENDAHARA''::peran_pengguna)', t);
    execute format('revoke all on table %I from anon, authenticated, service_role', t);
    execute format('grant select, insert, update, delete, references, trigger on table %I to authenticated', t);
    execute format('grant references, trigger, truncate on table %I to service_role', t);
    execute format('drop trigger if exists trg_audit on %I', t);
    execute format('create trigger trg_audit after insert or delete or update on %I for each row execute function catat_audit()', t);
  end loop;
end $$;

-- Pemetaan bawaan (kode rekening standar belanja daerah); dapat diubah di Master data bila kodenya berbeda
insert into rekening_pemetaan (jenis, kode_rekening) values
  ('SPPD_DALAM', '5.1.02.04.001.00003'),
  ('SPPD_LUAR',  '5.1.02.04.001.00001'),
  ('LEMBUR',     '5.1.02.02.001.00071')
on conflict (jenis) do nothing;

-- Kode dan nama rekening yang lazim dipakai (dari RKA); tambah atau ubah di Master data > Kode rekening belanja
insert into rekening_master (kode, nama) values
  ('5', 'BELANJA DAERAH'),
  ('5.1', 'BELANJA OPERASI'),
  ('5.1.02', 'Belanja Barang dan Jasa'),
  ('5.1.02.01', 'Belanja Barang'),
  ('5.1.02.01.001', 'Belanja Barang Pakai Habis'),
  ('5.1.02.01.001.00024', 'Belanja Alat/Bahan untuk Kegiatan Kantor-Alat Tulis Kantor'),
  ('5.1.02.01.001.00025', 'Belanja Alat/Bahan untuk Kegiatan Kantor- Kertas dan Cover'),
  ('5.1.02.01.001.00026', 'Belanja Alat/Bahan untuk Kegiatan Kantor- Bahan Cetak'),
  ('5.1.02.01.001.00029', 'Belanja Alat/Bahan untuk Kegiatan Kantor-Bahan Komputer'),
  ('5.1.02.01.001.00035', 'Belanja Alat/Bahan untuk Kegiatan Kantor- Suvenir/Cendera Mata'),
  ('5.1.02.01.001.00036', 'Belanja Alat/Bahan untuk Kegiatan Kantor-Alat/Bahan untuk Kegiatan Kantor Lainnya'),
  ('5.1.02.01.001.00052', 'Belanja Makanan dan Minuman Rapat'),
  ('5.1.02.02', 'Belanja Jasa'),
  ('5.1.02.02.001', 'Belanja Jasa Kantor'),
  ('5.1.02.02.001.00055', 'Belanja Jasa Iklan/Reklame, Film, dan Pemotretan'),
  ('5.1.02.02.001.00071', 'Belanja Lembur'),
  ('5.1.02.02.001.00080', 'Belanja Honorarium Penanggungjawaban Pengelola Keuangan'),
  ('5.1.02.04', 'Belanja Perjalanan Dinas'),
  ('5.1.02.04.001', 'Belanja Perjalanan Dinas Dalam Negeri'),
  ('5.1.02.04.001.00001', 'Belanja Perjalanan Dinas Biasa'),
  ('5.1.02.04.001.00003', 'Belanja Perjalanan Dinas Dalam Kota')
on conflict (kode) do nothing;

create or replace function kode_rek_belanja(p_jenis text) returns text
language sql stable security definer set search_path = public as $$
  select coalesce((select norm_rekening(kode_rekening) from rekening_pemetaan where jenis = p_jenis),
    case p_jenis when 'SPPD_DALAM' then '5.1.02.04.001.00003' when 'SPPD_LUAR' then '5.1.02.04.001.00001' when 'LEMBUR' then '5.1.02.02.001.00071' end)
$$;
revoke all on function kode_rek_belanja(text) from public, anon;
grant execute on function kode_rek_belanja(text) to authenticated, service_role;
revoke all on function norm_rekening(text) from public, anon;
grant execute on function norm_rekening(text) to authenticated, service_role;

-- Menyalin klasifikasi satu tahun ke tahun lain (hanya subbagian yang belum punya baris pada tahun tujuan)
create or replace function salin_klasifikasi(p_dari int, p_ke int) returns int
language plpgsql security definer set search_path = public as $$
declare v_n int;
begin
  perform cek_peran(array['ADMIN', 'BENDAHARA']::peran_pengguna[]);
  if p_dari is null or p_ke is null or p_dari = p_ke then raise exception 'Tahun asal dan tujuan harus berbeda.'; end if;
  insert into klasifikasi_subbagian (tahun, sub_bagian_id, urusan_kode, urusan_nama, bidang_kode, bidang_nama, unit_kode, unit_nama, subunit_kode, subunit_nama,
                                     program_kode, program_nama, kegiatan_kode, kegiatan_nama, subkeg_kode, subkeg_nama, sumber_dana, dicatat_oleh)
  select p_ke, sub_bagian_id, urusan_kode, urusan_nama, bidang_kode, bidang_nama, unit_kode, unit_nama, subunit_kode, subunit_nama,
         program_kode, program_nama, kegiatan_kode, kegiatan_nama, subkeg_kode, subkeg_nama, sumber_dana, auth.uid()
    from klasifikasi_subbagian k where k.tahun = p_dari
     and not exists (select 1 from klasifikasi_subbagian x where x.tahun = p_ke and x.sub_bagian_id = k.sub_bagian_id);
  get diagnostics v_n = row_count;
  return v_n;
end $$;
revoke all on function salin_klasifikasi(int, int) from public, anon;
grant execute on function salin_klasifikasi(int, int) to authenticated, service_role;

-- ============ 3. Pagu rekening: pencocokan memakai bentuk ringkas, terpakai = A2 + perjalanan dinas + lembur ============
create or replace function pagu_rekening_berlaku(p_tahun integer, p_sub bigint, p_kode text, p_kecuali bigint default null)
returns bigint language sql stable security definer set search_path = public as $$
  select d.jumlah from pagu_rekening d
   where d.tahun = p_tahun and d.sub_bagian_id = p_sub and norm_rekening(d.kode_rekening) = norm_rekening(p_kode)
     and d.id is distinct from p_kecuali
   order by d.tanggal desc, d.id desc limit 1
$$;
revoke all on function pagu_rekening_berlaku(integer, bigint, text, bigint) from public, anon, authenticated, service_role;
grant execute on function pagu_rekening_berlaku(integer, bigint, text, bigint) to authenticated;

-- Jumlah yang sudah dipakai pada satu kode rekening subbagian: A2 (semua status pemeriksaan) + perjalanan dinas diajukan sampai dicairkan
-- (bila kode itu kode perjalanan dinas) + uang makan lembur (bila kode itu kode lembur). Parameter "kecuali" untuk menyunting data sendiri.
create or replace function terpakai_rekening(p_tahun int, p_sub bigint, p_kode text, p_kecuali_a2 bigint default null,
                                             p_kecuali_sppd bigint default null, p_kecuali_lembur bigint default null)
returns bigint language plpgsql stable security definer set search_path = public as $$
declare v_k text := norm_rekening(p_kode); v bigint := 0; v_x bigint;
begin
  select coalesce(sum(bruto), 0) into v_x from a2
   where tahun = p_tahun and sub_bagian_id = p_sub and norm_rekening(kode_rekening) = v_k and id is distinct from p_kecuali_a2;
  v := v + v_x;
  if v_k = kode_rek_belanja('SPPD_DALAM') then
    select coalesce(sum(p.jumlah), 0) into v_x from peserta p join kegiatan k on k.id = p.kegiatan_id
     where k.tahun = p_tahun and k.sub_bagian_id = p_sub and k.jenis = 'SPPD' and k.kode_dn = 'D'
       and k.status in ('DIAJUKAN', 'TERVERIFIKASI', 'DICETAK', 'DICAIRKAN') and k.id is distinct from p_kecuali_sppd;
    v := v + v_x;
  end if;
  if v_k = kode_rek_belanja('SPPD_LUAR') then
    select coalesce(sum(p.jumlah), 0) into v_x from peserta p join kegiatan k on k.id = p.kegiatan_id
     where k.tahun = p_tahun and k.sub_bagian_id = p_sub and k.jenis = 'SPPD' and k.kode_dn = 'L'
       and k.status in ('DIAJUKAN', 'TERVERIFIKASI', 'DICETAK', 'DICAIRKAN') and k.id is distinct from p_kecuali_sppd;
    v := v + v_x;
  end if;
  if v_k = kode_rek_belanja('LEMBUR') then
    select coalesce(sum(p.uang_makan), 0) into v_x from lembur_peserta p join lembur_kegiatan k on k.id = p.lembur_id
     where k.tahun = p_tahun and k.sub_bagian_id = p_sub and k.id is distinct from p_kecuali_lembur;
    v := v + v_x;
  end if;
  return v;
end $$;
revoke all on function terpakai_rekening(int, bigint, text, bigint, bigint, bigint) from public, anon, authenticated, service_role;
grant execute on function terpakai_rekening(int, bigint, text, bigint, bigint, bigint) to authenticated;

create or replace function simpan_pagu_rekening(p_tahun int, p_sub_bagian_id bigint, p_kode_rekening text, p_uraian text,
                                                p_jumlah bigint, p_tanggal date, p_keterangan text)
returns bigint
language plpgsql security definer set search_path = public as $$
declare v_id bigint; v_kode text := norm_rekening(coalesce(p_kode_rekening, '')); v_pakai bigint; v_uraian text;
begin
  perform cek_peran(array['ADMIN', 'BENDAHARA']::peran_pengguna[]);
  if p_tahun is null or p_tahun not between 2000 and 2100 then raise exception 'Tahun anggaran tidak valid.'; end if;
  if p_sub_bagian_id is null or not exists (select 1 from sub_bagian where id = p_sub_bagian_id) then raise exception 'Subbagian wajib dipilih.'; end if;
  if v_kode = '' then raise exception 'Kode rekening wajib diisi.'; end if;
  if v_kode !~ '^5(\.[0-9]+)+$' then raise exception 'Kode rekening % tidak dikenali. Tulis seperti 5.1.02.01.001.00024.', v_kode; end if;
  if p_jumlah is null or p_jumlah < 0 then raise exception 'Jumlah pagu tidak valid.'; end if;
  if coalesce(btrim(p_keterangan), '') = '' then raise exception 'Keterangan wajib diisi (mis. DPA awal, Perubahan APBD).'; end if;
  perform pg_advisory_xact_lock(hashtext('pagu_rekening'), p_tahun);
  -- pagu tidak boleh lebih kecil daripada yang sudah terpakai pada rekening itu (A2, perjalanan dinas, lembur)
  v_pakai := terpakai_rekening(p_tahun, p_sub_bagian_id, v_kode);
  if p_jumlah < v_pakai then
    raise exception 'Pagu % lebih kecil daripada yang sudah terpakai pada rekening ini (%). Periksa kembali jumlahnya.', rupiah_teks(p_jumlah), rupiah_teks(v_pakai);
  end if;
  v_uraian := coalesce(nullif(btrim(coalesce(p_uraian, '')), ''), (select nama from rekening_master where kode = v_kode), '');
  insert into pagu_rekening (tahun, sub_bagian_id, kode_rekening, uraian, jumlah, tanggal, keterangan, dicatat_oleh)
  values (p_tahun, p_sub_bagian_id, v_kode, v_uraian, p_jumlah, coalesce(p_tanggal, current_date), btrim(p_keterangan), auth.uid())
  returning id into v_id;
  return v_id;
end $$;

create or replace function hapus_pagu_rekening(p_id bigint) returns void
language plpgsql security definer set search_path = public as $$
declare v pagu_rekening; v_sisa bigint; v_pakai bigint;
begin
  perform cek_peran(array['ADMIN']::peran_pengguna[]);
  select * into v from pagu_rekening where id = p_id;
  if not found then raise exception 'Catatan pagu rekening tidak ditemukan.'; end if;
  perform pg_advisory_xact_lock(hashtext('pagu_rekening'), v.tahun);
  v_sisa := pagu_rekening_berlaku(v.tahun, v.sub_bagian_id, v.kode_rekening, p_id);
  v_pakai := terpakai_rekening(v.tahun, v.sub_bagian_id, v.kode_rekening);
  if v_sisa is not null and v_sisa < v_pakai then
    raise exception 'Catatan ini tidak dapat dihapus: pagu yang tersisa (%) lebih kecil daripada yang sudah terpakai (%).', rupiah_teks(v_sisa), rupiah_teks(v_pakai);
  end if;
  delete from pagu_rekening where id = p_id;
end $$;

-- Pagu lama menu Anggaran: pengisian pagu kini lewat Pagu rekening. Fungsi lama tetap ada agar halaman lama yang masih tersimpan di peramban tidak rusak.
create or replace function simpan_pagu(p_tahun integer, p_sub_bagian_id bigint, p_jenis kode_dn_t, p_jumlah bigint, p_tanggal date, p_keterangan text)
returns bigint language plpgsql security definer set search_path = public as $$
begin
  return simpan_pagu_rekening(p_tahun, p_sub_bagian_id, kode_rek_belanja(case when p_jenis = 'L' then 'SPPD_LUAR' else 'SPPD_DALAM' end), '', p_jumlah, p_tanggal, p_keterangan);
end $$;
create or replace function simpan_pagu_lembur(p_tahun integer, p_sub_bagian_id bigint, p_jumlah bigint, p_tanggal date, p_keterangan text)
returns bigint language plpgsql security definer set search_path = public as $$
begin
  return simpan_pagu_rekening(p_tahun, p_sub_bagian_id, kode_rek_belanja('LEMBUR'), '', p_jumlah, p_tanggal, p_keterangan);
end $$;
create or replace function hapus_pagu(p_id bigint) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform cek_peran(array['ADMIN']::peran_pengguna[]);
  raise exception 'Pagu perjalanan dinas dan lembur kini dikelola di menu Pagu rekening. Hapus catatannya di sana.';
end $$;
create or replace function hapus_pagu_lembur(p_id bigint) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform cek_peran(array['ADMIN']::peran_pengguna[]);
  raise exception 'Pagu perjalanan dinas dan lembur kini dikelola di menu Pagu rekening. Hapus catatannya di sana.';
end $$;

-- ============ 4. Penjaga pagu perjalanan dinas (saat SPPD diajukan) ============
create or replace function cek_pagu_saat_ajukan() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_tahun int; v_kode text; v_pagu bigint; v_pakai bigint; v_ini bigint; v_nama text; v_sub text;
begin
  if new.jenis <> 'SPPD' or new.kode_dn is null or new.sub_bagian_id is null then return new; end if;
  v_tahun := extract(year from new.tgl_berangkat)::int;
  perform pg_advisory_xact_lock(hashtext('pagu_rekening'), v_tahun);   -- cegah dua pengajuan bersamaan sama-sama lolos
  v_kode := kode_rek_belanja(case when new.kode_dn = 'L' then 'SPPD_LUAR' else 'SPPD_DALAM' end);
  v_pagu := pagu_rekening_berlaku(v_tahun, new.sub_bagian_id, v_kode);
  if v_pagu is null then return new; end if;
  v_pakai := terpakai_rekening(v_tahun, new.sub_bagian_id, v_kode, null, new.id, null);
  select coalesce(sum(jumlah), 0) into v_ini from peserta where kegiatan_id = new.id;
  if v_pakai + v_ini > v_pagu then
    v_nama := case when new.kode_dn = 'D' then 'Dalam Daerah' else 'Luar Daerah' end;
    select nama into v_sub from sub_bagian where id = new.sub_bagian_id;
    raise exception 'Pengajuan ditolak: biaya kegiatan ini (%) melebihi sisa pagu rekening % (Perjalanan Dinas %) untuk % tahun % (pagu %, terpakai %, sisa %). Minta Bendahara memperbarui pagu di menu Pagu rekening bila ada perubahan anggaran.',
      rupiah_teks(v_ini), v_kode, v_nama, v_sub, v_tahun, rupiah_teks(v_pagu), rupiah_teks(v_pakai), rupiah_teks(greatest(v_pagu - v_pakai, 0));
  end if;
  return new;
end $$;
revoke all on function cek_pagu_saat_ajukan() from public, anon, authenticated, service_role;

-- ============ 5. Ringkasan pagu (bentuk keluaran tetap; pagu kini dari pagu_rekening) ============
create or replace function ringkasan_pagu(p_tahun integer)
returns table(sub_bagian_id bigint, sub_kode text, sub_nama text, jenis kode_dn_t, kode_rekening text, pagu bigint, tanggal date, keterangan text, komitmen bigint, dicairkan bigint, rencana bigint, sisa bigint)
language sql stable set search_path = public as $$
  with j(jenis, kode) as (values ('D'::kode_dn_t, kode_rek_belanja('SPPD_DALAM')), ('L'::kode_dn_t, kode_rek_belanja('SPPD_LUAR'))),
  pg as (
    select distinct on (d.sub_bagian_id, norm_rekening(d.kode_rekening)) d.sub_bagian_id, norm_rekening(d.kode_rekening) as kode, d.jumlah, d.tanggal, d.keterangan
    from pagu_rekening d where d.tahun = p_tahun
    order by d.sub_bagian_id, norm_rekening(d.kode_rekening), d.tanggal desc, d.id desc
  ),
  rl as (
    select k.sub_bagian_id, k.kode_dn as jenis,
      coalesce(sum(p.jumlah) filter (where k.status in ('DIAJUKAN', 'TERVERIFIKASI', 'DICETAK', 'DICAIRKAN')), 0)::bigint as komitmen,
      coalesce(sum(p.jumlah) filter (where k.status = 'DICAIRKAN'), 0)::bigint as dicairkan,
      coalesce(sum(p.jumlah) filter (where k.status in ('DRAFT', 'DIKEMBALIKAN')), 0)::bigint as rencana
    from kegiatan k join peserta p on p.kegiatan_id = k.id
    where k.tahun = p_tahun and k.jenis = 'SPPD' and k.kode_dn is not null
    group by k.sub_bagian_id, k.kode_dn
  )
  select s.id, s.kode, s.nama, j.jenis, j.kode,
         pg.jumlah, pg.tanggal, pg.keterangan,
         coalesce(rl.komitmen, 0)::bigint, coalesce(rl.dicairkan, 0)::bigint, coalesce(rl.rencana, 0)::bigint,
         case when pg.jumlah is null then null else pg.jumlah - terpakai_rekening(p_tahun, s.id, j.kode) end::bigint
  from sub_bagian s cross join j
  left join pg on pg.sub_bagian_id = s.id and pg.kode = j.kode
  left join rl on rl.sub_bagian_id = s.id and rl.jenis = j.jenis
  order by s.id, j.jenis
$$;
revoke all on function ringkasan_pagu(integer) from public, anon, authenticated, service_role;
grant execute on function ringkasan_pagu(integer) to authenticated, service_role;

create or replace function ringkasan_pagu_lembur(p_tahun integer)
returns table(sub_bagian_id bigint, sub_kode text, sub_nama text, kode_rekening text, pagu bigint, tanggal date, keterangan text, terpakai bigint, sudah_spj bigint, belum_spj bigint, jumlah_kegiatan bigint, jumlah_peserta bigint, sisa bigint)
language sql stable set search_path = public as $$
  with kd as (select kode_rek_belanja('LEMBUR') as kode),
  pg as (
    select distinct on (d.sub_bagian_id) d.sub_bagian_id, d.jumlah, d.tanggal, d.keterangan
    from pagu_rekening d, kd where d.tahun = p_tahun and norm_rekening(d.kode_rekening) = kd.kode
    order by d.sub_bagian_id, d.tanggal desc, d.id desc
  ),
  rl as (
    select k.sub_bagian_id, count(distinct k.id)::bigint as kegiatan, count(p.id)::bigint as orang,
           coalesce(sum(p.uang_makan), 0)::bigint as terpakai,
           coalesce(sum(p.uang_makan) filter (where k.dikunci_pada is not null), 0)::bigint as spj
    from lembur_kegiatan k left join lembur_peserta p on p.lembur_id = k.id
    where k.tahun = p_tahun
    group by k.sub_bagian_id
  )
  select s.id, s.kode, s.nama, (select kode from kd),
         pg.jumlah, pg.tanggal, pg.keterangan,
         coalesce(rl.terpakai, 0)::bigint, coalesce(rl.spj, 0)::bigint, (coalesce(rl.terpakai, 0) - coalesce(rl.spj, 0))::bigint,
         coalesce(rl.kegiatan, 0)::bigint, coalesce(rl.orang, 0)::bigint,
         case when pg.jumlah is null then null else pg.jumlah - terpakai_rekening(p_tahun, s.id, (select kode from kd)) end::bigint
  from sub_bagian s
  left join pg on pg.sub_bagian_id = s.id
  left join rl on rl.sub_bagian_id = s.id
  order by s.id
$$;
revoke all on function ringkasan_pagu_lembur(integer) from public, anon, authenticated, service_role;
grant execute on function ringkasan_pagu_lembur(integer) to authenticated, service_role;

create or replace function ringkasan_pagu_rekening(p_tahun integer)
returns table(sub_bagian_id bigint, sub_kode text, sub_nama text, kode_rekening text, uraian text, pagu bigint, tanggal date, keterangan text, jumlah_a2 integer, a2 bigint, sisa bigint)
language sql stable set search_path = public as $$
  with pg as (
    select distinct on (d.sub_bagian_id, norm_rekening(d.kode_rekening)) d.sub_bagian_id, norm_rekening(d.kode_rekening) as kode, d.uraian, d.jumlah, d.tanggal, d.keterangan
    from pagu_rekening d where d.tahun = p_tahun
    order by d.sub_bagian_id, norm_rekening(d.kode_rekening), d.tanggal desc, d.id desc
  ),
  re as (
    select x.sub_bagian_id, norm_rekening(x.kode_rekening) as kode, count(*)::int as n, sum(x.bruto)::bigint as total
    from a2 x where x.tahun = p_tahun group by x.sub_bagian_id, norm_rekening(x.kode_rekening)
  ),
  kunci as (select sub_bagian_id, kode from pg union select sub_bagian_id, kode from re)
  select k.sub_bagian_id, s.kode, s.nama, k.kode, coalesce(nullif(pg.uraian, ''), m.nama, ''),
         pg.jumlah, pg.tanggal, pg.keterangan, coalesce(re.n, 0), coalesce(re.total, 0)::bigint,
         case when pg.jumlah is null then null else pg.jumlah - coalesce(re.total, 0) end::bigint
  from kunci k
  join sub_bagian s on s.id = k.sub_bagian_id
  left join pg on pg.sub_bagian_id = k.sub_bagian_id and pg.kode = k.kode
  left join re on re.sub_bagian_id = k.sub_bagian_id and re.kode = k.kode
  left join rekening_master m on m.kode = k.kode
  where peran_saya() is not null
  order by k.kode, s.id
$$;
revoke all on function ringkasan_pagu_rekening(integer) from public, anon, authenticated, service_role;
grant execute on function ringkasan_pagu_rekening(integer) to authenticated;

-- ============ 6. Penyimpanan lembur dan A2 dengan penjaga pagu rekening ============
create or replace function public.simpan_lembur(p_data jsonb)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_id     bigint := nullif(p_data ->> 'id', '')::bigint;
  v_tgl    date   := nullif(p_data ->> 'tanggal', '')::date;
  v_sub    bigint := nullif(p_data ->> 'sub_bagian_id', '')::bigint;
  v_acara  text   := btrim(coalesce(p_data ->> 'acara', ''));
  v_jam    numeric;
  v_ids    bigint[];
  v_pid    bigint;
  v_urut   int := 0;
  v_lama   lembur_kegiatan;
  g        pegawai;
  r        pegawai_riwayat;
  v_kel    text;
  t        lembur_tarif;
  v_info   text;
  v_tahun  int;
  v_pagu   bigint;
  v_lain   bigint;
  v_ini    bigint;
  v_lama_total bigint := 0;
  v_sub_nama text;
  v_kode   text;
begin
  perform cek_peran(array['ADMIN', 'OPERATOR']::peran_pengguna[]);
  if v_tgl is null then raise exception 'Tanggal lembur wajib diisi.'; end if;
  if v_acara = '' then raise exception 'Uraian kegiatan lembur wajib diisi.'; end if;
  if v_sub is null or not exists (select 1 from sub_bagian where id = v_sub) then
    raise exception 'Subbagian wajib dipilih.';
  end if;
  select array_agg(x::bigint) into v_ids from jsonb_array_elements_text(coalesce(p_data -> 'peserta', '[]'::jsonb)) x;
  if v_ids is null or cardinality(v_ids) = 0 then raise exception 'Pilih paling sedikit satu pegawai yang lembur.'; end if;
  if (select count(distinct x) from unnest(v_ids) x) <> cardinality(v_ids) then
    raise exception 'Ada pegawai yang dipilih dua kali.';
  end if;
  v_jam := coalesce(nullif(nilai_pengaturan('LEMBUR_JAM_PER_HARI', v_tgl), '')::numeric, 3);

  if v_id is not null then
    select * into v_lama from lembur_kegiatan where id = v_id for update;
    if not found then raise exception 'Kegiatan lembur tidak ditemukan.'; end if;
    if v_lama.dikunci_pada is not null then
      raise exception 'Kegiatan lembur ini sudah dikunci (SPJ sudah dibuat). Minta Bendahara atau Admin membuka kunci periodenya.';
    end if;
    update lembur_kegiatan set
      tahun = extract(year from v_tgl)::int, sub_bagian_id = v_sub, tanggal = v_tgl, acara = v_acara,
      tempat = nullif(btrim(p_data ->> 'tempat'), ''), jam_mulai = nullif(p_data ->> 'jam_mulai', '')::time,
      jam_selesai = nullif(p_data ->> 'jam_selesai', '')::time, jam_lembur = v_jam,
      no_sp_urut = nullif(btrim(p_data ->> 'no_sp_urut'), ''), kode_surat = nullif(btrim(p_data ->> 'kode_surat'), ''),
      tgl_sp = coalesce(nullif(p_data ->> 'tgl_sp', '')::date, v_tgl), diubah_pada = now()
    where id = v_id;
    -- biaya kegiatan ini sebelum diubah (dipakai penjaga pagu; bila subbagian/tahun pindah, dihitung sebagai kegiatan baru)
    if v_lama.sub_bagian_id = v_sub and v_lama.tahun = extract(year from v_tgl)::int then
      select coalesce(sum(uang_makan), 0) into v_lama_total from lembur_peserta where lembur_id = v_id;
    end if;
    delete from lembur_peserta where lembur_id = v_id;
  else
    insert into lembur_kegiatan (tahun, sub_bagian_id, tanggal, acara, tempat, jam_mulai, jam_selesai, jam_lembur, no_sp_urut, kode_surat, tgl_sp)
    values (extract(year from v_tgl)::int, v_sub, v_tgl, v_acara, nullif(btrim(p_data ->> 'tempat'), ''),
            nullif(p_data ->> 'jam_mulai', '')::time, nullif(p_data ->> 'jam_selesai', '')::time, v_jam,
            nullif(btrim(p_data ->> 'no_sp_urut'), ''), nullif(btrim(p_data ->> 'kode_surat'), ''),
            coalesce(nullif(p_data ->> 'tgl_sp', '')::date, v_tgl))
    returning id into v_id;
  end if;

  foreach v_pid in array v_ids loop
    v_urut := v_urut + 1;
    select * into g from pegawai where id = v_pid;
    if not found then raise exception 'Pegawai id % tidak ditemukan.', v_pid; end if;
    r := riwayat_pada(v_pid, v_tgl);
    if r.id is null then
      raise exception 'Pegawai id % tidak punya data kepegawaian yang berlaku pada %.', v_pid, to_char(v_tgl, 'DD-MM-YYYY');
    end if;
    if not g.aktif then raise exception '% sudah dinonaktifkan.', r.nama_lengkap; end if;

    -- Aturan: hanya pegawai yang hari itu tidak ada SPPD
    select 'SPPD "' || k.acara || '" (' || to_char(k.tgl_berangkat, 'DD-MM-YYYY') || case when k.tgl_kembali <> k.tgl_berangkat then ' s.d. ' || to_char(k.tgl_kembali, 'DD-MM-YYYY') else '' end || ')'
      into v_info
    from peserta p join kegiatan k on k.id = p.kegiatan_id
    where p.pegawai_id = v_pid and k.jenis = 'SPPD' and v_tgl between k.tgl_berangkat and k.tgl_kembali
    limit 1;
    if v_info is not null then
      raise exception '% tidak dapat lembur pada % karena pada hari itu tercatat dalam %.', r.nama_lengkap, to_char(v_tgl, 'DD-MM-YYYY'), v_info;
    end if;
    -- Aturan: satu kali per hari
    select '"' || lk.acara || '"' into v_info
    from lembur_peserta lp join lembur_kegiatan lk on lk.id = lp.lembur_id
    where lp.pegawai_id = v_pid and lp.tanggal = v_tgl and lp.lembur_id <> v_id limit 1;
    if v_info is not null then
      raise exception '% sudah tercatat lembur pada % di kegiatan %. Uang makan lembur hanya dibayar satu kali per hari.', r.nama_lengkap, to_char(v_tgl, 'DD-MM-YYYY'), v_info;
    end if;

    v_kel := lembur_kelompok(g.jenis, r.golongan);
    if v_kel is null then
      raise exception 'Golongan % belum diisi/tidak dikenali pada data kepegawaian (contoh yang benar: III/c).', r.nama_lengkap;
    end if;
    select * into t from lembur_tarif
     where kelompok = v_kel and berlaku_dari <= v_tgl and (berlaku_sampai is null or berlaku_sampai >= v_tgl)
     order by berlaku_dari desc limit 1;
    if t.id is null then
      raise exception 'Tarif uang makan lembur untuk kelompok % belum ada pada tanggal %. Isi di Master data > Tarif lembur.', v_kel, to_char(v_tgl, 'DD-MM-YYYY');
    end if;
    insert into lembur_peserta (lembur_id, pegawai_id, tanggal, urutan, nama_cetak, nip_cetak, jabatan_cetak, sebutan_cetak,
                                jenis_cetak, kelompok, uang_makan, pph_persen, pph)
    values (v_id, v_pid, v_tgl, v_urut, r.nama_lengkap, g.nip, r.jabatan, r.sebutan_laporan,
            g.jenis, v_kel, t.uang_makan, t.pph_persen, round(t.uang_makan * t.pph_persen / 100));
  end loop;
  -- Penjaga pagu rekening lembur: penambahan biaya tidak boleh melebihi sisa pagu kode rekening lembur subbagian
  -- (pagu dari menu Pagu rekening; terpakai = uang makan lembur + A2 pada kode yang sama; hanya bila pagu sudah diinput)
  v_tahun := extract(year from v_tgl)::int;
  perform pg_advisory_xact_lock(hashtext('pagu_rekening'), v_tahun);   -- cegah dua simpanan bersamaan sama-sama lolos
  v_kode := kode_rek_belanja('LEMBUR');
  v_pagu := pagu_rekening_berlaku(v_tahun, v_sub, v_kode);
  if v_pagu is not null then
    select coalesce(sum(p.uang_makan), 0) into v_ini from lembur_peserta p where p.lembur_id = v_id;
    if v_ini > v_lama_total then   -- menyunting tanpa menambah biaya tetap diizinkan
      v_lain := terpakai_rekening(v_tahun, v_sub, v_kode, null, null, v_id);
      if v_lain + v_ini > v_pagu then
        select nama into v_sub_nama from sub_bagian where id = v_sub;
        raise exception 'Lembur ditolak: uang makan kegiatan ini (%) melebihi sisa pagu rekening % (uang makan lembur) % tahun % (pagu %, terpakai %, sisa %). Minta Bendahara memperbarui pagu di menu Pagu rekening bila ada perubahan anggaran.',
          rupiah_teks(v_ini), v_kode, v_sub_nama, v_tahun, rupiah_teks(v_pagu), rupiah_teks(v_lain), rupiah_teks(greatest(v_pagu - v_lain, 0));
      end if;
    end if;
  end if;
  return v_id;
end $function$;
revoke all on function public.simpan_lembur(p_data jsonb) from public, anon, authenticated, service_role;
grant execute on function public.simpan_lembur(p_data jsonb) to authenticated, service_role;

create or replace function simpan_a2(p_data jsonb) returns bigint
language plpgsql security definer set search_path = public as $$
declare
  v_id     bigint := nullif(p_data ->> 'id', '')::bigint;
  v_sub    bigint := nullif(p_data ->> 'sub_bagian_id', '')::bigint;
  v_tgl    date   := nullif(p_data ->> 'tanggal', '')::date;
  v_kode   text   := norm_rekening(coalesce(p_data ->> 'kode_rekening', ''));
  v_uraian text   := btrim(coalesce(p_data ->> 'uraian', ''));
  v_no     text   := btrim(coalesce(p_data ->> 'no_a2', ''));
  v_bruto  bigint := coalesce(nullif(p_data ->> 'bruto', '')::bigint, 0);
  v_tahun  int;
  v_pagu   bigint;
  v_pakai  bigint;
  v_lama   a2;
  v_sumber text;
  v_bonpeg bigint;
  v_status text;
  v_lunas  date;
  v_peran  text;
  v_subs   bigint[];
  v_penuh  boolean;
  v_setuju boolean;
  v_periksa text;
  v_oleh   uuid;
  v_pada   timestamptz;
begin
  -- siapa yang menyimpan: Admin/Bendahara (penuh) atau PPTK (terbatas subbagian sendiri dan menunggu pemeriksaan)
  v_peran := case when auth.uid() is null then 'ADMIN' else coalesce(peran_saya()::text, '') end;
  if v_peran in ('ADMIN', 'BENDAHARA') then
    if not punya_fitur('A2_INPUT') then raise exception 'Anda tidak memiliki akses untuk mengelola A2.'; end if;
    v_penuh := true;
  elsif v_peran = 'PPTK' then
    if not punya_fitur('A2_INPUT') then raise exception 'Akun Anda hanya dapat melihat A2. Minta Admin memberi akses "A2 (input)".'; end if;
    v_subs := sub_pptk_pengguna(auth.uid());
    if coalesce(array_length(v_subs, 1), 0) = 0 then
      raise exception 'Akun Anda belum tercatat sebagai PPTK pada subbagian mana pun (Master data > Pejabat). Hubungi Admin.';
    end if;
    if v_sub is not null and not (v_sub = any (v_subs)) then raise exception 'PPTK hanya dapat membuat atau mengubah A2 untuk subbagiannya sendiri.'; end if;
    v_penuh := false;
    p_data := p_data - 'sumber_bayar' - 'bon_pegawai_id' - 'status_spj' - 'tgl_lunas' - 'setujui';   -- diisi Bendahara
  else
    raise exception 'Peran Anda tidak dapat membuat atau mengubah A2.';
  end if;
  if v_tgl is null then raise exception 'Tanggal wajib diisi.'; end if;
  if v_sub is null or not exists (select 1 from sub_bagian where id = v_sub) then raise exception 'Subbagian wajib dipilih.'; end if;
  if v_kode = '' then raise exception 'Kode rekening wajib diisi.'; end if;
  if v_uraian = '' then raise exception 'Uraian pembayaran wajib diisi.'; end if;
  if v_bruto <= 0 then raise exception 'Jumlah bruto harus lebih dari nol.'; end if;
  if coalesce(nullif(p_data ->> 'pph21', '')::bigint, 0) + coalesce(nullif(p_data ->> 'pph22', '')::bigint, 0) + coalesce(nullif(p_data ->> 'pph23', '')::bigint, 0)
     + coalesce(nullif(p_data ->> 'pph4_2', '')::bigint, 0) + coalesce(nullif(p_data ->> 'ppn', '')::bigint, 0) + coalesce(nullif(p_data ->> 'sspd', '')::bigint, 0)
     + coalesce(nullif(p_data ->> 'lain_lain', '')::bigint, 0) > v_bruto then
    raise exception 'Jumlah potongan melebihi jumlah bruto. Periksa kembali nilai pajaknya.';
  end if;
  v_tahun := extract(year from v_tgl)::int;
  if v_id is not null then
    select * into v_lama from a2 where id = v_id for update;
    if not found then raise exception 'A2 tidak ditemukan.'; end if;
    if not v_penuh then
      if not (v_lama.sub_bagian_id = any (v_subs)) then raise exception 'A2 ini milik subbagian lain. PPTK hanya dapat mengubah A2 subbagiannya sendiri.'; end if;
      if v_lama.status_periksa = 'DISETUJUI' then
        raise exception 'A2 ini sudah disetujui Bendahara sehingga tidak dapat diubah oleh PPTK. Hubungi Bendahara bila perlu dikoreksi.';
      end if;
    end if;
  end if;
  -- sumber pembayaran dan status SPJ (bila tidak dikirim, nilai lama dipertahankan; A2 baru: TIDAK dan BERKAS)
  v_sumber := upper(coalesce(nullif(p_data ->> 'sumber_bayar', ''), v_lama.sumber_bayar, 'TIDAK'));
  if v_sumber not in ('KAS', 'BANK', 'BON', 'TIDAK') then raise exception 'Sumber pembayaran harus KAS, BANK, BON, atau TIDAK.'; end if;
  v_bonpeg := case when v_sumber = 'BON' then coalesce(nullif(p_data ->> 'bon_pegawai_id', '')::bigint, v_lama.bon_pegawai_id) end;
  if v_sumber = 'BON' and (v_bonpeg is null or not exists (select 1 from pegawai where id = v_bonpeg)) then
    raise exception 'Pilih pegawai pemegang bon untuk A2 yang dibayar dari bon.';
  end if;
  v_status := upper(coalesce(nullif(p_data ->> 'status_spj', ''), v_lama.status_spj, 'BERKAS'));
  if v_status not in ('BERKAS', 'LUNAS') then raise exception 'Status SPJ harus BERKAS atau LUNAS.'; end if;
  v_lunas := case when v_status = 'LUNAS' then coalesce(nullif(p_data ->> 'tgl_lunas', '')::date, v_lama.tgl_lunas, current_date) end;

  -- status pemeriksaan: buatan PPTK = MENUNGGU; buatan Admin/Bendahara = DISETUJUI; ubahan Admin/Bendahara mempertahankan status
  -- kecuali "simpan dan setujui"
  v_setuju := v_penuh and lower(coalesce(p_data ->> 'setujui', '')) in ('true', 't', '1', 'ya');
  v_periksa := case when not v_penuh then 'MENUNGGU'
                    when v_id is null or v_setuju then 'DISETUJUI'
                    else v_lama.status_periksa end;
  if v_periksa <> 'DISETUJUI' then
    if v_penuh and (v_sumber <> 'TIDAK' or v_status <> 'BERKAS') then
      raise exception 'A2 ini belum disetujui sehingga sumber pembayaran harus TIDAK dan status SPJ BERKAS. Pakai "Simpan dan setujui", atau setujui A2 lebih dulu.';
    end if;
    v_sumber := 'TIDAK'; v_bonpeg := null; v_status := 'BERKAS'; v_lunas := null;
  end if;
  if v_periksa = 'DISETUJUI' and (v_id is null or v_setuju) then v_oleh := auth.uid(); v_pada := now();
  elsif v_periksa = 'MENUNGGU' then v_oleh := null; v_pada := null;
  else v_oleh := v_lama.diperiksa_oleh; v_pada := v_lama.diperiksa_pada;
  end if;

  perform pg_advisory_xact_lock(hashtext('pagu_rekening'), v_tahun);
  if v_no = '' then v_no := nomor_a2_berikut(v_tahun); end if;
  if exists (select 1 from a2 where tahun = v_tahun and no_a2 = v_no and id is distinct from v_id) then
    raise exception 'Nomor A2 % sudah dipakai pada tahun %.', v_no, v_tahun;
  end if;
  -- penjaga pagu rekening (hanya bila pagu rekening itu sudah diinput); A2 yang menunggu ikut dihitung
  v_pagu := pagu_rekening_berlaku(v_tahun, v_sub, v_kode);
  if v_pagu is not null then
    v_pakai := terpakai_rekening(v_tahun, v_sub, v_kode, v_id);   -- A2 + perjalanan dinas + lembur pada kode yang sama
    if v_pakai + v_bruto > v_pagu then
      raise exception 'Jumlah A2 (%) melebihi sisa pagu rekening % (sisa %). Perbarui pagu rekening lebih dulu bila ada perubahan anggaran.',
        rupiah_teks(v_bruto), v_kode, rupiah_teks(greatest(v_pagu - v_pakai, 0));
    end if;
  end if;
  if v_id is null then
    insert into a2 (tahun, sub_bagian_id, no_a2, tanggal, kode_rekening, uraian, penerima, penerima_alamat, pejabat_pengadaan,
                    bruto, pph21, pph22, pph23, pph4_2, ppn, sspd, lain_lain, lain_ket, catatan,
                    sumber_bayar, bon_pegawai_id, status_spj, tgl_lunas, status_periksa, diperiksa_oleh, diperiksa_pada, dicatat_oleh)
    values (v_tahun, v_sub, v_no, v_tgl, v_kode, v_uraian, nullif(btrim(p_data ->> 'penerima'), ''), nullif(btrim(p_data ->> 'penerima_alamat'), ''),
            nullif(btrim(p_data ->> 'pejabat_pengadaan'), ''), v_bruto,
            coalesce(nullif(p_data ->> 'pph21', '')::bigint, 0), coalesce(nullif(p_data ->> 'pph22', '')::bigint, 0),
            coalesce(nullif(p_data ->> 'pph23', '')::bigint, 0), coalesce(nullif(p_data ->> 'pph4_2', '')::bigint, 0),
            coalesce(nullif(p_data ->> 'ppn', '')::bigint, 0), coalesce(nullif(p_data ->> 'sspd', '')::bigint, 0),
            coalesce(nullif(p_data ->> 'lain_lain', '')::bigint, 0), nullif(btrim(p_data ->> 'lain_ket'), ''),
            nullif(btrim(p_data ->> 'catatan'), ''), v_sumber, v_bonpeg, v_status, v_lunas, v_periksa, v_oleh, v_pada, auth.uid())
    returning id into v_id;
  else
    update a2 set tahun = v_tahun, sub_bagian_id = v_sub, no_a2 = v_no, tanggal = v_tgl, kode_rekening = v_kode, uraian = v_uraian,
      penerima = nullif(btrim(p_data ->> 'penerima'), ''), penerima_alamat = nullif(btrim(p_data ->> 'penerima_alamat'), ''),
      pejabat_pengadaan = nullif(btrim(p_data ->> 'pejabat_pengadaan'), ''), bruto = v_bruto,
      pph21 = coalesce(nullif(p_data ->> 'pph21', '')::bigint, 0), pph22 = coalesce(nullif(p_data ->> 'pph22', '')::bigint, 0),
      pph23 = coalesce(nullif(p_data ->> 'pph23', '')::bigint, 0), pph4_2 = coalesce(nullif(p_data ->> 'pph4_2', '')::bigint, 0),
      ppn = coalesce(nullif(p_data ->> 'ppn', '')::bigint, 0), sspd = coalesce(nullif(p_data ->> 'sspd', '')::bigint, 0),
      lain_lain = coalesce(nullif(p_data ->> 'lain_lain', '')::bigint, 0), lain_ket = nullif(btrim(p_data ->> 'lain_ket'), ''),
      catatan = nullif(btrim(p_data ->> 'catatan'), ''), sumber_bayar = v_sumber, bon_pegawai_id = v_bonpeg,
      status_spj = v_status, tgl_lunas = v_lunas, status_periksa = v_periksa, diperiksa_oleh = v_oleh, diperiksa_pada = v_pada,
      catatan_periksa = case when v_periksa = 'DISETUJUI' and v_setuju then null else catatan_periksa end,
      diubah_pada = now()
    where id = v_id;
  end if;
  perform sinkron_kas_a2(v_id);
  return v_id;
end $$;
revoke all on function simpan_a2(jsonb) from public, anon, authenticated;
grant execute on function simpan_a2(jsonb) to authenticated, service_role;

-- ============ 7. Memindahkan pagu lama tanpa kode ke Pagu rekening, lalu menghapusnya ============
do $$
declare v_a int := 0; v_b int := 0; v_hapus_a int := 0; v_hapus_b int := 0;
begin
  with ins as (
    insert into pagu_rekening (tahun, sub_bagian_id, kode_rekening, uraian, jumlah, tanggal, keterangan, dicatat_oleh)
    select d.tahun, d.sub_bagian_id, kode_rek_belanja(case when d.jenis = 'L' then 'SPPD_LUAR' else 'SPPD_DALAM' end),
           coalesce((select m.nama from rekening_master m where m.kode = kode_rek_belanja(case when d.jenis = 'L' then 'SPPD_LUAR' else 'SPPD_DALAM' end)), ''),
           d.jumlah, d.tanggal, d.keterangan, d.dicatat_oleh
      from pagu_dipa d
     where d.sub_bagian_id is not null
       and not exists (select 1 from pagu_rekening r where r.tahun = d.tahun and r.sub_bagian_id = d.sub_bagian_id
                         and norm_rekening(r.kode_rekening) = kode_rek_belanja(case when d.jenis = 'L' then 'SPPD_LUAR' else 'SPPD_DALAM' end))
     order by d.tahun, d.sub_bagian_id, d.jenis, d.tanggal, d.id
    returning 1)
  select count(*) into v_a from ins;
  with ins as (
    insert into pagu_rekening (tahun, sub_bagian_id, kode_rekening, uraian, jumlah, tanggal, keterangan, dicatat_oleh)
    select d.tahun, d.sub_bagian_id, kode_rek_belanja('LEMBUR'),
           coalesce((select m.nama from rekening_master m where m.kode = kode_rek_belanja('LEMBUR')), ''),
           d.jumlah, d.tanggal, d.keterangan, d.dicatat_oleh
      from pagu_lembur d
     where not exists (select 1 from pagu_rekening r where r.tahun = d.tahun and r.sub_bagian_id = d.sub_bagian_id
                         and norm_rekening(r.kode_rekening) = kode_rek_belanja('LEMBUR'))
     order by d.tahun, d.sub_bagian_id, d.tanggal, d.id
    returning 1)
  select count(*) into v_b from ins;
  select count(*) into v_hapus_a from pagu_dipa;
  select count(*) into v_hapus_b from pagu_lembur;
  delete from pagu_dipa where ctid is not null;
  delete from pagu_lembur where ctid is not null;
  raise notice 'Pagu lama dipindahkan: % catatan perjalanan dinas dan % catatan lembur ke Pagu rekening; % + % baris lama dihapus.', v_a, v_b, v_hapus_a, v_hapus_b;
end $$;

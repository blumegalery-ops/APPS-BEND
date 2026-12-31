-- =====================================================================
-- 03d_periksa_pptk_subbagian.sql
-- Menu Pemeriksaan: PPTK hanya dapat memeriksa SPJ subbagiannya sendiri.
--   * Membuat catatan revisi, menandai selesai, membuka kembali, dan menghapus catatan: untuk PPTK hanya pada SPJ
--     (SPPD, lembur, A2, bon) milik subbagian tempat ia tercatat sebagai PPTK (Master data > Pejabat, yang masih berlaku).
--   * Catatan pemeriksaan milik subbagian lain tidak lagi terbaca oleh PPTK.
--   * PPTK yang belum tercatat sebagai PPTK pada subbagian mana pun tidak dapat memeriksa apa pun.
--   * Peran lain (Admin, Bendahara, Kabag) tidak berubah. Pembuat SPJ tetap dapat menandai catatan pada SPJ miliknya "diperbaiki".
--   * Memverifikasi SPPD oleh PPTK sudah dibatasi pada subbagiannya sejak awal; tidak diubah.
-- Syarat: 01_skema.sql, 02_fungsi.sql, dan 03_keamanan.sql sudah dijalankan. Jalankan SESUDAH 03c dan SEBELUM 04_data_dasar.sql (urutan 03b, 03c, 03d).
-- Tidak mengubah data. Aman dijalankan berulang. JANGAN menjalankan ulang 01_skema.sql.
-- =====================================================================

do $$
begin
  if to_regclass('public.catatan_periksa') is null or to_regprocedure('public.buat_catatan_periksa(integer,text,bigint,integer,text)') is null then
    raise exception 'Jalankan 01_skema.sql, 02_fungsi.sql, dan 03_keamanan.sql terlebih dahulu, baru berkas ini.';
  end if;
  if to_regprocedure('public.sub_pptk_pengguna(uuid)') is null then
    raise exception 'Jalankan 01_skema.sql, 02_fungsi.sql, dan 03_keamanan.sql terlebih dahulu, baru berkas ini.';
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 1. Fungsi bantu
-- ---------------------------------------------------------------------
-- Subbagian dari SPJ yang dicatat: SPPD = kegiatan, A2 = A2, LEMBUR = id subbagian itu sendiri, BON = subbagian pegawai.
create or replace function sub_catatan_periksa(p_jenis text, p_ref bigint) returns bigint
language plpgsql stable security definer set search_path = public as $$
declare v bigint;
begin
  if p_jenis = 'SPPD' then select sub_bagian_id into v from kegiatan where id = p_ref;
  elsif p_jenis = 'A2' then select sub_bagian_id into v from a2 where id = p_ref;
  elsif p_jenis = 'LEMBUR' then v := p_ref;
  elsif p_jenis = 'BON' then select sub_bagian_id into v from pegawai where id = p_ref;
  end if;
  return v;
end $$;

-- Apakah pengguna yang login boleh memeriksa SPJ pada subbagian ini? Selain PPTK: selalu boleh.
create or replace function sub_periksa_boleh(p_sub bigint) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare v_peran text;
begin
  if auth.uid() is null then return true; end if;
  select peran::text into v_peran from pengguna where id = auth.uid() and aktif;
  if v_peran is distinct from 'PPTK' then return true; end if;
  return p_sub is not null and p_sub = any (sub_pptk_pengguna(auth.uid()));
end $$;

-- ---------------------------------------------------------------------
-- 2. Catatan hanya terbaca pada subbagian yang boleh diperiksa (pembuat SPJ tetap melihat catatan SPJ miliknya)
-- ---------------------------------------------------------------------
drop policy if exists baca on catatan_periksa;
create policy baca on catatan_periksa for select to authenticated
  using ((punya_fitur('PERIKSA') and sub_periksa_boleh(sub_catatan_periksa(jenis, ref_id))) or pemilik = auth.uid());

-- ---------------------------------------------------------------------
-- 3. Membuat, mengubah status, dan menghapus catatan (menggantikan versi 26)
-- ---------------------------------------------------------------------
create or replace function buat_catatan_periksa(p_tahun int, p_jenis text, p_ref bigint, p_bulan int, p_catatan text)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_cat text := btrim(coalesce(p_catatan, '')); v_bulan int := coalesce(p_bulan, 0); v_pem uuid; v_ada boolean := false; v_id bigint;
begin
  perform fitur_wajib('PERIKSA');
  if p_jenis is null or p_jenis not in ('SPPD', 'LEMBUR', 'A2', 'BON') then raise exception 'Jenis SPJ tidak dikenal.'; end if;
  if v_cat = '' then raise exception 'Isi catatan wajib diisi.'; end if;
  if length(v_cat) > 1000 then raise exception 'Catatan terlalu panjang (maksimal 1000 karakter).'; end if;
  if p_tahun is null or p_tahun < 2000 or p_tahun > 2100 then raise exception 'Tahun tidak valid.'; end if;
  if p_ref is null then raise exception 'SPJ yang dicatat belum dipilih.'; end if;

  if p_jenis = 'SPPD' then
    v_bulan := 0;
    select true, dibuat_oleh into v_ada, v_pem from kegiatan where id = p_ref;
  elsif p_jenis = 'A2' then
    v_bulan := 0;
    select true, dicatat_oleh into v_ada, v_pem from a2 where id = p_ref;
  elsif p_jenis = 'BON' then
    v_bulan := 0;
    select true into v_ada from pegawai where id = p_ref;
    select dicatat_oleh into v_pem from bon_buku where pegawai_id = p_ref and tahun = p_tahun order by id desc limit 1;
  else  -- LEMBUR: per subbagian dan bulan; pemilik = pencatat kegiatan lembur terakhir pada bulan itu
    if v_bulan < 1 or v_bulan > 12 then raise exception 'Bulan SPJ lembur wajib dipilih.'; end if;
    if to_regclass('public.lembur_kegiatan') is null then raise exception 'Fitur lembur belum terpasang di database ini.'; end if;
    execute 'select true, dibuat_oleh from lembur_kegiatan where sub_bagian_id = $1 and tahun = $2 and extract(month from tanggal)::int = $3 order by id desc limit 1'
      into v_ada, v_pem using p_ref, p_tahun, v_bulan;
  end if;
  if not coalesce(v_ada, false) then raise exception 'SPJ yang dimaksud tidak ditemukan.'; end if;
  if not sub_periksa_boleh(sub_catatan_periksa(p_jenis, p_ref)) then
    raise exception 'PPTK hanya dapat memeriksa SPJ subbagiannya sendiri.';
  end if;

  insert into catatan_periksa (tahun, jenis, ref_id, bulan, catatan, pemilik, dibuat_oleh)
  values (p_tahun, p_jenis, p_ref, v_bulan, v_cat, v_pem, auth.uid()) returning id into v_id;
  return v_id;
end $$;

-- Mengubah status catatan.
--   DIPERBAIKI: pemilik SPJ atau pemeriksa (dari TERBUKA). Isi balasan opsional.
--   SELESAI   : pemeriksa (dari TERBUKA atau DIPERBAIKI).
--   TERBUKA   : pemeriksa membuka kembali (dari DIPERBAIKI atau SELESAI); alasan wajib dan ditambahkan ke catatan.
-- "Pemeriksa" = pemegang fitur Pemeriksaan; untuk PPTK hanya pada subbagiannya sendiri.
create or replace function ubah_status_catatan(p_id bigint, p_status text, p_teks text default null)
returns void language plpgsql security definer set search_path = public as $$
declare c catatan_periksa%rowtype; v_pemeriksa boolean; v_fitur boolean; v_teks text := nullif(btrim(coalesce(p_teks, '')), ''); v_stempel text;
begin
  if p_status is null or p_status not in ('TERBUKA', 'DIPERBAIKI', 'SELESAI') then raise exception 'Status tidak dikenal.'; end if;
  if v_teks is not null and length(v_teks) > 1000 then raise exception 'Teks terlalu panjang (maksimal 1000 karakter).'; end if;
  select * into c from catatan_periksa where id = p_id for update;
  if not found then raise exception 'Catatan tidak ditemukan.'; end if;
  v_fitur := punya_fitur('PERIKSA');
  v_pemeriksa := v_fitur and sub_periksa_boleh(sub_catatan_periksa(c.jenis, c.ref_id));
  v_stempel := to_char(now() at time zone 'Asia/Jakarta', 'DD/MM/YYYY');

  if p_status = 'DIPERBAIKI' then
    if not (v_pemeriksa or c.pemilik = auth.uid()) then raise exception 'Anda tidak berhak mengubah catatan ini.'; end if;
    if c.status <> 'TERBUKA' then raise exception 'Catatan ini tidak sedang terbuka.'; end if;
    update catatan_periksa set status = 'DIPERBAIKI', diperbaiki_oleh = auth.uid(), diperbaiki_pada = now(),
      balasan = case when v_teks is null then balasan else coalesce(balasan || E'\n', '') || '[' || v_stempel || '] ' || v_teks end
    where id = p_id;
  elsif p_status = 'SELESAI' then
    if v_fitur and not v_pemeriksa then raise exception 'PPTK hanya dapat memeriksa SPJ subbagiannya sendiri.'; end if;
    if not v_pemeriksa then raise exception 'Anda tidak memiliki akses untuk tindakan ini.'; end if;
    if c.status = 'SELESAI' then raise exception 'Catatan ini sudah selesai.'; end if;
    update catatan_periksa set status = 'SELESAI', selesai_oleh = auth.uid(), selesai_pada = now() where id = p_id;
  else
    if v_fitur and not v_pemeriksa then raise exception 'PPTK hanya dapat memeriksa SPJ subbagiannya sendiri.'; end if;
    if not v_pemeriksa then raise exception 'Anda tidak memiliki akses untuk tindakan ini.'; end if;
    if c.status = 'TERBUKA' then raise exception 'Catatan ini sudah terbuka.'; end if;
    if v_teks is null then raise exception 'Tulis alasan membuka kembali catatan.'; end if;
    update catatan_periksa set status = 'TERBUKA', selesai_oleh = null, selesai_pada = null,
      catatan = catatan || E'\n[' || v_stempel || ' · dibuka kembali] ' || v_teks
    where id = p_id;
  end if;
end $$;

-- Menghapus catatan: Admin, atau pembuat catatan selama masih terbuka (PPTK: hanya pada subbagiannya sendiri).
create or replace function hapus_catatan_periksa(p_id bigint)
returns void language plpgsql security definer set search_path = public as $$
declare c catatan_periksa%rowtype;
begin
  perform fitur_wajib('PERIKSA');
  select * into c from catatan_periksa where id = p_id;
  if not found then raise exception 'Catatan tidak ditemukan.'; end if;
  if not (auth.uid() is null or peran_saya() = 'ADMIN'
          or (c.dibuat_oleh = auth.uid() and c.status = 'TERBUKA' and sub_periksa_boleh(sub_catatan_periksa(c.jenis, c.ref_id)))) then
    raise exception 'Hanya Admin, atau pembuat catatan yang masih terbuka pada subbagian yang boleh diperiksanya, yang dapat menghapusnya.';
  end if;
  delete from catatan_periksa where id = p_id;
end $$;

-- ---------------------------------------------------------------------
-- 4. Hak akses
-- ---------------------------------------------------------------------
revoke all on function sub_catatan_periksa(text, bigint), sub_periksa_boleh(bigint) from public, anon;
grant execute on function sub_catatan_periksa(text, bigint), sub_periksa_boleh(bigint) to authenticated;
revoke all on function buat_catatan_periksa(int, text, bigint, int, text), ubah_status_catatan(bigint, text, text), hapus_catatan_periksa(bigint) from public, anon;
grant execute on function buat_catatan_periksa(int, text, bigint, int, text), ubah_status_catatan(bigint, text, text), hapus_catatan_periksa(bigint) to authenticated;

notify pgrst, 'reload schema';
select 'OK: Pemeriksaan PPTK dibatasi pada subbagiannya sendiri' as hasil;

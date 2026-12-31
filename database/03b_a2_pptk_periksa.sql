-- =====================================================================
-- 03b_a2_pptk_periksa.sql
-- A2 oleh PPTK dengan pemeriksaan Bendahara.
--   1. Fitur baru "A2_INPUT" (A2 (input)). Bawaan hanya Admin dan Bendahara. Admin dapat memberikannya kepada PPTK tertentu
--      di Master data > Pengguna > Akses fitur. PPTK tanpa fitur ini hanya dapat MELIHAT A2 (seperti sekarang).
--   2. PPTK yang diberi A2_INPUT dapat membuat, mengubah, dan menghapus A2 HANYA untuk subbagian tempat ia tercatat sebagai PPTK
--      (Master data > Pejabat, sama dengan lingkup anggaran). Sumber pembayaran dan status SPJ tidak dapat diisi PPTK.
--   3. Setiap A2 buatan PPTK berstatus MENUNGGU sampai diperiksa Bendahara (atau Admin):
--        DISETUJUI    -> A2 berlaku penuh (dapat diberi sumber pembayaran, ditandai SPJ lunas, dan masuk cashflow).
--        DIKEMBALIKAN -> PPTK diminta memperbaiki (ada catatan); setelah PPTK menyimpan lagi, berstatus MENUNGGU.
--      A2 yang belum disetujui TIDAK masuk cashflow dan tidak dihitung sebagai "SPJ siap GU", tetapi tetap dihitung pada realisasi
--      dan pagu per kode rekening agar pagu tidak terlampaui. PPTK tidak dapat mengubah atau menghapus A2 yang sudah disetujui.
--   4. A2 yang sudah ada (dan A2 buatan Admin/Bendahara) otomatis berstatus DISETUJUI sehingga tidak ada angka yang berubah.
-- Syarat: 01_skema.sql, 02_fungsi.sql, dan 03_keamanan.sql sudah dijalankan. Jalankan SESUDAH 03_keamanan.sql dan SEBELUM 04_data_dasar.sql.
-- Aman dijalankan berulang. JANGAN menjalankan ulang 01_skema.sql.
-- =====================================================================

do $$
begin
  if to_regclass('public.a2') is null or to_regprocedure('public.sub_pptk_pengguna(uuid)') is null
     or to_regprocedure('public.tandai_spj(bigint[],text,date)') is null or to_regprocedure('public.ringkasan_kas(integer)') is null
     or to_regprocedure('public.katalog_fitur()') is null then
    raise exception 'Jalankan 01_skema.sql, 02_fungsi.sql, dan 03_keamanan.sql terlebih dahulu, baru berkas ini.';
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 1. Kolom status pemeriksaan pada A2
-- ---------------------------------------------------------------------
alter table a2 add column if not exists status_periksa  text not null default 'DISETUJUI';
alter table a2 add column if not exists diperiksa_oleh  uuid references pengguna(id) on delete set null;
alter table a2 add column if not exists diperiksa_pada  timestamptz;
alter table a2 add column if not exists catatan_periksa text;
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'a2_status_periksa_sah' and conrelid = 'a2'::regclass) then
    alter table a2 add constraint a2_status_periksa_sah check (status_periksa in ('MENUNGGU', 'DISETUJUI', 'DIKEMBALIKAN'));
  end if;
  -- A2 yang belum disetujui tidak boleh punya efek kas: sumber pembayaran TIDAK dan SPJ BERKAS
  if not exists (select 1 from pg_constraint where conname = 'a2_periksa_wajar' and conrelid = 'a2'::regclass) then
    alter table a2 add constraint a2_periksa_wajar check (status_periksa = 'DISETUJUI' or (sumber_bayar = 'TIDAK' and status_spj = 'BERKAS'));
  end if;
end $$;
create index if not exists a2_belum_disetujui on a2 (tahun, status_periksa) where status_periksa <> 'DISETUJUI';

-- ---------------------------------------------------------------------
-- 2. Katalog fitur: tambah A2_INPUT (bawaan "input" = Admin dan Bendahara, lewat fitur_bawaan)
-- ---------------------------------------------------------------------
create or replace function katalog_fitur() returns table (fitur text, nama text, keterangan text)
language sql immutable set search_path = public as $$
  select * from (values
    ('SPJ_LEMBUR',    'SPJ lembur',                 'Halaman SPJ lembur: rekap, kuitansi, dan dokumen SPJ lembur'),
    ('A2',            'A2 (Kuitansi)',              'Daftar, pembuatan, dan cetak A2 (Tanda Bukti Pengeluaran)'),
    ('A2_INPUT',      'A2 (input)',                 'Membuat, mengubah, dan menghapus A2. Untuk PPTK hanya pada subbagiannya sendiri dan menunggu pemeriksaan Bendahara'),
    ('REKAP',         'Rekap',                      'Rekap SPPD dan lembur'),
    ('ANGGARAN',      'Anggaran dan Pagu rekening', 'Pagu DIPA, pagu per kode rekening, dan realisasi anggaran'),
    ('BON',           'Buku Bon dan Cashflow',      'Bon pegawai, saldo kas, saldo bank, dan SPJ siap GU'),
    ('PERIKSA',       'Pemeriksaan',                'Pemeriksaan kelengkapan dan kewajaran data'),
    ('APEL',          'Kehadiran apel (lihat)',     'Melihat presensi dan rekap kehadiran apel'),
    ('APEL_INPUT',    'Kehadiran apel (input)',     'Mencatat dan mengubah presensi apel'),
    ('KINERJA',       'Indikator kinerja (lihat)',  'Melihat indikator kinerja, target, dan capaian'),
    ('KINERJA_INPUT', 'Indikator kinerja (input)',  'Mengelola indikator dan mengisi capaian bulanan'),
    ('DOKUMEN',       'Dokumen (lihat)',            'Melihat daftar dokumen'),
    ('DOKUMEN_INPUT', 'Dokumen (input)',            'Menambah, mengubah, dan menghapus dokumen')
  ) v (fitur, nama, keterangan)
$$;

-- A2 dapat dibaca oleh pemegang fitur A2, A2_INPUT, atau Anggaran (dan tetap dibatasi lingkup anggaran PPTK)
drop policy if exists baca on a2;
create policy baca on a2 for select to authenticated
  using ((punya_fitur('A2') or punya_fitur('A2_INPUT') or punya_fitur('ANGGARAN')) and sub_anggaran_boleh(sub_bagian_id));

-- ---------------------------------------------------------------------
-- 3. Mutasi kas otomatis: hanya A2 yang DISETUJUI, dibayar dari kas/bank, dan SPJ-nya lunas
-- ---------------------------------------------------------------------
create or replace function sinkron_kas_a2(p_id bigint) returns void
language plpgsql security definer set search_path = public as $$
declare a record; v_tgl date;
begin
  delete from kas_buku where a2_id = p_id;
  select * into a from a2 where id = p_id;
  if not found then return; end if;
  if a.status_periksa = 'DISETUJUI' and a.sumber_bayar in ('KAS', 'BANK') and a.status_spj = 'LUNAS' then
    v_tgl := coalesce(a.tgl_lunas, a.tanggal);
    insert into kas_buku (tahun, tanggal, akun, arah, jenis, jumlah, keterangan, a2_id, dicatat_oleh)
    values (extract(year from v_tgl)::int, v_tgl, a.sumber_bayar, 'KELUAR', 'BELANJA', a.bruto,
            'A2 ' || a.no_a2 || ' – ' || a.uraian || ' (SPJ lunas)', a.id, auth.uid());
  end if;
end $$;
revoke all on function sinkron_kas_a2(bigint) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 4. simpan_a2 (menggantikan versi sebelumnya): peran, lingkup PPTK, dan status pemeriksaan
--    Parameter tambahan p_data.setujui = true (Admin/Bendahara): simpan sekaligus menyetujui.
-- ---------------------------------------------------------------------
create or replace function simpan_a2(p_data jsonb) returns bigint
language plpgsql security definer set search_path = public as $$
declare
  v_id     bigint := nullif(p_data ->> 'id', '')::bigint;
  v_sub    bigint := nullif(p_data ->> 'sub_bagian_id', '')::bigint;
  v_tgl    date   := nullif(p_data ->> 'tanggal', '')::date;
  v_kode   text   := btrim(coalesce(p_data ->> 'kode_rekening', ''));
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
    select coalesce(sum(bruto), 0) into v_pakai from a2
     where tahun = v_tahun and sub_bagian_id = v_sub and kode_rekening = v_kode and id is distinct from v_id;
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

-- ---------------------------------------------------------------------
-- 5. hapus_a2: Admin/Bendahara (dengan akses A2 input); PPTK hanya A2 subbagiannya yang belum disetujui
-- ---------------------------------------------------------------------
create or replace function hapus_a2(p_id bigint) returns void
language plpgsql security definer set search_path = public as $$
declare v a2; v_peran text; v_subs bigint[];
begin
  v_peran := case when auth.uid() is null then 'ADMIN' else coalesce(peran_saya()::text, '') end;
  select * into v from a2 where id = p_id for update;
  if not found then raise exception 'A2 tidak ditemukan.'; end if;
  if v_peran in ('ADMIN', 'BENDAHARA') then
    if not punya_fitur('A2_INPUT') then raise exception 'Anda tidak memiliki akses untuk mengelola A2.'; end if;
  elsif v_peran = 'PPTK' then
    if not punya_fitur('A2_INPUT') then raise exception 'Akun Anda hanya dapat melihat A2. Minta Admin memberi akses "A2 (input)".'; end if;
    v_subs := sub_pptk_pengguna(auth.uid());
    if not (v.sub_bagian_id = any (v_subs)) then raise exception 'A2 ini milik subbagian lain. PPTK hanya dapat menghapus A2 subbagiannya sendiri.'; end if;
    if v.status_periksa = 'DISETUJUI' then raise exception 'A2 ini sudah disetujui Bendahara sehingga tidak dapat dihapus oleh PPTK.'; end if;
  else
    raise exception 'Peran Anda tidak dapat menghapus A2.';
  end if;
  delete from a2 where id = p_id;
end $$;

-- ---------------------------------------------------------------------
-- 6. periksa_a2: Bendahara/Admin menyetujui atau mengembalikan A2 (catatan wajib saat mengembalikan)
-- ---------------------------------------------------------------------
create or replace function periksa_a2(p_id bigint, p_hasil text, p_catatan text default null) returns void
language plpgsql security definer set search_path = public as $$
declare v a2; h text := upper(coalesce(p_hasil, '')); c text := nullif(btrim(coalesce(p_catatan, '')), '');
begin
  perform cek_peran(array['ADMIN', 'BENDAHARA']::peran_pengguna[]);
  if h not in ('DISETUJUI', 'DIKEMBALIKAN') then raise exception 'Hasil pemeriksaan harus DISETUJUI atau DIKEMBALIKAN.'; end if;
  select * into v from a2 where id = p_id for update;
  if not found then raise exception 'A2 tidak ditemukan.'; end if;
  if h = 'DIKEMBALIKAN' then
    if c is null then raise exception 'Tulis catatan agar PPTK tahu apa yang perlu diperbaiki.'; end if;
    if v.status_spj = 'LUNAS' then
      raise exception 'SPJ A2 ini sudah lunas. Ubah status SPJ menjadi berkas lebih dulu bila A2 perlu dikembalikan.';
    end if;
    update a2 set status_periksa = 'DIKEMBALIKAN', sumber_bayar = 'TIDAK', bon_pegawai_id = null, status_spj = 'BERKAS', tgl_lunas = null,
      diperiksa_oleh = auth.uid(), diperiksa_pada = now(), catatan_periksa = c, diubah_pada = now() where id = p_id;
  else
    update a2 set status_periksa = 'DISETUJUI', diperiksa_oleh = auth.uid(), diperiksa_pada = now(), catatan_periksa = c, diubah_pada = now() where id = p_id;
  end if;
  perform sinkron_kas_a2(p_id);
end $$;

-- ---------------------------------------------------------------------
-- 7. Menandai SPJ lunas hanya untuk A2 yang sudah disetujui
-- ---------------------------------------------------------------------
create or replace function tandai_spj(p_ids bigint[], p_status text, p_tanggal date default null) returns int
language plpgsql security definer set search_path = public as $$
declare v_status text := upper(coalesce(p_status, '')); v_n int;
begin
  perform cek_peran(array['ADMIN', 'BENDAHARA']::peran_pengguna[]);
  if v_status not in ('BERKAS', 'LUNAS') then raise exception 'Status SPJ harus BERKAS atau LUNAS.'; end if;
  if p_ids is null or array_length(p_ids, 1) is null then raise exception 'Pilih minimal satu A2.'; end if;
  if v_status = 'LUNAS' and exists (select 1 from a2 where id = any (p_ids) and status_periksa <> 'DISETUJUI') then
    raise exception 'Ada A2 yang belum disetujui Bendahara. Periksa dan setujui A2 itu lebih dulu sebelum menandai SPJ lunas.';
  end if;
  update a2 set status_spj = v_status, tgl_lunas = case when v_status = 'LUNAS' then coalesce(p_tanggal, current_date) end, diubah_pada = now()
   where id = any (p_ids);
  get diagnostics v_n = row_count;
  perform sinkron_kas_a2(x) from unnest(p_ids) x;
  return v_n;
end $$;

-- ---------------------------------------------------------------------
-- 8. Ringkasan kas: "SPJ siap GU" dan "SPJ lunas" hanya dari A2 yang sudah disetujui
-- ---------------------------------------------------------------------
create or replace function ringkasan_kas(p_tahun int)
returns table (saldo_kas_awal bigint, saldo_bank_awal bigint, saldo_kas bigint, saldo_bank bigint, masuk_up bigint, masuk_gu bigint, masuk_tu bigint,
               masuk_lain bigint, keluar_belanja bigint, keluar_bon bigint, keluar_lain bigint, bon_beredar bigint, spj_berkas bigint, spj_lunas bigint)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  if not punya_fitur('BON') then return; end if;
  return query
  select
    coalesce(sum(case k.arah when 'MASUK' then k.jumlah else -k.jumlah end) filter (where k.akun = 'KAS' and k.tahun < p_tahun), 0)::bigint,
    coalesce(sum(case k.arah when 'MASUK' then k.jumlah else -k.jumlah end) filter (where k.akun = 'BANK' and k.tahun < p_tahun), 0)::bigint,
    coalesce(sum(case k.arah when 'MASUK' then k.jumlah else -k.jumlah end) filter (where k.akun = 'KAS'), 0)::bigint,
    coalesce(sum(case k.arah when 'MASUK' then k.jumlah else -k.jumlah end) filter (where k.akun = 'BANK'), 0)::bigint,
    coalesce(sum(k.jumlah) filter (where k.jenis = 'UP' and k.tahun = p_tahun), 0)::bigint,
    coalesce(sum(k.jumlah) filter (where k.jenis = 'GU' and k.tahun = p_tahun), 0)::bigint,
    coalesce(sum(k.jumlah) filter (where k.jenis = 'TU' and k.tahun = p_tahun), 0)::bigint,
    coalesce(sum(k.jumlah) filter (where k.tahun = p_tahun and k.arah = 'MASUK' and k.jenis in ('LAIN', 'BON_KEMBALI', 'SALDO_AWAL')), 0)::bigint,
    coalesce(sum(k.jumlah) filter (where k.tahun = p_tahun and k.jenis in ('BELANJA', 'PAJAK')), 0)::bigint,
    coalesce(sum(k.jumlah) filter (where k.tahun = p_tahun and k.jenis = 'BON'), 0)::bigint,
    coalesce(sum(k.jumlah) filter (where k.tahun = p_tahun and k.jenis = 'LAIN' and k.arah = 'KELUAR'), 0)::bigint,
    (coalesce((select sum(case b.jenis when 'BON' then b.jumlah else -b.jumlah end) from bon_buku b where b.tahun <= p_tahun), 0)
     - coalesce((select sum(a.bruto) from a2 a where a.sumber_bayar = 'BON' and a.status_periksa = 'DISETUJUI' and a.tahun <= p_tahun), 0))::bigint,
    coalesce((select sum(a.bruto) from a2 a where a.status_spj = 'BERKAS' and a.status_periksa = 'DISETUJUI' and a.tahun <= p_tahun), 0)::bigint,
    coalesce((select sum(a.bruto) from a2 a where a.status_spj = 'LUNAS' and a.status_periksa = 'DISETUJUI' and a.tahun = p_tahun), 0)::bigint
  from kas_buku k where k.tahun <= p_tahun;
end $$;

-- ---------------------------------------------------------------------
-- 9. Hak akses fungsi
-- ---------------------------------------------------------------------
revoke all on function simpan_a2(jsonb), hapus_a2(bigint), periksa_a2(bigint, text, text), tandai_spj(bigint[], text, date),
  ringkasan_kas(int), katalog_fitur() from public, anon;
grant execute on function simpan_a2(jsonb), hapus_a2(bigint), periksa_a2(bigint, text, text), tandai_spj(bigint[], text, date),
  ringkasan_kas(int), katalog_fitur() to authenticated;

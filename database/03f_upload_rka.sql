-- ============================================================================
-- 03f_upload_rka.sql - Upload RKA per subbagian (Cetak RKA Rincian Belanja dari SIPD-RI)
--   * Tabel rka_dokumen: catatan tiap unggahan RKA (berkas, hasil bacaan lengkap sampai rincian, ringkasan dampaknya).
--   * Fungsi impor_rka(jsonb): satu transaksi yang menyimpan jenjang organisasi (Urusan sampai Sub Kegiatan), kode rekening
--     beserta namanya (master), dan pagu tiap kode rekening untuk satu subbagian dan tahun.
--     Gagal sebagian = tidak ada yang tersimpan.
-- Bagaimana RKA diterapkan pada pagu:
--   - Kode rekening baru                  -> dicatat sebagai pagu baru (bila jumlahnya lebih dari nol).
--   - Jumlah berbeda dari pagu berlaku    -> dicatat sebagai baris pagu baru (riwayat lama tetap ada), lewat simpan_pagu_rekening
--                                            sehingga penjaga "pagu tidak boleh di bawah yang sudah terpakai" tetap berlaku.
--   - Jumlah sama                         -> tidak ada perubahan.
--   - Rekening yang tidak ada di berkas   -> hanya dilaporkan; dinolkan hanya bila diminta (p_data.nolkan_hilang = true).
--   - Jenjang organisasi subbagian tahun itu diperbarui sesuai berkas.
--   - Berkas yang sama persis (sidik SHA-256) hanya ditolak bila tidak ada lagi yang perlu diterapkan; bila pagu atau jenjang tercatat sudah berbeda
--     dari isinya (mis. sesudah Reset pagu), berkas itu diterapkan lagi dan catatan unggahannya diperbarui.
-- Syarat : 01 sampai 03e sudah dijalankan. Jalankan sesudah 03e dan sebelum 04_data_dasar.sql (pada database yang sudah berjalan: kapan saja). Aman dijalankan berulang.
--          JANGAN menjalankan ulang 01_skema.sql. Berkas ini umum (tidak memuat data instansi tertentu).
-- Hak    : hanya ADMIN dan BENDAHARA yang dapat mengunggah; semua pengguna yang masuk dapat melihat riwayatnya.
-- ============================================================================
do $$
begin
  if to_regclass('public.klasifikasi_subbagian') is null or to_regclass('public.rekening_master') is null
     or to_regprocedure('public.simpan_pagu_rekening(integer,bigint,text,text,bigint,date,text)') is null
     or to_regprocedure('public.pagu_rekening_berlaku(integer,bigint,text,bigint)') is null then
    raise exception 'Jalankan 03c_klasifikasi_pagu_satu_sumber.sql terlebih dahulu, baru berkas ini.';
  end if;
end $$;

create table if not exists rka_dokumen (
  id              bigint generated always as identity primary key,
  tahun           int    not null check (tahun between 2000 and 2100),
  sub_bagian_id   bigint not null references sub_bagian(id) on delete cascade,
  nama_berkas     text   not null check (length(btrim(nama_berkas)) > 0),
  sha256          text   not null check (sha256 ~ '^[0-9a-f]{64}$'),
  subkeg_kode     text   not null default '',
  subkeg_nama     text   not null default '',
  total           bigint not null check (total >= 0),
  jumlah_rekening int    not null check (jumlah_rekening >= 0),
  dicetak_pada    text   not null default '',          -- teks catatan kaki SIPD, mis. "19 November 2026 07:59"
  tahap           text   not null default '',          -- mis. "Penyampaian Rancangan APBD Tahun Anggaran 2027 ke DPRD"
  tanggal         date   not null,                     -- tanggal berlaku pagu yang dicatat dari berkas ini
  keterangan      text   not null check (length(btrim(keterangan)) > 0),
  hasil           jsonb  not null default '{}',        -- ringkasan dampak: pagu baru, diubah, sama, dst.
  data            jsonb  not null,                     -- hasil bacaan lengkap (identitas, rekening, blok, komponen, baris rincian)
  diunggah_oleh   uuid references pengguna(id) on delete set null,
  diunggah_pada   timestamptz not null default now()
);
create index if not exists rka_dokumen_cari on rka_dokumen (tahun, sub_bagian_id, diunggah_pada desc);
create unique index if not exists rka_dokumen_berkas_unik on rka_dokumen (tahun, sub_bagian_id, sha256);

alter table rka_dokumen enable row level security;
drop policy if exists "baca" on rka_dokumen;
create policy "baca" on rka_dokumen as permissive for select to authenticated using (peran_saya() is not null);
revoke all on table rka_dokumen from anon, authenticated;
grant select on table rka_dokumen to authenticated;     -- menulis hanya lewat impor_rka (SECURITY DEFINER)

create or replace function impor_rka(p_data jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_tahun   int    := nullif(p_data ->> 'tahun', '')::int;
  v_sub     bigint := nullif(p_data ->> 'sub_bagian_id', '')::bigint;
  v_tgl     date   := coalesce(nullif(p_data ->> 'tanggal', '')::date, current_date);
  v_ket     text   := btrim(coalesce(p_data ->> 'keterangan', ''));
  v_berkas  text   := btrim(coalesce(p_data ->> 'nama_berkas', ''));
  v_sha     text   := lower(coalesce(p_data ->> 'sha256', ''));
  v_nolkan  boolean := coalesce((p_data ->> 'nolkan_hilang')::boolean, false);
  v_kl      jsonb  := case when jsonb_typeof(p_data -> 'klasifikasi') = 'object' then p_data -> 'klasifikasi' else '{}'::jsonb end;
  v_tot     bigint := nullif(p_data ->> 'total', '')::bigint;
  r         record;
  v_lama    bigint;
  v_baru int := 0; v_ubah int := 0; v_sama int := 0; v_nol int := 0; v_dinolkan int := 0; v_master int := 0;
  v_err     text[] := array[]::text[];
  v_hilang  jsonb := '[]'::jsonb;
  v_kls     text;
  v_old     klasifikasi_subbagian;
  v_dok     bigint;
  v_dup     bigint;
  v_ada     timestamptz;
  v_maks    date;
begin
  perform cek_peran(array['ADMIN', 'BENDAHARA']::peran_pengguna[]);

  -- ---- pemeriksaan masukan ----
  if v_tahun is null or v_tahun not between 2000 and 2100 then raise exception 'Tahun anggaran tidak valid.'; end if;
  if v_sub is null or not exists (select 1 from sub_bagian where id = v_sub) then raise exception 'Subbagian wajib dipilih.'; end if;
  if v_berkas = '' then raise exception 'Nama berkas tidak terbaca.'; end if;
  if v_sha !~ '^[0-9a-f]{64}$' then raise exception 'Sidik berkas (SHA-256) tidak valid.'; end if;
  if v_ket = '' then raise exception 'Keterangan pagu wajib diisi (mis. DPA awal, Perubahan APBD).'; end if;
  if jsonb_typeof(p_data -> 'pagu') <> 'array' or jsonb_array_length(p_data -> 'pagu') = 0 then raise exception 'Berkas tidak memuat satu pun kode rekening berjumlah.'; end if;
  if jsonb_array_length(p_data -> 'pagu') > 3000 then raise exception 'Jumlah kode rekening terlalu banyak untuk satu berkas.'; end if;
  if jsonb_typeof(p_data -> 'data') is distinct from 'object' then raise exception 'Hasil bacaan berkas tidak lengkap.'; end if;
  if v_tot is null or v_tot < 0 then raise exception 'Total RKA tidak valid.'; end if;

  create temp table if not exists _rka_pagu (kode text primary key, nama text, jumlah bigint not null) on commit drop;
  delete from _rka_pagu where kode is not null;   -- WHERE wajib: Supabase (pg-safeupdate) menolak DELETE tanpa WHERE lewat API
  for r in select * from jsonb_to_recordset(p_data -> 'pagu') as x(kode text, nama text, jumlah numeric) loop
    if r.kode is null or r.kode !~ '^5(\.[0-9]+){5,}$' then raise exception 'Kode rekening "%" tidak dikenali. Tulis seperti 5.1.02.01.001.00024.', coalesce(r.kode, ''); end if;
    if r.jumlah is null or r.jumlah < 0 or r.jumlah <> trunc(r.jumlah) then raise exception 'Jumlah untuk rekening % harus bilangan bulat rupiah dan tidak negatif.', r.kode; end if;
    if exists (select 1 from _rka_pagu where kode = r.kode) then raise exception 'Kode rekening % muncul lebih dari sekali dalam berkas.', r.kode; end if;
    insert into _rka_pagu values (r.kode, btrim(coalesce(r.nama, '')), r.jumlah::bigint);
  end loop;
  if (select coalesce(sum(jumlah), 0) from _rka_pagu) <> v_tot then
    raise exception 'Total RKA (%) tidak sama dengan jumlah seluruh kode rekening (%). Berkas tidak disimpan.', rupiah_teks(v_tot), rupiah_teks((select coalesce(sum(jumlah), 0) from _rka_pagu)::bigint);
  end if;

  perform pg_advisory_xact_lock(hashtext('pagu_rekening'), v_tahun);
  -- Berkas yang sama persis boleh diterapkan lagi bila pagu atau jenjang yang tercatat sudah berbeda dari isinya (mis. sesudah reset);
  -- yang ditolak hanya unggahan ulang yang tidak mengubah apa pun (diperiksa di akhir, sebelum dicatat).
  select id, diunggah_pada into v_dup, v_ada from rka_dokumen where tahun = v_tahun and sub_bagian_id = v_sub and sha256 = v_sha limit 1;
  -- pagu berlaku = catatan bertanggal terbaru; berkas ini harus bertanggal sama atau lebih baru agar benar-benar berlaku
  select max(tanggal) into v_maks from pagu_rekening where tahun = v_tahun and sub_bagian_id = v_sub;
  if v_maks is not null and v_maks > v_tgl then
    raise exception 'Tanggal berlaku (%) lebih lama daripada catatan pagu terakhir subbagian ini (%). Pakai tanggal yang sama atau lebih baru agar RKA ini yang berlaku.', to_char(v_tgl, 'DD-MM-YYYY'), to_char(v_maks, 'DD-MM-YYYY');
  end if;

  -- ---- 1. jenjang organisasi tahun ini ----
  select * into v_old from klasifikasi_subbagian where tahun = v_tahun and sub_bagian_id = v_sub;
  if not found then
    insert into klasifikasi_subbagian (tahun, sub_bagian_id, urusan_kode, urusan_nama, bidang_kode, bidang_nama, unit_kode, unit_nama, subunit_kode, subunit_nama,
                                       program_kode, program_nama, kegiatan_kode, kegiatan_nama, subkeg_kode, subkeg_nama, sumber_dana, dicatat_oleh)
    values (v_tahun, v_sub, btrim(coalesce(v_kl ->> 'urusan_kode', '')), btrim(coalesce(v_kl ->> 'urusan_nama', '')), btrim(coalesce(v_kl ->> 'bidang_kode', '')), btrim(coalesce(v_kl ->> 'bidang_nama', '')),
            btrim(coalesce(v_kl ->> 'unit_kode', '')), btrim(coalesce(v_kl ->> 'unit_nama', '')), btrim(coalesce(v_kl ->> 'subunit_kode', '')), btrim(coalesce(v_kl ->> 'subunit_nama', '')),
            btrim(coalesce(v_kl ->> 'program_kode', '')), btrim(coalesce(v_kl ->> 'program_nama', '')), btrim(coalesce(v_kl ->> 'kegiatan_kode', '')), btrim(coalesce(v_kl ->> 'kegiatan_nama', '')),
            btrim(coalesce(v_kl ->> 'subkeg_kode', '')), btrim(coalesce(v_kl ->> 'subkeg_nama', '')), btrim(coalesce(v_kl ->> 'sumber_dana', '')), auth.uid());
    v_kls := 'baru';
  elsif (v_old.urusan_kode, v_old.urusan_nama, v_old.bidang_kode, v_old.bidang_nama, v_old.unit_kode, v_old.unit_nama, v_old.subunit_kode, v_old.subunit_nama,
         v_old.program_kode, v_old.program_nama, v_old.kegiatan_kode, v_old.kegiatan_nama, v_old.subkeg_kode, v_old.subkeg_nama, v_old.sumber_dana)
        is not distinct from
        (btrim(coalesce(v_kl ->> 'urusan_kode', '')), btrim(coalesce(v_kl ->> 'urusan_nama', '')), btrim(coalesce(v_kl ->> 'bidang_kode', '')), btrim(coalesce(v_kl ->> 'bidang_nama', '')),
         btrim(coalesce(v_kl ->> 'unit_kode', '')), btrim(coalesce(v_kl ->> 'unit_nama', '')), btrim(coalesce(v_kl ->> 'subunit_kode', '')), btrim(coalesce(v_kl ->> 'subunit_nama', '')),
         btrim(coalesce(v_kl ->> 'program_kode', '')), btrim(coalesce(v_kl ->> 'program_nama', '')), btrim(coalesce(v_kl ->> 'kegiatan_kode', '')), btrim(coalesce(v_kl ->> 'kegiatan_nama', '')),
         btrim(coalesce(v_kl ->> 'subkeg_kode', '')), btrim(coalesce(v_kl ->> 'subkeg_nama', '')), btrim(coalesce(v_kl ->> 'sumber_dana', ''))) then
    v_kls := 'sama';
  else
    update klasifikasi_subbagian set
      urusan_kode = btrim(coalesce(v_kl ->> 'urusan_kode', '')), urusan_nama = btrim(coalesce(v_kl ->> 'urusan_nama', '')),
      bidang_kode = btrim(coalesce(v_kl ->> 'bidang_kode', '')), bidang_nama = btrim(coalesce(v_kl ->> 'bidang_nama', '')),
      unit_kode = btrim(coalesce(v_kl ->> 'unit_kode', '')), unit_nama = btrim(coalesce(v_kl ->> 'unit_nama', '')),
      subunit_kode = btrim(coalesce(v_kl ->> 'subunit_kode', '')), subunit_nama = btrim(coalesce(v_kl ->> 'subunit_nama', '')),
      program_kode = btrim(coalesce(v_kl ->> 'program_kode', '')), program_nama = btrim(coalesce(v_kl ->> 'program_nama', '')),
      kegiatan_kode = btrim(coalesce(v_kl ->> 'kegiatan_kode', '')), kegiatan_nama = btrim(coalesce(v_kl ->> 'kegiatan_nama', '')),
      subkeg_kode = btrim(coalesce(v_kl ->> 'subkeg_kode', '')), subkeg_nama = btrim(coalesce(v_kl ->> 'subkeg_nama', '')),
      sumber_dana = btrim(coalesce(v_kl ->> 'sumber_dana', '')), dicatat_oleh = auth.uid(), dicatat_pada = now()
    where id = v_old.id;
    v_kls := 'diperbarui';
  end if;

  -- ---- 2. kode rekening dan namanya (semua jenjang); nama yang sudah ada tidak ditimpa ----
  if jsonb_typeof(p_data -> 'master') = 'array' then
    insert into rekening_master (kode, nama, dicatat_oleh)
    select distinct on (x.kode) x.kode, btrim(x.nama), auth.uid()
    from jsonb_to_recordset(p_data -> 'master') as x(kode text, nama text)
    where x.kode ~ '^5(\.[0-9]+)*$' and btrim(coalesce(x.nama, '')) <> ''
    order by x.kode
    on conflict (kode) do nothing;
    get diagnostics v_master = row_count;
  end if;

  -- ---- 3. pagu tiap kode rekening ----
  for r in select * from _rka_pagu order by kode loop
    v_lama := pagu_rekening_berlaku(v_tahun, v_sub, r.kode);
    begin
      if v_lama is null then
        if r.jumlah > 0 then
          perform simpan_pagu_rekening(v_tahun, v_sub, r.kode, r.nama, r.jumlah, v_tgl, v_ket); v_baru := v_baru + 1;
        else v_nol := v_nol + 1; end if;
      elsif v_lama = r.jumlah then v_sama := v_sama + 1;
      else
        perform simpan_pagu_rekening(v_tahun, v_sub, r.kode, r.nama, r.jumlah, v_tgl, v_ket); v_ubah := v_ubah + 1;
      end if;
    exception when others then
      v_err := v_err || (r.kode || ': ' || sqlerrm);
    end;
  end loop;

  -- ---- 4. rekening yang punya pagu berlaku tetapi tidak ada di berkas ----
  for r in
    select distinct on (norm_rekening(d.kode_rekening)) norm_rekening(d.kode_rekening) as kode, d.jumlah, d.uraian
    from pagu_rekening d
    where d.tahun = v_tahun and d.sub_bagian_id = v_sub
    order by norm_rekening(d.kode_rekening), d.tanggal desc, d.id desc
  loop
    if r.jumlah > 0 and not exists (select 1 from _rka_pagu p where p.kode = r.kode) then
      v_hilang := v_hilang || jsonb_build_array(jsonb_build_object('kode', r.kode, 'uraian', r.uraian, 'jumlah', r.jumlah));
      if v_nolkan then
        begin
          perform simpan_pagu_rekening(v_tahun, v_sub, r.kode, r.uraian, 0, v_tgl, v_ket || ' (tidak ada dalam RKA)'); v_dinolkan := v_dinolkan + 1;
        exception when others then v_err := v_err || (r.kode || ': ' || sqlerrm); end;
      end if;
    end if;
  end loop;

  if cardinality(v_err) > 0 then
    raise exception E'Unggahan dibatalkan; tidak ada data yang berubah. Perbaiki hal berikut lalu ulangi:\n%', array_to_string(v_err[1:8], E'\n') || case when cardinality(v_err) > 8 then E'\n…dan ' || (cardinality(v_err) - 8) || ' lainnya.' else '' end;
  end if;

  -- ---- 5. catat unggahan ----
  if v_dup is not null and v_baru = 0 and v_ubah = 0 and v_dinolkan = 0 and v_master = 0 and v_kls = 'sama' then
    raise exception 'Berkas yang sama persis sudah pernah diunggah untuk subbagian dan tahun ini (%), dan pagu serta jenjang kegiatan sudah sesuai isinya. Tidak ada yang perlu disimpan.', to_char(v_ada at time zone 'Asia/Jakarta', 'DD-MM-YYYY HH24:MI');
  end if;
  if v_dup is not null then          -- berkas yang sama diterapkan lagi: perbarui catatan unggahan yang ada
    update rka_dokumen set nama_berkas = left(v_berkas, 300), subkeg_kode = btrim(coalesce(v_kl ->> 'subkeg_kode', '')), subkeg_nama = btrim(coalesce(v_kl ->> 'subkeg_nama', '')),
           total = v_tot, jumlah_rekening = (select count(*) from _rka_pagu), dicetak_pada = left(btrim(coalesce(p_data ->> 'dicetak_pada', '')), 120),
           tahap = left(btrim(coalesce(p_data ->> 'tahap', '')), 300), tanggal = v_tgl, keterangan = left(v_ket, 300),
           hasil = jsonb_build_object('klasifikasi', v_kls, 'pagu_baru', v_baru, 'pagu_diubah', v_ubah, 'pagu_sama', v_sama, 'pagu_nol_dilewati', v_nol, 'pagu_dinolkan', v_dinolkan,
                                      'rekening_master_baru', v_master, 'tidak_ada_di_berkas', v_hilang),
           data = p_data -> 'data', diunggah_oleh = auth.uid(), diunggah_pada = now()
     where id = v_dup;
    v_dok := v_dup;
    return jsonb_build_object('dokumen_id', v_dok, 'klasifikasi', v_kls, 'pagu_baru', v_baru, 'pagu_diubah', v_ubah, 'pagu_sama', v_sama, 'pagu_nol_dilewati', v_nol,
                              'pagu_dinolkan', v_dinolkan, 'rekening_master_baru', v_master, 'tidak_ada_di_berkas', v_hilang, 'diterapkan_ulang', true);
  end if;
  insert into rka_dokumen (tahun, sub_bagian_id, nama_berkas, sha256, subkeg_kode, subkeg_nama, total, jumlah_rekening, dicetak_pada, tahap, tanggal, keterangan, hasil, data, diunggah_oleh)
  values (v_tahun, v_sub, left(v_berkas, 300), v_sha, btrim(coalesce(v_kl ->> 'subkeg_kode', '')), btrim(coalesce(v_kl ->> 'subkeg_nama', '')), v_tot, (select count(*) from _rka_pagu),
          left(btrim(coalesce(p_data ->> 'dicetak_pada', '')), 120), left(btrim(coalesce(p_data ->> 'tahap', '')), 300), v_tgl, left(v_ket, 300),
          jsonb_build_object('klasifikasi', v_kls, 'pagu_baru', v_baru, 'pagu_diubah', v_ubah, 'pagu_sama', v_sama, 'pagu_nol_dilewati', v_nol, 'pagu_dinolkan', v_dinolkan,
                             'rekening_master_baru', v_master, 'tidak_ada_di_berkas', v_hilang),
          p_data -> 'data', auth.uid())
  returning id into v_dok;

  return jsonb_build_object('dokumen_id', v_dok, 'klasifikasi', v_kls, 'pagu_baru', v_baru, 'pagu_diubah', v_ubah, 'pagu_sama', v_sama, 'pagu_nol_dilewati', v_nol,
                            'pagu_dinolkan', v_dinolkan, 'rekening_master_baru', v_master, 'tidak_ada_di_berkas', v_hilang);
end $$;

revoke all on function impor_rka(jsonb) from public, anon;
grant execute on function impor_rka(jsonb) to authenticated;

select 'OK: Upload RKA terpasang. Menu "Upload RKA" memakai fungsi ini.' as hasil;

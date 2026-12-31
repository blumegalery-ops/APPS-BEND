-- =====================================================================
-- 03e_ganti_nama_organisasi.sql
-- Ganti nama organisasi (SKPD dan Bagian) sekaligus di seluruh aplikasi
--
-- Admin menyebut pasangan "nama lama -> nama baru". Fungsi ini menggantinya pada:
--   * pengaturan tersimpan: Istilah, Nama & logo aplikasi, Identitas instansi (kop), Tentang, templat dokumen;
--   * jabatan pada Master data (riwayat pegawai, sebutan pejabat);
--   * salinan jabatan pada SPJ yang sudah dibuat (peserta SPPD, peserta lembur, nota dinas);
--   * nama unit pada klasifikasi anggaran (RKA).
-- Nama dicari seperti tertulis dan dalam HURUF BESAR (HURUF BESAR diganti menjadi HURUF BESAR), dan
-- pemisah baris "|" atau spasi ganda di tengah nama diabaikan. Tidak ada tabel baru; hanya dua fungsi pembantu dan satu fungsi utama.
-- Aman dijalankan ulang. Prasyarat: tabel istilah dan fungsi peran_saya() (01 sampai 03d sudah dijalankan).
-- Jalankan SESUDAH 03d dan SEBELUM 04_data_dasar.sql (urutan 03b, 03c, 03d, 03e). Pada database yang sudah berjalan, jalankan kapan saja.
-- =====================================================================

do $$
begin
  if to_regclass('public.istilah') is null then raise exception 'Prasyarat: tabel istilah belum ada.'; end if;
  if to_regprocedure('public.peran_saya()') is null then raise exception 'Prasyarat: fungsi peran_saya() belum ada.'; end if;
end $$;

-- ---------- 1. Pola pencarian dari sebuah nama ----------
create or replace function public.frasa_pola(p_nama text) returns text
language sql immutable set search_path = public, pg_catalog as $$
  select case when btrim(p_nama) ~ '^[[:alnum:]]' then '\y' else '' end
      || regexp_replace(regexp_replace(btrim(p_nama), '([\\.^$*+?(){}|\[\]])', '\\\1', 'g'), '[[:space:]]+', '[[:space:]|]+', 'g')
      || case when btrim(p_nama) ~ '[[:alnum:]]$' then '\y' else '' end
$$;

-- ---------- 2. Ganti semua pasangan pada satu teks (sekali jalan, tanpa penggantian berantai) ----------
-- p_pasangan: [{"lama": "...", "baru": "..."}, ...]
create or replace function public.ganti_frasa(p_teks text, p_pasangan jsonb) returns text
language plpgsql immutable set search_path = public, pg_catalog as $$
declare
  t text := p_teks;
  r record;
  baru_kode text[] := '{}';     -- isi pengganti menurut nomor kode
  n int := 0;
  lama_i text; baru_i text;
  i int;
begin
  if t is null or p_pasangan is null or jsonb_typeof(p_pasangan) <> 'array' then return t; end if;
  -- pasangan terpanjang lebih dulu; tiap pasangan dicari dalam dua bentuk: seperti tertulis dan HURUF BESAR
  for r in
    select btrim(e->>'lama') as l, btrim(e->>'baru') as b
    from jsonb_array_elements(p_pasangan) e
    where length(btrim(coalesce(e->>'lama', ''))) >= 3 and length(btrim(coalesce(e->>'baru', ''))) >= 1
    order by length(btrim(e->>'lama')) desc
  loop
    for i in 1..2 loop
      if i = 1 then lama_i := r.l; baru_i := r.b; else lama_i := upper(r.l); baru_i := upper(r.b); end if;
      if i = 2 and lama_i = r.l then continue; end if;
      n := n + 1;
      -- nama yang diganti ditandai dulu, baru diisi nama baru: nama baru tidak ikut diganti oleh pasangan lain
      t := regexp_replace(t, frasa_pola(lama_i), chr(1) || n::text || chr(2), 'g');
      baru_kode := baru_kode || baru_i;
    end loop;
  end loop;
  for i in 1..n loop
    t := replace(t, chr(1) || i::text || chr(2), baru_kode[i]);
  end loop;
  return t;
end $$;

-- ---------- 3. Fungsi utama (khusus Admin) ----------
-- p_pasangan : pasangan nama lama -> baru
-- p_teks     : teks cetak/istilah yang sedang dipakai aplikasi, {kunci: nilai}; hasil ganti disimpan sebagai istilah
-- p_app      : nilai nama aplikasi yang sedang dipakai {kolom: nilai}   (tabel pengaturan_aplikasi)
-- p_kop      : nilai kop surat yang sedang dipakai {kolom: nilai}       (tabel identitas_instansi)
-- p_nama     : nama organisasi baru {kunci: nilai}; disimpan sebagai istilah org_<kunci> (isian awal pada kali berikutnya)
-- p_cakupan  : subset dari 'pegawai', 'spj', 'klasifikasi' (pengaturan dan teks cetak selalu ikut)
-- p_terapkan : false = hanya pratinjau (tidak ada yang diubah); true = ubah
create or replace function public.ganti_nama_organisasi(
  p_pasangan jsonb, p_teks jsonb default '{}'::jsonb, p_app jsonb default '{}'::jsonb, p_kop jsonb default '{}'::jsonb,
  p_nama jsonb default '{}'::jsonb, p_cakupan text[] default '{}', p_terapkan boolean default false)
returns jsonb
language plpgsql security definer set search_path = public, pg_catalog as $$
declare
  v_teks jsonb := '[]'; v_app jsonb := '[]'; v_kop jsonb := '[]'; v_tabel jsonb := '[]';
  k text; v jsonb; baru text; lama text;
  v_kol text[]; v_nilai text[]; v_ada boolean; n_pasang int;
  rec record; sql text; n bigint; contoh jsonb;
  -- daftar tabel.kolom yang boleh diubah (daftar putih)
  daftar text[][] := array[
    ['pengaturan','istilah','nilai'],
    ['pengaturan','tentang_aplikasi','judul'], ['pengaturan','tentang_aplikasi','isi'],
    ['pengaturan','templat_dokumen','isi'],
    ['pegawai','pegawai_riwayat','jabatan'], ['pegawai','pegawai_riwayat','sebutan_laporan'], ['pegawai','pejabat','jabatan_label'],
    ['spj','peserta','jabatan_cetak'], ['spj','peserta','sebutan_laporan_cetak'],
    ['spj','lembur_peserta','jabatan_cetak'], ['spj','lembur_peserta','sebutan_cetak'],
    ['spj','laporan_perjalanan','dari_sebutan'], ['spj','laporan_perjalanan','kepada'],
    ['klasifikasi','klasifikasi_subbagian','unit_nama'], ['klasifikasi','klasifikasi_subbagian','subunit_nama']];
  kol_app text[] := array['nama_app','subjudul','judul_tab','judul_login','subjudul_login','label_login'];
  kol_kop text[] := array['nama_baris1','nama_baris2','alamat','kodepos','telepon','faksimile','laman'];
  i int;
begin
  if peran_saya() is distinct from 'ADMIN'::peran_pengguna then raise exception 'Hanya Admin yang dapat mengganti nama organisasi.'; end if;
  if p_pasangan is null or jsonb_typeof(p_pasangan) <> 'array' then raise exception 'Pasangan nama harus berupa daftar.'; end if;
  n_pasang := jsonb_array_length(p_pasangan);
  if n_pasang < 1 or n_pasang > 12 then raise exception 'Isi 1 sampai 12 pasangan nama (lama dan baru).'; end if;
  for v in select * from jsonb_array_elements(p_pasangan) loop
    lama := btrim(coalesce(v->>'lama', '')); baru := btrim(coalesce(v->>'baru', ''));
    if length(lama) < 3 then raise exception 'Nama lama minimal 3 huruf: "%".', lama; end if;
    if length(lama) > 200 or length(baru) > 200 then raise exception 'Nama terlalu panjang (maksimal 200 huruf).'; end if;
    if baru = '' then raise exception 'Nama baru untuk "%" belum diisi.', lama; end if;
    if baru = lama then raise exception 'Nama baru sama dengan nama lama: "%".', lama; end if;
  end loop;
  p_cakupan := coalesce(p_cakupan, '{}');
  if p_terapkan then perform set_config('sppd.via_fungsi', 'on', true); end if;

  -- 1. teks cetak dan istilah
  if jsonb_typeof(coalesce(p_teks, '{}')) = 'object' then
    for k, v in select * from jsonb_each(p_teks) loop
      if k !~ '^[a-z0-9_]{2,40}$' or k like 'org\_%' or jsonb_typeof(v) <> 'string' then continue; end if;
      lama := v #>> '{}'; baru := ganti_frasa(lama, p_pasangan);
      if baru is distinct from lama then
        v_teks := v_teks || jsonb_build_array(jsonb_build_object('kunci', k, 'lama', lama, 'baru', baru));
        if p_terapkan then
          insert into istilah (kunci, nilai, diubah_pada) values (k, baru, now())
          on conflict (kunci) do update set nilai = excluded.nilai, diubah_pada = now();
        end if;
      end if;
    end loop;
  end if;

  -- 2. nama aplikasi dan kop surat (nilai yang sedang dipakai, termasuk bawaan aplikasi bila belum ada baris)
  for i in 1..2 loop
    declare
      sumber jsonb := case when i = 1 then coalesce(p_app, '{}') else coalesce(p_kop, '{}') end;
      tabel text := case when i = 1 then 'pengaturan_aplikasi' else 'identitas_instansi' end;
      kolom_boleh text[] := case when i = 1 then kol_app else kol_kop end;
      hasil jsonb := '[]';
    begin
      v_kol := '{}'; v_nilai := '{}';
      if jsonb_typeof(sumber) = 'object' and to_regclass('public.' || tabel) is not null then
        for k, v in select * from jsonb_each(sumber) loop
          if not (k = any (kolom_boleh)) or jsonb_typeof(v) <> 'string' then continue; end if;
          perform 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = tabel and c.column_name = k;
          if not found then continue; end if;
          lama := v #>> '{}'; baru := ganti_frasa(lama, p_pasangan);
          v_kol := v_kol || k; v_nilai := v_nilai || coalesce(baru, '');
          if baru is distinct from lama then hasil := hasil || jsonb_build_array(jsonb_build_object('kolom', k, 'lama', lama, 'baru', baru)); end if;
        end loop;
        if jsonb_array_length(hasil) > 0 and p_terapkan then
          execute format('select exists (select 1 from public.%I where id = 1)', tabel) into v_ada;
          if v_ada then   -- baris sudah ada: ubah kolom yang berubah saja
            sql := (select string_agg(format('%I = %L', e->>'kolom', e->>'baru'), ', ') from jsonb_array_elements(hasil) e);
            execute format('update public.%I set %s, diubah_pada = now() where id = 1', tabel, sql);
          else            -- belum ada baris (aplikasi memakai nilai bawaan): buat baris dari nilai yang sedang dipakai
            execute format('insert into public.%I (id, %s) values (1, %s)', tabel,
              (select string_agg(quote_ident(x), ', ') from unnest(v_kol) x), (select string_agg(quote_nullable(y), ', ') from unnest(v_nilai) y));
          end if;
        end if;
      end if;
      if i = 1 then v_app := hasil; else v_kop := hasil; end if;
    end;
  end loop;

  -- 3. tabel data (daftar putih; tabel atau kolom yang belum ada dilewati)
  for i in 1..array_length(daftar, 1) loop
    if daftar[i][1] <> 'pengaturan' and not (daftar[i][1] = any (p_cakupan)) then continue; end if;
    if to_regclass('public.' || daftar[i][2]) is null then continue; end if;
    perform 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = daftar[i][2] and c.column_name = daftar[i][3];
    if not found then continue; end if;
    sql := '';
    if daftar[i][2] = 'istilah' then   -- istilah yang sudah diproses lewat p_teks tidak diproses dua kali
      sql := format(' and kunci not like %L and not (%L::jsonb ? kunci)', 'org\_%', coalesce(p_teks, '{}')::text);
    end if;
    execute format('select count(*) from public.%I where %I is not null and public.ganti_frasa(%I, %L::jsonb) is distinct from %I%s',
                   daftar[i][2], daftar[i][3], daftar[i][3], p_pasangan::text, daftar[i][3], sql) into n;
    if n > 0 then
      execute format('select coalesce(jsonb_agg(jsonb_build_object(''lama'', left(x.lama, 160), ''baru'', left(x.baru, 160))), ''[]''::jsonb) from (
                        select distinct %I as lama, public.ganti_frasa(%I, %L::jsonb) as baru from public.%I
                        where %I is not null and public.ganti_frasa(%I, %L::jsonb) is distinct from %I%s limit 3) x',
                     daftar[i][3], daftar[i][3], p_pasangan::text, daftar[i][2], daftar[i][3], daftar[i][3], p_pasangan::text, daftar[i][3], sql) into contoh;
      v_tabel := v_tabel || jsonb_build_array(jsonb_build_object('cakupan', daftar[i][1], 'tabel', daftar[i][2], 'kolom', daftar[i][3], 'baris', n, 'contoh', contoh));
      if p_terapkan then
        execute format('update public.%I set %I = public.ganti_frasa(%I, %L::jsonb) where %I is not null and public.ganti_frasa(%I, %L::jsonb) is distinct from %I%s',
                       daftar[i][2], daftar[i][3], daftar[i][3], p_pasangan::text, daftar[i][3], daftar[i][3], p_pasangan::text, daftar[i][3], sql);
      end if;
    end if;
  end loop;

  -- 4. catat nama organisasi yang baru (isian awal pada penggantian berikutnya)
  if p_terapkan and jsonb_typeof(coalesce(p_nama, '{}')) = 'object' then
    for k, v in select * from jsonb_each(p_nama) loop
      if k !~ '^[a-z0-9_]{2,30}$' or jsonb_typeof(v) <> 'string' or btrim(v #>> '{}') = '' then continue; end if;
      insert into istilah (kunci, nilai, diubah_pada) values ('org_' || k, btrim(v #>> '{}'), now())
      on conflict (kunci) do update set nilai = excluded.nilai, diubah_pada = now();
    end loop;
  end if;

  return jsonb_build_object('diterapkan', p_terapkan, 'teks', v_teks, 'app', v_app, 'kop', v_kop, 'tabel', v_tabel);
end $$;

revoke all on function public.frasa_pola(text) from public, anon;
revoke all on function public.ganti_frasa(text, jsonb) from public, anon;
revoke all on function public.ganti_nama_organisasi(jsonb, jsonb, jsonb, jsonb, jsonb, text[], boolean) from public, anon;
grant execute on function public.frasa_pola(text) to authenticated;
grant execute on function public.ganti_frasa(text, jsonb) to authenticated;
grant execute on function public.ganti_nama_organisasi(jsonb, jsonb, jsonb, jsonb, jsonb, text[], boolean) to authenticated;

select 'OK: Ganti nama organisasi terpasang (khusus Admin)' as hasil;

-- =====================================================================
-- 02_fungsi.sql  -  Fungsi (aturan bisnis, perhitungan, pembatas akses) beserta hak eksekusinya. Aman dijalankan berulang.
-- =====================================================================
set client_min_messages = warning;
set check_function_bodies = off;

CREATE OR REPLACE FUNCTION public._hitung(p_tabel text)
 RETURNS bigint
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare n bigint;
begin
  if to_regclass('public.' || quote_ident(p_tabel)) is null then return 0; end if;
  execute format('select count(*) from public.%I', p_tabel) into n;
  return n;
end $function$;
revoke all on function public._hitung(p_tabel text) from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.ajukan_kegiatan(p_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare k kegiatan%rowtype;
begin
  perform cek_peran(array['ADMIN', 'OPERATOR']::peran_pengguna[]);
  select * into k from kegiatan where id = p_id for update;
  if not found then raise exception 'Kegiatan % tidak ditemukan.', p_id; end if;
  if k.jenis <> 'SPPD' then raise exception 'Surat tugas saja tidak melalui verifikasi biaya.'; end if;
  if k.status not in ('DRAFT', 'DIKEMBALIKAN') then
    raise exception 'Kegiatan berstatus % tidak dapat diajukan.', k.status;
  end if;
  if not exists (select 1 from peserta where kegiatan_id = p_id) then
    raise exception 'Tambahkan minimal satu peserta.';
  end if;
  if not exists (select 1 from kegiatan_tujuan where kegiatan_id = p_id) then
    raise exception 'Pilih minimal satu tujuan.';
  end if;
  if k.dibekukan_pada is null then perform hitung_kegiatan(p_id); end if;
  perform beri_nomor_spd(p_id);
  perform set_config('sppd.via_fungsi', 'on', true);
  update kegiatan set status = 'DIAJUKAN', diajukan_oleh = auth.uid(), diajukan_pada = now() where id = p_id;
end $function$;
revoke all on function public.ajukan_kegiatan(p_id bigint) from public, anon, authenticated, service_role;
grant execute on function public.ajukan_kegiatan(p_id bigint) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.akun_belum_terdaftar()
 RETURNS TABLE(id uuid, email text, dibuat timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform cek_peran(array['ADMIN', 'BENDAHARA']::peran_pengguna[]);
  return query select u.id, u.email::text, u.created_at from auth.users u
               where not exists (select 1 from public.pengguna p where p.id = u.id) order by u.created_at;
end $function$;
revoke all on function public.akun_belum_terdaftar() from public, anon, authenticated, service_role;
grant execute on function public.akun_belum_terdaftar() to authenticated;

CREATE OR REPLACE FUNCTION public.atur_akses_fitur(p_pengguna uuid, p_fitur text, p_izin boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_peran peran_pengguna;
begin
  perform cek_peran(array['ADMIN']::peran_pengguna[]);
  if not exists (select 1 from katalog_fitur() k where k.fitur = p_fitur) then raise exception 'Fitur % tidak dikenal.', p_fitur; end if;
  select peran into v_peran from pengguna where id = p_pengguna;
  if v_peran is null then raise exception 'Pengguna tidak ditemukan.'; end if;
  if v_peran = 'ADMIN' then raise exception 'Akun Admin selalu memiliki semua fitur dan tidak dapat dibatasi.'; end if;
  if p_izin is null or p_izin = fitur_bawaan(p_fitur, v_peran) then
    delete from akses_fitur where pengguna_id = p_pengguna and fitur = p_fitur;       -- sama dengan bawaan peran: tidak perlu catatan
  else
    insert into akses_fitur (pengguna_id, fitur, izin, diubah_oleh) values (p_pengguna, p_fitur, p_izin, auth.uid())
    on conflict (pengguna_id, fitur) do update set izin = excluded.izin, diubah_oleh = auth.uid(), diubah_pada = now();
  end if;
end $function$;
revoke all on function public.atur_akses_fitur(p_pengguna uuid, p_fitur text, p_izin boolean) from public, anon, authenticated, service_role;
grant execute on function public.atur_akses_fitur(p_pengguna uuid, p_fitur text, p_izin boolean) to authenticated;

CREATE OR REPLACE FUNCTION public.atur_lingkup_anggaran(p_pengguna uuid, p_lingkup text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not (auth.uid() is null or peran_saya() = 'ADMIN') then raise exception 'Hanya Admin yang dapat mengubah lingkup anggaran.'; end if;
  if not exists (select 1 from pengguna where id = p_pengguna and peran::text = 'PPTK') then raise exception 'Pengaturan ini hanya untuk akun berperan PPTK.'; end if;
  if p_lingkup is null or btrim(p_lingkup) = '' then delete from lingkup_anggaran where pengguna_id = p_pengguna; return; end if;
  if p_lingkup not in ('SEMUA', 'SENDIRI') then raise exception 'Lingkup tidak dikenal.'; end if;
  insert into lingkup_anggaran (pengguna_id, lingkup, diubah_oleh, diubah_pada) values (p_pengguna, p_lingkup, auth.uid(), now())
  on conflict (pengguna_id) do update set lingkup = excluded.lingkup, diubah_oleh = auth.uid(), diubah_pada = now();
end $function$;
revoke all on function public.atur_lingkup_anggaran(p_pengguna uuid, p_lingkup text) from public, anon, authenticated, service_role;
grant execute on function public.atur_lingkup_anggaran(p_pengguna uuid, p_lingkup text) to authenticated;

CREATE OR REPLACE FUNCTION public.batalkan_perhitungan_uang_muka(p_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare u uang_muka%rowtype; k kegiatan%rowtype;
begin
  perform cek_peran(array['ADMIN', 'BENDAHARA']::peran_pengguna[]);
  select * into u from uang_muka where id = p_id for update;
  if not found then raise exception 'Uang muka tidak ditemukan.'; end if;
  select * into k from kegiatan where id = u.kegiatan_id;
  if k.status = 'DICAIRKAN' then raise exception 'Kegiatan sudah Dicairkan; perhitungan tidak dapat dibatalkan.'; end if;
  update uang_muka set tgl_perhitungan = null, jumlah_disetor = 0, diperhitungkan_oleh = null where id = p_id;
end $function$;
revoke all on function public.batalkan_perhitungan_uang_muka(p_id bigint) from public, anon, authenticated, service_role;
grant execute on function public.batalkan_perhitungan_uang_muka(p_id bigint) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.beri_nomor_spd(p_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare k kegiatan%rowtype; p record; n int;
begin
  perform cek_peran(array['ADMIN', 'OPERATOR']::peran_pengguna[]);
  select * into k from kegiatan where id = p_id for update;
  if not found then raise exception 'Kegiatan % tidak ditemukan.', p_id; end if;
  if k.jenis <> 'SPPD' then return; end if;
  perform set_config('sppd.via_fungsi', 'on', true);
  insert into penomoran (tahun, jenis) values (k.tahun, 'SPD') on conflict do nothing;
  for p in select id from peserta where kegiatan_id = p_id and no_spd is null and not pengikut order by urutan loop
    update penomoran set nomor_terakhir = nomor_terakhir + 1
     where tahun = k.tahun and jenis = 'SPD' returning nomor_terakhir into n;
    update peserta set no_spd = n, tahun_spd = k.tahun where id = p.id;
  end loop;
end $function$;
revoke all on function public.beri_nomor_spd(p_id bigint) from public, anon, authenticated, service_role;
grant execute on function public.beri_nomor_spd(p_id bigint) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.bon_sisa(p_pegawai bigint, p_kecuali bigint DEFAULT NULL::bigint)
 RETURNS bigint
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce((select sum(case b.jenis when 'BON' then b.jumlah else -b.jumlah end) from bon_buku b
                    where b.pegawai_id = p_pegawai and b.id is distinct from p_kecuali), 0)
       - coalesce((select sum(x.bruto) from a2 x where x.sumber_bayar = 'BON' and x.bon_pegawai_id = p_pegawai), 0)
$function$;
revoke all on function public.bon_sisa(p_pegawai bigint, p_kecuali bigint) from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.buat_catatan_periksa(p_tahun integer, p_jenis text, p_ref bigint, p_bulan integer, p_catatan text)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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

  insert into catatan_periksa (tahun, jenis, ref_id, bulan, catatan, pemilik, dibuat_oleh)
  values (p_tahun, p_jenis, p_ref, v_bulan, v_cat, v_pem, auth.uid()) returning id into v_id;
  return v_id;
end $function$;
revoke all on function public.buat_catatan_periksa(p_tahun integer, p_jenis text, p_ref bigint, p_bulan integer, p_catatan text) from public, anon, authenticated, service_role;
grant execute on function public.buat_catatan_periksa(p_tahun integer, p_jenis text, p_ref bigint, p_bulan integer, p_catatan text) to authenticated;

CREATE OR REPLACE FUNCTION public.catat_audit()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  insert into audit_log (user_id, aksi, tabel, baris_id, data_lama, data_baru)
  values (auth.uid(), tg_op, tg_table_name,
          coalesce(to_jsonb(new) ->> 'id', to_jsonb(old) ->> 'id'),
          case when tg_op <> 'INSERT' then to_jsonb(old) end,
          case when tg_op <> 'DELETE' then to_jsonb(new) end);
  return null;
end $function$;
revoke all on function public.catat_audit() from public, anon, authenticated, service_role;
grant execute on function public.catat_audit() to public, authenticated;

CREATE OR REPLACE FUNCTION public.catat_uang_muka(p_kegiatan_id bigint, p_pegawai_id bigint, p_jumlah bigint, p_tgl date, p_keterangan text DEFAULT NULL::text)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare k kegiatan%rowtype; v_id bigint; v_ada bigint;
begin
  perform cek_peran(array['ADMIN', 'BENDAHARA']::peran_pengguna[]);
  select * into k from kegiatan where id = p_kegiatan_id for update;
  if not found then raise exception 'Kegiatan % tidak ditemukan.', p_kegiatan_id; end if;
  if k.jenis <> 'SPPD' then raise exception 'Uang muka hanya untuk kegiatan SPPD.'; end if;
  if k.status not in ('DIAJUKAN', 'TERVERIFIKASI', 'DICETAK') then
    raise exception 'Uang muka hanya dapat dicatat pada kegiatan berstatus Diajukan, Terverifikasi, atau Dicetak (status sekarang: %).', k.status;
  end if;
  if p_jumlah is null or p_jumlah <= 0 then raise exception 'Jumlah uang muka harus lebih dari nol.'; end if;
  if p_tgl is null then raise exception 'Tanggal pemberian uang muka wajib diisi.'; end if;
  select coalesce(sum(jumlah), 0) into v_ada from uang_muka where kegiatan_id = p_kegiatan_id;
  if v_ada + p_jumlah > total_biaya_kegiatan(p_kegiatan_id) then
    raise exception 'Total uang muka (%) tidak boleh melebihi total biaya kegiatan (%).',
      rupiah_teks(v_ada + p_jumlah), rupiah_teks(total_biaya_kegiatan(p_kegiatan_id));
  end if;
  if p_pegawai_id is not null and not exists (select 1 from peserta where kegiatan_id = p_kegiatan_id and pegawai_id = p_pegawai_id) then
    raise exception 'Penerima uang muka harus salah satu peserta kegiatan ini.';
  end if;
  insert into uang_muka (kegiatan_id, pegawai_id, jumlah, tgl_diberikan, keterangan, dicatat_oleh)
  values (p_kegiatan_id, p_pegawai_id, p_jumlah, p_tgl, nullif(trim(p_keterangan), ''), auth.uid())
  returning id into v_id;
  return v_id;
end $function$;
revoke all on function public.catat_uang_muka(p_kegiatan_id bigint, p_pegawai_id bigint, p_jumlah bigint, p_tgl date, p_keterangan text) from public, anon, authenticated, service_role;
grant execute on function public.catat_uang_muka(p_kegiatan_id bigint, p_pegawai_id bigint, p_jumlah bigint, p_tgl date, p_keterangan text) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.cek_pagu_saat_ajukan()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_tahun int; v_pagu bigint; v_komit bigint; v_ini bigint; v_nama text; v_sub text;
begin
  if new.jenis <> 'SPPD' or new.kode_dn is null or new.sub_bagian_id is null then return new; end if;
  v_tahun := extract(year from new.tgl_berangkat)::int;
  -- cegah dua pengajuan bersamaan sama-sama lolos
  perform pg_advisory_xact_lock(hashtext('pagu_dipa'), ((v_tahun * 1000 + (new.sub_bagian_id % 1000)::int) * 2 + (case when new.kode_dn = 'L' then 1 else 0 end))::int);
  select d.jumlah into v_pagu from pagu_dipa d
   where d.tahun = v_tahun and d.sub_bagian_id = new.sub_bagian_id and d.jenis = new.kode_dn order by d.tanggal desc, d.id desc limit 1;
  if v_pagu is null then return new; end if;
  select coalesce(sum(p.jumlah), 0) into v_komit
    from peserta p join kegiatan k on k.id = p.kegiatan_id
   where k.id <> new.id and k.tahun = v_tahun and k.sub_bagian_id = new.sub_bagian_id and k.kode_dn = new.kode_dn and k.jenis = 'SPPD'
     and k.status in ('DIAJUKAN', 'TERVERIFIKASI', 'DICETAK', 'DICAIRKAN');
  select coalesce(sum(jumlah), 0) into v_ini from peserta where kegiatan_id = new.id;
  if v_komit + v_ini > v_pagu then
    v_nama := case when new.kode_dn = 'D' then 'Dalam Daerah' else 'Luar Daerah' end;
    select nama into v_sub from sub_bagian where id = new.sub_bagian_id;
    raise exception 'Pengajuan ditolak: biaya kegiatan ini (%) melebihi sisa pagu DIPA Perjalanan Dinas % untuk % tahun % (pagu %, terpakai %, sisa %). Minta Bendahara memperbarui pagu bila ada perubahan DIPA.',
      rupiah_teks(v_ini), v_nama, v_sub, v_tahun, rupiah_teks(v_pagu), rupiah_teks(v_komit), rupiah_teks(greatest(v_pagu - v_komit, 0));
  end if;
  return new;
end $function$;
revoke all on function public.cek_pagu_saat_ajukan() from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.cek_peran(p_boleh peran_pengguna[])
 RETURNS void
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v peran_pengguna;
begin
  if auth.uid() is null then return; end if;           -- akses server/SQL Editor
  v := peran_saya();
  if v is null or not (v = any (p_boleh) or (v in ('BENDAHARA', 'PPTK', 'KABAG') and 'OPERATOR' = any (p_boleh))) then
    raise exception 'Peran Anda tidak berwenang untuk tindakan ini.';
  end if;
end $function$;
revoke all on function public.cek_peran(p_boleh peran_pengguna[]) from public, anon, authenticated, service_role;
grant execute on function public.cek_peran(p_boleh peran_pengguna[]) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.cek_uang_muka_saat_cair()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_n int;
begin
  select count(*) into v_n from uang_muka where kegiatan_id = new.id and tgl_perhitungan is null;
  if v_n > 0 then
    raise exception 'Uang muka kegiatan ini belum diperhitungkan (% catatan). Perhitungkan dahulu pada kartu "Uang muka" di halaman kegiatan.', v_n;
  end if;
  return new;
end $function$;
revoke all on function public.cek_uang_muka_saat_cair() from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.daftar_lingkup_anggaran()
 RETURNS TABLE(pengguna_id uuid, lingkup text, sub_ids bigint[])
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not (auth.uid() is null or peran_saya() = 'ADMIN') then raise exception 'Hanya Admin yang dapat melihat pengaturan ini.'; end if;
  return query select u.id, coalesce(a.lingkup, 'SEMUA'), sub_pptk_pengguna(u.id)
               from pengguna u left join lingkup_anggaran a on a.pengguna_id = u.id
               where u.aktif and u.peran::text = 'PPTK' order by u.nama;
end $function$;
revoke all on function public.daftar_lingkup_anggaran() from public, anon, authenticated, service_role;
grant execute on function public.daftar_lingkup_anggaran() to authenticated;

CREATE OR REPLACE FUNCTION public.daftar_pengguna()
 RETURNS TABLE(id uuid, email text, nama text, peran peran_pengguna, pegawai_id bigint, aktif boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform cek_peran(array['ADMIN', 'BENDAHARA']::peran_pengguna[]);
  return query select p.id, u.email::text, p.nama, p.peran, p.pegawai_id, p.aktif
               from public.pengguna p left join auth.users u on u.id = p.id order by p.nama;
end $function$;
revoke all on function public.daftar_pengguna() from public, anon, authenticated, service_role;
grant execute on function public.daftar_pengguna() to authenticated;

CREATE OR REPLACE FUNCTION public.fitur_bawaan(p_fitur text, p_peran peran_pengguna)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select case when p_fitur like '%\_INPUT' then p_peran in ('ADMIN', 'BENDAHARA')
              else p_peran in ('ADMIN', 'BENDAHARA', 'PPTK', 'KABAG') end
$function$;
revoke all on function public.fitur_bawaan(p_fitur text, p_peran peran_pengguna) from public, anon, authenticated, service_role;
grant execute on function public.fitur_bawaan(p_fitur text, p_peran peran_pengguna) to authenticated;

CREATE OR REPLACE FUNCTION public.fitur_saya()
 RETURNS TABLE(fitur text, izin boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select k.fitur, punya_fitur(k.fitur) from katalog_fitur() k
$function$;
revoke all on function public.fitur_saya() from public, anon, authenticated, service_role;
grant execute on function public.fitur_saya() to authenticated;

CREATE OR REPLACE FUNCTION public.fitur_wajib(p_fitur text)
 RETURNS void
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not punya_fitur(p_fitur) then raise exception 'Anda tidak memiliki akses untuk tindakan ini.'; end if;
end $function$;
revoke all on function public.fitur_wajib(p_fitur text) from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.hapus_a2(p_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform cek_peran(array['ADMIN', 'BENDAHARA']::peran_pengguna[]);
  delete from a2 where id = p_id;
  if not found then raise exception 'A2 tidak ditemukan.'; end if;
end $function$;
revoke all on function public.hapus_a2(p_id bigint) from public, anon, authenticated, service_role;
grant execute on function public.hapus_a2(p_id bigint) to authenticated;

CREATE OR REPLACE FUNCTION public.hapus_apel_hari(p_tanggal date)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare n int;
begin
  perform fitur_wajib('APEL_INPUT');
  delete from apel where tanggal = p_tanggal;
  get diagnostics n = row_count;
  return n;
end $function$;
revoke all on function public.hapus_apel_hari(p_tanggal date) from public, anon, authenticated, service_role;
grant execute on function public.hapus_apel_hari(p_tanggal date) to authenticated;

CREATE OR REPLACE FUNCTION public.hapus_bon(p_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v bon_buku;
begin
  perform cek_peran(array['ADMIN', 'BENDAHARA']::peran_pengguna[]);
  select * into v from bon_buku where id = p_id for update;
  if not found then raise exception 'Catatan bon tidak ditemukan.'; end if;
  if v.jenis = 'BON' and bon_sisa(v.pegawai_id, p_id) < 0 then
    raise exception 'Bon ini tidak dapat dihapus: setoran dan SPJ yang sudah tercatat pada pegawai ini lebih besar daripada bon lainnya.';
  end if;
  delete from bon_buku where id = p_id;      -- baris kas pasangan ikut terhapus
end $function$;
revoke all on function public.hapus_bon(p_id bigint) from public, anon, authenticated, service_role;
grant execute on function public.hapus_bon(p_id bigint) to authenticated;

CREATE OR REPLACE FUNCTION public.hapus_catatan_periksa(p_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c catatan_periksa%rowtype;
begin
  perform fitur_wajib('PERIKSA');
  select * into c from catatan_periksa where id = p_id;
  if not found then raise exception 'Catatan tidak ditemukan.'; end if;
  if not (auth.uid() is null or peran_saya() = 'ADMIN' or (c.dibuat_oleh = auth.uid() and c.status = 'TERBUKA')) then
    raise exception 'Hanya Admin, atau pembuat catatan yang masih terbuka, yang dapat menghapusnya.';
  end if;
  delete from catatan_periksa where id = p_id;
end $function$;
revoke all on function public.hapus_catatan_periksa(p_id bigint) from public, anon, authenticated, service_role;
grant execute on function public.hapus_catatan_periksa(p_id bigint) to authenticated;

CREATE OR REPLACE FUNCTION public.hapus_dokumen(p_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform fitur_wajib('DOKUMEN_INPUT');
  delete from dokumen where id = p_id;
  if not found then raise exception 'Dokumen tidak ditemukan.'; end if;
end $function$;
revoke all on function public.hapus_dokumen(p_id bigint) from public, anon, authenticated, service_role;
grant execute on function public.hapus_dokumen(p_id bigint) to authenticated;

CREATE OR REPLACE FUNCTION public.hapus_indikator(p_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform fitur_wajib('KINERJA_INPUT');
  delete from kinerja_indikator where id = p_id;      -- capaian ikut terhapus
  if not found then raise exception 'Indikator tidak ditemukan.'; end if;
end $function$;
revoke all on function public.hapus_indikator(p_id bigint) from public, anon, authenticated, service_role;
grant execute on function public.hapus_indikator(p_id bigint) to authenticated;

CREATE OR REPLACE FUNCTION public.hapus_kas(p_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v kas_buku;
begin
  perform cek_peran(array['ADMIN', 'BENDAHARA']::peran_pengguna[]);
  select * into v from kas_buku where id = p_id for update;
  if not found then raise exception 'Catatan kas tidak ditemukan.'; end if;
  if v.bon_id is not null or v.a2_id is not null then
    raise exception 'Catatan ini dibuat otomatis dari Buku Bon atau A2. Hapus atau ubah dari sumbernya.';
  end if;
  if v.kelompok_pindah is not null then delete from kas_buku where kelompok_pindah = v.kelompok_pindah; else delete from kas_buku where id = p_id; end if;
end $function$;
revoke all on function public.hapus_kas(p_id bigint) from public, anon, authenticated, service_role;
grant execute on function public.hapus_kas(p_id bigint) to authenticated;

CREATE OR REPLACE FUNCTION public.hapus_lembur(p_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v lembur_kegiatan;
begin
  perform cek_peran(array['ADMIN', 'OPERATOR']::peran_pengguna[]);
  select * into v from lembur_kegiatan where id = p_id for update;
  if not found then raise exception 'Kegiatan lembur tidak ditemukan.'; end if;
  if v.dikunci_pada is not null then
    raise exception 'Kegiatan lembur ini sudah dikunci (SPJ sudah dibuat). Minta Bendahara atau Admin membuka kunci periodenya.';
  end if;
  delete from lembur_kegiatan where id = p_id;
end $function$;
revoke all on function public.hapus_lembur(p_id bigint) from public, anon, authenticated, service_role;
grant execute on function public.hapus_lembur(p_id bigint) to authenticated;

CREATE OR REPLACE FUNCTION public.hapus_pagu(p_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform cek_peran(array['ADMIN']::peran_pengguna[]);
  delete from pagu_dipa where id = p_id;
  if not found then raise exception 'Catatan pagu tidak ditemukan.'; end if;
end $function$;
revoke all on function public.hapus_pagu(p_id bigint) from public, anon, authenticated, service_role;
grant execute on function public.hapus_pagu(p_id bigint) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.hapus_pagu_lembur(p_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform cek_peran(array['ADMIN']::peran_pengguna[]);
  delete from pagu_lembur where id = p_id;
  if not found then raise exception 'Catatan pagu lembur tidak ditemukan.'; end if;
end $function$;
revoke all on function public.hapus_pagu_lembur(p_id bigint) from public, anon, authenticated, service_role;
grant execute on function public.hapus_pagu_lembur(p_id bigint) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.hapus_pagu_rekening(p_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v pagu_rekening; v_sisa bigint; v_a2 bigint;
begin
  perform cek_peran(array['ADMIN']::peran_pengguna[]);
  select * into v from pagu_rekening where id = p_id;
  if not found then raise exception 'Catatan pagu rekening tidak ditemukan.'; end if;
  perform pg_advisory_xact_lock(hashtext('pagu_rekening'), v.tahun);
  v_sisa := pagu_rekening_berlaku(v.tahun, v.sub_bagian_id, v.kode_rekening, p_id);
  select coalesce(sum(bruto), 0) into v_a2 from a2 where tahun = v.tahun and sub_bagian_id = v.sub_bagian_id and kode_rekening = v.kode_rekening;
  if v_sisa is not null and v_sisa < v_a2 then
    raise exception 'Catatan ini tidak dapat dihapus: pagu yang tersisa (%) lebih kecil daripada A2 yang sudah dibuat (%).', rupiah_teks(v_sisa), rupiah_teks(v_a2);
  end if;
  delete from pagu_rekening where id = p_id;
end $function$;
revoke all on function public.hapus_pagu_rekening(p_id bigint) from public, anon, authenticated, service_role;
grant execute on function public.hapus_pagu_rekening(p_id bigint) to authenticated;

CREATE OR REPLACE FUNCTION public.hapus_uang_muka(p_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare u uang_muka%rowtype; k kegiatan%rowtype;
begin
  perform cek_peran(array['ADMIN', 'BENDAHARA']::peran_pengguna[]);
  select * into u from uang_muka where id = p_id for update;
  if not found then raise exception 'Uang muka tidak ditemukan.'; end if;
  select * into k from kegiatan where id = u.kegiatan_id;
  if k.status = 'DICAIRKAN' then raise exception 'Kegiatan sudah Dicairkan; uang muka tidak dapat dihapus.'; end if;
  if u.tgl_perhitungan is not null then raise exception 'Uang muka sudah diperhitungkan. Batalkan perhitungan terlebih dahulu.'; end if;
  delete from uang_muka where id = p_id;
end $function$;
revoke all on function public.hapus_uang_muka(p_id bigint) from public, anon, authenticated, service_role;
grant execute on function public.hapus_uang_muka(p_id bigint) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.hitung_kegiatan(p_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  k kegiatan%rowtype;
  p record;
  r pegawai_riwayat%rowtype;
  v_eselon eselon_t; v_tarif bigint; v_tambah bigint; v_hilang text; v_sppd boolean;
  v_nominal text;
begin
  perform cek_peran(array['ADMIN', 'OPERATOR']::peran_pengguna[]);
  select * into k from kegiatan where id = p_id for update;
  if not found then raise exception 'Kegiatan % tidak ditemukan.', p_id; end if;
  if k.dibekukan_pada is not null then
    raise exception 'Kegiatan sudah dibekukan; angka tidak dihitung ulang (gunakan revisi untuk biaya manual).';
  end if;
  if k.status not in ('DRAFT', 'DIKEMBALIKAN') then
    raise exception 'Kegiatan berstatus % tidak dapat dihitung ulang.', k.status;
  end if;

  perform set_config('sppd.via_fungsi', 'on', true);
  perform perbarui_kode_dn(p_id);
  select * into k from kegiatan where id = p_id;
  v_sppd := (k.jenis = 'SPPD');

  if v_sppd and k.kode_dn is null then
    raise exception 'Pilih minimal satu tujuan sebelum menghitung biaya.';
  end if;

  for p in select * from peserta where kegiatan_id = p_id order by urutan loop
    r := riwayat_pada(p.pegawai_id, k.tgl_berangkat);
    if r.id is null then
      raise exception 'Pegawai id % tidak punya data kepegawaian yang berlaku pada %.', p.pegawai_id, k.tgl_berangkat;
    end if;

    update peserta set
      pegawai_riwayat_id = r.id,
      nama_cetak = r.nama_lengkap,
      nip_cetak = (select nip from pegawai where id = p.pegawai_id),
      golongan_cetak = r.golongan, pangkat_cetak = r.pangkat, jabatan_cetak = r.jabatan,
      sebutan_laporan_cetak = r.sebutan_laporan,
      jenis_cetak = (select jenis from pegawai where id = p.pegawai_id),
      is_kabag_cetak = r.is_kabag,
      eselon_cetak = case when (select jenis from pegawai where id = p.pegawai_id) in ('NON_ASN', 'PPPK')
                          then 'V'::eselon_t else r.eselon end
    where id = p.id;

    if v_sppd then
      v_eselon := case when (select jenis from pegawai where id = p.pegawai_id) in ('NON_ASN', 'PPPK')
                       then 'V'::eselon_t else r.eselon end;

      select string_agg(t.nama, ', ') into v_hilang
      from kegiatan_tujuan kt join tujuan t on t.id = kt.tujuan_id
      where kt.kegiatan_id = p_id
        and not exists (select 1 from tarif_harian th
                        where th.tujuan_id = kt.tujuan_id and th.eselon = v_eselon
                          and th.berlaku_dari <= k.tgl_berangkat
                          and (th.berlaku_sampai is null or th.berlaku_sampai >= k.tgl_berangkat));
      if v_hilang is not null then
        raise exception 'Tarif tidak ditemukan untuk % (eselon %) pada %.', v_hilang, v_eselon, k.tgl_berangkat;
      end if;

      v_tarif := tarif_tujuan(p_id, v_eselon, k.tgl_berangkat);

      if (select jenis from pegawai where id = p.pegawai_id) in ('NON_ASN', 'PPPK')
         and k.kode_dn = 'L'
         and coalesce(nilai_pengaturan('NON_ASN_LUAR_DAERAH_MODE', k.tgl_berangkat), 'ESELON_V') = 'TETAP' then
        v_nominal := nilai_pengaturan('NON_ASN_LUAR_DAERAH_NOMINAL', k.tgl_berangkat);
        if v_nominal is null then
          raise exception 'Pengaturan NON_ASN_LUAR_DAERAH_NOMINAL belum diisi untuk %.', k.tgl_berangkat;
        end if;
        v_tarif := v_nominal::bigint;
      end if;

      v_tambah := case when k.kode_dn = 'D' and k.is_lembur
                       then coalesce(nilai_pengaturan('LEMBUR_DALAM_DAERAH', k.tgl_berangkat)::bigint, 0)
                       else 0 end;

      update peserta set tarif_dasar = v_tarif, tambahan_lembur = v_tambah,
                         harian = (v_tarif + v_tambah) * k.lama_hari
      where id = p.id;
    else
      update peserta set tarif_dasar = 0, tambahan_lembur = 0, harian = 0,
                         transport = 0, inap = 0, kontribusi = 0, representasi = 0
      where id = p.id;
    end if;
  end loop;

  -- kode surat tugas: dari peserta urutan paling awal (urutan 1)
  update kegiatan set kode_surat_tugas =
    case when coalesce((select is_kabag_cetak from peserta where kegiatan_id = p_id order by urutan limit 1), false)
         then '{{KODE_ST_ATASAN}}' else '{{KODE_ST_UNIT}}' end
  where id = p_id;
end $function$;
revoke all on function public.hitung_kegiatan(p_id bigint) from public, anon, authenticated, service_role;
grant execute on function public.hitung_kegiatan(p_id bigint) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.impor_sppd(p_data jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  e jsonb; r jsonb; v_hasil jsonb := '[]'::jsonb; v_id bigint; v_dup bigint; v_status text; v_spj date; k public.kegiatan%rowtype;
begin
  perform public.cek_peran(array['ADMIN']::public.peran_pengguna[]);
  if jsonb_typeof(p_data) is distinct from 'array' then raise exception 'Data impor harus berupa daftar kegiatan.'; end if;
  if jsonb_array_length(p_data) > 100 then raise exception 'Terlalu banyak sekaligus (maksimal 100 kegiatan per permintaan).'; end if;

  for e in select * from jsonb_array_elements(p_data) loop
    begin
      v_status := upper(coalesce(nullif(trim(e ->> 'status'), ''), 'DRAFT'));
      if v_status not in ('DRAFT', 'TERVERIFIKASI', 'DICETAK', 'DICAIRKAN') then
        raise exception 'Status "%" tidak dikenal (gunakan Draft, Terverifikasi, Dicetak, atau Dicairkan).', e ->> 'status';
      end if;
      if nullif(trim(e ->> 'acara'), '') is null then raise exception 'Acara kosong.'; end if;
      if nullif(e ->> 'tgl_berangkat', '') is null or nullif(e ->> 'tgl_kembali', '') is null then raise exception 'Tanggal berangkat/kembali kosong.'; end if;
      if nullif(e ->> 'sub_bagian_id', '') is null then raise exception 'Subbagian kosong.'; end if;
      if coalesce(jsonb_array_length(e -> 'tujuan'), 0) = 0 then raise exception 'Tujuan kosong.'; end if;
      if coalesce(jsonb_array_length(e -> 'peserta'), 0) = 0 then raise exception 'Peserta kosong.'; end if;

      select id into v_dup from public.kegiatan
       where sub_bagian_id = (e ->> 'sub_bagian_id')::bigint and lower(trim(acara)) = lower(trim(e ->> 'acara'))
         and tgl_berangkat = (e ->> 'tgl_berangkat')::date and tgl_kembali = (e ->> 'tgl_kembali')::date
       limit 1;
      if found then
        v_hasil := v_hasil || jsonb_build_array(jsonb_build_object('no', e -> 'no', 'hasil', 'DILEWATI', 'id', v_dup, 'pesan', 'Sudah ada di aplikasi (id ' || v_dup || ').'));
        continue;
      end if;

      r := public.simpan_kegiatan(e);
      v_id := (r ->> 'id')::bigint;

      if v_status <> 'DRAFT' then
        if r ->> 'peringatan' is not null then
          raise exception 'Biaya belum dapat dihitung, jadi tidak bisa berstatus %: %', initcap(v_status), r ->> 'peringatan';
        end if;
        select * into k from public.kegiatan where id = v_id;
        v_spj := coalesce(nullif(e ->> 'tgl_spj', '')::date, k.tgl_kembali);
        if v_spj < k.tgl_kembali then raise exception 'Tanggal SPJ tidak boleh sebelum tanggal kembali.'; end if;
        perform public.beri_nomor_spd(v_id);
        perform set_config('sppd.via_fungsi', 'on', true);
        update public.kegiatan set
               status = v_status::public.status_kegiatan, dalam_revisi = false,
               diajukan_oleh = auth.uid(), diajukan_pada = now(), diverifikasi_oleh = auth.uid(), diverifikasi_pada = now(),
               dibekukan_pada = now(),
               pejabat_spd = public.snapshot_pejabat(k.sub_bagian_id, k.tgl_berangkat),
               pejabat_surat_tugas = public.snapshot_pejabat(k.sub_bagian_id, coalesce(k.tgl_surat_tugas, k.tgl_berangkat)),
               tgl_spj = v_spj, pejabat_spj = public.snapshot_pejabat(k.sub_bagian_id, v_spj)
         where id = v_id;
        insert into public.persetujuan (kegiatan_id, tahap, oleh, peran, keputusan, catatan)
        values (v_id, 'VERIFIKASI', auth.uid(), coalesce(public.peran_saya(), 'ADMIN'), 'SETUJU', 'Diimpor dari Excel');
      end if;

      v_hasil := v_hasil || jsonb_build_array(jsonb_build_object('no', e -> 'no', 'hasil', 'OK', 'id', v_id, 'status', v_status, 'pesan', r ->> 'peringatan'));
    exception when others then
      v_hasil := v_hasil || jsonb_build_array(jsonb_build_object('no', e -> 'no', 'hasil', 'GAGAL', 'pesan', sqlerrm));
    end;
  end loop;

  insert into public.audit_log (user_id, aksi, tabel, baris_id, data_lama, data_baru)
  values (auth.uid(), 'IMPOR_SPPD', 'kegiatan', null, null,
          jsonb_build_object('ok', (select count(*) from jsonb_array_elements(v_hasil) x where x ->> 'hasil' = 'OK'),
                             'dilewati', (select count(*) from jsonb_array_elements(v_hasil) x where x ->> 'hasil' = 'DILEWATI'),
                             'gagal', (select count(*) from jsonb_array_elements(v_hasil) x where x ->> 'hasil' = 'GAGAL')));
  return v_hasil;
end $function$;
revoke all on function public.impor_sppd(p_data jsonb) from public, anon, authenticated, service_role;
grant execute on function public.impor_sppd(p_data jsonb) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.isi_tgl_spj_koreksi(p_id bigint, p_tgl date)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare k kegiatan%rowtype;
begin
  perform cek_peran(array['ADMIN']::peran_pengguna[]);
  select * into k from kegiatan where id = p_id for update;
  if not found then raise exception 'Kegiatan % tidak ditemukan.', p_id; end if;
  if p_tgl < k.tgl_kembali then raise exception 'Tanggal SPJ tidak boleh sebelum tanggal kembali.'; end if;
  perform set_config('sppd.via_fungsi', 'on', true);
  update kegiatan set tgl_spj = p_tgl, pejabat_spj = snapshot_pejabat(k.sub_bagian_id, p_tgl) where id = p_id;
  insert into audit_log (user_id, aksi, tabel, baris_id, data_lama, data_baru)
  values (auth.uid(), 'KOREKSI_TGL_SPJ', 'kegiatan', p_id::text, to_jsonb(k.tgl_spj), to_jsonb(p_tgl));
end $function$;
revoke all on function public.isi_tgl_spj_koreksi(p_id bigint, p_tgl date) from public, anon, authenticated, service_role;
grant execute on function public.isi_tgl_spj_koreksi(p_id bigint, p_tgl date) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.jaga_kegiatan()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
declare via boolean := coalesce(current_setting('sppd.via_fungsi', true), '') = 'on';
begin
  if not via then
    if new.status is distinct from old.status
       or new.dalam_revisi is distinct from old.dalam_revisi
       or new.dibekukan_pada is distinct from old.dibekukan_pada
       or new.pejabat_spd is distinct from old.pejabat_spd
       or new.pejabat_spj is distinct from old.pejabat_spj
       or new.pejabat_surat_tugas is distinct from old.pejabat_surat_tugas
       or new.diajukan_oleh is distinct from old.diajukan_oleh
       or new.diverifikasi_oleh is distinct from old.diverifikasi_oleh
       or new.kode_surat_tugas is distinct from old.kode_surat_tugas then
      raise exception 'Status, pembekuan, dan pejabat hanya dapat diubah lewat fungsi alur (ajukan, verifikasi, dst.).';
    end if;
    -- kolom generated (tahun, lama_hari) belum terhitung di trigger BEFORE, jadi dikecualikan dari perbandingan
    if (to_jsonb(new) - 'no_surat_tugas_urut' - 'diubah_pada' - 'tahun' - 'lama_hari')
       = (to_jsonb(old) - 'no_surat_tugas_urut' - 'diubah_pada' - 'tahun' - 'lama_hari') then
      return new;   -- angka urut surat tugas (dari OPD lain) boleh diisi kapan saja
    end if;
    if old.status not in ('DRAFT', 'DIKEMBALIKAN') then
      raise exception 'Kegiatan berstatus % terkunci. Gunakan revisi_kegiatan() untuk koreksi.', old.status;
    end if;
    if old.dibekukan_pada is not null and (
         new.tgl_berangkat is distinct from old.tgl_berangkat
         or new.tgl_kembali is distinct from old.tgl_kembali
         or new.is_lembur is distinct from old.is_lembur
         or new.sub_bagian_id is distinct from old.sub_bagian_id
         or new.jenis is distinct from old.jenis) then
      raise exception 'Tanggal, lembur, subbagian, dan jenis kegiatan sudah dibekukan.';
    end if;
  end if;
  return new;
end $function$;
revoke all on function public.jaga_kegiatan() from public, anon, authenticated, service_role;
grant execute on function public.jaga_kegiatan() to public, authenticated;

CREATE OR REPLACE FUNCTION public.jaga_kegiatan_hapus()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin
  if old.status <> 'DRAFT' or old.dibekukan_pada is not null or exists (select 1 from peserta where kegiatan_id = old.id and no_spd is not null) then
    raise exception 'Hanya kegiatan Draft tanpa nomor SPD yang dapat dihapus.';
  end if;
  return old;
end $function$;
revoke all on function public.jaga_kegiatan_hapus() from public, anon, authenticated, service_role;
grant execute on function public.jaga_kegiatan_hapus() to public, authenticated;

CREATE OR REPLACE FUNCTION public.jaga_kegiatan_tujuan()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id bigint := case when tg_op = 'DELETE' then old.kegiatan_id else new.kegiatan_id end; k kegiatan%rowtype;
begin
  select * into k from kegiatan where id = v_id;
  if found and coalesce(current_setting('sppd.via_fungsi', true), '') <> 'on' then
    if k.status not in ('DRAFT', 'DIKEMBALIKAN') or k.dibekukan_pada is not null then
      raise exception 'Tujuan kegiatan terkunci (status %).', k.status;
    end if;
  end if;
  return coalesce(new, old);
end $function$;
revoke all on function public.jaga_kegiatan_tujuan() from public, anon, authenticated, service_role;
grant execute on function public.jaga_kegiatan_tujuan() to public, authenticated;

CREATE OR REPLACE FUNCTION public.jaga_peserta()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
declare
  via boolean := coalesce(current_setting('sppd.via_fungsi', true), '') = 'on';
  k kegiatan%rowtype;
  v_id bigint := coalesce(case when tg_op = 'DELETE' then old.kegiatan_id else new.kegiatan_id end, 0);
begin
  select * into k from kegiatan where id = v_id;
  if not found or via then return coalesce(new, old); end if;
  if k.status not in ('DRAFT', 'DIKEMBALIKAN') then
    raise exception 'Peserta kegiatan berstatus % terkunci. Gunakan revisi_kegiatan() untuk koreksi.', k.status;
  end if;
  if k.dibekukan_pada is not null then
    if tg_op in ('INSERT', 'DELETE') then
      raise exception 'Daftar peserta sudah dibekukan; peserta tidak dapat ditambah atau dihapus.';
    end if;
    if new.pegawai_id is distinct from old.pegawai_id or new.urutan is distinct from old.urutan
       or new.pengikut is distinct from old.pengikut
       or new.nama_cetak is distinct from old.nama_cetak or new.nip_cetak is distinct from old.nip_cetak
       or new.golongan_cetak is distinct from old.golongan_cetak or new.pangkat_cetak is distinct from old.pangkat_cetak
       or new.jabatan_cetak is distinct from old.jabatan_cetak or new.eselon_cetak is distinct from old.eselon_cetak
       or new.is_kabag_cetak is distinct from old.is_kabag_cetak
       or new.tarif_dasar is distinct from old.tarif_dasar or new.tambahan_lembur is distinct from old.tambahan_lembur
       or new.harian is distinct from old.harian then
      raise exception 'Data pegawai, tarif, dan uang harian sudah dibekukan; hanya biaya manual yang dapat direvisi.';
    end if;
  end if;
  return coalesce(new, old);
end $function$;
revoke all on function public.jaga_peserta() from public, anon, authenticated, service_role;
grant execute on function public.jaga_peserta() to public, authenticated;

CREATE OR REPLACE FUNCTION public.jaga_verifikasi_sendiri()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.status = 'TERVERIFIKASI' and old.status is distinct from 'TERVERIFIKASI'
     and new.dibuat_oleh is not null and new.dibuat_oleh = auth.uid() and peran_saya() = 'BENDAHARA' then
    raise exception 'Bendahara tidak dapat memverifikasi kegiatan yang ia buat sendiri. Minta PPTK subbagian untuk memverifikasi.';
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.katalog_fitur()
 RETURNS TABLE(fitur text, nama text, keterangan text)
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select * from (values
    ('SPJ_LEMBUR',    'SPJ lembur',                 'Halaman SPJ lembur: rekap, kuitansi, dan dokumen SPJ lembur'),
    ('A2',            'A2 (Kuitansi)',              'Daftar, pembuatan, dan cetak A2 (Tanda Bukti Pengeluaran)'),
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
$function$;
revoke all on function public.katalog_fitur() from public, anon, authenticated, service_role;
grant execute on function public.katalog_fitur() to authenticated;

CREATE OR REPLACE FUNCTION public.kembalikan_kegiatan(p_id bigint, p_catatan text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare k kegiatan%rowtype; v_pg bigint;
begin
  perform cek_peran(array['PPTK', 'BENDAHARA']::peran_pengguna[]);
  if coalesce(trim(p_catatan), '') = '' then raise exception 'Catatan pengembalian wajib diisi.'; end if;
  select * into k from kegiatan where id = p_id for update;
  if not found then raise exception 'Kegiatan % tidak ditemukan.', p_id; end if;
  if k.status <> 'DIAJUKAN' then raise exception 'Hanya kegiatan berstatus Diajukan yang dapat dikembalikan.'; end if;
  v_pg := pegawai_id_saya();
  if v_pg is not null and exists (select 1 from peserta where kegiatan_id = p_id and pegawai_id = v_pg) then
    raise exception 'Pemeriksa tidak boleh menjadi peserta kegiatan yang diperiksanya.';
  end if;
  perform set_config('sppd.via_fungsi', 'on', true);
  update kegiatan set status = 'DIKEMBALIKAN' where id = p_id;
  insert into persetujuan (kegiatan_id, tahap, oleh, peran, keputusan, catatan)
  values (p_id, 'VERIFIKASI', auth.uid(), peran_saya(), 'KEMBALIKAN', p_catatan);
end $function$;
revoke all on function public.kembalikan_kegiatan(p_id bigint, p_catatan text) from public, anon, authenticated, service_role;
grant execute on function public.kembalikan_kegiatan(p_id bigint, p_catatan text) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.kendali_a2_bulanan(p_tahun integer)
 RETURNS TABLE(sub_bagian_id bigint, kode_rekening text, bulan integer, jumlah bigint)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select a.sub_bagian_id, a.kode_rekening, extract(month from a.tanggal)::int, sum(a.bruto)::bigint
  from a2 a
  where a.tahun = p_tahun and punya_fitur('ANGGARAN') and sub_anggaran_boleh(a.sub_bagian_id)
  group by a.sub_bagian_id, a.kode_rekening, extract(month from a.tanggal)::int
$function$;
revoke all on function public.kendali_a2_bulanan(p_tahun integer) from public, anon, authenticated, service_role;
grant execute on function public.kendali_a2_bulanan(p_tahun integer) to authenticated;

CREATE OR REPLACE FUNCTION public.kunci_lembur(p_sub bigint, p_dari date, p_sampai date, p_kunci boolean)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare n int;
begin
  perform cek_peran(array['ADMIN', 'BENDAHARA']::peran_pengguna[]);
  update lembur_kegiatan set dikunci_pada = case when p_kunci then now() else null end
   where sub_bagian_id = p_sub and tanggal between p_dari and p_sampai;
  get diagnostics n = row_count;
  return n;
end $function$;
revoke all on function public.kunci_lembur(p_sub bigint, p_dari date, p_sampai date, p_kunci boolean) from public, anon, authenticated, service_role;
grant execute on function public.kunci_lembur(p_sub bigint, p_dari date, p_sampai date, p_kunci boolean) to authenticated;

CREATE OR REPLACE FUNCTION public.lembur_bentrok(p_sub bigint, p_dari date, p_sampai date)
 RETURNS TABLE(lembur_id bigint, tanggal date, pegawai_id bigint, nama text, acara_sppd text, status_sppd text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select lp.lembur_id, lp.tanggal, lp.pegawai_id, lp.nama_cetak, k.acara, k.status::text
  from lembur_kegiatan lk
  join lembur_peserta lp on lp.lembur_id = lk.id
  join peserta p on p.pegawai_id = lp.pegawai_id
  join kegiatan k on k.id = p.kegiatan_id and k.jenis = 'SPPD' and lp.tanggal between k.tgl_berangkat and k.tgl_kembali
  where peran_saya() is not null and lk.sub_bagian_id = p_sub and lk.tanggal between p_dari and p_sampai
  order by lp.tanggal, lp.nama_cetak
$function$;
revoke all on function public.lembur_bentrok(p_sub bigint, p_dari date, p_sampai date) from public, anon, authenticated, service_role;
grant execute on function public.lembur_bentrok(p_sub bigint, p_dari date, p_sampai date) to authenticated;

CREATE OR REPLACE FUNCTION public.lembur_kelompok(p_jenis jenis_pegawai, p_golongan text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select case when p_jenis = 'PPPK' then 'PPPK'
              when p_jenis = 'NON_ASN' then 'NON_ASN'
              else (regexp_match(upper(btrim(coalesce(p_golongan, ''))), '^(IV|III|II|I)(?![IV])'))[1] end
$function$;
revoke all on function public.lembur_kelompok(p_jenis jenis_pegawai, p_golongan text) from public, anon, authenticated, service_role;
grant execute on function public.lembur_kelompok(p_jenis jenis_pegawai, p_golongan text) to authenticated;

CREATE OR REPLACE FUNCTION public.lembur_tidak_tersedia(p_tanggal date, p_kegiatan bigint DEFAULT NULL::bigint)
 RETURNS TABLE(pegawai_id bigint, alasan text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select p.pegawai_id, 'SPPD: ' || k.acara
  from peserta p join kegiatan k on k.id = p.kegiatan_id
  where peran_saya() is not null and k.jenis = 'SPPD' and p_tanggal between k.tgl_berangkat and k.tgl_kembali
  union all
  select lp.pegawai_id, 'Sudah lembur: ' || lk.acara
  from lembur_peserta lp join lembur_kegiatan lk on lk.id = lp.lembur_id
  where peran_saya() is not null and lp.tanggal = p_tanggal and lk.id is distinct from p_kegiatan
$function$;
revoke all on function public.lembur_tidak_tersedia(p_tanggal date, p_kegiatan bigint) from public, anon, authenticated, service_role;
grant execute on function public.lembur_tidak_tersedia(p_tanggal date, p_kegiatan bigint) to authenticated;

CREATE OR REPLACE FUNCTION public.lingkup_anggaran_saya()
 RETURNS TABLE(lingkup text, sub_ids bigint[])
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_peran text; v_l text;
begin
  select peran::text into v_peran from pengguna where id = auth.uid() and aktif;
  if v_peran is distinct from 'PPTK' then return query select 'SEMUA'::text, '{}'::bigint[]; return; end if;
  select a.lingkup into v_l from lingkup_anggaran a where a.pengguna_id = auth.uid();
  return query select coalesce(v_l, 'SEMUA'), sub_pptk_pengguna(auth.uid());
end $function$;
revoke all on function public.lingkup_anggaran_saya() from public, anon, authenticated, service_role;
grant execute on function public.lingkup_anggaran_saya() to authenticated;

CREATE OR REPLACE FUNCTION public.nilai_pengaturan(p_kunci text, p_tanggal date)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  select nilai from pengaturan_tarif
  where kunci = p_kunci and berlaku_dari <= p_tanggal
    and (berlaku_sampai is null or berlaku_sampai >= p_tanggal)
  order by berlaku_dari desc limit 1
$function$;
revoke all on function public.nilai_pengaturan(p_kunci text, p_tanggal date) from public, anon, authenticated, service_role;
grant execute on function public.nilai_pengaturan(p_kunci text, p_tanggal date) to public, authenticated;

CREATE OR REPLACE FUNCTION public.nomor_a2_berikut(p_tahun integer)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select 'A2-' || lpad((coalesce(max(nullif(substring(no_a2 from '([0-9]+)\s*$'), '')::bigint), 0) + 1)::text, 4, '0')
  from a2 where tahun = p_tahun and peran_saya() is not null
$function$;
revoke all on function public.nomor_a2_berikut(p_tahun integer) from public, anon, authenticated, service_role;
grant execute on function public.nomor_a2_berikut(p_tahun integer) to authenticated;

CREATE OR REPLACE FUNCTION public.pagu_rekening_berlaku(p_tahun integer, p_sub bigint, p_kode text, p_kecuali bigint DEFAULT NULL::bigint)
 RETURNS bigint
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select d.jumlah from pagu_rekening d
   where d.tahun = p_tahun and d.sub_bagian_id = p_sub and d.kode_rekening = btrim(p_kode)
     and d.id is distinct from p_kecuali
   order by d.tanggal desc, d.id desc limit 1
$function$;
revoke all on function public.pagu_rekening_berlaku(p_tahun integer, p_sub bigint, p_kode text, p_kecuali bigint) from public, anon, authenticated, service_role;
grant execute on function public.pagu_rekening_berlaku(p_tahun integer, p_sub bigint, p_kode text, p_kecuali bigint) to authenticated;

CREATE OR REPLACE FUNCTION public.pegawai_id_saya()
 RETURNS bigint
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select pegawai_id from pengguna where id = auth.uid() and aktif
$function$;
revoke all on function public.pegawai_id_saya() from public, anon, authenticated, service_role;
grant execute on function public.pegawai_id_saya() to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.pejabat_pada(p_peran peran_pejabat, p_sub bigint, p_tanggal date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  select jsonb_build_object(
           'peran', pj.peran, 'pegawai_id', pj.pegawai_id,
           'nama', r.nama_lengkap, 'nip', pg.nip, 'golongan', r.golongan,
           'pangkat', r.pangkat, 'jabatan', r.jabatan, 'jabatan_label', pj.jabatan_label)
  from pejabat pj
  join pegawai pg on pg.id = pj.pegawai_id
  left join lateral riwayat_pada(pj.pegawai_id, p_tanggal) r on true
  where pj.peran = p_peran
    and pj.sub_bagian_id is not distinct from (case when p_peran = 'PPTK' then p_sub else null end)
    and pj.berlaku_dari <= p_tanggal and (pj.berlaku_sampai is null or pj.berlaku_sampai >= p_tanggal)
  order by pj.berlaku_dari desc limit 1
$function$;
revoke all on function public.pejabat_pada(p_peran peran_pejabat, p_sub bigint, p_tanggal date) from public, anon, authenticated, service_role;
grant execute on function public.pejabat_pada(p_peran peran_pejabat, p_sub bigint, p_tanggal date) to public, authenticated;

CREATE OR REPLACE FUNCTION public.peran_saya()
 RETURNS peran_pengguna
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select peran from pengguna where id = auth.uid() and aktif
$function$;
revoke all on function public.peran_saya() from public, anon, authenticated, service_role;
grant execute on function public.peran_saya() to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.perbarui_kode_dn(p_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v kode_dn_t;
begin
  select case when count(*) = 0 then null
              when bool_and(t.kode_dn = 'D') then 'D'::kode_dn_t else 'L'::kode_dn_t end
    into v
  from kegiatan_tujuan kt join tujuan t on t.id = kt.tujuan_id
  where kt.kegiatan_id = p_id;
  update kegiatan
     set kode_dn = v,
         is_lembur = case when v = 'L' then false else is_lembur end
   where id = p_id;
end $function$;
revoke all on function public.perbarui_kode_dn(p_id bigint) from public, anon, authenticated, service_role;
grant execute on function public.perbarui_kode_dn(p_id bigint) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.perhitungkan_uang_muka(p_id bigint, p_tgl date, p_disetor bigint DEFAULT 0)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare u uang_muka%rowtype; k kegiatan%rowtype;
begin
  perform cek_peran(array['ADMIN', 'BENDAHARA']::peran_pengguna[]);
  select * into u from uang_muka where id = p_id for update;
  if not found then raise exception 'Uang muka tidak ditemukan.'; end if;
  select * into k from kegiatan where id = u.kegiatan_id;
  if k.status not in ('TERVERIFIKASI', 'DICETAK') then
    raise exception 'Uang muka dihitung setelah kegiatan Terverifikasi dan sebelum Dicairkan (status sekarang: %).', k.status;
  end if;
  if p_tgl is null then raise exception 'Tanggal perhitungan wajib diisi.'; end if;
  if p_tgl < u.tgl_diberikan then raise exception 'Tanggal perhitungan tidak boleh sebelum tanggal uang muka diberikan.'; end if;
  if coalesce(p_disetor, 0) < 0 or coalesce(p_disetor, 0) > u.jumlah then
    raise exception 'Jumlah yang disetor kembali harus antara 0 dan jumlah uang muka (%).', rupiah_teks(u.jumlah);
  end if;
  update uang_muka set tgl_perhitungan = p_tgl, jumlah_disetor = coalesce(p_disetor, 0), diperhitungkan_oleh = auth.uid()
   where id = p_id;
end $function$;
revoke all on function public.perhitungkan_uang_muka(p_id bigint, p_tgl date, p_disetor bigint) from public, anon, authenticated, service_role;
grant execute on function public.perhitungkan_uang_muka(p_id bigint, p_tgl date, p_disetor bigint) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.peringatan_kegiatan(p_id bigint)
 RETURNS text[]
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public'
AS $function$
declare k kegiatan%rowtype; w text[] := '{}'; v text; v_rank_min int; v_rank_1 int;
begin
  select * into k from kegiatan where id = p_id;
  if not found then return w; end if;
  -- peringkat eselon (1 = tertinggi); non-ASN tidak diperhitungkan
  select min(rk), (array_agg(rk order by urutan))[1]
    into v_rank_min, v_rank_1
  from (
    select p.urutan,
           case (select r.eselon from pegawai_riwayat r
                 where r.pegawai_id = p.pegawai_id and r.berlaku_dari <= k.tgl_berangkat
                   and (r.berlaku_sampai is null or r.berlaku_sampai >= k.tgl_berangkat)
                 order by r.berlaku_dari desc limit 1)
             when 'II' then 1 when 'III' then 2 when 'IV' then 3 else 4 end as rk
    from peserta p
    join pegawai g on g.id = p.pegawai_id and g.jenis = 'ASN'
    where p.kegiatan_id = p_id
  ) x;
  if v_rank_min is not null and v_rank_1 is not null and v_rank_min < v_rank_1 then
    w := array_append(w, 'Peserta urutan 1 bukan yang berjabatan/bergolongan tertinggi.');
  end if;
  select string_agg(distinct pg_nama, ', ') into v from (
    select (select nama_lengkap from pegawai_riwayat r where r.pegawai_id = a.pegawai_id
            order by berlaku_dari desc limit 1) as pg_nama
    from peserta a
    join peserta b on b.pegawai_id = a.pegawai_id and b.kegiatan_id <> a.kegiatan_id
    join kegiatan kb on kb.id = b.kegiatan_id
    where a.kegiatan_id = p_id
      and daterange(k.tgl_berangkat, k.tgl_kembali + 1, '[)') && daterange(kb.tgl_berangkat, kb.tgl_kembali + 1, '[)')
  ) s;
  if v is not null then w := array_append(w, ('Peserta bentrok dengan kegiatan lain pada tanggal yang sama: ' || v)); end if;
  if k.no_surat_tugas_urut is null then w := array_append(w, 'Angka urut surat tugas belum diisi.'); end if;
  if k.tgl_surat_tugas is null then w := array_append(w, 'Tanggal surat tugas belum diisi.'); end if;
  if k.no_surat_tugas_urut is not null and k.tgl_surat_tugas is not null and exists (
       select 1 from kegiatan o
       where o.id <> k.id and o.kode_surat_tugas is not distinct from k.kode_surat_tugas
         and o.no_surat_tugas_urut = k.no_surat_tugas_urut
         and date_trunc('month', o.tgl_surat_tugas) = date_trunc('month', k.tgl_surat_tugas)) then
    w := array_append(w, 'Angka urut surat tugas sama dengan kegiatan lain pada kode dan bulan yang sama.');
  end if;
  return w;
end $function$;
revoke all on function public.peringatan_kegiatan(p_id bigint) from public, anon, authenticated, service_role;
grant execute on function public.peringatan_kegiatan(p_id bigint) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.punya_fitur(p_fitur text)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_peran peran_pengguna; v_izin boolean;
begin
  if auth.uid() is null then return true; end if;
  select peran into v_peran from pengguna where id = auth.uid() and aktif;
  if v_peran is null then return false; end if;
  if v_peran = 'ADMIN' then return true; end if;
  select a.izin into v_izin from akses_fitur a where a.pengguna_id = auth.uid() and a.fitur = p_fitur;
  return coalesce(v_izin, fitur_bawaan(p_fitur, v_peran));
end $function$;
revoke all on function public.punya_fitur(p_fitur text) from public, anon, authenticated, service_role;
grant execute on function public.punya_fitur(p_fitur text) to authenticated;

CREATE OR REPLACE FUNCTION public.rekap_a2_bulanan(p_tahun integer)
 RETURNS TABLE(bulan integer, bruto bigint, jumlah integer)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  select m.b, coalesce(sum(x.bruto), 0)::bigint, count(x.id)::int
  from generate_series(1, 12) m(b)
  left join a2 x on x.tahun = p_tahun and extract(month from x.tanggal)::int = m.b and peran_saya() is not null
  group by m.b order by m.b
$function$;
revoke all on function public.rekap_a2_bulanan(p_tahun integer) from public, anon, authenticated, service_role;
grant execute on function public.rekap_a2_bulanan(p_tahun integer) to authenticated;

CREATE OR REPLACE FUNCTION public.rekap_anggaran_bulanan(p_tahun integer)
 RETURNS TABLE(bulan integer, dalam bigint, luar bigint, lembur bigint)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  with m(b) as (select generate_series(1, 12)),
  s as (
    select extract(month from k.tgl_berangkat)::int as b,
           coalesce(sum(p.jumlah) filter (where k.kode_dn = 'D'), 0)::bigint as d,
           coalesce(sum(p.jumlah) filter (where k.kode_dn = 'L'), 0)::bigint as l
    from kegiatan k join peserta p on p.kegiatan_id = k.id
    where k.tahun = p_tahun and k.jenis = 'SPPD' and k.kode_dn is not null
      and k.status in ('DIAJUKAN', 'TERVERIFIKASI', 'DICETAK', 'DICAIRKAN')
    group by 1
  ),
  w as (
    select extract(month from k.tanggal)::int as b, coalesce(sum(p.uang_makan), 0)::bigint as u
    from lembur_kegiatan k join lembur_peserta p on p.lembur_id = k.id
    where k.tahun = p_tahun
    group by 1
  )
  select m.b, coalesce(s.d, 0)::bigint, coalesce(s.l, 0)::bigint, coalesce(w.u, 0)::bigint
  from m left join s on s.b = m.b left join w on w.b = m.b
  order by m.b
$function$;
revoke all on function public.rekap_anggaran_bulanan(p_tahun integer) from public, anon, authenticated, service_role;
grant execute on function public.rekap_anggaran_bulanan(p_tahun integer) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.reset_a2(p_konfirmasi text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v jsonb;
begin
  perform public.cek_peran(array['ADMIN']::public.peran_pengguna[]);
  if p_konfirmasi is distinct from 'RESET A2' then
    raise exception 'Kata konfirmasi salah. Ketik persis: RESET A2';
  end if;
  v := jsonb_build_object('a2', (select count(*) from public.a2), 'kas_dari_a2', (select count(*) from public.kas_buku where a2_id is not null),
                          'catatan_periksa', (select count(*) from public.catatan_periksa where jenis = 'A2'));
  delete from public.a2 where ctid is not null;                                   -- mutasi kas otomatis dari A2 ikut terhapus (on delete cascade)
  delete from public.catatan_periksa where jenis = 'A2';
  perform setval(pg_get_serial_sequence('public.a2', 'id'), 1, false);
  insert into public.audit_log (user_id, aksi, tabel, baris_id, data_lama, data_baru)
  values (auth.uid(), 'RESET_A2', 'a2', null, v, null);
  return v;
end $function$;
revoke all on function public.reset_a2(p_konfirmasi text) from public, anon, authenticated, service_role;
grant execute on function public.reset_a2(p_konfirmasi text) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.reset_bon_kas(p_konfirmasi text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v jsonb;
begin
  perform public.cek_peran(array['ADMIN']::public.peran_pengguna[]);
  if p_konfirmasi is distinct from 'RESET BON' then
    raise exception 'Kata konfirmasi salah. Ketik persis: RESET BON';
  end if;
  v := jsonb_build_object('bon_buku', (select count(*) from public.bon_buku),
                          'kas_buku', (select count(*) from public.kas_buku where a2_id is null),
                          'catatan_periksa', (select count(*) from public.catatan_periksa where jenis = 'BON'));
  delete from public.bon_buku where ctid is not null;                             -- mutasi kas otomatis dari bon ikut terhapus (on delete cascade)
  delete from public.kas_buku where a2_id is null;         -- saldo awal, UP/GU/TU, pindah, dan lain-lain; mutasi kas dari A2 dipertahankan
  delete from public.catatan_periksa where jenis = 'BON';
  perform setval(pg_get_serial_sequence('public.bon_buku', 'id'), 1, false);
  perform setval(pg_get_serial_sequence('public.kas_buku', 'id'), coalesce((select max(id) from public.kas_buku), 0) + 1, false);
  insert into public.audit_log (user_id, aksi, tabel, baris_id, data_lama, data_baru)
  values (auth.uid(), 'RESET_BON_KAS', 'bon_buku', null, v, null);
  return v;
end $function$;
revoke all on function public.reset_bon_kas(p_konfirmasi text) from public, anon, authenticated, service_role;
grant execute on function public.reset_bon_kas(p_konfirmasi text) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.reset_lembur(p_konfirmasi text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v jsonb;
begin
  perform public.cek_peran(array['ADMIN']::public.peran_pengguna[]);
  if p_konfirmasi is distinct from 'RESET LEMBUR' then
    raise exception 'Kata konfirmasi salah. Ketik persis: RESET LEMBUR';
  end if;
  v := jsonb_build_object('lembur', public._hitung('lembur_kegiatan'), 'lembur_peserta', public._hitung('lembur_peserta'),
                          'catatan_periksa', (select count(*) from public.catatan_periksa where jenis = 'LEMBUR'));
  truncate table public.lembur_peserta, public.lembur_kegiatan restart identity;
  delete from public.catatan_periksa where jenis = 'LEMBUR';
  insert into public.audit_log (user_id, aksi, tabel, baris_id, data_lama, data_baru)
  values (auth.uid(), 'RESET_LEMBUR', 'lembur_kegiatan', null, v, null);
  return v;
end $function$;
revoke all on function public.reset_lembur(p_konfirmasi text) from public, anon, authenticated, service_role;
grant execute on function public.reset_lembur(p_konfirmasi text) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.reset_pabrik(p_konfirmasi text, p_hapus_referensi boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v jsonb; t text; r record; i int; n bigint; v_n bigint; v_lain jsonb := '[]'::jsonb;
  v_ref boolean := coalesce(p_hapus_referensi, false);
  v_master text[];
begin
  perform public.cek_peran(array['ADMIN']::public.peran_pengguna[]);
  if p_konfirmasi is distinct from 'RESET PABRIK' then
    raise exception 'Kata konfirmasi salah. Ketik persis: RESET PABRIK';
  end if;
  v := public.ringkasan_data() || jsonb_build_object('hapus_tujuan_dan_tarif', v_ref);

  -- transaksi: SPPD, lembur, A2, bon dan kas, pendukung, catatan pemeriksaan
  truncate table public.lembur_peserta, public.lembur_kegiatan,
                 public.lampiran, public.laporan_agenda, public.laporan_perjalanan, public.riwayat_cetak, public.persetujuan,
                 public.uang_muka, public.peserta, public.kegiatan_tujuan, public.kegiatan, public.penomoran,
                 public.kas_buku, public.bon_buku, public.a2, public.apel, public.kinerja_capaian, public.kinerja_indikator,
                 public.dokumen, public.catatan_periksa restart identity;

  -- master data (DELETE, karena akun pengguna masih menunjuk ke pegawai)
  update public.pengguna set pegawai_id = null where pegawai_id is not null;
  delete from public.pagu_dipa where ctid is not null;
  delete from public.pagu_rekening where ctid is not null;
  if to_regclass('public.pagu_lembur') is not null then execute 'delete from public.pagu_lembur where ctid is not null'; end if;

  -- tabel lain (mis. dari berkas SQL tambahan) yang masih menunjuk ke data master yang akan dihapus
  v_master := array['pegawai', 'pegawai_riwayat', 'sub_bagian', 'pejabat', 'pejabat_kecamatan', 'rekening_subbagian', 'kendaraan', 'pagu_dipa']
              || case when v_ref then array['tujuan', 'tarif_harian'] else array[]::text[] end;
  for i in 1..5 loop
    n := 0;
    for r in
      select distinct cl.relname as nama
        from pg_constraint c
        join pg_class cl  on cl.oid = c.conrelid
        join pg_class ref on ref.oid = c.confrelid
       where c.contype = 'f' and cl.relnamespace = 'public'::regnamespace and ref.relnamespace = 'public'::regnamespace
         and ref.relname = any (v_master) and cl.relname <> all (v_master || array['pengguna'])
    loop
      begin
        execute format('delete from public.%I where ctid is not null', r.nama);
        get diagnostics v_n = row_count;
        n := n + v_n;
        if v_n > 0 and not v_lain @> to_jsonb(r.nama) then v_lain := v_lain || to_jsonb(r.nama); end if;
      exception when foreign_key_violation then null;      -- dicoba lagi pada putaran berikutnya
      end;
    end loop;
    exit when n = 0;
  end loop;

  delete from public.pejabat where ctid is not null;
  delete from public.pejabat_kecamatan where ctid is not null;
  delete from public.pegawai_riwayat where ctid is not null;
  delete from public.pegawai where ctid is not null;
  delete from public.rekening_subbagian where ctid is not null;
  delete from public.kendaraan where ctid is not null;
  delete from public.sub_bagian where ctid is not null;
  if v_ref then
    delete from public.tarif_harian where ctid is not null;
    delete from public.tujuan where ctid is not null;
  end if;

  -- nomor urut kembali ke 1
  foreach t in array array['pagu_dipa', 'pagu_rekening', 'pagu_lembur', 'pejabat', 'pejabat_kecamatan', 'pegawai_riwayat', 'pegawai', 'rekening_subbagian', 'kendaraan', 'sub_bagian'] loop
    if to_regclass('public.' || t) is not null then perform setval(pg_get_serial_sequence('public.' || t, 'id'), 1, false); end if;
  end loop;
  if v_ref then
    perform setval(pg_get_serial_sequence('public.tarif_harian', 'id'), 1, false);
    perform setval(pg_get_serial_sequence('public.tujuan', 'id'), 1, false);
  end if;

  v := v || jsonb_build_object('tabel_lain_dikosongkan', v_lain);
  insert into public.audit_log (user_id, aksi, tabel, baris_id, data_lama, data_baru)
  values (auth.uid(), 'RESET_PABRIK', '*', null, v, null);
  return v;
end $function$;
revoke all on function public.reset_pabrik(p_konfirmasi text, p_hapus_referensi boolean) from public, anon, authenticated, service_role;
grant execute on function public.reset_pabrik(p_konfirmasi text, p_hapus_referensi boolean) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.reset_pagu(p_konfirmasi text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v jsonb;
begin
  perform public.cek_peran(array['ADMIN']::public.peran_pengguna[]);
  if p_konfirmasi is distinct from 'RESET PAGU' then
    raise exception 'Kata konfirmasi salah. Ketik persis: RESET PAGU';
  end if;
  v := jsonb_build_object('pagu', public._hitung('pagu_dipa'), 'pagu_lembur', public._hitung('pagu_lembur'), 'pagu_rekening', public._hitung('pagu_rekening'));
  delete from public.pagu_dipa where ctid is not null;
  delete from public.pagu_rekening where ctid is not null;
  if to_regclass('public.pagu_lembur') is not null then execute 'delete from public.pagu_lembur where ctid is not null'; end if;
  -- riwayat unggahan RKA (menu Upload RKA) menjelaskan pagu yang baru saja dihapus, jadi ikut dihapus; jenjang kegiatan (master data) tetap
  if to_regclass('public.rka_dokumen') is not null then
    v := v || jsonb_build_object('rka_dokumen', public._hitung('rka_dokumen'));
    execute 'delete from public.rka_dokumen where ctid is not null';
  end if;
  perform setval(pg_get_serial_sequence('public.pagu_dipa', 'id'), 1, false);
  perform setval(pg_get_serial_sequence('public.pagu_rekening', 'id'), 1, false);
  if to_regclass('public.pagu_lembur') is not null then perform setval(pg_get_serial_sequence('public.pagu_lembur', 'id'), 1, false); end if;
  insert into public.audit_log (user_id, aksi, tabel, baris_id, data_lama, data_baru)
  values (auth.uid(), 'RESET_PAGU', 'pagu_dipa', null, v, null);
  return v;
end $function$;
revoke all on function public.reset_pagu(p_konfirmasi text) from public, anon, authenticated, service_role;
grant execute on function public.reset_pagu(p_konfirmasi text) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.reset_pendukung(p_konfirmasi text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v jsonb;
begin
  perform public.cek_peran(array['ADMIN']::public.peran_pengguna[]);
  if p_konfirmasi is distinct from 'RESET PENDUKUNG' then
    raise exception 'Kata konfirmasi salah. Ketik persis: RESET PENDUKUNG';
  end if;
  v := jsonb_build_object('apel', public._hitung('apel'), 'kinerja_indikator', public._hitung('kinerja_indikator'),
                          'kinerja_capaian', public._hitung('kinerja_capaian'), 'dokumen', public._hitung('dokumen'));
  truncate table public.kinerja_capaian, public.kinerja_indikator, public.apel, public.dokumen restart identity;
  insert into public.audit_log (user_id, aksi, tabel, baris_id, data_lama, data_baru)
  values (auth.uid(), 'RESET_PENDUKUNG', 'apel', null, v, null);
  return v;
end $function$;
revoke all on function public.reset_pendukung(p_konfirmasi text) from public, anon, authenticated, service_role;
grant execute on function public.reset_pendukung(p_konfirmasi text) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.reset_pengaturan_aplikasi()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform cek_peran(array['ADMIN']::peran_pengguna[]);
  delete from pengaturan_aplikasi where id = 1;
end $function$;
revoke all on function public.reset_pengaturan_aplikasi() from public, anon, authenticated, service_role;
grant execute on function public.reset_pengaturan_aplikasi() to authenticated;

CREATE OR REPLACE FUNCTION public.reset_sppd(p_konfirmasi text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v jsonb;
begin
  perform public.cek_peran(array['ADMIN']::public.peran_pengguna[]);
  if p_konfirmasi is distinct from 'RESET SPPD' then
    raise exception 'Kata konfirmasi salah. Ketik persis: RESET SPPD';
  end if;
  v := jsonb_build_object('kegiatan', public._hitung('kegiatan'), 'peserta', public._hitung('peserta'),
                          'uang_muka', public._hitung('uang_muka'), 'nota_dinas', public._hitung('laporan_perjalanan'),
                          'catatan_periksa', (select count(*) from public.catatan_periksa where jenis = 'SPPD'));
  -- TRUNCATE tidak menjalankan pengaman "hanya Draft yang boleh dihapus"; sengaja, karena ini reset menyeluruh oleh Admin.
  truncate table public.lampiran, public.laporan_agenda, public.laporan_perjalanan, public.riwayat_cetak, public.persetujuan,
                 public.uang_muka, public.peserta, public.kegiatan_tujuan, public.kegiatan, public.penomoran restart identity;
  delete from public.catatan_periksa where jenis = 'SPPD';
  insert into public.audit_log (user_id, aksi, tabel, baris_id, data_lama, data_baru)
  values (auth.uid(), 'RESET_SPPD', 'kegiatan', null, v, null);
  return v;
end $function$;
revoke all on function public.reset_sppd(p_konfirmasi text) from public, anon, authenticated, service_role;
grant execute on function public.reset_sppd(p_konfirmasi text) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.reset_tentang()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not (auth.uid() is null or peran_saya() = 'ADMIN') then raise exception 'Hanya Admin yang dapat mengubah halaman Tentang.'; end if;
  delete from tentang_aplikasi where id = 1;
end $function$;
revoke all on function public.reset_tentang() from public, anon, authenticated, service_role;
grant execute on function public.reset_tentang() to authenticated;

CREATE OR REPLACE FUNCTION public.revisi_kegiatan(p_id bigint, p_alasan text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare k kegiatan%rowtype;
begin
  perform cek_peran(array['ADMIN', 'OPERATOR']::peran_pengguna[]);
  if coalesce(trim(p_alasan), '') = '' then raise exception 'Alasan revisi wajib diisi.'; end if;
  select * into k from kegiatan where id = p_id for update;
  if not found then raise exception 'Kegiatan % tidak ditemukan.', p_id; end if;
  if k.status not in ('TERVERIFIKASI', 'DICETAK', 'DICAIRKAN') then
    raise exception 'Revisi hanya untuk kegiatan yang sudah Terverifikasi.';
  end if;
  if k.status = 'DICAIRKAN' and auth.uid() is not null and peran_saya() <> 'ADMIN' then
    raise exception 'Kegiatan yang sudah Dicairkan hanya dapat direvisi oleh admin.';
  end if;
  perform set_config('sppd.via_fungsi', 'on', true);
  update kegiatan set status = 'DIKEMBALIKAN', dalam_revisi = true where id = p_id;
  insert into persetujuan (kegiatan_id, tahap, oleh, peran, keputusan, catatan)
  values (p_id, 'REVISI', auth.uid(), peran_saya(), 'KEMBALIKAN', p_alasan);
end $function$;
revoke all on function public.revisi_kegiatan(p_id bigint, p_alasan text) from public, anon, authenticated, service_role;
grant execute on function public.revisi_kegiatan(p_id bigint, p_alasan text) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.rincian_bon(p_pegawai bigint, p_tahun integer)
 RETURNS TABLE(tanggal date, jenis text, jumlah bigint, keterangan text, status_spj text, ref_id bigint)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
begin
  if not punya_fitur('BON') then return; end if;
  return query
    select b.tanggal, b.jenis::text, b.jumlah, coalesce(b.keterangan, ''), null::text, b.id
      from bon_buku b where b.pegawai_id = p_pegawai and b.tahun = p_tahun
    union all
    select a.tanggal, 'SPJ'::text, a.bruto, a.no_a2 || ' – ' || a.uraian, a.status_spj, a.id
      from a2 a where a.sumber_bayar = 'BON' and a.bon_pegawai_id = p_pegawai and a.tahun = p_tahun
    order by 1, 2, 6;
end $function$;
revoke all on function public.rincian_bon(p_pegawai bigint, p_tahun integer) from public, anon, authenticated, service_role;
grant execute on function public.rincian_bon(p_pegawai bigint, p_tahun integer) to authenticated;

CREATE OR REPLACE FUNCTION public.ringkasan_apel(p_dari date, p_sampai date)
 RETURNS TABLE(pegawai_id bigint, hadir integer, ijin integer, dl integer, alpha integer, hari_apel integer)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select a.pegawai_id,
         count(*) filter (where a.status = 'HADIR')::int, count(*) filter (where a.status = 'IJIN')::int,
         count(*) filter (where a.status = 'DL')::int,    count(*) filter (where a.status = 'ALPHA')::int,
         (select count(distinct x.tanggal) from apel x where x.tanggal between p_dari and p_sampai)::int
  from apel a
  where (punya_fitur('APEL') or punya_fitur('APEL_INPUT')) and a.tanggal between p_dari and p_sampai
  group by a.pegawai_id
$function$;
revoke all on function public.ringkasan_apel(p_dari date, p_sampai date) from public, anon, authenticated, service_role;
grant execute on function public.ringkasan_apel(p_dari date, p_sampai date) to authenticated;

CREATE OR REPLACE FUNCTION public.ringkasan_bon(p_tahun integer)
 RETURNS TABLE(pegawai_id bigint, saldo_awal bigint, bon bigint, setor bigint, spj bigint, spj_lunas bigint, spj_berkas bigint, sisa bigint)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with b as (
    select x.pegawai_id,
      sum(case when x.tahun < p_tahun then (case x.jenis when 'BON' then x.jumlah else -x.jumlah end) else 0 end) as awal,
      sum(case when x.tahun = p_tahun and x.jenis = 'BON' then x.jumlah else 0 end) as bon,
      sum(case when x.tahun = p_tahun and x.jenis = 'SETOR' then x.jumlah else 0 end) as setor
    from bon_buku x where x.tahun <= p_tahun group by x.pegawai_id
  ), s as (
    select y.bon_pegawai_id as pegawai_id,
      sum(case when y.tahun < p_tahun then y.bruto else 0 end) as awal,
      sum(case when y.tahun = p_tahun then y.bruto else 0 end) as spj,
      sum(case when y.tahun = p_tahun and y.status_spj = 'LUNAS' then y.bruto else 0 end) as lunas,
      sum(case when y.tahun = p_tahun and y.status_spj = 'BERKAS' then y.bruto else 0 end) as berkas
    from a2 y where y.sumber_bayar = 'BON' and y.bon_pegawai_id is not null and y.tahun <= p_tahun group by y.bon_pegawai_id
  )
  select coalesce(b.pegawai_id, s.pegawai_id),
         (coalesce(b.awal, 0) - coalesce(s.awal, 0))::bigint,
         coalesce(b.bon, 0)::bigint, coalesce(b.setor, 0)::bigint,
         coalesce(s.spj, 0)::bigint, coalesce(s.lunas, 0)::bigint, coalesce(s.berkas, 0)::bigint,
         (coalesce(b.awal, 0) - coalesce(s.awal, 0) + coalesce(b.bon, 0) - coalesce(b.setor, 0) - coalesce(s.spj, 0))::bigint
  from b full join s on s.pegawai_id = b.pegawai_id
  where punya_fitur('BON')
  order by 8
$function$;
revoke all on function public.ringkasan_bon(p_tahun integer) from public, anon, authenticated, service_role;
grant execute on function public.ringkasan_bon(p_tahun integer) to authenticated;

CREATE OR REPLACE FUNCTION public.ringkasan_data()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform public.cek_peran(array['ADMIN']::public.peran_pengguna[]);
  return jsonb_build_object(
    'kegiatan',          public._hitung('kegiatan'),
    'peserta',           public._hitung('peserta'),
    'uang_muka',         public._hitung('uang_muka'),
    'lembur',            public._hitung('lembur_kegiatan'),
    'lembur_peserta',    public._hitung('lembur_peserta'),
    'pagu',              public._hitung('pagu_dipa'),
    'pagu_lembur',       public._hitung('pagu_lembur'),
    'pagu_rekening',     public._hitung('pagu_rekening'),
    'rka_dokumen',       public._hitung('rka_dokumen'),
    'a2',                public._hitung('a2'),
    'bon_buku',          public._hitung('bon_buku'),
    'kas_buku',          public._hitung('kas_buku'),
    'apel',              public._hitung('apel'),
    'kinerja_indikator', public._hitung('kinerja_indikator'),
    'kinerja_capaian',   public._hitung('kinerja_capaian'),
    'dokumen',           public._hitung('dokumen'),
    'catatan_periksa',   public._hitung('catatan_periksa'),
    'pegawai',           public._hitung('pegawai'),
    'pejabat',           public._hitung('pejabat'),
    'sub_bagian',        public._hitung('sub_bagian'),
    'rekening',          public._hitung('rekening_subbagian'),
    'kendaraan',         public._hitung('kendaraan'),
    'tujuan',            public._hitung('tujuan'),
    'tarif_harian',      public._hitung('tarif_harian'),
    'pengguna',          public._hitung('pengguna'));
end $function$;
revoke all on function public.ringkasan_data() from public, anon, authenticated, service_role;
grant execute on function public.ringkasan_data() to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.ringkasan_kas(p_tahun integer)
 RETURNS TABLE(saldo_kas_awal bigint, saldo_bank_awal bigint, saldo_kas bigint, saldo_bank bigint, masuk_up bigint, masuk_gu bigint, masuk_tu bigint, masuk_lain bigint, keluar_belanja bigint, keluar_bon bigint, keluar_lain bigint, bon_beredar bigint, spj_berkas bigint, spj_lunas bigint)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
     - coalesce((select sum(a.bruto) from a2 a where a.sumber_bayar = 'BON' and a.tahun <= p_tahun), 0))::bigint,
    coalesce((select sum(a.bruto) from a2 a where a.status_spj = 'BERKAS' and a.tahun <= p_tahun), 0)::bigint,
    coalesce((select sum(a.bruto) from a2 a where a.status_spj = 'LUNAS' and a.tahun = p_tahun), 0)::bigint
  from kas_buku k where k.tahun <= p_tahun;
end $function$;
revoke all on function public.ringkasan_kas(p_tahun integer) from public, anon, authenticated, service_role;
grant execute on function public.ringkasan_kas(p_tahun integer) to authenticated;

CREATE OR REPLACE FUNCTION public.ringkasan_pagu(p_tahun integer)
 RETURNS TABLE(sub_bagian_id bigint, sub_kode text, sub_nama text, jenis kode_dn_t, kode_rekening text, pagu bigint, tanggal date, keterangan text, komitmen bigint, dicairkan bigint, rencana bigint, sisa bigint)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  with j(jenis) as (values ('D'::kode_dn_t), ('L'::kode_dn_t)),
  pg as (
    select distinct on (d.sub_bagian_id, d.jenis) d.sub_bagian_id, d.jenis, d.jumlah, d.tanggal, d.keterangan
    from pagu_dipa d where d.tahun = p_tahun and d.sub_bagian_id is not null
    order by d.sub_bagian_id, d.jenis, d.tanggal desc, d.id desc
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
  select s.id, s.kode, s.nama, j.jenis,
         case when j.jenis = 'D' then rs.kode_rek_dalam else rs.kode_rek_luar end,
         pg.jumlah, pg.tanggal, pg.keterangan,
         coalesce(rl.komitmen, 0)::bigint, coalesce(rl.dicairkan, 0)::bigint, coalesce(rl.rencana, 0)::bigint,
         case when pg.jumlah is null then null else pg.jumlah - coalesce(rl.komitmen, 0) end::bigint
  from sub_bagian s cross join j
  left join pg on pg.sub_bagian_id = s.id and pg.jenis = j.jenis
  left join rl on rl.sub_bagian_id = s.id and rl.jenis = j.jenis
  left join rekening_subbagian rs on rs.sub_bagian_id = s.id and rs.tahun = p_tahun
  order by s.id, j.jenis
$function$;
revoke all on function public.ringkasan_pagu(p_tahun integer) from public, anon, authenticated, service_role;
grant execute on function public.ringkasan_pagu(p_tahun integer) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.ringkasan_pagu_lembur(p_tahun integer)
 RETURNS TABLE(sub_bagian_id bigint, sub_kode text, sub_nama text, kode_rekening text, pagu bigint, tanggal date, keterangan text, terpakai bigint, sudah_spj bigint, belum_spj bigint, jumlah_kegiatan bigint, jumlah_peserta bigint, sisa bigint)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  with pg as (
    select distinct on (d.sub_bagian_id) d.sub_bagian_id, d.jumlah, d.tanggal, d.keterangan
    from pagu_lembur d where d.tahun = p_tahun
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
  select s.id, s.kode, s.nama, rs.kode_rek_lembur,
         pg.jumlah, pg.tanggal, pg.keterangan,
         coalesce(rl.terpakai, 0)::bigint, coalesce(rl.spj, 0)::bigint, (coalesce(rl.terpakai, 0) - coalesce(rl.spj, 0))::bigint,
         coalesce(rl.kegiatan, 0)::bigint, coalesce(rl.orang, 0)::bigint,
         case when pg.jumlah is null then null else pg.jumlah - coalesce(rl.terpakai, 0) end::bigint
  from sub_bagian s
  left join pg on pg.sub_bagian_id = s.id
  left join rl on rl.sub_bagian_id = s.id
  left join rekening_subbagian rs on rs.sub_bagian_id = s.id and rs.tahun = p_tahun
  order by s.id
$function$;
revoke all on function public.ringkasan_pagu_lembur(p_tahun integer) from public, anon, authenticated, service_role;
grant execute on function public.ringkasan_pagu_lembur(p_tahun integer) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.ringkasan_pagu_rekening(p_tahun integer)
 RETURNS TABLE(sub_bagian_id bigint, sub_kode text, sub_nama text, kode_rekening text, uraian text, pagu bigint, tanggal date, keterangan text, jumlah_a2 integer, a2 bigint, sisa bigint)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  with pg as (
    select distinct on (d.sub_bagian_id, d.kode_rekening) d.sub_bagian_id, d.kode_rekening, d.uraian, d.jumlah, d.tanggal, d.keterangan
    from pagu_rekening d where d.tahun = p_tahun
    order by d.sub_bagian_id, d.kode_rekening, d.tanggal desc, d.id desc
  ),
  re as (
    select x.sub_bagian_id, x.kode_rekening, count(*)::int as n, sum(x.bruto)::bigint as total
    from a2 x where x.tahun = p_tahun group by x.sub_bagian_id, x.kode_rekening
  ),
  kunci as (select sub_bagian_id, kode_rekening from pg union select sub_bagian_id, kode_rekening from re)
  select k.sub_bagian_id, s.kode, s.nama, k.kode_rekening, coalesce(pg.uraian, ''),
         pg.jumlah, pg.tanggal, pg.keterangan, coalesce(re.n, 0), coalesce(re.total, 0)::bigint,
         case when pg.jumlah is null then null else pg.jumlah - coalesce(re.total, 0) end::bigint
  from kunci k
  join sub_bagian s on s.id = k.sub_bagian_id
  left join pg on pg.sub_bagian_id = k.sub_bagian_id and pg.kode_rekening = k.kode_rekening
  left join re on re.sub_bagian_id = k.sub_bagian_id and re.kode_rekening = k.kode_rekening
  where peran_saya() is not null
  order by k.kode_rekening, s.id
$function$;
revoke all on function public.ringkasan_pagu_rekening(p_tahun integer) from public, anon, authenticated, service_role;
grant execute on function public.ringkasan_pagu_rekening(p_tahun integer) to authenticated;

CREATE OR REPLACE FUNCTION public.riwayat_pada(p_pegawai bigint, p_tanggal date)
 RETURNS pegawai_riwayat
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  select * from pegawai_riwayat
  where pegawai_id = p_pegawai and berlaku_dari <= p_tanggal
    and (berlaku_sampai is null or berlaku_sampai >= p_tanggal)
  order by berlaku_dari desc limit 1
$function$;
revoke all on function public.riwayat_pada(p_pegawai bigint, p_tanggal date) from public, anon, authenticated, service_role;
grant execute on function public.riwayat_pada(p_pegawai bigint, p_tanggal date) to public, authenticated;

CREATE OR REPLACE FUNCTION public.rupiah_teks(n bigint)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
AS $function$ select 'Rp ' || replace(to_char(coalesce(n, 0), 'FM999,999,999,999,999,999'), ',', '.') $function$;
revoke all on function public.rupiah_teks(n bigint) from public, anon, authenticated, service_role;
grant execute on function public.rupiah_teks(n bigint) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.set_diubah_pada()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin new.diubah_pada := now(); return new; end $function$;
revoke all on function public.set_diubah_pada() from public, anon, authenticated, service_role;
grant execute on function public.set_diubah_pada() to public, authenticated;

CREATE OR REPLACE FUNCTION public.set_tgl_spj(p_id bigint, p_tgl date)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare k kegiatan%rowtype; v jsonb;
begin
  perform cek_peran(array['ADMIN', 'OPERATOR', 'BENDAHARA']::peran_pengguna[]);
  select * into k from kegiatan where id = p_id for update;
  if not found then raise exception 'Kegiatan % tidak ditemukan.', p_id; end if;
  if k.status not in ('TERVERIFIKASI', 'DICETAK') then
    raise exception 'Tanggal SPJ hanya dapat diisi untuk kegiatan Terverifikasi atau Dicetak.';
  end if;
  if p_tgl < k.tgl_kembali then raise exception 'Tanggal SPJ tidak boleh sebelum tanggal kembali.'; end if;
  v := snapshot_pejabat(k.sub_bagian_id, p_tgl);
  if v->'KPA' = 'null'::jsonb or v->'PPTK' = 'null'::jsonb or v->'BENDAHARA' = 'null'::jsonb then
    raise exception 'Data pejabat (KPA, PPTK subbagian, Bendahara) belum lengkap untuk tanggal %.', p_tgl;
  end if;
  perform set_config('sppd.via_fungsi', 'on', true);
  update kegiatan set tgl_spj = p_tgl, pejabat_spj = v where id = p_id;
end $function$;
revoke all on function public.set_tgl_spj(p_id bigint, p_tgl date) from public, anon, authenticated, service_role;
grant execute on function public.set_tgl_spj(p_id bigint, p_tgl date) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.simpan_a2(p_data jsonb)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
begin
  perform cek_peran(array['ADMIN', 'BENDAHARA']::peran_pengguna[]);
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

  perform pg_advisory_xact_lock(hashtext('pagu_rekening'), v_tahun);
  if v_no = '' then v_no := nomor_a2_berikut(v_tahun); end if;
  if exists (select 1 from a2 where tahun = v_tahun and no_a2 = v_no and id is distinct from v_id) then
    raise exception 'Nomor A2 % sudah dipakai pada tahun %.', v_no, v_tahun;
  end if;
  -- penjaga pagu rekening (hanya bila pagu rekening itu sudah diinput)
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
                    sumber_bayar, bon_pegawai_id, status_spj, tgl_lunas, dicatat_oleh)
    values (v_tahun, v_sub, v_no, v_tgl, v_kode, v_uraian, nullif(btrim(p_data ->> 'penerima'), ''), nullif(btrim(p_data ->> 'penerima_alamat'), ''),
            nullif(btrim(p_data ->> 'pejabat_pengadaan'), ''), v_bruto,
            coalesce(nullif(p_data ->> 'pph21', '')::bigint, 0), coalesce(nullif(p_data ->> 'pph22', '')::bigint, 0),
            coalesce(nullif(p_data ->> 'pph23', '')::bigint, 0), coalesce(nullif(p_data ->> 'pph4_2', '')::bigint, 0),
            coalesce(nullif(p_data ->> 'ppn', '')::bigint, 0), coalesce(nullif(p_data ->> 'sspd', '')::bigint, 0),
            coalesce(nullif(p_data ->> 'lain_lain', '')::bigint, 0), nullif(btrim(p_data ->> 'lain_ket'), ''),
            nullif(btrim(p_data ->> 'catatan'), ''), v_sumber, v_bonpeg, v_status, v_lunas, auth.uid())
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
      status_spj = v_status, tgl_lunas = v_lunas, diubah_pada = now()
    where id = v_id;
  end if;
  -- mutasi kas otomatis: hanya A2 yang dibayar dari kas atau bank DAN SPJ-nya sudah lunas (lihat sinkron_kas_a2)
  perform sinkron_kas_a2(v_id);
  return v_id;
end $function$;
revoke all on function public.simpan_a2(p_data jsonb) from public, anon, authenticated, service_role;
grant execute on function public.simpan_a2(p_data jsonb) to authenticated;

CREATE OR REPLACE FUNCTION public.simpan_apel_hari(p_tanggal date, p_data jsonb)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r record; n int := 0; v_st text;
begin
  perform fitur_wajib('APEL_INPUT');
  if p_tanggal is null then raise exception 'Tanggal wajib diisi.'; end if;
  if p_data is null or jsonb_typeof(p_data) <> 'array' or jsonb_array_length(p_data) = 0 then raise exception 'Tidak ada data presensi.'; end if;
  perform pg_advisory_xact_lock(hashtext('apel'), (p_tanggal - date '2000-01-01'));
  for r in select (e ->> 'pegawai_id')::bigint as peg, upper(coalesce(e ->> 'status', '')) as st, nullif(btrim(coalesce(e ->> 'keterangan', '')), '') as ket
             from jsonb_array_elements(p_data) e loop
    v_st := r.st;
    if v_st not in ('HADIR', 'IJIN', 'DL', 'ALPHA') then raise exception 'Status presensi tidak dikenal: %.', v_st; end if;
    if not exists (select 1 from pegawai where id = r.peg) then raise exception 'Pegawai tidak ditemukan (id %).', r.peg; end if;
    insert into apel (tanggal, pegawai_id, status, keterangan, dicatat_oleh)
    values (p_tanggal, r.peg, v_st, r.ket, auth.uid())
    on conflict (tanggal, pegawai_id) do update set status = excluded.status, keterangan = excluded.keterangan,
      dicatat_oleh = auth.uid(), diubah_pada = now();
    n := n + 1;
  end loop;
  return n;
end $function$;
revoke all on function public.simpan_apel_hari(p_tanggal date, p_data jsonb) from public, anon, authenticated, service_role;
grant execute on function public.simpan_apel_hari(p_tanggal date, p_data jsonb) to authenticated;

CREATE OR REPLACE FUNCTION public.simpan_bon(p_data jsonb)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_id    bigint := nullif(p_data ->> 'id', '')::bigint;
  v_tgl   date   := nullif(p_data ->> 'tanggal', '')::date;
  v_peg   bigint := nullif(p_data ->> 'pegawai_id', '')::bigint;
  v_jenis text   := upper(coalesce(nullif(p_data ->> 'jenis', ''), 'BON'));
  v_kat   text   := upper(coalesce(nullif(p_data ->> 'kategori', ''), 'UANG_MUKA'));
  v_akun  text   := upper(coalesce(nullif(p_data ->> 'akun', ''), 'KAS'));
  v_jml   bigint := coalesce(nullif(p_data ->> 'jumlah', '')::bigint, 0);
  v_ket   text   := nullif(btrim(coalesce(p_data ->> 'keterangan', '')), '');
  v_lama  bon_buku;
  v_sisa  bigint;
  v_nama  text;
begin
  perform cek_peran(array['ADMIN', 'BENDAHARA']::peran_pengguna[]);
  if v_tgl is null then raise exception 'Tanggal wajib diisi.'; end if;
  if v_jenis not in ('BON', 'SETOR') then raise exception 'Jenis harus BON atau SETOR.'; end if;
  if v_kat not in ('UANG_MUKA', 'LAINNYA') then raise exception 'Kategori bon tidak dikenal.'; end if;
  if v_akun not in ('KAS', 'BANK') then raise exception 'Akun harus KAS atau BANK.'; end if;
  if v_jml <= 0 then raise exception 'Jumlah harus lebih dari nol.'; end if;
  if v_peg is null or not exists (select 1 from pegawai where id = v_peg) then raise exception 'Pegawai wajib dipilih.'; end if;
  perform pg_advisory_xact_lock(hashtext('bon_buku'), v_peg::int);
  if v_id is not null then
    select * into v_lama from bon_buku where id = v_id for update;
    if not found then raise exception 'Catatan bon tidak ditemukan.'; end if;
    if v_lama.pegawai_id <> v_peg or v_lama.jenis <> v_jenis then
      raise exception 'Pegawai dan jenis catatan tidak dapat diubah. Hapus catatan ini lalu catat ulang.';
    end if;
  end if;
  if v_jenis = 'SETOR' then
    v_sisa := greatest(bon_sisa(v_peg, v_id), 0);
    if v_jml > v_sisa then
      raise exception 'Setoran (%) melebihi sisa bon pegawai ini (%).', rupiah_teks(v_jml), rupiah_teks(v_sisa);
    end if;
  elsif v_id is not null and v_jml < v_lama.jumlah and bon_sisa(v_peg, v_id) + v_jml < 0 then
    raise exception 'Bon tidak dapat dikurangi menjadi %: setoran dan SPJ yang sudah tercatat lebih besar.', rupiah_teks(v_jml);
  end if;
  if v_id is null then
    insert into bon_buku (tahun, tanggal, pegawai_id, jenis, kategori, jumlah, keterangan, dicatat_oleh)
    values (extract(year from v_tgl)::int, v_tgl, v_peg, v_jenis, case when v_jenis = 'BON' then v_kat end, v_jml, v_ket, auth.uid())
    returning id into v_id;
  else
    update bon_buku set tahun = extract(year from v_tgl)::int, tanggal = v_tgl, kategori = case when v_jenis = 'BON' then v_kat end,
      jumlah = v_jml, keterangan = v_ket, diubah_pada = now() where id = v_id;
  end if;
  select coalesce(r.nama_lengkap, '(pegawai)') into v_nama from pegawai p
    left join pegawai_riwayat r on r.pegawai_id = p.id and r.berlaku_dari <= v_tgl and (r.berlaku_sampai is null or r.berlaku_sampai >= v_tgl)
   where p.id = v_peg limit 1;
  delete from kas_buku where bon_id = v_id;
  insert into kas_buku (tahun, tanggal, akun, arah, jenis, jumlah, keterangan, bon_id, dicatat_oleh)
  values (extract(year from v_tgl)::int, v_tgl, v_akun, case v_jenis when 'BON' then 'KELUAR' else 'MASUK' end,
          case v_jenis when 'BON' then 'BON' else 'BON_KEMBALI' end, v_jml,
          case v_jenis when 'BON' then 'Bon ' else 'Setoran bon ' end || coalesce(v_nama, '') || coalesce(' – ' || v_ket, ''), v_id, auth.uid());
  return v_id;
end $function$;
revoke all on function public.simpan_bon(p_data jsonb) from public, anon, authenticated, service_role;
grant execute on function public.simpan_bon(p_data jsonb) to authenticated;

CREATE OR REPLACE FUNCTION public.simpan_capaian(p_indikator bigint, p_data jsonb, p_catatan jsonb DEFAULT '{}'::jsonb)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare k text; v text; n int := 0; v_bln int; v_cat text;
begin
  perform fitur_wajib('KINERJA_INPUT');
  if not exists (select 1 from kinerja_indikator where id = p_indikator) then raise exception 'Indikator tidak ditemukan.'; end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' then raise exception 'Data capaian tidak valid.'; end if;
  for k, v in select key, value from jsonb_each_text(p_data) loop
    v_bln := k::int;
    if v_bln not between 1 and 12 then raise exception 'Bulan % tidak valid.', k; end if;
    v_cat := nullif(btrim(coalesce(p_catatan ->> k, '')), '');
    if v is null or btrim(v) = '' then
      delete from kinerja_capaian where indikator_id = p_indikator and bulan = v_bln;
    else
      insert into kinerja_capaian (indikator_id, bulan, nilai, catatan, diubah_oleh) values (p_indikator, v_bln, v::numeric, v_cat, auth.uid())
      on conflict (indikator_id, bulan) do update set nilai = excluded.nilai, catatan = excluded.catatan, diubah_oleh = auth.uid(), diubah_pada = now();
      n := n + 1;
    end if;
  end loop;
  return n;
end $function$;
revoke all on function public.simpan_capaian(p_indikator bigint, p_data jsonb, p_catatan jsonb) from public, anon, authenticated, service_role;
grant execute on function public.simpan_capaian(p_indikator bigint, p_data jsonb, p_catatan jsonb) to authenticated;

CREATE OR REPLACE FUNCTION public.simpan_dokumen(p_data jsonb)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_id   bigint := nullif(p_data ->> 'id', '')::bigint;
  v_tgl  date   := nullif(p_data ->> 'tanggal', '')::date;
  v_no   text   := nullif(btrim(coalesce(p_data ->> 'nomor', '')), '');
  v_per  text   := btrim(coalesce(p_data ->> 'perihal', ''));
  v_kat  text   := coalesce(nullif(btrim(coalesce(p_data ->> 'kategori', '')), ''), 'Lainnya');
  v_url  text   := nullif(btrim(coalesce(p_data ->> 'tautan', '')), '');
  v_sub  bigint := nullif(p_data ->> 'sub_bagian_id', '')::bigint;
  v_ket  text   := nullif(btrim(coalesce(p_data ->> 'keterangan', '')), '');
begin
  perform fitur_wajib('DOKUMEN_INPUT');
  if v_tgl is null then raise exception 'Tanggal dokumen wajib diisi.'; end if;
  if v_per = '' then raise exception 'Perihal dokumen wajib diisi.'; end if;
  if length(v_kat) > 60 then raise exception 'Kategori terlalu panjang (maksimal 60 karakter).'; end if;
  if v_url is not null and v_url !~* '^https?://' then raise exception 'Tautan harus diawali http:// atau https://.'; end if;
  if v_sub is not null and not exists (select 1 from sub_bagian where id = v_sub) then raise exception 'Subbagian tidak ditemukan.'; end if;
  if v_id is null then
    insert into dokumen (tahun, tanggal, nomor, perihal, kategori, tautan, sub_bagian_id, keterangan, dicatat_oleh)
    values (extract(year from v_tgl)::int, v_tgl, v_no, v_per, v_kat, v_url, v_sub, v_ket, auth.uid()) returning id into v_id;
  else
    update dokumen set tahun = extract(year from v_tgl)::int, tanggal = v_tgl, nomor = v_no, perihal = v_per, kategori = v_kat,
      tautan = v_url, sub_bagian_id = v_sub, keterangan = v_ket, diubah_pada = now() where id = v_id;
    if not found then raise exception 'Dokumen tidak ditemukan.'; end if;
  end if;
  return v_id;
end $function$;
revoke all on function public.simpan_dokumen(p_data jsonb) from public, anon, authenticated, service_role;
grant execute on function public.simpan_dokumen(p_data jsonb) to authenticated;

CREATE OR REPLACE FUNCTION public.simpan_indikator(p_data jsonb)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_id     bigint := nullif(p_data ->> 'id', '')::bigint;
  v_th     int    := coalesce(nullif(p_data ->> 'tahun', '')::int, extract(year from current_date)::int);
  v_nama   text   := btrim(coalesce(p_data ->> 'nama', ''));
  v_sat    text   := nullif(btrim(coalesce(p_data ->> 'satuan', '')), '');
  v_tgt    numeric := nullif(p_data ->> 'target', '')::numeric;
  v_agr    text   := upper(coalesce(nullif(p_data ->> 'agregat', ''), 'JUMLAH'));
  v_sub    bigint := nullif(p_data ->> 'sub_bagian_id', '')::bigint;
  v_ket    text   := nullif(btrim(coalesce(p_data ->> 'keterangan', '')), '');
  v_urut   int    := coalesce(nullif(p_data ->> 'urutan', '')::int, 0);
  v_aktif  boolean := coalesce(nullif(p_data ->> 'aktif', '')::boolean, true);
begin
  perform fitur_wajib('KINERJA_INPUT');
  if v_nama = '' then raise exception 'Nama indikator wajib diisi.'; end if;
  if v_tgt is null or v_tgt < 0 then raise exception 'Target harus berupa angka nol atau lebih.'; end if;
  if v_agr not in ('JUMLAH', 'RATA', 'TERAKHIR') then raise exception 'Cara hitung capaian tidak dikenal.'; end if;
  if v_sub is not null and not exists (select 1 from sub_bagian where id = v_sub) then raise exception 'Subbagian tidak ditemukan.'; end if;
  if v_id is null then
    insert into kinerja_indikator (tahun, urutan, nama, satuan, target, agregat, sub_bagian_id, keterangan, aktif, dicatat_oleh)
    values (v_th, v_urut, v_nama, v_sat, v_tgt, v_agr, v_sub, v_ket, v_aktif, auth.uid()) returning id into v_id;
  else
    update kinerja_indikator set tahun = v_th, urutan = v_urut, nama = v_nama, satuan = v_sat, target = v_tgt, agregat = v_agr,
      sub_bagian_id = v_sub, keterangan = v_ket, aktif = v_aktif, diubah_pada = now() where id = v_id;
    if not found then raise exception 'Indikator tidak ditemukan.'; end if;
  end if;
  return v_id;
end $function$;
revoke all on function public.simpan_indikator(p_data jsonb) from public, anon, authenticated, service_role;
grant execute on function public.simpan_indikator(p_data jsonb) to authenticated;

CREATE OR REPLACE FUNCTION public.simpan_kas(p_data jsonb)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_id    bigint := nullif(p_data ->> 'id', '')::bigint;
  v_tgl   date   := nullif(p_data ->> 'tanggal', '')::date;
  v_jenis text   := upper(coalesce(nullif(p_data ->> 'jenis', ''), ''));
  v_akun  text   := upper(coalesce(nullif(p_data ->> 'akun', ''), 'BANK'));
  v_arah  text   := upper(coalesce(nullif(p_data ->> 'arah', ''), 'MASUK'));
  v_dari  text   := upper(coalesce(nullif(p_data ->> 'dari', ''), 'BANK'));
  v_jml   bigint := coalesce(nullif(p_data ->> 'jumlah', '')::bigint, 0);
  v_ket   text   := nullif(btrim(coalesce(p_data ->> 'keterangan', '')), '');
  v_lama  kas_buku;
  v_grup  uuid;
  v_th    int;
begin
  perform cek_peran(array['ADMIN', 'BENDAHARA']::peran_pengguna[]);
  if v_tgl is null then raise exception 'Tanggal wajib diisi.'; end if;
  if v_jenis not in ('SALDO_AWAL', 'UP', 'GU', 'TU', 'PINDAH', 'BELANJA', 'PAJAK', 'LAIN') then raise exception 'Jenis mutasi tidak dikenal.'; end if;
  if v_jml <= 0 then raise exception 'Jumlah harus lebih dari nol.'; end if;
  if v_akun not in ('KAS', 'BANK') or v_dari not in ('KAS', 'BANK') then raise exception 'Akun harus KAS atau BANK.'; end if;
  v_th := extract(year from v_tgl)::int;
  if v_id is not null then
    select * into v_lama from kas_buku where id = v_id for update;
    if not found then raise exception 'Catatan kas tidak ditemukan.'; end if;
    if v_lama.bon_id is not null or v_lama.a2_id is not null then
      raise exception 'Catatan ini dibuat otomatis dari Buku Bon atau A2. Ubah dari sumbernya.';
    end if;
    if v_lama.kelompok_pindah is not null then delete from kas_buku where kelompok_pindah = v_lama.kelompok_pindah; else delete from kas_buku where id = v_id; end if;
  end if;
  if v_jenis = 'PINDAH' then
    v_grup := gen_random_uuid();
    insert into kas_buku (tahun, tanggal, akun, arah, jenis, jumlah, keterangan, kelompok_pindah, dicatat_oleh)
    values (v_th, v_tgl, v_dari, 'KELUAR', 'PINDAH', v_jml, coalesce(v_ket, case v_dari when 'BANK' then 'Tarik tunai dari bank' else 'Setor tunai ke bank' end), v_grup, auth.uid());
    insert into kas_buku (tahun, tanggal, akun, arah, jenis, jumlah, keterangan, kelompok_pindah, dicatat_oleh)
    values (v_th, v_tgl, case v_dari when 'BANK' then 'KAS' else 'BANK' end, 'MASUK', 'PINDAH', v_jml,
            coalesce(v_ket, case v_dari when 'BANK' then 'Tarik tunai dari bank' else 'Setor tunai ke bank' end), v_grup, auth.uid())
    returning id into v_id;
  else
    if v_jenis in ('SALDO_AWAL', 'UP', 'GU', 'TU') then v_arah := 'MASUK';
    elsif v_jenis in ('BELANJA', 'PAJAK') then v_arah := 'KELUAR';
    elsif v_arah not in ('MASUK', 'KELUAR') then raise exception 'Arah harus MASUK atau KELUAR.'; end if;
    insert into kas_buku (tahun, tanggal, akun, arah, jenis, jumlah, keterangan, dicatat_oleh)
    values (v_th, v_tgl, v_akun, v_arah, v_jenis, v_jml, v_ket, auth.uid()) returning id into v_id;
  end if;
  return v_id;
end $function$;
revoke all on function public.simpan_kas(p_data jsonb) from public, anon, authenticated, service_role;
grant execute on function public.simpan_kas(p_data jsonb) to authenticated;

CREATE OR REPLACE FUNCTION public.simpan_kegiatan(p_data jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_id bigint := nullif(p_data ->> 'id', '')::bigint;
  k public.kegiatan%rowtype;
  v_beku boolean := false;
  v_warn text;
  e jsonb; i int; v_pid bigint[]; v_ada_asn boolean;
begin
  perform public.cek_peran(array['ADMIN', 'OPERATOR']::public.peran_pengguna[]);

  if v_id is null then
    insert into public.kegiatan (jenis, acara, tempat_surat, tgl_berangkat, tgl_kembali, jam_mulai, jam_selesai, is_lembur,
                                 kendaraan_id, sub_bagian_id, dasar_penugasan, tgl_surat_tugas, no_surat_tugas_urut, dibuat_oleh)
    values (coalesce((p_data ->> 'jenis')::public.jenis_kegiatan, 'SPPD'), p_data ->> 'acara', nullif(p_data ->> 'tempat_surat', ''),
            (p_data ->> 'tgl_berangkat')::date, (p_data ->> 'tgl_kembali')::date,
            nullif(p_data ->> 'jam_mulai', '')::time, nullif(p_data ->> 'jam_selesai', '')::time,
            coalesce((p_data ->> 'is_lembur')::boolean, false), nullif(p_data ->> 'kendaraan_id', '')::bigint,
            (p_data ->> 'sub_bagian_id')::bigint, nullif(p_data ->> 'dasar_penugasan', ''),
            coalesce(nullif(p_data ->> 'tgl_surat_tugas', '')::date, (p_data ->> 'tgl_berangkat')::date),
            nullif(p_data ->> 'no_surat_tugas_urut', ''), auth.uid())
    returning id into v_id;
  else
    select * into k from public.kegiatan where id = v_id for update;
    if not found then raise exception 'Kegiatan % tidak ditemukan.', v_id; end if;
    if k.status not in ('DRAFT', 'DIKEMBALIKAN') then
      raise exception 'Kegiatan berstatus % tidak dapat diubah. Gunakan Revisi.', k.status;
    end if;
    v_beku := k.dibekukan_pada is not null;
    if v_beku then
      update public.kegiatan set acara = p_data ->> 'acara', tempat_surat = nullif(p_data ->> 'tempat_surat', ''),
             jam_mulai = nullif(p_data ->> 'jam_mulai', '')::time, jam_selesai = nullif(p_data ->> 'jam_selesai', '')::time,
             kendaraan_id = nullif(p_data ->> 'kendaraan_id', '')::bigint, dasar_penugasan = nullif(p_data ->> 'dasar_penugasan', ''),
             tgl_surat_tugas = coalesce(nullif(p_data ->> 'tgl_surat_tugas', '')::date, tgl_surat_tugas),
             no_surat_tugas_urut = nullif(p_data ->> 'no_surat_tugas_urut', '')
       where id = v_id;
    else
      update public.kegiatan set jenis = coalesce((p_data ->> 'jenis')::public.jenis_kegiatan, jenis), acara = p_data ->> 'acara',
             tempat_surat = nullif(p_data ->> 'tempat_surat', ''),
             tgl_berangkat = (p_data ->> 'tgl_berangkat')::date, tgl_kembali = (p_data ->> 'tgl_kembali')::date,
             jam_mulai = nullif(p_data ->> 'jam_mulai', '')::time, jam_selesai = nullif(p_data ->> 'jam_selesai', '')::time,
             is_lembur = coalesce((p_data ->> 'is_lembur')::boolean, false),
             kendaraan_id = nullif(p_data ->> 'kendaraan_id', '')::bigint, sub_bagian_id = (p_data ->> 'sub_bagian_id')::bigint,
             dasar_penugasan = nullif(p_data ->> 'dasar_penugasan', ''),
             tgl_surat_tugas = coalesce(nullif(p_data ->> 'tgl_surat_tugas', '')::date, tgl_surat_tugas),
             no_surat_tugas_urut = nullif(p_data ->> 'no_surat_tugas_urut', '')
       where id = v_id;
    end if;
  end if;

  if not v_beku then
    -- tujuan: ganti seluruhnya
    delete from public.kegiatan_tujuan where kegiatan_id = v_id;
    i := 0;
    for e in select * from jsonb_array_elements(coalesce(p_data -> 'tujuan', '[]'::jsonb)) loop
      i := i + 1;
      insert into public.kegiatan_tujuan (kegiatan_id, tujuan_id, urutan) values (v_id, (e #>> '{}')::bigint, i);
    end loop;
    perform public.perbarui_kode_dn(v_id);

    -- peserta: hapus yang dibuang, ubah yang ada (biaya manual tetap), tambah yang baru
    select coalesce(array_agg((x ->> 'pegawai_id')::bigint), '{}') into v_pid
      from jsonb_array_elements(coalesce(p_data -> 'peserta', '[]'::jsonb)) x;
    delete from public.peserta where kegiatan_id = v_id and not (pegawai_id = any (v_pid));
    -- urutan sementara besar agar tidak bentrok saat penyusunan ulang
    update public.peserta set urutan = urutan + 1000 where kegiatan_id = v_id;
  end if;

  -- PPPK otomatis menjadi pengikut bila ada ASN pada kegiatan ini (Non-ASN selalu pengikut)
  v_ada_asn := exists (select 1 from jsonb_array_elements(coalesce(p_data -> 'peserta', '[]'::jsonb)) x
                        join public.pegawai g on g.id = (x ->> 'pegawai_id')::bigint where g.jenis = 'ASN');
  i := 0;
  for e in select * from jsonb_array_elements(coalesce(p_data -> 'peserta', '[]'::jsonb)) loop
    i := i + 1;
    if v_beku then
      update public.peserta set transport = coalesce((e ->> 'transport')::bigint, transport), inap = coalesce((e ->> 'inap')::bigint, inap),
             kontribusi = coalesce((e ->> 'kontribusi')::bigint, kontribusi), representasi = coalesce((e ->> 'representasi')::bigint, representasi)
       where kegiatan_id = v_id and pegawai_id = (e ->> 'pegawai_id')::bigint;
    elsif exists (select 1 from public.peserta where kegiatan_id = v_id and pegawai_id = (e ->> 'pegawai_id')::bigint) then
      update public.peserta set urutan = i, pengikut = coalesce((e ->> 'pengikut')::boolean, false) or exists (select 1 from public.pegawai g where g.id = (e ->> 'pegawai_id')::bigint and (g.jenis = 'NON_ASN' or (g.jenis = 'PPPK' and v_ada_asn))),
             transport = coalesce((e ->> 'transport')::bigint, transport), inap = coalesce((e ->> 'inap')::bigint, inap),
             kontribusi = coalesce((e ->> 'kontribusi')::bigint, kontribusi), representasi = coalesce((e ->> 'representasi')::bigint, representasi)
       where kegiatan_id = v_id and pegawai_id = (e ->> 'pegawai_id')::bigint;
    else
      insert into public.peserta (kegiatan_id, pegawai_id, urutan, pengikut, transport, inap, kontribusi, representasi)
      values (v_id, (e ->> 'pegawai_id')::bigint, i, coalesce((e ->> 'pengikut')::boolean, false) or exists (select 1 from public.pegawai g where g.id = (e ->> 'pegawai_id')::bigint and (g.jenis = 'NON_ASN' or (g.jenis = 'PPPK' and v_ada_asn))),
              coalesce((e ->> 'transport')::bigint, 0), coalesce((e ->> 'inap')::bigint, 0),
              coalesce((e ->> 'kontribusi')::bigint, 0), coalesce((e ->> 'representasi')::bigint, 0));
    end if;
  end loop;

  if not v_beku then
    begin
      perform public.hitung_kegiatan(v_id);
    exception when others then
      v_warn := sqlerrm;   -- mis. tarif belum ada / belum ada tujuan: data tetap tersimpan sebagai draft
    end;
  end if;
  return jsonb_build_object('id', v_id, 'peringatan', v_warn);
end $function$;
revoke all on function public.simpan_kegiatan(p_data jsonb) from public, anon, authenticated, service_role;
grant execute on function public.simpan_kegiatan(p_data jsonb) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.simpan_lembur(p_data jsonb)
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
  -- Penjaga pagu DIPA Lembur: penambahan biaya tidak boleh melebihi sisa pagu subbagian (hanya bila pagu sudah diinput)
  v_tahun := extract(year from v_tgl)::int;
  perform pg_advisory_xact_lock(hashtext('pagu_lembur'), (v_tahun * 1000 + (v_sub % 1000)::int));   -- cegah dua simpanan bersamaan sama-sama lolos
  select d.jumlah into v_pagu from pagu_lembur d
   where d.tahun = v_tahun and d.sub_bagian_id = v_sub order by d.tanggal desc, d.id desc limit 1;
  if v_pagu is not null then
    select coalesce(sum(p.uang_makan), 0) into v_ini from lembur_peserta p where p.lembur_id = v_id;
    if v_ini > v_lama_total then   -- menyunting tanpa menambah biaya tetap diizinkan
      select coalesce(sum(p.uang_makan), 0) into v_lain
        from lembur_peserta p join lembur_kegiatan k on k.id = p.lembur_id
       where k.tahun = v_tahun and k.sub_bagian_id = v_sub and k.id <> v_id;
      if v_lain + v_ini > v_pagu then
        select nama into v_sub_nama from sub_bagian where id = v_sub;
        raise exception 'Lembur ditolak: uang makan kegiatan ini (%) melebihi sisa pagu DIPA Lembur % tahun % (pagu %, terpakai %, sisa %). Minta Bendahara memperbarui pagu bila ada perubahan DIPA.',
          rupiah_teks(v_ini), v_sub_nama, v_tahun, rupiah_teks(v_pagu), rupiah_teks(v_lain), rupiah_teks(greatest(v_pagu - v_lain, 0));
      end if;
    end if;
  end if;
  return v_id;
end $function$;
revoke all on function public.simpan_lembur(p_data jsonb) from public, anon, authenticated, service_role;
grant execute on function public.simpan_lembur(p_data jsonb) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.simpan_pagu(p_tahun integer, p_sub_bagian_id bigint, p_jenis kode_dn_t, p_jumlah bigint, p_tanggal date, p_keterangan text)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id bigint;
begin
  perform cek_peran(array['ADMIN', 'BENDAHARA']::peran_pengguna[]);
  if p_tahun is null or p_tahun not between 2000 and 2100 then raise exception 'Tahun anggaran tidak valid.'; end if;
  if p_sub_bagian_id is null or not exists (select 1 from sub_bagian where id = p_sub_bagian_id) then raise exception 'Subbagian wajib dipilih.'; end if;
  if p_jumlah is null or p_jumlah < 0 then raise exception 'Jumlah pagu tidak valid.'; end if;
  if coalesce(trim(p_keterangan), '') = '' then raise exception 'Keterangan wajib diisi (mis. DIPA awal, Perubahan DIPA).'; end if;
  insert into pagu_dipa (tahun, sub_bagian_id, jenis, jumlah, tanggal, keterangan, dicatat_oleh)
  values (p_tahun, p_sub_bagian_id, p_jenis, p_jumlah, coalesce(p_tanggal, current_date), trim(p_keterangan), auth.uid())
  returning id into v_id;
  return v_id;
end $function$;
revoke all on function public.simpan_pagu(p_tahun integer, p_sub_bagian_id bigint, p_jenis kode_dn_t, p_jumlah bigint, p_tanggal date, p_keterangan text) from public, anon, authenticated, service_role;
grant execute on function public.simpan_pagu(p_tahun integer, p_sub_bagian_id bigint, p_jenis kode_dn_t, p_jumlah bigint, p_tanggal date, p_keterangan text) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.simpan_pagu_lembur(p_tahun integer, p_sub_bagian_id bigint, p_jumlah bigint, p_tanggal date, p_keterangan text)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id bigint;
begin
  perform cek_peran(array['ADMIN', 'BENDAHARA']::peran_pengguna[]);
  if p_tahun is null or p_tahun not between 2000 and 2100 then raise exception 'Tahun anggaran tidak valid.'; end if;
  if p_sub_bagian_id is null or not exists (select 1 from sub_bagian where id = p_sub_bagian_id) then raise exception 'Subbagian wajib dipilih.'; end if;
  if p_jumlah is null or p_jumlah < 0 then raise exception 'Jumlah pagu tidak valid.'; end if;
  if coalesce(trim(p_keterangan), '') = '' then raise exception 'Keterangan wajib diisi (mis. DIPA awal, Perubahan DIPA).'; end if;
  insert into pagu_lembur (tahun, sub_bagian_id, jumlah, tanggal, keterangan, dicatat_oleh)
  values (p_tahun, p_sub_bagian_id, p_jumlah, coalesce(p_tanggal, current_date), trim(p_keterangan), auth.uid())
  returning id into v_id;
  return v_id;
end $function$;
revoke all on function public.simpan_pagu_lembur(p_tahun integer, p_sub_bagian_id bigint, p_jumlah bigint, p_tanggal date, p_keterangan text) from public, anon, authenticated, service_role;
grant execute on function public.simpan_pagu_lembur(p_tahun integer, p_sub_bagian_id bigint, p_jumlah bigint, p_tanggal date, p_keterangan text) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.simpan_pagu_rekening(p_tahun integer, p_sub_bagian_id bigint, p_kode_rekening text, p_uraian text, p_jumlah bigint, p_tanggal date, p_keterangan text)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id bigint; v_kode text := btrim(coalesce(p_kode_rekening, '')); v_a2 bigint;
begin
  perform cek_peran(array['ADMIN', 'BENDAHARA']::peran_pengguna[]);
  if p_tahun is null or p_tahun not between 2000 and 2100 then raise exception 'Tahun anggaran tidak valid.'; end if;
  if p_sub_bagian_id is null or not exists (select 1 from sub_bagian where id = p_sub_bagian_id) then raise exception 'Subbagian wajib dipilih.'; end if;
  if v_kode = '' then raise exception 'Kode rekening wajib diisi.'; end if;
  if p_jumlah is null or p_jumlah < 0 then raise exception 'Jumlah pagu tidak valid.'; end if;
  if coalesce(btrim(p_keterangan), '') = '' then raise exception 'Keterangan wajib diisi (mis. DPA awal, Perubahan APBD).'; end if;
  perform pg_advisory_xact_lock(hashtext('pagu_rekening'), p_tahun);
  -- pagu tidak boleh lebih kecil daripada A2 yang sudah dibuat pada rekening itu
  select coalesce(sum(bruto), 0) into v_a2 from a2 where tahun = p_tahun and sub_bagian_id = p_sub_bagian_id and kode_rekening = v_kode;
  if p_jumlah < v_a2 then
    raise exception 'Pagu % lebih kecil daripada A2 yang sudah dibuat pada rekening ini (%). Periksa kembali jumlahnya.', rupiah_teks(p_jumlah), rupiah_teks(v_a2);
  end if;
  insert into pagu_rekening (tahun, sub_bagian_id, kode_rekening, uraian, jumlah, tanggal, keterangan, dicatat_oleh)
  values (p_tahun, p_sub_bagian_id, v_kode, btrim(coalesce(p_uraian, '')), p_jumlah, coalesce(p_tanggal, current_date), btrim(p_keterangan), auth.uid())
  returning id into v_id;
  return v_id;
end $function$;
revoke all on function public.simpan_pagu_rekening(p_tahun integer, p_sub_bagian_id bigint, p_kode_rekening text, p_uraian text, p_jumlah bigint, p_tanggal date, p_keterangan text) from public, anon, authenticated, service_role;
grant execute on function public.simpan_pagu_rekening(p_tahun integer, p_sub_bagian_id bigint, p_kode_rekening text, p_uraian text, p_jumlah bigint, p_tanggal date, p_keterangan text) to authenticated;

CREATE OR REPLACE FUNCTION public.simpan_pengaturan_aplikasi(p_data jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_logo text := nullif(p_data ->> 'logo', '');
begin
  perform cek_peran(array['ADMIN']::peran_pengguna[]);
  if v_logo is not null then
    if v_logo !~ '^data:image/(png|jpeg|jpg|svg\+xml|webp|gif);base64,' then raise exception 'Logo harus berupa gambar PNG, JPG, SVG, WEBP, atau GIF.'; end if;
    if length(v_logo) > 700000 then raise exception 'Gambar logo terlalu besar. Perkecil gambar lalu coba lagi.'; end if;
  end if;
  insert into pengaturan_aplikasi (id, nama_app, subjudul, judul_tab, judul_login, subjudul_login, label_login, logo, diubah_oleh, diubah_pada)
  values (1, left(nullif(btrim(p_data ->> 'nama_app'), ''), 80), left(nullif(btrim(p_data ->> 'subjudul'), ''), 120),
          left(nullif(btrim(p_data ->> 'judul_tab'), ''), 120), left(nullif(btrim(p_data ->> 'judul_login'), ''), 80),
          left(nullif(btrim(p_data ->> 'subjudul_login'), ''), 120), left(nullif(btrim(p_data ->> 'label_login'), ''), 80),
          v_logo, auth.uid(), now())
  on conflict (id) do update set nama_app = excluded.nama_app, subjudul = excluded.subjudul, judul_tab = excluded.judul_tab,
    judul_login = excluded.judul_login, subjudul_login = excluded.subjudul_login, label_login = excluded.label_login,
    logo = excluded.logo, diubah_oleh = auth.uid(), diubah_pada = now();
end $function$;
revoke all on function public.simpan_pengaturan_aplikasi(p_data jsonb) from public, anon, authenticated, service_role;
grant execute on function public.simpan_pengaturan_aplikasi(p_data jsonb) to authenticated;

CREATE OR REPLACE FUNCTION public.simpan_tentang(p_judul text, p_isi text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_judul text := nullif(btrim(coalesce(p_judul, '')), ''); v_isi text := coalesce(p_isi, '');
begin
  if not (auth.uid() is null or peran_saya() = 'ADMIN') then raise exception 'Hanya Admin yang dapat mengubah halaman Tentang.'; end if;
  if length(v_isi) > 20000 then raise exception 'Isi terlalu panjang (maksimal 20.000 karakter).'; end if;
  if length(coalesce(v_judul, '')) > 150 then raise exception 'Judul terlalu panjang (maksimal 150 karakter).'; end if;
  insert into tentang_aplikasi (id, judul, isi, diubah_oleh, diubah_pada) values (1, v_judul, v_isi, auth.uid(), now())
  on conflict (id) do update set judul = excluded.judul, isi = excluded.isi, diubah_oleh = auth.uid(), diubah_pada = now();
end $function$;
revoke all on function public.simpan_tentang(p_judul text, p_isi text) from public, anon, authenticated, service_role;
grant execute on function public.simpan_tentang(p_judul text, p_isi text) to authenticated;

CREATE OR REPLACE FUNCTION public.sinkron_kas_a2(p_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare a record; v_tgl date;
begin
  delete from kas_buku where a2_id = p_id;
  select * into a from a2 where id = p_id;
  if not found then return; end if;
  if a.sumber_bayar in ('KAS', 'BANK') and a.status_spj = 'LUNAS' then
    v_tgl := coalesce(a.tgl_lunas, a.tanggal);
    insert into kas_buku (tahun, tanggal, akun, arah, jenis, jumlah, keterangan, a2_id, dicatat_oleh)
    values (extract(year from v_tgl)::int, v_tgl, a.sumber_bayar, 'KELUAR', 'BELANJA', a.bruto,
            'A2 ' || a.no_a2 || ' – ' || a.uraian || ' (SPJ lunas)', a.id, auth.uid());
  end if;
end $function$;
revoke all on function public.sinkron_kas_a2(p_id bigint) from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.sinkron_kode_dn()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform perbarui_kode_dn(case when tg_op = 'DELETE' then old.kegiatan_id else new.kegiatan_id end);
  return null;
end $function$;
revoke all on function public.sinkron_kode_dn() from public, anon, authenticated, service_role;
grant execute on function public.sinkron_kode_dn() to public, authenticated;

CREATE OR REPLACE FUNCTION public.snapshot_pejabat(p_sub bigint, p_tanggal date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  select jsonb_build_object(
    'tanggal_acuan', p_tanggal,
    'KPA',              pejabat_pada('KPA', null, p_tanggal),
    'PPTK',             pejabat_pada('PPTK', p_sub, p_tanggal),
    'BENDAHARA',        pejabat_pada('BENDAHARA', null, p_tanggal),
    'ASISTEN_ADM_UMUM', pejabat_pada('ASISTEN_ADM_UMUM', null, p_tanggal),
    'SEKDA',            pejabat_pada('SEKDA', null, p_tanggal))
$function$;
revoke all on function public.snapshot_pejabat(p_sub bigint, p_tanggal date) from public, anon, authenticated, service_role;
grant execute on function public.snapshot_pejabat(p_sub bigint, p_tanggal date) to public, authenticated;

CREATE OR REPLACE FUNCTION public.sub_anggaran_boleh(p_sub bigint)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_peran text; v_l text;
begin
  if auth.uid() is null then return true; end if;
  select peran::text into v_peran from pengguna where id = auth.uid() and aktif;
  if v_peran is distinct from 'PPTK' then return true; end if;
  select lingkup into v_l from lingkup_anggaran where pengguna_id = auth.uid();
  if coalesce(v_l, 'SEMUA') <> 'SENDIRI' then return true; end if;
  return p_sub = any (sub_pptk_pengguna(auth.uid()));
end $function$;
revoke all on function public.sub_anggaran_boleh(p_sub bigint) from public, anon, authenticated, service_role;
grant execute on function public.sub_anggaran_boleh(p_sub bigint) to authenticated;

CREATE OR REPLACE FUNCTION public.sub_pptk_pengguna(p_id uuid)
 RETURNS bigint[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(array_agg(distinct pj.sub_bagian_id order by pj.sub_bagian_id), '{}')
  from pejabat pj join pengguna u on u.pegawai_id = pj.pegawai_id
  where u.id = p_id and pj.peran::text = 'PPTK' and pj.sub_bagian_id is not null
    and pj.berlaku_dari <= current_date and (pj.berlaku_sampai is null or pj.berlaku_sampai >= current_date)
$function$;
revoke all on function public.sub_pptk_pengguna(p_id uuid) from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.tandai_dicairkan(p_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare k kegiatan%rowtype;
begin
  perform cek_peran(array['BENDAHARA']::peran_pengguna[]);
  select * into k from kegiatan where id = p_id for update;
  if not found then raise exception 'Kegiatan % tidak ditemukan.', p_id; end if;
  if k.status <> 'DICETAK' then raise exception 'Hanya kegiatan berstatus Dicetak yang dapat dicairkan.'; end if;
  if k.tgl_spj is null then raise exception 'Tanggal SPJ belum diisi.'; end if;
  if coalesce(nilai_pengaturan('LAPORAN_WAJIB_SEBELUM_DICAIRKAN', current_date), 'false') = 'true'
     and not exists (select 1 from laporan_perjalanan where kegiatan_id = p_id and status = 'FINAL') then
    raise exception 'Nota Dinas (laporan perjalanan) belum final.';
  end if;
  perform set_config('sppd.via_fungsi', 'on', true);
  update kegiatan set status = 'DICAIRKAN' where id = p_id;
end $function$;
revoke all on function public.tandai_dicairkan(p_id bigint) from public, anon, authenticated, service_role;
grant execute on function public.tandai_dicairkan(p_id bigint) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.tandai_dicetak(p_id bigint, p_dokumen text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare k kegiatan%rowtype;
begin
  perform cek_peran(array['ADMIN', 'OPERATOR', 'PPTK', 'BENDAHARA', 'KABAG']::peran_pengguna[]);   -- semua pengguna boleh mencetak
  select * into k from kegiatan where id = p_id for update;
  if not found then raise exception 'Kegiatan % tidak ditemukan.', p_id; end if;
  if p_dokumen not in ('SPD', 'KUITANSI', 'RPD', 'REKAP_RPD', 'SURAT_TUGAS', 'NOTA_DINAS') then
    raise exception 'Jenis dokumen % tidak dikenal.', p_dokumen;
  end if;
  if k.jenis = 'SURAT_TUGAS_SAJA' and p_dokumen not in ('SURAT_TUGAS', 'NOTA_DINAS') then
    raise exception 'Kegiatan surat tugas saja hanya punya surat tugas dan nota dinas.';
  end if;
  if p_dokumen = 'SURAT_TUGAS' and k.no_surat_tugas_urut is null then
    raise exception 'Angka urut surat tugas belum diisi.';
  end if;
  if p_dokumen in ('SPD', 'KUITANSI', 'RPD', 'REKAP_RPD') and k.status not in ('TERVERIFIKASI', 'DICETAK', 'DICAIRKAN') then
    raise exception 'Dokumen % baru dapat dicetak setelah kegiatan Terverifikasi.', p_dokumen;
  end if;
  if p_dokumen in ('KUITANSI', 'RPD', 'REKAP_RPD') and k.tgl_spj is null then
    raise exception 'Tanggal SPJ belum diisi.';
  end if;
  insert into riwayat_cetak (kegiatan_id, dokumen, dicetak_oleh) values (p_id, p_dokumen, auth.uid());
  if k.status = 'TERVERIFIKASI' and p_dokumen in ('SPD', 'KUITANSI', 'RPD', 'REKAP_RPD') then
    perform set_config('sppd.via_fungsi', 'on', true);
    update kegiatan set status = 'DICETAK' where id = p_id;
  end if;
end $function$;
revoke all on function public.tandai_dicetak(p_id bigint, p_dokumen text) from public, anon, authenticated, service_role;
grant execute on function public.tandai_dicetak(p_id bigint, p_dokumen text) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.tandai_spj(p_ids bigint[], p_status text, p_tanggal date DEFAULT NULL::date)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_status text := upper(coalesce(p_status, '')); v_n int;
begin
  perform cek_peran(array['ADMIN', 'BENDAHARA']::peran_pengguna[]);
  if v_status not in ('BERKAS', 'LUNAS') then raise exception 'Status SPJ harus BERKAS atau LUNAS.'; end if;
  if p_ids is null or array_length(p_ids, 1) is null then raise exception 'Pilih minimal satu A2.'; end if;
  update a2 set status_spj = v_status, tgl_lunas = case when v_status = 'LUNAS' then coalesce(p_tanggal, current_date) end, diubah_pada = now()
   where id = any (p_ids);
  get diagnostics v_n = row_count;
  perform sinkron_kas_a2(x) from unnest(p_ids) x;
  return v_n;
end $function$;
revoke all on function public.tandai_spj(p_ids bigint[], p_status text, p_tanggal date) from public, anon, authenticated, service_role;
grant execute on function public.tandai_spj(p_ids bigint[], p_status text, p_tanggal date) to authenticated;

CREATE OR REPLACE FUNCTION public.tarif_tujuan(p_kegiatan bigint, p_eselon eselon_t, p_tanggal date)
 RETURNS bigint
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  select max(th.nominal)
  from kegiatan_tujuan kt
  join tarif_harian th on th.tujuan_id = kt.tujuan_id and th.eselon = p_eselon
       and th.berlaku_dari <= p_tanggal and (th.berlaku_sampai is null or th.berlaku_sampai >= p_tanggal)
  where kt.kegiatan_id = p_kegiatan
$function$;
revoke all on function public.tarif_tujuan(p_kegiatan bigint, p_eselon eselon_t, p_tanggal date) from public, anon, authenticated, service_role;
grant execute on function public.tarif_tujuan(p_kegiatan bigint, p_eselon eselon_t, p_tanggal date) to public, authenticated;

CREATE OR REPLACE FUNCTION public.total_biaya_kegiatan(p_id bigint)
 RETURNS bigint
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(sum(jumlah), 0)::bigint from peserta where kegiatan_id = p_id
$function$;
revoke all on function public.total_biaya_kegiatan(p_id bigint) from public, anon, authenticated, service_role;
grant execute on function public.total_biaya_kegiatan(p_id bigint) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.ubah_status_catatan(p_id bigint, p_status text, p_teks text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c catatan_periksa%rowtype; v_pemeriksa boolean; v_teks text := nullif(btrim(coalesce(p_teks, '')), ''); v_stempel text;
begin
  if p_status is null or p_status not in ('TERBUKA', 'DIPERBAIKI', 'SELESAI') then raise exception 'Status tidak dikenal.'; end if;
  if v_teks is not null and length(v_teks) > 1000 then raise exception 'Teks terlalu panjang (maksimal 1000 karakter).'; end if;
  select * into c from catatan_periksa where id = p_id for update;
  if not found then raise exception 'Catatan tidak ditemukan.'; end if;
  v_pemeriksa := punya_fitur('PERIKSA');
  v_stempel := to_char(now() at time zone 'Asia/Jakarta', 'DD/MM/YYYY');

  if p_status = 'DIPERBAIKI' then
    if not (v_pemeriksa or c.pemilik = auth.uid()) then raise exception 'Anda tidak berhak mengubah catatan ini.'; end if;
    if c.status <> 'TERBUKA' then raise exception 'Catatan ini tidak sedang terbuka.'; end if;
    update catatan_periksa set status = 'DIPERBAIKI', diperbaiki_oleh = auth.uid(), diperbaiki_pada = now(),
      balasan = case when v_teks is null then balasan else coalesce(balasan || E'\n', '') || '[' || v_stempel || '] ' || v_teks end
    where id = p_id;
  elsif p_status = 'SELESAI' then
    if not v_pemeriksa then raise exception 'Anda tidak memiliki akses untuk tindakan ini.'; end if;
    if c.status = 'SELESAI' then raise exception 'Catatan ini sudah selesai.'; end if;
    update catatan_periksa set status = 'SELESAI', selesai_oleh = auth.uid(), selesai_pada = now() where id = p_id;
  else
    if not v_pemeriksa then raise exception 'Anda tidak memiliki akses untuk tindakan ini.'; end if;
    if c.status = 'TERBUKA' then raise exception 'Catatan ini sudah terbuka.'; end if;
    if v_teks is null then raise exception 'Tulis alasan membuka kembali catatan.'; end if;
    update catatan_periksa set status = 'TERBUKA', selesai_oleh = null, selesai_pada = null,
      catatan = catatan || E'\n[' || v_stempel || ' · dibuka kembali] ' || v_teks
    where id = p_id;
  end if;
end $function$;
revoke all on function public.ubah_status_catatan(p_id bigint, p_status text, p_teks text) from public, anon, authenticated, service_role;
grant execute on function public.ubah_status_catatan(p_id bigint, p_status text, p_teks text) to authenticated;

CREATE OR REPLACE FUNCTION public.ubah_uang_muka(p_id bigint, p_pegawai_id bigint, p_jumlah bigint, p_tgl date, p_keterangan text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare u uang_muka%rowtype; k kegiatan%rowtype; v_lain bigint;
begin
  perform cek_peran(array['ADMIN', 'BENDAHARA']::peran_pengguna[]);
  select * into u from uang_muka where id = p_id for update;
  if not found then raise exception 'Uang muka tidak ditemukan.'; end if;
  select * into k from kegiatan where id = u.kegiatan_id;
  if k.status = 'DICAIRKAN' then raise exception 'Kegiatan sudah Dicairkan; uang muka tidak dapat diubah.'; end if;
  if u.tgl_perhitungan is not null then raise exception 'Uang muka sudah diperhitungkan. Batalkan perhitungan terlebih dahulu.'; end if;
  if p_jumlah is null or p_jumlah <= 0 then raise exception 'Jumlah uang muka harus lebih dari nol.'; end if;
  if p_tgl is null then raise exception 'Tanggal pemberian uang muka wajib diisi.'; end if;
  select coalesce(sum(jumlah), 0) into v_lain from uang_muka where kegiatan_id = u.kegiatan_id and id <> p_id;
  if v_lain + p_jumlah > total_biaya_kegiatan(u.kegiatan_id) then
    raise exception 'Total uang muka (%) tidak boleh melebihi total biaya kegiatan (%).',
      rupiah_teks(v_lain + p_jumlah), rupiah_teks(total_biaya_kegiatan(u.kegiatan_id));
  end if;
  if p_pegawai_id is not null and not exists (select 1 from peserta where kegiatan_id = u.kegiatan_id and pegawai_id = p_pegawai_id) then
    raise exception 'Penerima uang muka harus salah satu peserta kegiatan ini.';
  end if;
  update uang_muka set pegawai_id = p_pegawai_id, jumlah = p_jumlah, tgl_diberikan = p_tgl, keterangan = nullif(trim(p_keterangan), '')
   where id = p_id;
end $function$;
revoke all on function public.ubah_uang_muka(p_id bigint, p_pegawai_id bigint, p_jumlah bigint, p_tgl date, p_keterangan text) from public, anon, authenticated, service_role;
grant execute on function public.ubah_uang_muka(p_id bigint, p_pegawai_id bigint, p_jumlah bigint, p_tgl date, p_keterangan text) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.verifikasi_kegiatan(p_id bigint, p_catatan text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare k kegiatan%rowtype; v_pg bigint; v_peran peran_pengguna; v_spd jsonb; v_st jsonb;
begin
  perform cek_peran(array['PPTK', 'BENDAHARA']::peran_pengguna[]);
  select * into k from kegiatan where id = p_id for update;
  if not found then raise exception 'Kegiatan % tidak ditemukan.', p_id; end if;
  if k.status <> 'DIAJUKAN' then raise exception 'Hanya kegiatan berstatus Diajukan yang dapat diverifikasi.'; end if;

  v_pg := pegawai_id_saya(); v_peran := peran_saya();
  -- Pemverifikasi (PPTK/Bendahara) BOLEH ikut sebagai peserta; keikutsertaan dicatat di riwayat persetujuan.
  if v_pg is not null and exists (select 1 from peserta where kegiatan_id = p_id and pegawai_id = v_pg) then
    p_catatan := trim(both ' ' from coalesce(p_catatan, '') || ' [Pemverifikasi ikut sebagai peserta kegiatan]');
  end if;
  if v_peran = 'PPTK' and not exists (
       select 1 from pejabat where peran = 'PPTK' and pegawai_id = v_pg and sub_bagian_id = k.sub_bagian_id
          and berlaku_dari <= current_date and (berlaku_sampai is null or berlaku_sampai >= current_date)) then
    raise exception 'Anda bukan PPTK untuk subbagian kegiatan ini.';
  end if;

  v_spd := coalesce(k.pejabat_spd, snapshot_pejabat(k.sub_bagian_id, k.tgl_berangkat));
  v_st  := coalesce(k.pejabat_surat_tugas,
                    snapshot_pejabat(k.sub_bagian_id, coalesce(k.tgl_surat_tugas, k.tgl_berangkat)));
  if v_spd->'KPA' = 'null'::jsonb or v_spd->'PPTK' = 'null'::jsonb or v_spd->'BENDAHARA' = 'null'::jsonb then
    raise exception 'Data pejabat (KPA, PPTK subbagian, Bendahara) belum lengkap untuk tanggal %.', k.tgl_berangkat;
  end if;

  perform set_config('sppd.via_fungsi', 'on', true);
  update kegiatan set status = 'TERVERIFIKASI', diverifikasi_oleh = auth.uid(), diverifikasi_pada = now(),
         dibekukan_pada = coalesce(dibekukan_pada, now()), dalam_revisi = false,
         pejabat_spd = v_spd, pejabat_surat_tugas = v_st
   where id = p_id;
  insert into persetujuan (kegiatan_id, tahap, oleh, peran, keputusan, catatan)
  values (p_id, 'VERIFIKASI', auth.uid(), v_peran, 'SETUJU', p_catatan);
end $function$;
revoke all on function public.verifikasi_kegiatan(p_id bigint, p_catatan text) from public, anon, authenticated, service_role;
grant execute on function public.verifikasi_kegiatan(p_id bigint, p_catatan text) to authenticated, service_role;


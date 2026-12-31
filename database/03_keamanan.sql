-- =====================================================================
-- 03_keamanan.sql  -  Trigger, tampilan (view), Row Level Security, kebijakan akses, dan hak tabel. Aman dijalankan berulang.
-- =====================================================================
set client_min_messages = warning;

-- Tampilan
drop view if exists public.v_rekap_bulanan, public.v_uang_muka_kegiatan, public.v_spd_ganda, public.v_rekap_peserta, public.v_bentrok_peserta;   -- semua tampilan dihapus sekaligus agar aman diulang
create view public.v_bentrok_peserta with (security_invoker=on) as
 SELECT a.pegawai_id,
    ( SELECT r.nama_lengkap
           FROM pegawai_riwayat r
          WHERE (r.pegawai_id = a.pegawai_id)
          ORDER BY r.berlaku_dari DESC
         LIMIT 1) AS nama,
    ka.id AS kegiatan_a,
    ka.acara AS acara_a,
    kb.id AS kegiatan_b,
    kb.acara AS acara_b,
    GREATEST(ka.tgl_berangkat, kb.tgl_berangkat) AS mulai_bentrok,
    LEAST(ka.tgl_kembali, kb.tgl_kembali) AS akhir_bentrok
   FROM (((peserta a
     JOIN kegiatan ka ON ((ka.id = a.kegiatan_id)))
     JOIN peserta b ON (((b.pegawai_id = a.pegawai_id) AND (b.kegiatan_id > a.kegiatan_id))))
     JOIN kegiatan kb ON ((kb.id = b.kegiatan_id)))
  WHERE (daterange(ka.tgl_berangkat, (ka.tgl_kembali + 1), '[)'::text) && daterange(kb.tgl_berangkat, (kb.tgl_kembali + 1), '[)'::text));
create view public.v_rekap_peserta with (security_invoker=on) as
 SELECT k.id AS kegiatan_id,
    k.tahun,
    (date_trunc('month'::text, (k.tgl_berangkat)::timestamp with time zone))::date AS bulan,
    k.acara,
    k.jenis,
    k.kode_dn,
    sb.kode AS subbag,
    k.status,
    k.tgl_berangkat,
    k.tgl_kembali,
    k.lama_hari,
    k.tgl_spj,
    ( SELECT string_agg(t.nama, ', '::text ORDER BY kt.urutan) AS string_agg
           FROM (kegiatan_tujuan kt
             JOIN tujuan t ON ((t.id = kt.tujuan_id)))
          WHERE (kt.kegiatan_id = k.id)) AS tujuan,
    p.urutan,
    p.no_spd,
    p.nama_cetak,
    p.nip_cetak,
    p.golongan_cetak,
    p.eselon_cetak,
    p.tarif_dasar,
    p.tambahan_lembur,
    p.harian,
    p.transport,
    p.inap,
    p.kontribusi,
    p.representasi,
    p.jumlah
   FROM ((kegiatan k
     JOIN sub_bagian sb ON ((sb.id = k.sub_bagian_id)))
     JOIN peserta p ON ((p.kegiatan_id = k.id)));
create view public.v_spd_ganda with (security_invoker=on) as
 SELECT tahun_spd,
    no_spd,
    count(*) AS jumlah,
    array_agg(DISTINCT kegiatan_id ORDER BY kegiatan_id) AS kegiatan_ids
   FROM peserta
  WHERE (no_spd IS NOT NULL)
  GROUP BY tahun_spd, no_spd
 HAVING (count(*) > 1);
create view public.v_uang_muka_kegiatan with (security_invoker=on) as
 SELECT k.id AS kegiatan_id,
    k.tahun,
    k.acara,
    k.tgl_berangkat,
    k.status,
    k.kode_dn,
    (( SELECT COALESCE(sum(p.jumlah), (0)::numeric) AS "coalesce"
           FROM peserta p
          WHERE (p.kegiatan_id = k.id)))::bigint AS total_biaya,
    um.jumlah_muka,
    um.jumlah_disetor,
    um.belum_dihitung,
    um.jumlah_baris
   FROM (kegiatan k
     JOIN ( SELECT uang_muka.kegiatan_id,
            (sum(uang_muka.jumlah))::bigint AS jumlah_muka,
            (sum(uang_muka.jumlah_disetor))::bigint AS jumlah_disetor,
            (count(*) FILTER (WHERE (uang_muka.tgl_perhitungan IS NULL)))::integer AS belum_dihitung,
            (count(*))::integer AS jumlah_baris
           FROM uang_muka
          GROUP BY uang_muka.kegiatan_id) um ON ((um.kegiatan_id = k.id)));
create view public.v_rekap_bulanan with (security_invoker=on) as
 SELECT tahun,
    bulan,
    kode_dn,
    subbag,
    count(DISTINCT kegiatan_id) AS jumlah_kegiatan,
    count(*) AS jumlah_peserta,
    sum(harian) AS total_harian,
    sum(transport) AS total_transport,
    sum(inap) AS total_inap,
    sum(kontribusi) AS total_kontribusi,
    sum(representasi) AS total_representasi,
    sum(jumlah) AS total
   FROM v_rekap_peserta
  GROUP BY tahun, bulan, kode_dn, subbag;

-- Trigger
drop trigger if exists trg_audit on public.a2;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.a2 FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_audit on public.akses_fitur;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.akses_fitur FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_audit on public.bon_buku;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.bon_buku FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_audit on public.catatan_periksa;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.catatan_periksa FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_audit on public.dokumen;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.dokumen FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_audit on public.istilah;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.istilah FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_audit on public.kas_buku;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.kas_buku FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_audit on public.kegiatan;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.kegiatan FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_cek_pagu on public.kegiatan;
CREATE TRIGGER trg_cek_pagu BEFORE UPDATE OF status ON public.kegiatan FOR EACH ROW WHEN (((new.status = 'DIAJUKAN'::status_kegiatan) AND (old.status IS DISTINCT FROM 'DIAJUKAN'::status_kegiatan))) EXECUTE FUNCTION cek_pagu_saat_ajukan();
drop trigger if exists trg_cek_uang_muka on public.kegiatan;
CREATE TRIGGER trg_cek_uang_muka BEFORE UPDATE OF status ON public.kegiatan FOR EACH ROW WHEN (((new.status = 'DICAIRKAN'::status_kegiatan) AND (old.status IS DISTINCT FROM 'DICAIRKAN'::status_kegiatan))) EXECUTE FUNCTION cek_uang_muka_saat_cair();
drop trigger if exists trg_jaga_kegiatan on public.kegiatan;
CREATE TRIGGER trg_jaga_kegiatan BEFORE UPDATE ON public.kegiatan FOR EACH ROW EXECUTE FUNCTION jaga_kegiatan();
drop trigger if exists trg_jaga_kegiatan_hapus on public.kegiatan;
CREATE TRIGGER trg_jaga_kegiatan_hapus BEFORE DELETE ON public.kegiatan FOR EACH ROW EXECUTE FUNCTION jaga_kegiatan_hapus();
drop trigger if exists trg_jaga_verifikasi_sendiri on public.kegiatan;
CREATE TRIGGER trg_jaga_verifikasi_sendiri BEFORE UPDATE OF status ON public.kegiatan FOR EACH ROW EXECUTE FUNCTION jaga_verifikasi_sendiri();
drop trigger if exists trg_kegiatan_diubah on public.kegiatan;
CREATE TRIGGER trg_kegiatan_diubah BEFORE UPDATE ON public.kegiatan FOR EACH ROW EXECUTE FUNCTION set_diubah_pada();
drop trigger if exists trg_audit on public.kegiatan_tujuan;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.kegiatan_tujuan FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_jaga_kegiatan_tujuan on public.kegiatan_tujuan;
CREATE TRIGGER trg_jaga_kegiatan_tujuan BEFORE INSERT OR DELETE OR UPDATE ON public.kegiatan_tujuan FOR EACH ROW EXECUTE FUNCTION jaga_kegiatan_tujuan();
drop trigger if exists trg_sinkron_kode_dn on public.kegiatan_tujuan;
CREATE TRIGGER trg_sinkron_kode_dn AFTER INSERT OR DELETE OR UPDATE ON public.kegiatan_tujuan FOR EACH ROW EXECUTE FUNCTION sinkron_kode_dn();
drop trigger if exists trg_audit on public.kinerja_capaian;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.kinerja_capaian FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_audit on public.kinerja_indikator;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.kinerja_indikator FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_audit on public.laporan_perjalanan;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.laporan_perjalanan FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_laporan_diubah on public.laporan_perjalanan;
CREATE TRIGGER trg_laporan_diubah BEFORE UPDATE ON public.laporan_perjalanan FOR EACH ROW EXECUTE FUNCTION set_diubah_pada();
drop trigger if exists trg_audit on public.lembur_kegiatan;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.lembur_kegiatan FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_audit on public.lembur_tarif;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.lembur_tarif FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_audit on public.lingkup_anggaran;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.lingkup_anggaran FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_audit on public.pagu_dipa;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.pagu_dipa FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_audit on public.pagu_lembur;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.pagu_lembur FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_audit on public.pagu_rekening;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.pagu_rekening FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_audit on public.pegawai;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.pegawai FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_audit on public.pegawai_riwayat;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.pegawai_riwayat FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_audit on public.pejabat;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.pejabat FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_audit on public.pejabat_kecamatan;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.pejabat_kecamatan FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_audit on public.pengaturan_aplikasi;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.pengaturan_aplikasi FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_audit on public.pengaturan_tarif;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.pengaturan_tarif FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_audit on public.pengguna;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.pengguna FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_audit on public.persetujuan;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.persetujuan FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_audit on public.peserta;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.peserta FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_jaga_peserta on public.peserta;
CREATE TRIGGER trg_jaga_peserta BEFORE INSERT OR DELETE OR UPDATE ON public.peserta FOR EACH ROW EXECUTE FUNCTION jaga_peserta();
drop trigger if exists trg_audit on public.rekening_subbagian;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.rekening_subbagian FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_audit on public.tarif_harian;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.tarif_harian FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_audit on public.templat_dokumen;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.templat_dokumen FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_audit on public.tentang_aplikasi;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.tentang_aplikasi FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_audit on public.tujuan;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.tujuan FOR EACH ROW EXECUTE FUNCTION catat_audit();
drop trigger if exists trg_audit on public.uang_muka;
CREATE TRIGGER trg_audit AFTER INSERT OR DELETE OR UPDATE ON public.uang_muka FOR EACH ROW EXECUTE FUNCTION catat_audit();

-- Row Level Security
alter table public.a2 enable row level security;
alter table public.akses_fitur enable row level security;
alter table public.apel enable row level security;
alter table public.audit_log enable row level security;
alter table public.bon_buku enable row level security;
alter table public.catatan_periksa enable row level security;
alter table public.dokumen enable row level security;
alter table public.identitas_instansi enable row level security;
alter table public.istilah enable row level security;
alter table public.kas_buku enable row level security;
alter table public.kegiatan enable row level security;
alter table public.kegiatan_tujuan enable row level security;
alter table public.kendaraan enable row level security;
alter table public.kinerja_capaian enable row level security;
alter table public.kinerja_indikator enable row level security;
alter table public.lampiran enable row level security;
alter table public.laporan_agenda enable row level security;
alter table public.laporan_perjalanan enable row level security;
alter table public.lembur_kegiatan enable row level security;
alter table public.lembur_peserta enable row level security;
alter table public.lembur_tarif enable row level security;
alter table public.lingkup_anggaran enable row level security;
alter table public.pagu_dipa enable row level security;
alter table public.pagu_lembur enable row level security;
alter table public.pagu_rekening enable row level security;
alter table public.pegawai enable row level security;
alter table public.pegawai_riwayat enable row level security;
alter table public.pejabat enable row level security;
alter table public.pejabat_kecamatan enable row level security;
alter table public.pengaturan_aplikasi enable row level security;
alter table public.pengaturan_tarif enable row level security;
alter table public.pengguna enable row level security;
alter table public.penomoran enable row level security;
alter table public.persetujuan enable row level security;
alter table public.peserta enable row level security;
alter table public.rekening_subbagian enable row level security;
alter table public.riwayat_cetak enable row level security;
alter table public.sub_bagian enable row level security;
alter table public.tarif_harian enable row level security;
alter table public.templat_dokumen enable row level security;
alter table public.tentang_aplikasi enable row level security;
alter table public.tujuan enable row level security;
alter table public.uang_muka enable row level security;

-- Kebijakan akses
drop policy if exists "baca" on public.a2;
create policy "baca" on public.a2 as permissive for select to authenticated
  using (((punya_fitur('A2'::text) OR punya_fitur('ANGGARAN'::text)) AND sub_anggaran_boleh(sub_bagian_id)));
drop policy if exists "baca" on public.akses_fitur;
create policy "baca" on public.akses_fitur as permissive for select to authenticated
  using (((pengguna_id = auth.uid()) OR (peran_saya() = 'ADMIN'::peran_pengguna)));
drop policy if exists "baca" on public.apel;
create policy "baca" on public.apel as permissive for select to authenticated
  using ((punya_fitur('APEL'::text) OR punya_fitur('APEL_INPUT'::text)));
drop policy if exists "baca_admin" on public.audit_log;
create policy "baca_admin" on public.audit_log as permissive for select to authenticated
  using ((peran_saya() = 'ADMIN'::peran_pengguna));
drop policy if exists "baca" on public.bon_buku;
create policy "baca" on public.bon_buku as permissive for select to authenticated
  using (punya_fitur('BON'::text));
drop policy if exists "baca" on public.catatan_periksa;
create policy "baca" on public.catatan_periksa as permissive for select to authenticated
  using ((punya_fitur('PERIKSA'::text) OR (pemilik = auth.uid())));
drop policy if exists "baca" on public.dokumen;
create policy "baca" on public.dokumen as permissive for select to authenticated
  using ((punya_fitur('DOKUMEN'::text) OR punya_fitur('DOKUMEN_INPUT'::text)));
drop policy if exists "baca" on public.identitas_instansi;
create policy "baca" on public.identitas_instansi as permissive for select to authenticated
  using ((peran_saya() IS NOT NULL));
drop policy if exists "tulis_admin" on public.identitas_instansi;
create policy "tulis_admin" on public.identitas_instansi as permissive for all to authenticated
  using ((peran_saya() = 'ADMIN'::peran_pengguna))
  with check ((peran_saya() = 'ADMIN'::peran_pengguna));
drop policy if exists "tulis_bendahara" on public.identitas_instansi;
create policy "tulis_bendahara" on public.identitas_instansi as permissive for all to authenticated
  using ((peran_saya() = 'BENDAHARA'::peran_pengguna))
  with check ((peran_saya() = 'BENDAHARA'::peran_pengguna));
drop policy if exists "baca" on public.istilah;
create policy "baca" on public.istilah as permissive for select to authenticated
  using ((peran_saya() IS NOT NULL));
drop policy if exists "tulis_admin" on public.istilah;
create policy "tulis_admin" on public.istilah as permissive for all to authenticated
  using ((peran_saya() = 'ADMIN'::peran_pengguna))
  with check ((peran_saya() = 'ADMIN'::peran_pengguna));
drop policy if exists "tulis_bendahara" on public.istilah;
create policy "tulis_bendahara" on public.istilah as permissive for all to authenticated
  using ((peran_saya() = 'BENDAHARA'::peran_pengguna))
  with check ((peran_saya() = 'BENDAHARA'::peran_pengguna));
drop policy if exists "baca" on public.kas_buku;
create policy "baca" on public.kas_buku as permissive for select to authenticated
  using (punya_fitur('BON'::text));
drop policy if exists "baca" on public.kegiatan;
create policy "baca" on public.kegiatan as permissive for select to authenticated
  using ((peran_saya() IS NOT NULL));
drop policy if exists "tulis_operator" on public.kegiatan;
create policy "tulis_operator" on public.kegiatan as permissive for all to authenticated
  using ((peran_saya() = ANY (ARRAY['ADMIN'::peran_pengguna, 'OPERATOR'::peran_pengguna])))
  with check ((peran_saya() = ANY (ARRAY['ADMIN'::peran_pengguna, 'OPERATOR'::peran_pengguna])));
drop policy if exists "tulis_peran_kerja" on public.kegiatan;
create policy "tulis_peran_kerja" on public.kegiatan as permissive for all to authenticated
  using ((peran_saya() = ANY (ARRAY['BENDAHARA'::peran_pengguna, 'PPTK'::peran_pengguna, 'KABAG'::peran_pengguna])))
  with check ((peran_saya() = ANY (ARRAY['BENDAHARA'::peran_pengguna, 'PPTK'::peran_pengguna, 'KABAG'::peran_pengguna])));
drop policy if exists "baca" on public.kegiatan_tujuan;
create policy "baca" on public.kegiatan_tujuan as permissive for select to authenticated
  using ((peran_saya() IS NOT NULL));
drop policy if exists "tulis_operator" on public.kegiatan_tujuan;
create policy "tulis_operator" on public.kegiatan_tujuan as permissive for all to authenticated
  using ((peran_saya() = ANY (ARRAY['ADMIN'::peran_pengguna, 'OPERATOR'::peran_pengguna])))
  with check ((peran_saya() = ANY (ARRAY['ADMIN'::peran_pengguna, 'OPERATOR'::peran_pengguna])));
drop policy if exists "tulis_peran_kerja" on public.kegiatan_tujuan;
create policy "tulis_peran_kerja" on public.kegiatan_tujuan as permissive for all to authenticated
  using ((peran_saya() = ANY (ARRAY['BENDAHARA'::peran_pengguna, 'PPTK'::peran_pengguna, 'KABAG'::peran_pengguna])))
  with check ((peran_saya() = ANY (ARRAY['BENDAHARA'::peran_pengguna, 'PPTK'::peran_pengguna, 'KABAG'::peran_pengguna])));
drop policy if exists "baca" on public.kendaraan;
create policy "baca" on public.kendaraan as permissive for select to authenticated
  using ((peran_saya() IS NOT NULL));
drop policy if exists "tulis_admin" on public.kendaraan;
create policy "tulis_admin" on public.kendaraan as permissive for all to authenticated
  using ((peran_saya() = 'ADMIN'::peran_pengguna))
  with check ((peran_saya() = 'ADMIN'::peran_pengguna));
drop policy if exists "tulis_bendahara" on public.kendaraan;
create policy "tulis_bendahara" on public.kendaraan as permissive for all to authenticated
  using ((peran_saya() = 'BENDAHARA'::peran_pengguna))
  with check ((peran_saya() = 'BENDAHARA'::peran_pengguna));
drop policy if exists "baca" on public.kinerja_capaian;
create policy "baca" on public.kinerja_capaian as permissive for select to authenticated
  using ((punya_fitur('KINERJA'::text) OR punya_fitur('KINERJA_INPUT'::text)));
drop policy if exists "baca" on public.kinerja_indikator;
create policy "baca" on public.kinerja_indikator as permissive for select to authenticated
  using ((punya_fitur('KINERJA'::text) OR punya_fitur('KINERJA_INPUT'::text)));
drop policy if exists "baca" on public.lampiran;
create policy "baca" on public.lampiran as permissive for select to authenticated
  using ((peran_saya() IS NOT NULL));
drop policy if exists "tulis_operator" on public.lampiran;
create policy "tulis_operator" on public.lampiran as permissive for all to authenticated
  using ((peran_saya() = ANY (ARRAY['ADMIN'::peran_pengguna, 'OPERATOR'::peran_pengguna])))
  with check ((peran_saya() = ANY (ARRAY['ADMIN'::peran_pengguna, 'OPERATOR'::peran_pengguna])));
drop policy if exists "tulis_peran_kerja" on public.lampiran;
create policy "tulis_peran_kerja" on public.lampiran as permissive for all to authenticated
  using ((peran_saya() = ANY (ARRAY['BENDAHARA'::peran_pengguna, 'PPTK'::peran_pengguna, 'KABAG'::peran_pengguna])))
  with check ((peran_saya() = ANY (ARRAY['BENDAHARA'::peran_pengguna, 'PPTK'::peran_pengguna, 'KABAG'::peran_pengguna])));
drop policy if exists "baca" on public.laporan_agenda;
create policy "baca" on public.laporan_agenda as permissive for select to authenticated
  using ((peran_saya() IS NOT NULL));
drop policy if exists "tulis_operator" on public.laporan_agenda;
create policy "tulis_operator" on public.laporan_agenda as permissive for all to authenticated
  using ((peran_saya() = ANY (ARRAY['ADMIN'::peran_pengguna, 'OPERATOR'::peran_pengguna])))
  with check ((peran_saya() = ANY (ARRAY['ADMIN'::peran_pengguna, 'OPERATOR'::peran_pengguna])));
drop policy if exists "tulis_peran_kerja" on public.laporan_agenda;
create policy "tulis_peran_kerja" on public.laporan_agenda as permissive for all to authenticated
  using ((peran_saya() = ANY (ARRAY['BENDAHARA'::peran_pengguna, 'PPTK'::peran_pengguna, 'KABAG'::peran_pengguna])))
  with check ((peran_saya() = ANY (ARRAY['BENDAHARA'::peran_pengguna, 'PPTK'::peran_pengguna, 'KABAG'::peran_pengguna])));
drop policy if exists "baca" on public.laporan_perjalanan;
create policy "baca" on public.laporan_perjalanan as permissive for select to authenticated
  using ((peran_saya() IS NOT NULL));
drop policy if exists "tulis_operator" on public.laporan_perjalanan;
create policy "tulis_operator" on public.laporan_perjalanan as permissive for all to authenticated
  using ((peran_saya() = ANY (ARRAY['ADMIN'::peran_pengguna, 'OPERATOR'::peran_pengguna])))
  with check ((peran_saya() = ANY (ARRAY['ADMIN'::peran_pengguna, 'OPERATOR'::peran_pengguna])));
drop policy if exists "tulis_peran_kerja" on public.laporan_perjalanan;
create policy "tulis_peran_kerja" on public.laporan_perjalanan as permissive for all to authenticated
  using ((peran_saya() = ANY (ARRAY['BENDAHARA'::peran_pengguna, 'PPTK'::peran_pengguna, 'KABAG'::peran_pengguna])))
  with check ((peran_saya() = ANY (ARRAY['BENDAHARA'::peran_pengguna, 'PPTK'::peran_pengguna, 'KABAG'::peran_pengguna])));
drop policy if exists "baca" on public.lembur_kegiatan;
create policy "baca" on public.lembur_kegiatan as permissive for select to authenticated
  using ((peran_saya() IS NOT NULL));
drop policy if exists "baca" on public.lembur_peserta;
create policy "baca" on public.lembur_peserta as permissive for select to authenticated
  using ((peran_saya() IS NOT NULL));
drop policy if exists "baca" on public.lembur_tarif;
create policy "baca" on public.lembur_tarif as permissive for select to authenticated
  using ((peran_saya() IS NOT NULL));
drop policy if exists "tulis_admin" on public.lembur_tarif;
create policy "tulis_admin" on public.lembur_tarif as permissive for all to authenticated
  using ((peran_saya() = 'ADMIN'::peran_pengguna))
  with check ((peran_saya() = 'ADMIN'::peran_pengguna));
drop policy if exists "tulis_bendahara" on public.lembur_tarif;
create policy "tulis_bendahara" on public.lembur_tarif as permissive for all to authenticated
  using ((peran_saya() = 'BENDAHARA'::peran_pengguna))
  with check ((peran_saya() = 'BENDAHARA'::peran_pengguna));
drop policy if exists "baca" on public.lingkup_anggaran;
create policy "baca" on public.lingkup_anggaran as permissive for select to authenticated
  using (((pengguna_id = auth.uid()) OR (peran_saya() = 'ADMIN'::peran_pengguna)));
drop policy if exists "baca" on public.pagu_dipa;
create policy "baca" on public.pagu_dipa as permissive for select to authenticated
  using ((peran_saya() = ANY (ARRAY['ADMIN'::peran_pengguna, 'BENDAHARA'::peran_pengguna, 'PPTK'::peran_pengguna, 'KABAG'::peran_pengguna])));
drop policy if exists "baca" on public.pagu_lembur;
create policy "baca" on public.pagu_lembur as permissive for select to authenticated
  using ((peran_saya() = ANY (ARRAY['ADMIN'::peran_pengguna, 'BENDAHARA'::peran_pengguna, 'PPTK'::peran_pengguna, 'KABAG'::peran_pengguna])));
drop policy if exists "baca" on public.pagu_rekening;
create policy "baca" on public.pagu_rekening as permissive for select to authenticated
  using (((punya_fitur('A2'::text) OR punya_fitur('ANGGARAN'::text)) AND sub_anggaran_boleh(sub_bagian_id)));
drop policy if exists "baca" on public.pegawai;
create policy "baca" on public.pegawai as permissive for select to authenticated
  using ((peran_saya() IS NOT NULL));
drop policy if exists "tulis_admin" on public.pegawai;
create policy "tulis_admin" on public.pegawai as permissive for all to authenticated
  using ((peran_saya() = 'ADMIN'::peran_pengguna))
  with check ((peran_saya() = 'ADMIN'::peran_pengguna));
drop policy if exists "tulis_bendahara" on public.pegawai;
create policy "tulis_bendahara" on public.pegawai as permissive for all to authenticated
  using ((peran_saya() = 'BENDAHARA'::peran_pengguna))
  with check ((peran_saya() = 'BENDAHARA'::peran_pengguna));
drop policy if exists "baca" on public.pegawai_riwayat;
create policy "baca" on public.pegawai_riwayat as permissive for select to authenticated
  using ((peran_saya() IS NOT NULL));
drop policy if exists "tulis_admin" on public.pegawai_riwayat;
create policy "tulis_admin" on public.pegawai_riwayat as permissive for all to authenticated
  using ((peran_saya() = 'ADMIN'::peran_pengguna))
  with check ((peran_saya() = 'ADMIN'::peran_pengguna));
drop policy if exists "tulis_bendahara" on public.pegawai_riwayat;
create policy "tulis_bendahara" on public.pegawai_riwayat as permissive for all to authenticated
  using ((peran_saya() = 'BENDAHARA'::peran_pengguna))
  with check ((peran_saya() = 'BENDAHARA'::peran_pengguna));
drop policy if exists "baca" on public.pejabat;
create policy "baca" on public.pejabat as permissive for select to authenticated
  using ((peran_saya() IS NOT NULL));
drop policy if exists "tulis_admin" on public.pejabat;
create policy "tulis_admin" on public.pejabat as permissive for all to authenticated
  using ((peran_saya() = 'ADMIN'::peran_pengguna))
  with check ((peran_saya() = 'ADMIN'::peran_pengguna));
drop policy if exists "tulis_bendahara" on public.pejabat;
create policy "tulis_bendahara" on public.pejabat as permissive for all to authenticated
  using ((peran_saya() = 'BENDAHARA'::peran_pengguna))
  with check ((peran_saya() = 'BENDAHARA'::peran_pengguna));
drop policy if exists "baca" on public.pejabat_kecamatan;
create policy "baca" on public.pejabat_kecamatan as permissive for select to authenticated
  using ((peran_saya() IS NOT NULL));
drop policy if exists "tulis_admin" on public.pejabat_kecamatan;
create policy "tulis_admin" on public.pejabat_kecamatan as permissive for all to authenticated
  using ((peran_saya() = 'ADMIN'::peran_pengguna))
  with check ((peran_saya() = 'ADMIN'::peran_pengguna));
drop policy if exists "tulis_bendahara" on public.pejabat_kecamatan;
create policy "tulis_bendahara" on public.pejabat_kecamatan as permissive for all to authenticated
  using ((peran_saya() = 'BENDAHARA'::peran_pengguna))
  with check ((peran_saya() = 'BENDAHARA'::peran_pengguna));
drop policy if exists "baca_semua" on public.pengaturan_aplikasi;
create policy "baca_semua" on public.pengaturan_aplikasi as permissive for select to anon,authenticated
  using (true);
drop policy if exists "baca" on public.pengaturan_tarif;
create policy "baca" on public.pengaturan_tarif as permissive for select to authenticated
  using ((peran_saya() IS NOT NULL));
drop policy if exists "tulis_admin" on public.pengaturan_tarif;
create policy "tulis_admin" on public.pengaturan_tarif as permissive for all to authenticated
  using ((peran_saya() = 'ADMIN'::peran_pengguna))
  with check ((peran_saya() = 'ADMIN'::peran_pengguna));
drop policy if exists "tulis_bendahara" on public.pengaturan_tarif;
create policy "tulis_bendahara" on public.pengaturan_tarif as permissive for all to authenticated
  using ((peran_saya() = 'BENDAHARA'::peran_pengguna))
  with check ((peran_saya() = 'BENDAHARA'::peran_pengguna));
drop policy if exists "baca_bendahara" on public.pengguna;
create policy "baca_bendahara" on public.pengguna as permissive for select to authenticated
  using ((peran_saya() = 'BENDAHARA'::peran_pengguna));
drop policy if exists "baca_sendiri_atau_admin" on public.pengguna;
create policy "baca_sendiri_atau_admin" on public.pengguna as permissive for select to authenticated
  using (((id = auth.uid()) OR (peran_saya() = 'ADMIN'::peran_pengguna)));
drop policy if exists "tambah_bendahara" on public.pengguna;
create policy "tambah_bendahara" on public.pengguna as permissive for insert to authenticated
  with check (((peran_saya() = 'BENDAHARA'::peran_pengguna) AND (peran <> 'ADMIN'::peran_pengguna)));
drop policy if exists "tulis_admin" on public.pengguna;
create policy "tulis_admin" on public.pengguna as permissive for all to authenticated
  using ((peran_saya() = 'ADMIN'::peran_pengguna))
  with check ((peran_saya() = 'ADMIN'::peran_pengguna));
drop policy if exists "ubah_bendahara" on public.pengguna;
create policy "ubah_bendahara" on public.pengguna as permissive for update to authenticated
  using (((peran_saya() = 'BENDAHARA'::peran_pengguna) AND (peran <> 'ADMIN'::peran_pengguna) AND (id <> auth.uid())))
  with check (((peran_saya() = 'BENDAHARA'::peran_pengguna) AND (peran <> 'ADMIN'::peran_pengguna) AND (id <> auth.uid())));
drop policy if exists "baca_admin" on public.penomoran;
create policy "baca_admin" on public.penomoran as permissive for select to authenticated
  using ((peran_saya() = 'ADMIN'::peran_pengguna));
drop policy if exists "baca" on public.persetujuan;
create policy "baca" on public.persetujuan as permissive for select to authenticated
  using ((peran_saya() IS NOT NULL));
drop policy if exists "baca" on public.peserta;
create policy "baca" on public.peserta as permissive for select to authenticated
  using ((peran_saya() IS NOT NULL));
drop policy if exists "tulis_operator" on public.peserta;
create policy "tulis_operator" on public.peserta as permissive for all to authenticated
  using ((peran_saya() = ANY (ARRAY['ADMIN'::peran_pengguna, 'OPERATOR'::peran_pengguna])))
  with check ((peran_saya() = ANY (ARRAY['ADMIN'::peran_pengguna, 'OPERATOR'::peran_pengguna])));
drop policy if exists "tulis_peran_kerja" on public.peserta;
create policy "tulis_peran_kerja" on public.peserta as permissive for all to authenticated
  using ((peran_saya() = ANY (ARRAY['BENDAHARA'::peran_pengguna, 'PPTK'::peran_pengguna, 'KABAG'::peran_pengguna])))
  with check ((peran_saya() = ANY (ARRAY['BENDAHARA'::peran_pengguna, 'PPTK'::peran_pengguna, 'KABAG'::peran_pengguna])));
drop policy if exists "baca" on public.rekening_subbagian;
create policy "baca" on public.rekening_subbagian as permissive for select to authenticated
  using ((peran_saya() IS NOT NULL));
drop policy if exists "tulis_admin" on public.rekening_subbagian;
create policy "tulis_admin" on public.rekening_subbagian as permissive for all to authenticated
  using ((peran_saya() = 'ADMIN'::peran_pengguna))
  with check ((peran_saya() = 'ADMIN'::peran_pengguna));
drop policy if exists "tulis_bendahara" on public.rekening_subbagian;
create policy "tulis_bendahara" on public.rekening_subbagian as permissive for all to authenticated
  using ((peran_saya() = 'BENDAHARA'::peran_pengguna))
  with check ((peran_saya() = 'BENDAHARA'::peran_pengguna));
drop policy if exists "baca" on public.riwayat_cetak;
create policy "baca" on public.riwayat_cetak as permissive for select to authenticated
  using ((peran_saya() IS NOT NULL));
drop policy if exists "baca" on public.sub_bagian;
create policy "baca" on public.sub_bagian as permissive for select to authenticated
  using ((peran_saya() IS NOT NULL));
drop policy if exists "tulis_admin" on public.sub_bagian;
create policy "tulis_admin" on public.sub_bagian as permissive for all to authenticated
  using ((peran_saya() = 'ADMIN'::peran_pengguna))
  with check ((peran_saya() = 'ADMIN'::peran_pengguna));
drop policy if exists "tulis_bendahara" on public.sub_bagian;
create policy "tulis_bendahara" on public.sub_bagian as permissive for all to authenticated
  using ((peran_saya() = 'BENDAHARA'::peran_pengguna))
  with check ((peran_saya() = 'BENDAHARA'::peran_pengguna));
drop policy if exists "baca" on public.tarif_harian;
create policy "baca" on public.tarif_harian as permissive for select to authenticated
  using ((peran_saya() IS NOT NULL));
drop policy if exists "tulis_admin" on public.tarif_harian;
create policy "tulis_admin" on public.tarif_harian as permissive for all to authenticated
  using ((peran_saya() = 'ADMIN'::peran_pengguna))
  with check ((peran_saya() = 'ADMIN'::peran_pengguna));
drop policy if exists "tulis_bendahara" on public.tarif_harian;
create policy "tulis_bendahara" on public.tarif_harian as permissive for all to authenticated
  using ((peran_saya() = 'BENDAHARA'::peran_pengguna))
  with check ((peran_saya() = 'BENDAHARA'::peran_pengguna));
drop policy if exists "baca" on public.templat_dokumen;
create policy "baca" on public.templat_dokumen as permissive for select to authenticated
  using ((peran_saya() IS NOT NULL));
drop policy if exists "tulis_admin" on public.templat_dokumen;
create policy "tulis_admin" on public.templat_dokumen as permissive for all to authenticated
  using ((peran_saya() = 'ADMIN'::peran_pengguna))
  with check ((peran_saya() = 'ADMIN'::peran_pengguna));
drop policy if exists "tulis_bendahara" on public.templat_dokumen;
create policy "tulis_bendahara" on public.templat_dokumen as permissive for all to authenticated
  using ((peran_saya() = 'BENDAHARA'::peran_pengguna))
  with check ((peran_saya() = 'BENDAHARA'::peran_pengguna));
drop policy if exists "baca" on public.tentang_aplikasi;
create policy "baca" on public.tentang_aplikasi as permissive for select to authenticated
  using (true);
drop policy if exists "baca" on public.tujuan;
create policy "baca" on public.tujuan as permissive for select to authenticated
  using ((peran_saya() IS NOT NULL));
drop policy if exists "tulis_admin" on public.tujuan;
create policy "tulis_admin" on public.tujuan as permissive for all to authenticated
  using ((peran_saya() = 'ADMIN'::peran_pengguna))
  with check ((peran_saya() = 'ADMIN'::peran_pengguna));
drop policy if exists "tulis_bendahara" on public.tujuan;
create policy "tulis_bendahara" on public.tujuan as permissive for all to authenticated
  using ((peran_saya() = 'BENDAHARA'::peran_pengguna))
  with check ((peran_saya() = 'BENDAHARA'::peran_pengguna));
drop policy if exists "baca" on public.uang_muka;
create policy "baca" on public.uang_muka as permissive for select to authenticated
  using ((peran_saya() = ANY (ARRAY['ADMIN'::peran_pengguna, 'BENDAHARA'::peran_pengguna, 'PPTK'::peran_pengguna, 'KABAG'::peran_pengguna])));

-- Hak akses tabel dan tampilan
revoke all on table public.a2 from anon, authenticated, service_role;
grant REFERENCES, SELECT, TRIGGER on table public.a2 to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.a2 to service_role;
revoke all on table public.akses_fitur from anon, authenticated, service_role;
grant REFERENCES, SELECT, TRIGGER on table public.akses_fitur to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.akses_fitur to service_role;
revoke all on table public.apel from anon, authenticated, service_role;
grant REFERENCES, SELECT, TRIGGER on table public.apel to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.apel to service_role;
revoke all on table public.audit_log from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.audit_log to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.audit_log to service_role;
revoke all on table public.bon_buku from anon, authenticated, service_role;
grant REFERENCES, SELECT, TRIGGER on table public.bon_buku to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.bon_buku to service_role;
revoke all on table public.catatan_periksa from anon, authenticated, service_role;
grant REFERENCES, SELECT, TRIGGER on table public.catatan_periksa to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.catatan_periksa to service_role;
revoke all on table public.dokumen from anon, authenticated, service_role;
grant REFERENCES, SELECT, TRIGGER on table public.dokumen to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.dokumen to service_role;
revoke all on table public.identitas_instansi from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.identitas_instansi to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.identitas_instansi to service_role;
revoke all on table public.istilah from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.istilah to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.istilah to service_role;
revoke all on table public.kas_buku from anon, authenticated, service_role;
grant REFERENCES, SELECT, TRIGGER on table public.kas_buku to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.kas_buku to service_role;
revoke all on table public.kegiatan from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.kegiatan to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.kegiatan to service_role;
revoke all on table public.kegiatan_tujuan from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.kegiatan_tujuan to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.kegiatan_tujuan to service_role;
revoke all on table public.kendaraan from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.kendaraan to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.kendaraan to service_role;
revoke all on table public.kinerja_capaian from anon, authenticated, service_role;
grant REFERENCES, SELECT, TRIGGER on table public.kinerja_capaian to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.kinerja_capaian to service_role;
revoke all on table public.kinerja_indikator from anon, authenticated, service_role;
grant REFERENCES, SELECT, TRIGGER on table public.kinerja_indikator to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.kinerja_indikator to service_role;
revoke all on table public.lampiran from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.lampiran to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.lampiran to service_role;
revoke all on table public.laporan_agenda from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.laporan_agenda to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.laporan_agenda to service_role;
revoke all on table public.laporan_perjalanan from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.laporan_perjalanan to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.laporan_perjalanan to service_role;
revoke all on table public.lembur_kegiatan from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.lembur_kegiatan to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.lembur_kegiatan to service_role;
revoke all on table public.lembur_peserta from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.lembur_peserta to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.lembur_peserta to service_role;
revoke all on table public.lembur_tarif from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.lembur_tarif to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.lembur_tarif to service_role;
revoke all on table public.lingkup_anggaran from anon, authenticated, service_role;
grant REFERENCES, SELECT, TRIGGER on table public.lingkup_anggaran to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.lingkup_anggaran to service_role;
revoke all on table public.pagu_dipa from anon, authenticated, service_role;
grant REFERENCES, TRIGGER, TRUNCATE on table public.pagu_dipa to anon;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.pagu_dipa to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.pagu_dipa to service_role;
revoke all on table public.pagu_lembur from anon, authenticated, service_role;
grant REFERENCES, TRIGGER, TRUNCATE on table public.pagu_lembur to anon;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.pagu_lembur to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.pagu_lembur to service_role;
revoke all on table public.pagu_rekening from anon, authenticated, service_role;
grant REFERENCES, SELECT, TRIGGER on table public.pagu_rekening to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.pagu_rekening to service_role;
revoke all on table public.pegawai from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.pegawai to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.pegawai to service_role;
revoke all on table public.pegawai_riwayat from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.pegawai_riwayat to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.pegawai_riwayat to service_role;
revoke all on table public.pejabat from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.pejabat to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.pejabat to service_role;
revoke all on table public.pejabat_kecamatan from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.pejabat_kecamatan to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.pejabat_kecamatan to service_role;
revoke all on table public.pengaturan_aplikasi from anon, authenticated, service_role;
grant SELECT on table public.pengaturan_aplikasi to anon;
grant REFERENCES, SELECT, TRIGGER on table public.pengaturan_aplikasi to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.pengaturan_aplikasi to service_role;
revoke all on table public.pengaturan_tarif from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.pengaturan_tarif to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.pengaturan_tarif to service_role;
revoke all on table public.pengguna from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.pengguna to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.pengguna to service_role;
revoke all on table public.penomoran from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.penomoran to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.penomoran to service_role;
revoke all on table public.persetujuan from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.persetujuan to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.persetujuan to service_role;
revoke all on table public.peserta from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.peserta to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.peserta to service_role;
revoke all on table public.rekening_subbagian from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.rekening_subbagian to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.rekening_subbagian to service_role;
revoke all on table public.riwayat_cetak from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.riwayat_cetak to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.riwayat_cetak to service_role;
revoke all on table public.sub_bagian from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.sub_bagian to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.sub_bagian to service_role;
revoke all on table public.tarif_harian from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.tarif_harian to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.tarif_harian to service_role;
revoke all on table public.templat_dokumen from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.templat_dokumen to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.templat_dokumen to service_role;
revoke all on table public.tentang_aplikasi from anon, authenticated, service_role;
grant REFERENCES, SELECT, TRIGGER on table public.tentang_aplikasi to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.tentang_aplikasi to service_role;
revoke all on table public.tujuan from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.tujuan to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.tujuan to service_role;
revoke all on table public.uang_muka from anon, authenticated, service_role;
grant REFERENCES, TRIGGER, TRUNCATE on table public.uang_muka to anon;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.uang_muka to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.uang_muka to service_role;
revoke all on table public.v_bentrok_peserta from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.v_bentrok_peserta to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.v_bentrok_peserta to service_role;
revoke all on table public.v_rekap_bulanan from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.v_rekap_bulanan to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.v_rekap_bulanan to service_role;
revoke all on table public.v_rekap_peserta from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.v_rekap_peserta to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.v_rekap_peserta to service_role;
revoke all on table public.v_spd_ganda from anon, authenticated, service_role;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.v_spd_ganda to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.v_spd_ganda to service_role;
revoke all on table public.v_uang_muka_kegiatan from anon, authenticated, service_role;
grant REFERENCES, TRIGGER, TRUNCATE on table public.v_uang_muka_kegiatan to anon;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.v_uang_muka_kegiatan to authenticated;
grant REFERENCES, TRIGGER, TRUNCATE on table public.v_uang_muka_kegiatan to service_role;

-- =====================================================================
-- 01_skema.sql  -  Struktur database: tipe, tabel, kendala, indeks.
-- Jalankan SEKALI di database kosong (Supabase > SQL Editor). Setelah itu jalankan 02, 03, ... berurutan.
-- JANGAN dijalankan ulang pada database yang sudah berisi data.
-- =====================================================================
set client_min_messages = warning;
set check_function_bodies = off;

do $$ begin if to_regclass('public.kegiatan') is not null then
  raise exception 'Skema sudah terpasang (tabel kegiatan sudah ada). 01_skema.sql hanya untuk database kosong.'; end if; end $$;

create extension if not exists btree_gist;
create extension if not exists pgcrypto;

do $$ begin create type public.eselon_t as enum ('II', 'III', 'IV', 'V'); exception when duplicate_object then null; end $$;
do $$ begin create type public.jenis_kegiatan as enum ('SPPD', 'SURAT_TUGAS_SAJA'); exception when duplicate_object then null; end $$;
do $$ begin create type public.jenis_pegawai as enum ('ASN', 'PPPK', 'NON_ASN'); exception when duplicate_object then null; end $$;
do $$ begin create type public.keputusan_t as enum ('SETUJU', 'KEMBALIKAN'); exception when duplicate_object then null; end $$;
do $$ begin create type public.kode_dn_t as enum ('D', 'L'); exception when duplicate_object then null; end $$;
do $$ begin create type public.peran_pejabat as enum ('KPA', 'PPTK', 'BENDAHARA', 'ASISTEN_ADM_UMUM', 'SEKDA'); exception when duplicate_object then null; end $$;
do $$ begin create type public.peran_pengguna as enum ('ADMIN', 'OPERATOR', 'PPTK', 'BENDAHARA', 'KABAG'); exception when duplicate_object then null; end $$;
do $$ begin create type public.status_kegiatan as enum ('DRAFT', 'DIAJUKAN', 'DIKEMBALIKAN', 'TERVERIFIKASI', 'DICETAK', 'DICAIRKAN'); exception when duplicate_object then null; end $$;
do $$ begin create type public.tingkat_tujuan as enum ('KECAMATAN', 'KAB_KOTA'); exception when duplicate_object then null; end $$;

create table if not exists public.a2 (
  id bigint generated always as identity not null,
  tahun integer not null,
  sub_bagian_id bigint not null,
  no_a2 text not null,
  tanggal date not null,
  kode_rekening text not null,
  uraian text not null,
  penerima text,
  penerima_alamat text,
  pejabat_pengadaan text,
  bruto bigint not null,
  pph21 bigint not null default 0,
  pph22 bigint not null default 0,
  pph23 bigint not null default 0,
  pph4_2 bigint not null default 0,
  ppn bigint not null default 0,
  sspd bigint not null default 0,
  lain_lain bigint not null default 0,
  lain_ket text,
  catatan text,
  dicatat_oleh uuid,
  dicatat_pada timestamp with time zone not null default now(),
  diubah_pada timestamp with time zone not null default now(),
  sumber_bayar text not null default 'TIDAK'::text,
  bon_pegawai_id bigint,
  status_spj text not null default 'BERKAS'::text,
  tgl_lunas date
);
create table if not exists public.akses_fitur (
  pengguna_id uuid not null,
  fitur text not null,
  izin boolean not null,
  diubah_oleh uuid,
  diubah_pada timestamp with time zone not null default now()
);
create table if not exists public.apel (
  id bigint generated always as identity not null,
  tanggal date not null,
  pegawai_id bigint not null,
  status text not null,
  keterangan text,
  dicatat_oleh uuid,
  dicatat_pada timestamp with time zone not null default now(),
  diubah_pada timestamp with time zone not null default now()
);
create table if not exists public.audit_log (
  id bigint generated always as identity not null,
  user_id uuid,
  aksi text not null,
  tabel text not null,
  baris_id text,
  data_lama jsonb,
  data_baru jsonb,
  waktu timestamp with time zone not null default now()
);
create table if not exists public.bon_buku (
  id bigint generated always as identity not null,
  tahun integer not null,
  tanggal date not null,
  pegawai_id bigint not null,
  jenis text not null,
  kategori text,
  jumlah bigint not null,
  keterangan text,
  dicatat_oleh uuid,
  dicatat_pada timestamp with time zone not null default now(),
  diubah_pada timestamp with time zone not null default now()
);
create table if not exists public.catatan_periksa (
  id bigint generated always as identity not null,
  tahun integer not null,
  jenis text not null,
  ref_id bigint not null,
  bulan integer not null default 0,
  catatan text not null,
  status text not null default 'TERBUKA'::text,
  pemilik uuid,
  dibuat_oleh uuid,
  dibuat_pada timestamp with time zone not null default now(),
  balasan text,
  diperbaiki_oleh uuid,
  diperbaiki_pada timestamp with time zone,
  selesai_oleh uuid,
  selesai_pada timestamp with time zone
);
create table if not exists public.dokumen (
  id bigint generated always as identity not null,
  tahun integer not null,
  tanggal date not null,
  nomor text,
  perihal text not null,
  kategori text not null default 'Lainnya'::text,
  tautan text,
  sub_bagian_id bigint,
  keterangan text,
  dicatat_oleh uuid,
  dicatat_pada timestamp with time zone not null default now(),
  diubah_pada timestamp with time zone not null default now()
);
create table if not exists public.identitas_instansi (
  id integer not null default 1,
  nama_baris1 text not null,
  nama_baris2 text,
  alamat text,
  kodepos text,
  telepon text,
  faksimile text,
  laman text,
  logo text,
  diubah_pada timestamp with time zone not null default now(),
  diubah_oleh uuid
);
create table if not exists public.istilah (
  kunci text not null,
  nilai text not null,
  diubah_pada timestamp with time zone not null default now()
);
create table if not exists public.kas_buku (
  id bigint generated always as identity not null,
  tahun integer not null,
  tanggal date not null,
  akun text not null,
  arah text not null,
  jenis text not null,
  jumlah bigint not null,
  keterangan text,
  bon_id bigint,
  a2_id bigint,
  kelompok_pindah uuid,
  dicatat_oleh uuid,
  dicatat_pada timestamp with time zone not null default now()
);
create table if not exists public.kegiatan (
  id bigint generated always as identity not null,
  jenis jenis_kegiatan not null default 'SPPD'::jenis_kegiatan,
  acara text not null,
  tempat_surat text,
  kode_dn kode_dn_t,
  tgl_berangkat date not null,
  tgl_kembali date not null,
  tahun integer generated always as ((EXTRACT(year FROM tgl_berangkat))::integer) stored,
  lama_hari integer generated always as (((tgl_kembali - tgl_berangkat) + 1)) stored,
  jam_mulai time without time zone,
  jam_selesai time without time zone,
  is_lembur boolean not null default false,
  kendaraan_id bigint,
  sub_bagian_id bigint not null,
  dasar_penugasan text,
  kode_surat_tugas text,
  no_surat_tugas_urut text,
  tgl_surat_tugas date,
  tgl_spj date,
  status status_kegiatan not null default 'DRAFT'::status_kegiatan,
  dalam_revisi boolean not null default false,
  diajukan_oleh uuid,
  diajukan_pada timestamp with time zone,
  diverifikasi_oleh uuid,
  diverifikasi_pada timestamp with time zone,
  dibekukan_pada timestamp with time zone,
  pejabat_spd jsonb,
  pejabat_spj jsonb,
  pejabat_surat_tugas jsonb,
  dibuat_oleh uuid,
  dibuat_pada timestamp with time zone not null default now(),
  diubah_pada timestamp with time zone not null default now()
);
create table if not exists public.kegiatan_tujuan (
  id bigint generated always as identity not null,
  kegiatan_id bigint not null,
  tujuan_id bigint not null,
  urutan integer not null default 1
);
create table if not exists public.kendaraan (
  id bigint generated always as identity not null,
  jenis text not null,
  nopol text not null
);
create table if not exists public.kinerja_capaian (
  indikator_id bigint not null,
  bulan integer not null,
  nilai numeric(18,2) not null,
  catatan text,
  diubah_oleh uuid,
  diubah_pada timestamp with time zone not null default now()
);
create table if not exists public.kinerja_indikator (
  id bigint generated always as identity not null,
  tahun integer not null,
  urutan integer not null default 0,
  nama text not null,
  satuan text,
  target numeric(18,2) not null,
  agregat text not null default 'JUMLAH'::text,
  sub_bagian_id bigint,
  keterangan text,
  aktif boolean not null default true,
  dicatat_oleh uuid,
  dicatat_pada timestamp with time zone not null default now(),
  diubah_pada timestamp with time zone not null default now()
);
create table if not exists public.lampiran (
  id bigint generated always as identity not null,
  laporan_id bigint not null,
  berkas text not null,
  keterangan text
);
create table if not exists public.laporan_agenda (
  id bigint generated always as identity not null,
  laporan_id bigint not null,
  urutan integer not null default 1,
  label text,
  judul text,
  waktu_teks text,
  tempat text,
  peserta_teks text,
  rangkaian text[]
);
create table if not exists public.laporan_perjalanan (
  id bigint generated always as identity not null,
  kegiatan_id bigint not null,
  tgl_nota date,
  kepada text,
  dari_sebutan text,
  perihal text,
  latar_belakang text,
  tugas text[],
  narasi text,
  disusun_oleh bigint,
  status text not null default 'DRAFT'::text,
  dibuat_pada timestamp with time zone not null default now(),
  diubah_pada timestamp with time zone not null default now()
);
create table if not exists public.lembur_kegiatan (
  id bigint generated always as identity not null,
  tahun integer not null,
  sub_bagian_id bigint not null,
  tanggal date not null,
  acara text not null,
  tempat text,
  jam_mulai time without time zone,
  jam_selesai time without time zone,
  jam_lembur numeric(4,1) not null default 3,
  no_sp_urut text,
  kode_surat text,
  tgl_sp date,
  dikunci_pada timestamp with time zone,
  dibuat_oleh uuid default auth.uid(),
  dibuat_pada timestamp with time zone not null default now(),
  diubah_pada timestamp with time zone not null default now()
);
create table if not exists public.lembur_peserta (
  id bigint generated always as identity not null,
  lembur_id bigint not null,
  pegawai_id bigint not null,
  tanggal date not null,
  urutan integer not null default 1,
  nama_cetak text not null,
  nip_cetak text,
  jabatan_cetak text,
  sebutan_cetak text,
  jenis_cetak jenis_pegawai not null,
  kelompok text not null,
  uang_makan bigint not null,
  pph_persen numeric(5,2) not null default 0,
  pph bigint not null default 0
);
create table if not exists public.lembur_tarif (
  id bigint generated always as identity not null,
  kelompok text not null,
  uang_makan bigint not null,
  pph_persen numeric(5,2) not null default 0,
  berlaku_dari date not null,
  berlaku_sampai date
);
create table if not exists public.lingkup_anggaran (
  pengguna_id uuid not null,
  lingkup text not null,
  diubah_oleh uuid,
  diubah_pada timestamp with time zone not null default now()
);
create table if not exists public.pagu_dipa (
  id bigint generated always as identity not null,
  tahun integer not null,
  jenis kode_dn_t not null,
  jumlah bigint not null,
  tanggal date not null default CURRENT_DATE,
  keterangan text not null,
  dicatat_oleh uuid,
  dicatat_pada timestamp with time zone not null default now(),
  sub_bagian_id bigint
);
create table if not exists public.pagu_lembur (
  id bigint generated always as identity not null,
  tahun integer not null,
  sub_bagian_id bigint not null,
  jumlah bigint not null,
  tanggal date not null default CURRENT_DATE,
  keterangan text not null,
  dicatat_oleh uuid,
  dicatat_pada timestamp with time zone not null default now()
);
create table if not exists public.pagu_rekening (
  id bigint generated always as identity not null,
  tahun integer not null,
  sub_bagian_id bigint not null,
  kode_rekening text not null,
  uraian text not null default ''::text,
  jumlah bigint not null,
  tanggal date not null default CURRENT_DATE,
  keterangan text not null,
  dicatat_oleh uuid,
  dicatat_pada timestamp with time zone not null default now()
);
create table if not exists public.pegawai (
  id bigint generated always as identity not null,
  jenis jenis_pegawai not null default 'ASN'::jenis_pegawai,
  nip text,
  tgl_lahir date,
  aktif boolean not null default true,
  dibuat_pada timestamp with time zone not null default now(),
  ket_spd text,
  sub_bagian_id bigint
);
create table if not exists public.pegawai_riwayat (
  id bigint generated always as identity not null,
  pegawai_id bigint not null,
  nama_lengkap text not null,
  golongan text,
  pangkat text,
  jabatan text,
  sebutan_laporan text,
  eselon eselon_t not null,
  is_kabag boolean not null default false,
  berlaku_dari date not null,
  berlaku_sampai date
);
create table if not exists public.pejabat (
  id bigint generated always as identity not null,
  peran peran_pejabat not null,
  pegawai_id bigint not null,
  sub_bagian_id bigint,
  jabatan_label text,
  berlaku_dari date not null,
  berlaku_sampai date
);
create table if not exists public.pejabat_kecamatan (
  id bigint generated always as identity not null,
  tujuan_id bigint not null,
  nama text not null,
  nip text,
  jabatan text not null,
  berlaku_dari date not null,
  berlaku_sampai date
);
create table if not exists public.pengaturan_aplikasi (
  id integer not null default 1,
  nama_app text,
  subjudul text,
  judul_tab text,
  judul_login text,
  subjudul_login text,
  label_login text,
  logo text,
  diubah_oleh uuid,
  diubah_pada timestamp with time zone not null default now()
);
create table if not exists public.pengaturan_tarif (
  id bigint generated always as identity not null,
  kunci text not null,
  nilai text not null,
  berlaku_dari date not null,
  berlaku_sampai date,
  alasan text,
  diubah_oleh uuid,
  dibuat_pada timestamp with time zone not null default now()
);
create table if not exists public.pengguna (
  id uuid not null,
  nama text not null,
  peran peran_pengguna not null,
  pegawai_id bigint,
  aktif boolean not null default true
);
create table if not exists public.penomoran (
  tahun integer not null,
  jenis text not null default 'SPD'::text,
  nomor_terakhir integer not null default 0
);
create table if not exists public.persetujuan (
  id bigint generated always as identity not null,
  kegiatan_id bigint not null,
  tahap text not null,
  oleh uuid,
  peran peran_pengguna,
  keputusan keputusan_t not null,
  catatan text,
  waktu timestamp with time zone not null default now()
);
create table if not exists public.peserta (
  id bigint generated always as identity not null,
  kegiatan_id bigint not null,
  pegawai_id bigint not null,
  pegawai_riwayat_id bigint,
  urutan integer not null,
  pengikut boolean not null default false,
  no_spd integer,
  tahun_spd integer,
  nama_cetak text,
  nip_cetak text,
  golongan_cetak text,
  pangkat_cetak text,
  jabatan_cetak text,
  sebutan_laporan_cetak text,
  eselon_cetak eselon_t,
  jenis_cetak jenis_pegawai,
  is_kabag_cetak boolean not null default false,
  tarif_dasar bigint not null default 0,
  tambahan_lembur bigint not null default 0,
  harian bigint not null default 0,
  transport bigint not null default 0,
  inap bigint not null default 0,
  kontribusi bigint not null default 0,
  representasi bigint not null default 0,
  jumlah bigint generated always as (((((harian + transport) + inap) + kontribusi) + representasi)) stored
);
create table if not exists public.rekening_subbagian (
  id bigint generated always as identity not null,
  sub_bagian_id bigint not null,
  tahun integer not null,
  kode_rek_dalam text,
  kode_rek_luar text,
  kode_rek_lembur text,
  dasar_lembur text
);
create table if not exists public.riwayat_cetak (
  id bigint generated always as identity not null,
  kegiatan_id bigint not null,
  dokumen text not null,
  dicetak_oleh uuid,
  waktu timestamp with time zone not null default now()
);
create table if not exists public.sub_bagian (
  id bigint generated always as identity not null,
  kode text not null,
  nama text not null,
  kode_rek_dalam text,
  kode_rek_luar text,
  sub_kegiatan text,
  kegiatan text
);
create table if not exists public.tarif_harian (
  id bigint generated always as identity not null,
  tujuan_id bigint not null,
  eselon eselon_t not null,
  nominal bigint not null,
  berlaku_dari date not null,
  berlaku_sampai date
);
create table if not exists public.templat_dokumen (
  id bigint generated always as identity not null,
  jenis text not null,
  kunci text not null,
  isi text not null,
  berlaku_dari date not null default '2026-01-01'::date
);
create table if not exists public.tentang_aplikasi (
  id integer not null default 1,
  judul text,
  isi text,
  diubah_oleh uuid,
  diubah_pada timestamp with time zone not null default now()
);
create table if not exists public.tujuan (
  id bigint generated always as identity not null,
  nama text not null,
  tingkat tingkat_tujuan not null,
  kab_induk text,
  provinsi text,
  kode_dn kode_dn_t generated always as (
CASE
    WHEN ((tingkat = 'KECAMATAN'::tingkat_tujuan) AND (kab_induk = '{{NAMA_KABUPATEN}}'::text)) THEN 'D'::kode_dn_t
    ELSE 'L'::kode_dn_t
END) stored,
  aktif boolean not null default true
);
create table if not exists public.uang_muka (
  id bigint generated always as identity not null,
  kegiatan_id bigint not null,
  pegawai_id bigint,
  jumlah bigint not null,
  tgl_diberikan date not null,
  keterangan text,
  tgl_perhitungan date,
  jumlah_disetor bigint not null default 0,
  diperhitungkan_oleh uuid,
  dicatat_oleh uuid,
  dicatat_pada timestamp with time zone not null default now()
);

-- Kendala (kunci utama, unik, pengecualian tumpang tindih, pemeriksaan, kunci asing)
alter table public.a2 add constraint a2_pkey PRIMARY KEY (id);
alter table public.akses_fitur add constraint akses_fitur_pkey PRIMARY KEY (pengguna_id, fitur);
alter table public.apel add constraint apel_pkey PRIMARY KEY (id);
alter table public.audit_log add constraint audit_log_pkey PRIMARY KEY (id);
alter table public.bon_buku add constraint bon_buku_pkey PRIMARY KEY (id);
alter table public.catatan_periksa add constraint catatan_periksa_pkey PRIMARY KEY (id);
alter table public.dokumen add constraint dokumen_pkey PRIMARY KEY (id);
alter table public.identitas_instansi add constraint identitas_instansi_pkey PRIMARY KEY (id);
alter table public.istilah add constraint istilah_pkey PRIMARY KEY (kunci);
alter table public.kas_buku add constraint kas_buku_pkey PRIMARY KEY (id);
alter table public.kegiatan add constraint kegiatan_pkey PRIMARY KEY (id);
alter table public.kegiatan_tujuan add constraint kegiatan_tujuan_pkey PRIMARY KEY (id);
alter table public.kendaraan add constraint kendaraan_pkey PRIMARY KEY (id);
alter table public.kinerja_capaian add constraint kinerja_capaian_pkey PRIMARY KEY (indikator_id, bulan);
alter table public.kinerja_indikator add constraint kinerja_indikator_pkey PRIMARY KEY (id);
alter table public.lampiran add constraint lampiran_pkey PRIMARY KEY (id);
alter table public.laporan_agenda add constraint laporan_agenda_pkey PRIMARY KEY (id);
alter table public.laporan_perjalanan add constraint laporan_perjalanan_pkey PRIMARY KEY (id);
alter table public.lembur_kegiatan add constraint lembur_kegiatan_pkey PRIMARY KEY (id);
alter table public.lembur_peserta add constraint lembur_peserta_pkey PRIMARY KEY (id);
alter table public.lembur_tarif add constraint lembur_tarif_pkey PRIMARY KEY (id);
alter table public.lingkup_anggaran add constraint lingkup_anggaran_pkey PRIMARY KEY (pengguna_id);
alter table public.pagu_dipa add constraint pagu_dipa_pkey PRIMARY KEY (id);
alter table public.pagu_lembur add constraint pagu_lembur_pkey PRIMARY KEY (id);
alter table public.pagu_rekening add constraint pagu_rekening_pkey PRIMARY KEY (id);
alter table public.pegawai add constraint pegawai_pkey PRIMARY KEY (id);
alter table public.pegawai_riwayat add constraint pegawai_riwayat_pkey PRIMARY KEY (id);
alter table public.pejabat add constraint pejabat_pkey PRIMARY KEY (id);
alter table public.pejabat_kecamatan add constraint pejabat_kecamatan_pkey PRIMARY KEY (id);
alter table public.pengaturan_aplikasi add constraint pengaturan_aplikasi_pkey PRIMARY KEY (id);
alter table public.pengaturan_tarif add constraint pengaturan_tarif_pkey PRIMARY KEY (id);
alter table public.pengguna add constraint pengguna_pkey PRIMARY KEY (id);
alter table public.penomoran add constraint penomoran_pkey PRIMARY KEY (tahun, jenis);
alter table public.persetujuan add constraint persetujuan_pkey PRIMARY KEY (id);
alter table public.peserta add constraint peserta_pkey PRIMARY KEY (id);
alter table public.rekening_subbagian add constraint rekening_subbagian_pkey PRIMARY KEY (id);
alter table public.riwayat_cetak add constraint riwayat_cetak_pkey PRIMARY KEY (id);
alter table public.sub_bagian add constraint sub_bagian_pkey PRIMARY KEY (id);
alter table public.tarif_harian add constraint tarif_harian_pkey PRIMARY KEY (id);
alter table public.templat_dokumen add constraint templat_dokumen_pkey PRIMARY KEY (id);
alter table public.tentang_aplikasi add constraint tentang_aplikasi_pkey PRIMARY KEY (id);
alter table public.tujuan add constraint tujuan_pkey PRIMARY KEY (id);
alter table public.uang_muka add constraint uang_muka_pkey PRIMARY KEY (id);
alter table public.a2 add constraint a2_nomor_unik UNIQUE (tahun, no_a2);
alter table public.apel add constraint apel_tanggal_pegawai_id_key UNIQUE (tanggal, pegawai_id);
alter table public.kegiatan_tujuan add constraint kegiatan_tujuan_kegiatan_id_tujuan_id_key UNIQUE (kegiatan_id, tujuan_id);
alter table public.kendaraan add constraint kendaraan_nopol_key UNIQUE (nopol);
alter table public.laporan_perjalanan add constraint laporan_perjalanan_kegiatan_id_key UNIQUE (kegiatan_id);
alter table public.lembur_peserta add constraint lembur_peserta_lembur_id_pegawai_id_key UNIQUE (lembur_id, pegawai_id);
alter table public.lembur_peserta add constraint lembur_satu_kali_per_hari UNIQUE (pegawai_id, tanggal);
alter table public.pegawai add constraint pegawai_nip_key UNIQUE (nip);
alter table public.peserta add constraint peserta_kegiatan_id_pegawai_id_key UNIQUE (kegiatan_id, pegawai_id);
alter table public.peserta add constraint peserta_kegiatan_id_urutan_key UNIQUE (kegiatan_id, urutan) DEFERRABLE INITIALLY DEFERRED;
alter table public.rekening_subbagian add constraint rekening_subbagian_sub_bagian_id_tahun_key UNIQUE (sub_bagian_id, tahun);
alter table public.sub_bagian add constraint sub_bagian_kode_key UNIQUE (kode);
alter table public.templat_dokumen add constraint templat_dokumen_jenis_kunci_berlaku_dari_key UNIQUE (jenis, kunci, berlaku_dari);
alter table public.tujuan add constraint tujuan_nama_key UNIQUE (nama);
alter table public.lembur_tarif add constraint lembur_tarif_tumpang_tindih EXCLUDE USING gist (kelompok WITH =, daterange(berlaku_dari, COALESCE((berlaku_sampai + 1), 'infinity'::date), '[)'::text) WITH &&);
alter table public.pegawai_riwayat add constraint riwayat_tidak_tumpang_tindih EXCLUDE USING gist (pegawai_id WITH =, daterange(berlaku_dari, COALESCE((berlaku_sampai + 1), 'infinity'::date), '[)'::text) WITH &&);
alter table public.pejabat add constraint pejabat_tidak_tumpang_tindih EXCLUDE USING gist (peran WITH =, COALESCE(sub_bagian_id, (0)::bigint) WITH =, daterange(berlaku_dari, COALESCE((berlaku_sampai + 1), 'infinity'::date), '[)'::text) WITH &&);
alter table public.pejabat_kecamatan add constraint pejabat_kec_tidak_tumpang_tindih EXCLUDE USING gist (tujuan_id WITH =, jabatan WITH =, daterange(berlaku_dari, COALESCE((berlaku_sampai + 1), 'infinity'::date), '[)'::text) WITH &&);
alter table public.pengaturan_tarif add constraint pengaturan_tidak_tumpang_tindih EXCLUDE USING gist (kunci WITH =, daterange(berlaku_dari, COALESCE((berlaku_sampai + 1), 'infinity'::date), '[)'::text) WITH &&);
alter table public.tarif_harian add constraint tarif_tidak_tumpang_tindih EXCLUDE USING gist (tujuan_id WITH =, eselon WITH =, daterange(berlaku_dari, COALESCE((berlaku_sampai + 1), 'infinity'::date), '[)'::text) WITH &&);
alter table public.a2 add constraint a2_bon_wajar CHECK (((sumber_bayar = 'BON'::text) = (bon_pegawai_id IS NOT NULL)));
alter table public.a2 add constraint a2_bruto_check CHECK ((bruto > 0));
alter table public.a2 add constraint a2_kode_rekening_check CHECK ((length(btrim(kode_rekening)) > 0));
alter table public.a2 add constraint a2_lain_lain_check CHECK ((lain_lain >= 0));
alter table public.a2 add constraint a2_no_a2_check CHECK ((length(btrim(no_a2)) > 0));
alter table public.a2 add constraint a2_potongan_wajar CHECK ((((((((pph21 + pph22) + pph23) + pph4_2) + ppn) + sspd) + lain_lain) <= bruto));
alter table public.a2 add constraint a2_pph21_check CHECK ((pph21 >= 0));
alter table public.a2 add constraint a2_pph22_check CHECK ((pph22 >= 0));
alter table public.a2 add constraint a2_pph23_check CHECK ((pph23 >= 0));
alter table public.a2 add constraint a2_pph4_2_check CHECK ((pph4_2 >= 0));
alter table public.a2 add constraint a2_ppn_check CHECK ((ppn >= 0));
alter table public.a2 add constraint a2_sspd_check CHECK ((sspd >= 0));
alter table public.a2 add constraint a2_status_spj_check CHECK ((status_spj = ANY (ARRAY['BERKAS'::text, 'LUNAS'::text])));
alter table public.a2 add constraint a2_sumber_bayar_check CHECK ((sumber_bayar = ANY (ARRAY['KAS'::text, 'BANK'::text, 'BON'::text, 'TIDAK'::text])));
alter table public.a2 add constraint a2_tahun_check CHECK (((tahun >= 2000) AND (tahun <= 2100)));
alter table public.a2 add constraint a2_uraian_check CHECK ((length(btrim(uraian)) > 0));
alter table public.apel add constraint apel_status_check CHECK ((status = ANY (ARRAY['HADIR'::text, 'IJIN'::text, 'DL'::text, 'ALPHA'::text])));
alter table public.bon_buku add constraint bon_buku_jenis_check CHECK ((jenis = ANY (ARRAY['BON'::text, 'SETOR'::text])));
alter table public.bon_buku add constraint bon_buku_jumlah_check CHECK ((jumlah > 0));
alter table public.bon_buku add constraint bon_buku_kategori_check CHECK ((kategori = ANY (ARRAY['UANG_MUKA'::text, 'LAINNYA'::text])));
alter table public.bon_buku add constraint bon_buku_tahun_check CHECK (((tahun >= 2000) AND (tahun <= 2100)));
alter table public.bon_buku add constraint bon_kategori_wajar CHECK ((((jenis = 'BON'::text) AND (kategori IS NOT NULL)) OR ((jenis = 'SETOR'::text) AND (kategori IS NULL))));
alter table public.catatan_periksa add constraint catatan_periksa_bulan_check CHECK (((bulan >= 0) AND (bulan <= 12)));
alter table public.catatan_periksa add constraint catatan_periksa_catatan_check CHECK ((length(btrim(catatan)) > 0));
alter table public.catatan_periksa add constraint catatan_periksa_jenis_check CHECK ((jenis = ANY (ARRAY['SPPD'::text, 'LEMBUR'::text, 'A2'::text, 'BON'::text])));
alter table public.catatan_periksa add constraint catatan_periksa_status_check CHECK ((status = ANY (ARRAY['TERBUKA'::text, 'DIPERBAIKI'::text, 'SELESAI'::text])));
alter table public.catatan_periksa add constraint catatan_periksa_tahun_check CHECK (((tahun >= 2000) AND (tahun <= 2100)));
alter table public.dokumen add constraint dokumen_kategori_check CHECK (((btrim(kategori) <> ''::text) AND (length(kategori) <= 60)));
alter table public.dokumen add constraint dokumen_perihal_check CHECK ((btrim(perihal) <> ''::text));
alter table public.dokumen add constraint dokumen_tahun_check CHECK (((tahun >= 2000) AND (tahun <= 2100)));
alter table public.dokumen add constraint dokumen_tautan_check CHECK (((tautan IS NULL) OR (tautan ~* '^https?://'::text)));
alter table public.identitas_instansi add constraint identitas_instansi_id_check CHECK ((id = 1));
alter table public.kas_buku add constraint kas_arah_sesuai CHECK ((((jenis = ANY (ARRAY['SALDO_AWAL'::text, 'UP'::text, 'GU'::text, 'TU'::text, 'BON_KEMBALI'::text])) AND (arah = 'MASUK'::text)) OR ((jenis = ANY (ARRAY['BON'::text, 'BELANJA'::text, 'PAJAK'::text])) AND (arah = 'KELUAR'::text)) OR (jenis = ANY (ARRAY['PINDAH'::text, 'LAIN'::text]))));
alter table public.kas_buku add constraint kas_buku_akun_check CHECK ((akun = ANY (ARRAY['KAS'::text, 'BANK'::text])));
alter table public.kas_buku add constraint kas_buku_arah_check CHECK ((arah = ANY (ARRAY['MASUK'::text, 'KELUAR'::text])));
alter table public.kas_buku add constraint kas_buku_jenis_check CHECK ((jenis = ANY (ARRAY['SALDO_AWAL'::text, 'UP'::text, 'GU'::text, 'TU'::text, 'PINDAH'::text, 'BON'::text, 'BON_KEMBALI'::text, 'BELANJA'::text, 'PAJAK'::text, 'LAIN'::text])));
alter table public.kas_buku add constraint kas_buku_jumlah_check CHECK ((jumlah > 0));
alter table public.kas_buku add constraint kas_buku_tahun_check CHECK (((tahun >= 2000) AND (tahun <= 2100)));
alter table public.kegiatan add constraint lembur_hanya_d CHECK ((NOT (is_lembur AND (kode_dn = 'L'::kode_dn_t))));
alter table public.kegiatan add constraint st_saja_tanpa_lembur CHECK (((jenis = 'SPPD'::jenis_kegiatan) OR (NOT is_lembur)));
alter table public.kegiatan add constraint tanggal_valid CHECK ((tgl_kembali >= tgl_berangkat));
alter table public.kinerja_capaian add constraint kinerja_capaian_bulan_check CHECK (((bulan >= 1) AND (bulan <= 12)));
alter table public.kinerja_indikator add constraint kinerja_indikator_agregat_check CHECK ((agregat = ANY (ARRAY['JUMLAH'::text, 'RATA'::text, 'TERAKHIR'::text])));
alter table public.kinerja_indikator add constraint kinerja_indikator_nama_check CHECK ((btrim(nama) <> ''::text));
alter table public.kinerja_indikator add constraint kinerja_indikator_tahun_check CHECK (((tahun >= 2000) AND (tahun <= 2100)));
alter table public.kinerja_indikator add constraint kinerja_indikator_target_check CHECK ((target >= (0)::numeric));
alter table public.laporan_perjalanan add constraint laporan_perjalanan_status_check CHECK ((status = ANY (ARRAY['DRAFT'::text, 'FINAL'::text])));
alter table public.lembur_tarif add constraint lembur_tarif_kelompok_check CHECK ((kelompok = ANY (ARRAY['I'::text, 'II'::text, 'III'::text, 'IV'::text, 'PPPK'::text, 'NON_ASN'::text])));
alter table public.lembur_tarif add constraint lembur_tarif_pph_persen_check CHECK (((pph_persen >= (0)::numeric) AND (pph_persen <= (100)::numeric)));
alter table public.lembur_tarif add constraint lembur_tarif_rentang CHECK (((berlaku_sampai IS NULL) OR (berlaku_sampai >= berlaku_dari)));
alter table public.lembur_tarif add constraint lembur_tarif_uang_makan_check CHECK ((uang_makan >= 0));
alter table public.lingkup_anggaran add constraint lingkup_anggaran_lingkup_check CHECK ((lingkup = ANY (ARRAY['SEMUA'::text, 'SENDIRI'::text])));
alter table public.pagu_dipa add constraint pagu_dipa_jumlah_check CHECK ((jumlah >= 0));
alter table public.pagu_dipa add constraint pagu_dipa_keterangan_check CHECK ((length(TRIM(BOTH FROM keterangan)) > 0));
alter table public.pagu_dipa add constraint pagu_dipa_tahun_check CHECK (((tahun >= 2000) AND (tahun <= 2100)));
alter table public.pagu_dipa add constraint pagu_subbagian_wajib CHECK ((sub_bagian_id IS NOT NULL)) NOT VALID;
alter table public.pagu_lembur add constraint pagu_lembur_jumlah_check CHECK ((jumlah >= 0));
alter table public.pagu_lembur add constraint pagu_lembur_keterangan_check CHECK ((length(TRIM(BOTH FROM keterangan)) > 0));
alter table public.pagu_lembur add constraint pagu_lembur_tahun_check CHECK (((tahun >= 2000) AND (tahun <= 2100)));
alter table public.pagu_rekening add constraint pagu_rekening_jumlah_check CHECK ((jumlah >= 0));
alter table public.pagu_rekening add constraint pagu_rekening_keterangan_check CHECK ((length(btrim(keterangan)) > 0));
alter table public.pagu_rekening add constraint pagu_rekening_kode_rekening_check CHECK ((length(btrim(kode_rekening)) > 0));
alter table public.pagu_rekening add constraint pagu_rekening_tahun_check CHECK (((tahun >= 2000) AND (tahun <= 2100)));
alter table public.pegawai add constraint asn_wajib_nip CHECK (((jenis = 'NON_ASN'::jenis_pegawai) OR (nip IS NOT NULL)));
alter table public.pegawai_riwayat add constraint rentang_valid CHECK (((berlaku_sampai IS NULL) OR (berlaku_sampai >= berlaku_dari)));
alter table public.pejabat add constraint pptk_wajib_subbag CHECK (((peran = 'PPTK'::peran_pejabat) = (sub_bagian_id IS NOT NULL)));
alter table public.pejabat add constraint rentang_valid CHECK (((berlaku_sampai IS NULL) OR (berlaku_sampai >= berlaku_dari)));
alter table public.pejabat_kecamatan add constraint rentang_valid CHECK (((berlaku_sampai IS NULL) OR (berlaku_sampai >= berlaku_dari)));
alter table public.pengaturan_aplikasi add constraint pengaturan_aplikasi_id_check CHECK ((id = 1));
alter table public.pengaturan_tarif add constraint rentang_valid CHECK (((berlaku_sampai IS NULL) OR (berlaku_sampai >= berlaku_dari)));
alter table public.peserta add constraint peserta_harian_check CHECK ((harian >= 0));
alter table public.peserta add constraint peserta_inap_check CHECK ((inap >= 0));
alter table public.peserta add constraint peserta_kontribusi_check CHECK ((kontribusi >= 0));
alter table public.peserta add constraint peserta_representasi_check CHECK ((representasi >= 0));
alter table public.peserta add constraint peserta_tambahan_lembur_check CHECK ((tambahan_lembur >= 0));
alter table public.peserta add constraint peserta_tarif_dasar_check CHECK ((tarif_dasar >= 0));
alter table public.peserta add constraint peserta_transport_check CHECK ((transport >= 0));
alter table public.peserta add constraint peserta_urutan_check CHECK ((urutan >= 1));
alter table public.rekening_subbagian add constraint rekening_subbagian_tahun_check CHECK (((tahun >= 2000) AND (tahun <= 2100)));
alter table public.riwayat_cetak add constraint riwayat_cetak_dokumen_check CHECK ((dokumen = ANY (ARRAY['SPD'::text, 'KUITANSI'::text, 'RPD'::text, 'REKAP_RPD'::text, 'SURAT_TUGAS'::text, 'NOTA_DINAS'::text])));
alter table public.tarif_harian add constraint rentang_valid CHECK (((berlaku_sampai IS NULL) OR (berlaku_sampai >= berlaku_dari)));
alter table public.tarif_harian add constraint tarif_harian_nominal_check CHECK ((nominal >= 0));
alter table public.templat_dokumen add constraint templat_dokumen_jenis_check CHECK ((jenis = ANY (ARRAY['SURAT_TUGAS_SEKDA'::text, 'SURAT_TUGAS_KABAG'::text, 'NOTA_DINAS'::text])));
alter table public.tentang_aplikasi add constraint tentang_aplikasi_id_check CHECK ((id = 1));
alter table public.tujuan add constraint bukan_kecamatan_kantor CHECK ((NOT ((tingkat = 'KECAMATAN'::tingkat_tujuan) AND (kab_induk = '{{NAMA_KABUPATEN}}'::text) AND (lower(nama) = ANY (ARRAY['{{KECAMATAN_KANTOR}}'::text, 'kecamatan {{KECAMATAN_KANTOR}}'::text])))));
alter table public.tujuan add constraint kecamatan_wajib_induk CHECK (((tingkat <> 'KECAMATAN'::tingkat_tujuan) OR (kab_induk IS NOT NULL)));
alter table public.uang_muka add constraint setor_perlu_perhitungan CHECK (((tgl_perhitungan IS NOT NULL) OR (jumlah_disetor = 0)));
alter table public.uang_muka add constraint setor_tidak_melebihi CHECK ((jumlah_disetor <= jumlah));
alter table public.uang_muka add constraint uang_muka_jumlah_check CHECK ((jumlah > 0));
alter table public.uang_muka add constraint uang_muka_jumlah_disetor_check CHECK ((jumlah_disetor >= 0));
alter table public.a2 add constraint a2_bon_pegawai_id_fkey FOREIGN KEY (bon_pegawai_id) REFERENCES pegawai(id);
alter table public.a2 add constraint a2_dicatat_oleh_fkey FOREIGN KEY (dicatat_oleh) REFERENCES pengguna(id) ON DELETE SET NULL;
alter table public.a2 add constraint a2_sub_bagian_id_fkey FOREIGN KEY (sub_bagian_id) REFERENCES sub_bagian(id);
alter table public.akses_fitur add constraint akses_fitur_diubah_oleh_fkey FOREIGN KEY (diubah_oleh) REFERENCES pengguna(id) ON DELETE SET NULL;
alter table public.akses_fitur add constraint akses_fitur_pengguna_id_fkey FOREIGN KEY (pengguna_id) REFERENCES pengguna(id) ON DELETE CASCADE;
alter table public.apel add constraint apel_dicatat_oleh_fkey FOREIGN KEY (dicatat_oleh) REFERENCES pengguna(id) ON DELETE SET NULL;
alter table public.apel add constraint apel_pegawai_id_fkey FOREIGN KEY (pegawai_id) REFERENCES pegawai(id);
alter table public.bon_buku add constraint bon_buku_dicatat_oleh_fkey FOREIGN KEY (dicatat_oleh) REFERENCES pengguna(id) ON DELETE SET NULL;
alter table public.bon_buku add constraint bon_buku_pegawai_id_fkey FOREIGN KEY (pegawai_id) REFERENCES pegawai(id);
alter table public.catatan_periksa add constraint catatan_periksa_dibuat_oleh_fkey FOREIGN KEY (dibuat_oleh) REFERENCES pengguna(id) ON DELETE SET NULL;
alter table public.catatan_periksa add constraint catatan_periksa_diperbaiki_oleh_fkey FOREIGN KEY (diperbaiki_oleh) REFERENCES pengguna(id) ON DELETE SET NULL;
alter table public.catatan_periksa add constraint catatan_periksa_pemilik_fkey FOREIGN KEY (pemilik) REFERENCES pengguna(id) ON DELETE SET NULL;
alter table public.catatan_periksa add constraint catatan_periksa_selesai_oleh_fkey FOREIGN KEY (selesai_oleh) REFERENCES pengguna(id) ON DELETE SET NULL;
alter table public.dokumen add constraint dokumen_dicatat_oleh_fkey FOREIGN KEY (dicatat_oleh) REFERENCES pengguna(id) ON DELETE SET NULL;
alter table public.dokumen add constraint dokumen_sub_bagian_id_fkey FOREIGN KEY (sub_bagian_id) REFERENCES sub_bagian(id);
alter table public.identitas_instansi add constraint identitas_instansi_diubah_oleh_fkey FOREIGN KEY (diubah_oleh) REFERENCES pengguna(id) ON DELETE SET NULL;
alter table public.kas_buku add constraint kas_buku_a2_id_fkey FOREIGN KEY (a2_id) REFERENCES a2(id) ON DELETE CASCADE;
alter table public.kas_buku add constraint kas_buku_bon_id_fkey FOREIGN KEY (bon_id) REFERENCES bon_buku(id) ON DELETE CASCADE;
alter table public.kas_buku add constraint kas_buku_dicatat_oleh_fkey FOREIGN KEY (dicatat_oleh) REFERENCES pengguna(id) ON DELETE SET NULL;
alter table public.kegiatan add constraint kegiatan_diajukan_oleh_fkey FOREIGN KEY (diajukan_oleh) REFERENCES pengguna(id) ON DELETE SET NULL;
alter table public.kegiatan add constraint kegiatan_dibuat_oleh_fkey FOREIGN KEY (dibuat_oleh) REFERENCES pengguna(id) ON DELETE SET NULL;
alter table public.kegiatan add constraint kegiatan_diverifikasi_oleh_fkey FOREIGN KEY (diverifikasi_oleh) REFERENCES pengguna(id) ON DELETE SET NULL;
alter table public.kegiatan add constraint kegiatan_kendaraan_id_fkey FOREIGN KEY (kendaraan_id) REFERENCES kendaraan(id);
alter table public.kegiatan add constraint kegiatan_sub_bagian_id_fkey FOREIGN KEY (sub_bagian_id) REFERENCES sub_bagian(id);
alter table public.kegiatan_tujuan add constraint kegiatan_tujuan_kegiatan_id_fkey FOREIGN KEY (kegiatan_id) REFERENCES kegiatan(id) ON DELETE CASCADE;
alter table public.kegiatan_tujuan add constraint kegiatan_tujuan_tujuan_id_fkey FOREIGN KEY (tujuan_id) REFERENCES tujuan(id);
alter table public.kinerja_capaian add constraint kinerja_capaian_diubah_oleh_fkey FOREIGN KEY (diubah_oleh) REFERENCES pengguna(id) ON DELETE SET NULL;
alter table public.kinerja_capaian add constraint kinerja_capaian_indikator_id_fkey FOREIGN KEY (indikator_id) REFERENCES kinerja_indikator(id) ON DELETE CASCADE;
alter table public.kinerja_indikator add constraint kinerja_indikator_dicatat_oleh_fkey FOREIGN KEY (dicatat_oleh) REFERENCES pengguna(id) ON DELETE SET NULL;
alter table public.kinerja_indikator add constraint kinerja_indikator_sub_bagian_id_fkey FOREIGN KEY (sub_bagian_id) REFERENCES sub_bagian(id);
alter table public.lampiran add constraint lampiran_laporan_id_fkey FOREIGN KEY (laporan_id) REFERENCES laporan_perjalanan(id) ON DELETE CASCADE;
alter table public.laporan_agenda add constraint laporan_agenda_laporan_id_fkey FOREIGN KEY (laporan_id) REFERENCES laporan_perjalanan(id) ON DELETE CASCADE;
alter table public.laporan_perjalanan add constraint laporan_perjalanan_disusun_oleh_fkey FOREIGN KEY (disusun_oleh) REFERENCES pegawai(id);
alter table public.laporan_perjalanan add constraint laporan_perjalanan_kegiatan_id_fkey FOREIGN KEY (kegiatan_id) REFERENCES kegiatan(id) ON DELETE CASCADE;
alter table public.lembur_kegiatan add constraint lembur_kegiatan_sub_bagian_id_fkey FOREIGN KEY (sub_bagian_id) REFERENCES sub_bagian(id);
alter table public.lembur_peserta add constraint lembur_peserta_lembur_id_fkey FOREIGN KEY (lembur_id) REFERENCES lembur_kegiatan(id) ON DELETE CASCADE;
alter table public.lembur_peserta add constraint lembur_peserta_pegawai_id_fkey FOREIGN KEY (pegawai_id) REFERENCES pegawai(id);
alter table public.lingkup_anggaran add constraint lingkup_anggaran_diubah_oleh_fkey FOREIGN KEY (diubah_oleh) REFERENCES pengguna(id) ON DELETE SET NULL;
alter table public.lingkup_anggaran add constraint lingkup_anggaran_pengguna_id_fkey FOREIGN KEY (pengguna_id) REFERENCES pengguna(id) ON DELETE CASCADE;
alter table public.pagu_dipa add constraint pagu_dipa_dicatat_oleh_fkey FOREIGN KEY (dicatat_oleh) REFERENCES pengguna(id) ON DELETE SET NULL;
alter table public.pagu_dipa add constraint pagu_dipa_sub_bagian_id_fkey FOREIGN KEY (sub_bagian_id) REFERENCES sub_bagian(id);
alter table public.pagu_lembur add constraint pagu_lembur_dicatat_oleh_fkey FOREIGN KEY (dicatat_oleh) REFERENCES pengguna(id) ON DELETE SET NULL;
alter table public.pagu_lembur add constraint pagu_lembur_sub_bagian_id_fkey FOREIGN KEY (sub_bagian_id) REFERENCES sub_bagian(id) ON DELETE CASCADE;
alter table public.pagu_rekening add constraint pagu_rekening_dicatat_oleh_fkey FOREIGN KEY (dicatat_oleh) REFERENCES pengguna(id) ON DELETE SET NULL;
alter table public.pagu_rekening add constraint pagu_rekening_sub_bagian_id_fkey FOREIGN KEY (sub_bagian_id) REFERENCES sub_bagian(id);
alter table public.pegawai add constraint pegawai_sub_bagian_id_fkey FOREIGN KEY (sub_bagian_id) REFERENCES sub_bagian(id);
alter table public.pegawai_riwayat add constraint pegawai_riwayat_pegawai_id_fkey FOREIGN KEY (pegawai_id) REFERENCES pegawai(id) ON DELETE RESTRICT;
alter table public.pejabat add constraint pejabat_pegawai_id_fkey FOREIGN KEY (pegawai_id) REFERENCES pegawai(id);
alter table public.pejabat add constraint pejabat_sub_bagian_id_fkey FOREIGN KEY (sub_bagian_id) REFERENCES sub_bagian(id);
alter table public.pejabat_kecamatan add constraint pejabat_kecamatan_tujuan_id_fkey FOREIGN KEY (tujuan_id) REFERENCES tujuan(id);
alter table public.pengaturan_aplikasi add constraint pengaturan_aplikasi_diubah_oleh_fkey FOREIGN KEY (diubah_oleh) REFERENCES pengguna(id) ON DELETE SET NULL;
alter table public.pengaturan_tarif add constraint pengaturan_tarif_diubah_oleh_fkey FOREIGN KEY (diubah_oleh) REFERENCES pengguna(id) ON DELETE SET NULL;
alter table public.pengguna add constraint pengguna_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.pengguna add constraint pengguna_pegawai_id_fkey FOREIGN KEY (pegawai_id) REFERENCES pegawai(id);
alter table public.persetujuan add constraint persetujuan_kegiatan_id_fkey FOREIGN KEY (kegiatan_id) REFERENCES kegiatan(id) ON DELETE CASCADE;
alter table public.persetujuan add constraint persetujuan_oleh_fkey FOREIGN KEY (oleh) REFERENCES pengguna(id) ON DELETE SET NULL;
alter table public.peserta add constraint peserta_kegiatan_id_fkey FOREIGN KEY (kegiatan_id) REFERENCES kegiatan(id) ON DELETE CASCADE;
alter table public.peserta add constraint peserta_pegawai_id_fkey FOREIGN KEY (pegawai_id) REFERENCES pegawai(id);
alter table public.peserta add constraint peserta_pegawai_riwayat_id_fkey FOREIGN KEY (pegawai_riwayat_id) REFERENCES pegawai_riwayat(id);
alter table public.rekening_subbagian add constraint rekening_subbagian_sub_bagian_id_fkey FOREIGN KEY (sub_bagian_id) REFERENCES sub_bagian(id);
alter table public.riwayat_cetak add constraint riwayat_cetak_dicetak_oleh_fkey FOREIGN KEY (dicetak_oleh) REFERENCES pengguna(id) ON DELETE SET NULL;
alter table public.riwayat_cetak add constraint riwayat_cetak_kegiatan_id_fkey FOREIGN KEY (kegiatan_id) REFERENCES kegiatan(id) ON DELETE CASCADE;
alter table public.tarif_harian add constraint tarif_harian_tujuan_id_fkey FOREIGN KEY (tujuan_id) REFERENCES tujuan(id);
alter table public.tentang_aplikasi add constraint tentang_aplikasi_diubah_oleh_fkey FOREIGN KEY (diubah_oleh) REFERENCES pengguna(id) ON DELETE SET NULL;
alter table public.uang_muka add constraint uang_muka_dicatat_oleh_fkey FOREIGN KEY (dicatat_oleh) REFERENCES pengguna(id) ON DELETE SET NULL;
alter table public.uang_muka add constraint uang_muka_diperhitungkan_oleh_fkey FOREIGN KEY (diperhitungkan_oleh) REFERENCES pengguna(id) ON DELETE SET NULL;
alter table public.uang_muka add constraint uang_muka_kegiatan_id_fkey FOREIGN KEY (kegiatan_id) REFERENCES kegiatan(id);
alter table public.uang_muka add constraint uang_muka_pegawai_id_fkey FOREIGN KEY (pegawai_id) REFERENCES pegawai(id);

-- Indeks
CREATE INDEX IF NOT EXISTS a2_bon ON public.a2 USING btree (bon_pegawai_id) WHERE (bon_pegawai_id IS NOT NULL);
CREATE INDEX IF NOT EXISTS a2_cari ON public.a2 USING btree (tahun, tanggal, id);
CREATE INDEX IF NOT EXISTS a2_rekening ON public.a2 USING btree (tahun, sub_bagian_id, kode_rekening);
CREATE INDEX IF NOT EXISTS a2_spj ON public.a2 USING btree (tahun, status_spj);
CREATE INDEX IF NOT EXISTS apel_pegawai ON public.apel USING btree (pegawai_id, tanggal);
CREATE INDEX IF NOT EXISTS audit_log_tabel_baris_id_idx ON public.audit_log USING btree (tabel, baris_id);
CREATE INDEX IF NOT EXISTS bon_buku_pegawai ON public.bon_buku USING btree (pegawai_id, tanggal, id);
CREATE INDEX IF NOT EXISTS bon_buku_tahun ON public.bon_buku USING btree (tahun, tanggal, id);
CREATE INDEX IF NOT EXISTS catatan_periksa_pemilik ON public.catatan_periksa USING btree (pemilik) WHERE (pemilik IS NOT NULL);
CREATE INDEX IF NOT EXISTS catatan_periksa_ref ON public.catatan_periksa USING btree (tahun, jenis, ref_id, bulan);
CREATE INDEX IF NOT EXISTS catatan_periksa_status ON public.catatan_periksa USING btree (status);
CREATE INDEX IF NOT EXISTS dokumen_cari ON public.dokumen USING btree (tahun, tanggal DESC, id DESC);
CREATE INDEX IF NOT EXISTS kas_buku_a2 ON public.kas_buku USING btree (a2_id) WHERE (a2_id IS NOT NULL);
CREATE INDEX IF NOT EXISTS kas_buku_bon ON public.kas_buku USING btree (bon_id) WHERE (bon_id IS NOT NULL);
CREATE INDEX IF NOT EXISTS kas_buku_cari ON public.kas_buku USING btree (tahun, tanggal, id);
CREATE INDEX IF NOT EXISTS kas_buku_pindah ON public.kas_buku USING btree (kelompok_pindah) WHERE (kelompok_pindah IS NOT NULL);
CREATE INDEX IF NOT EXISTS kegiatan_status_idx ON public.kegiatan USING btree (status);
CREATE INDEX IF NOT EXISTS kegiatan_sub_bagian_id_idx ON public.kegiatan USING btree (sub_bagian_id);
CREATE INDEX IF NOT EXISTS kegiatan_tahun_tgl_berangkat_idx ON public.kegiatan USING btree (tahun, tgl_berangkat);
CREATE INDEX IF NOT EXISTS kinerja_indikator_tahun ON public.kinerja_indikator USING btree (tahun, urutan, id);
CREATE INDEX IF NOT EXISTS lembur_kegiatan_sub_tgl ON public.lembur_kegiatan USING btree (sub_bagian_id, tanggal);
CREATE INDEX IF NOT EXISTS lembur_peserta_lembur ON public.lembur_peserta USING btree (lembur_id);
CREATE INDEX IF NOT EXISTS pagu_dipa_cari2 ON public.pagu_dipa USING btree (tahun, sub_bagian_id, jenis, tanggal DESC, id DESC);
CREATE INDEX IF NOT EXISTS pagu_lembur_cari ON public.pagu_lembur USING btree (tahun, sub_bagian_id, tanggal DESC, id DESC);
CREATE INDEX IF NOT EXISTS pagu_rekening_cari ON public.pagu_rekening USING btree (tahun, sub_bagian_id, kode_rekening, tanggal DESC, id DESC);
CREATE INDEX IF NOT EXISTS pegawai_riwayat_pegawai_id_berlaku_dari_idx ON public.pegawai_riwayat USING btree (pegawai_id, berlaku_dari);
CREATE INDEX IF NOT EXISTS peserta_pegawai_id_idx ON public.peserta USING btree (pegawai_id);
CREATE INDEX IF NOT EXISTS peserta_tahun_spd_no_spd_idx ON public.peserta USING btree (tahun_spd, no_spd);
CREATE INDEX IF NOT EXISTS uang_muka_kegiatan ON public.uang_muka USING btree (kegiatan_id);

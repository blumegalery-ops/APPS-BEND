-- =====================================================================
-- 04_data_dasar.sql  -  Data dasar: aturan tarif, tarif uang makan lembur, dan kop surat awal.
-- Isian {{...}} diisi otomatis oleh siapkan.py dari konfigurasi.json. Aman dijalankan berulang (tidak menggandakan baris).
-- Mulai berlaku: TANGGAL_MULAI. Bila peraturan berubah, jangan ubah baris ini; tambah baris baru berlaku-tanggal di aplikasi
-- (Master data > Pengaturan, Tarif lembur, Tarif harian).
-- =====================================================================
set client_min_messages = warning;

-- Aturan perhitungan biaya (periksa kesesuaiannya dengan peraturan instansi Anda; lihat panduan/02_PENYESUAIAN.md bagian 5)
insert into pengaturan_tarif (kunci, nilai, berlaku_dari, alasan)
select v.kunci, v.nilai, date '{{TANGGAL_MULAI}}', v.alasan
from (values
  ('LEMBUR_DALAM_DAERAH',             '70000',    'Tambahan uang harian kegiatan dalam daerah 8 jam atau lebih (dikalikan lama hari)'),
  ('NON_ASN_LUAR_DAERAH_MODE',        'ESELON_V', 'ESELON_V = tarif eselon V; TETAP = pakai NON_ASN_LUAR_DAERAH_NOMINAL'),
  ('NON_ASN_LUAR_DAERAH_NOMINAL',     '50000',    'Dipakai hanya bila mode = TETAP'),
  ('LAPORAN_WAJIB_SEBELUM_DICAIRKAN', 'false',    'true = Nota Dinas harus berstatus FINAL sebelum Dicairkan'),
  ('LEMBUR_JAM_PER_HARI',             '3',        'Jam lembur yang dihitung per hari (uang makan lembur dibayar satu kali per hari)')
) as v(kunci, nilai, alasan)
where not exists (select 1 from pengaturan_tarif p where p.kunci = v.kunci);

-- Uang makan lembur per orang per hari dan PPh 21. CONTOH BENTUK: ganti dengan ketentuan instansi Anda (Master data > Tarif lembur).
insert into lembur_tarif (kelompok, uang_makan, pph_persen, berlaku_dari)
select v.kelompok, v.uang_makan, v.pph, date '{{TANGGAL_MULAI}}'
from (values ('I', 35000, 0), ('II', 35000, 0), ('III', 37000, 5), ('IV', 41000, 15), ('PPPK', 35000, 0), ('NON_ASN', 35000, 0))
     as v(kelompok, uang_makan, pph)
where not exists (select 1 from lembur_tarif x where x.kelompok = v.kelompok);

-- Kop surat awal (selanjutnya diubah Admin di aplikasi: Master data > Identitas instansi)
insert into identitas_instansi (id, nama_baris1, nama_baris2, alamat, kodepos, telepon, faksimile, laman)
values (1, '{{KOP_NAMA_1}}', nullif('{{KOP_NAMA_2}}', ''), nullif('{{KOP_ALAMAT}}', ''), nullif('{{KOP_KODEPOS}}', ''),
        nullif('{{KOP_TELEPON}}', ''), nullif('{{KOP_FAKSIMILE}}', ''), nullif('{{KOP_LAMAN}}', ''))
on conflict (id) do nothing;

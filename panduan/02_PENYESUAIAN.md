# 02. Penyesuaian: semua isian, tarif, aturan biaya, struktur organisasi

## 1. Cara kerja isian
`konfigurasi.json` berisi pasangan **KUNCI: nilai**. `siapkan.py` menyisipkan nilai itu ke aplikasi dan berkas SQL.

- Nilai yang memuat `{KUNCI}` otomatis mengambil isi kunci lain. Contoh: `"APP_NAMA": "SPPD {NAMA_UNIT}"` menjadi `SPPD Bagian Umum`.
- `{KUNCI_KAPITAL}` mengambil isi kunci itu dalam huruf besar semua (mis. `{NAMA_UNIT_KAPITAL}` = `BAGIAN UMUM`).
- Tanda `|` pada nilai berarti ganti baris pada dokumen cetak.
- Kunci yang diawali garis bawah (`_baca`, `_1_SAMBUNGAN_SUPABASE`, dst.) hanya catatan dan diabaikan.
- Teks harus diapit tanda petik dua; hindari tanda petik dua di dalam nilai.
- Setelah mengubah konfigurasi, jalankan `siapkan.py` lagi dan unggah ulang `hasil/web`. Isian yang tertanam di database (kode surat tugas pada fungsi perhitungan, nama kabupaten pada aturan tujuan) hanya terpasang saat 01 dan 02 dijalankan; untuk mengubahnya sesudah berjalan lihat bagian 6.

## 2. Daftar isian

### Sambungan
| Kunci | Arti |
|---|---|
| `SUPABASE_URL` | Project URL dari Supabase |
| `SUPABASE_KEY` | kunci **publishable** atau **anon**; bukan service_role/secret |
| `ADMIN_EMAIL` | email akun Admin pertama (dipakai `07_admin.sql`) |

### Identitas
| Kunci | Arti | Contoh |
|---|---|---|
| `NAMA_KABUPATEN` | nama kabupaten/kota, **persis** seperti di daftar tujuan | `Kabupaten Contoh` |
| `SINGKATAN_PEMDA` | singkatan untuk kalimat dokumen | `Kab. Contoh` |
| `TEMPAT_KEDUDUKAN` | kota pada "Kota, tanggal", "Berangkat dari", "Tiba di" | `Contoh` |
| `KECAMATAN_KANTOR` | kecamatan tempat kantor berada (huruf kecil); kecamatan ini tidak dianggap tujuan perjalanan dinas | `contoh` |
| `NAMA_UNIT` | unit pelaksana | `Bagian Umum` |
| `INSTANSI_SINGKAT` | singkatan instansi | `Setda {SINGKATAN_PEMDA}` |
| `LABEL_PIMPINAN` | sebutan pimpinan unit (juga kotak centang pegawai) | `Kepala Bagian` |
| `TAHUN_ANGGARAN` | 4 angka | `2026` |
| `TANGGAL_MULAI` | tanggal mulai berlaku tarif dan templat awal | `2026-01-01` |

### Kode surat
| Kunci | Arti |
|---|---|
| `KODE_ST_UNIT` | kode klasifikasi Surat Tugas bila penandatangan pertama bukan pimpinan unit (peserta urutan 1 bukan pimpinan); juga kode Surat Perintah Lembur |
| `KODE_ST_ATASAN` | kode Surat Tugas bila peserta urutan 1 adalah pimpinan unit (ditandatangani atasan) |
| `KODE_SPD` | kode pada kotak "Kode" dan "Nomor" SPD |

### Tampilan aplikasi
`APP_NAMA` (judul di bilah atas dan nama aplikasi terpasang) dan `APP_SUB` (anak judul). Admin dapat mengubahnya lagi di aplikasi: Master data > Nama & logo aplikasi.

### Kop surat awal
`KOP_NAMA_1`, `KOP_NAMA_2`, `KOP_ALAMAT`, `KOP_KODEPOS`, `KOP_TELEPON`, `KOP_FAKSIMILE`, `KOP_LAMAN`. Ini hanya isian awal; kop dan **logo** selanjutnya diubah Admin di Master data > Identitas instansi.

### Redaksi dokumen
| Kunci | Dipakai di |
|---|---|
| `SKPD_NAMA` | butir "SKPD" pada SPD |
| `KPA_JABATAN` | jabatan Kuasa Pengguna Anggaran pada SPD |
| `DASAR_PENUGASAN_ATASAN`, `DASAR_PENUGASAN_UNIT` | baris "Dasar" Surat Tugas (dua jenis penandatangan) |
| `ST_APBD` | "Segala biaya dibebankan pada ..." |
| `ST_TTD_ATASAN`, `ST_TTD_UNIT` | blok tanda tangan Surat Tugas |
| `ST_LAPOR_ATASAN`, `ST_LAPOR_UNIT` | "Melaporkan hasilnya kepada ..." |
| `KUITANSI_PENERIMA`, `KUITANSI_ALAMAT` | "Telah terima dari" dan alamat pada kuitansi |
| `REKAP_JUDUL_UNIT`, `REKAP_MENGETAHUI`, `REKAP_BENDAHARA` | judul dan tanda tangan Rekap RPD |
| `NOTA_KEPADA_ATASAN`, `NOTA_KEPADA_UNIT`, `NOTA_DARI_UNIT`, `NOTA_TTD_UNIT`, `NOTA_TTD_LAIN` | Nota Dinas (laporan perjalanan) |
| `EXCEL_UNIT`, `FILE_PREFIX` | judul laporan Excel dan awalan nama berkas |

Dokumen lembur (Surat Perintah Lembur, kuitansi, rekap) memakai `NAMA_UNIT`, `LABEL_PIMPINAN`, `INSTANSI_SINGKAT`, `KUITANSI_PENERIMA`, `REKAP_JUDUL_UNIT`; sebutan jabatannya dapat disesuaikan Admin di Master data > **Istilah**.

## 3. Tujuan dan tarif uang harian (`alat/tarif.csv`)
Salin `alat/tarif_contoh.csv` menjadi `alat/tarif.csv` dan isi. Baris pertama = judul kolom, sandi UTF-8, pemisah koma atau titik koma (Excel: *Simpan sebagai CSV UTF-8*).

| Kolom | Isi |
|---|---|
| `nama` | nama tujuan, unik (mis. `Kecamatan Contoh Satu`, `Kota Semarang`) |
| `tingkat` | `KECAMATAN` atau `KAB_KOTA` |
| `kab_induk` | khusus KECAMATAN: kabupaten induknya; **kosong = kabupaten Anda** (kode D) |
| `provinsi` | khusus KAB_KOTA; boleh kosong |
| `II`, `III`, `IV`, `V` | uang harian per hari (Rupiah, angka saja) untuk eselon II sampai V |

Kecamatan di kabupaten Anda otomatis berkode **D** (dalam daerah); tujuan lain otomatis **L** (luar daerah). Pegawai PPPK dan Non-ASN memakai tarif eselon V.

Perubahan tarif sesudah aplikasi berjalan dilakukan di aplikasi (Master data > **Tarif harian**) dengan menambah baris berlaku-tanggal; tarif lama tetap dipakai untuk kegiatan bertanggal lama.

## 4. Aturan perhitungan biaya
Aturan ini umum; **periksa kesesuaiannya dengan peraturan kepala daerah instansi Anda** sebelum dipakai.

- **Uang harian** = tarif per hari (menurut tujuan dan eselon pegawai pada tanggal berangkat) × lama hari (tanggal kembali − tanggal berangkat + 1).
- **Lembur dalam daerah** (kegiatan 8 jam atau lebih ke tujuan berkode D): ditambah `LEMBUR_DALAM_DAERAH` × lama hari.
- **Non-ASN ke luar daerah**: `NON_ASN_LUAR_DAERAH_MODE` = `ESELON_V` (memakai tarif eselon V tujuan) atau `TETAP` (memakai `NON_ASN_LUAR_DAERAH_NOMINAL`).
- **Pengikut**: Non-ASN selalu pengikut; PPPK otomatis pengikut bila ada ASN pada kegiatan itu.
- **Nota Dinas**: `LAPORAN_WAJIB_SEBELUM_DICAIRKAN` = `true` mewajibkan Nota Dinas berstatus FINAL sebelum pencairan.
- **Lembur (SPJ lembur)**: tarif uang makan dan PPh 21 per kelompok (I, II, III, IV, PPPK, Non-ASN) di Master data > **Tarif lembur**; jam lembur per hari = `LEMBUR_JAM_PER_HARI`.
- Transport, penginapan, kontribusi, dan representasi diinput manual per peserta.

Nilai-nilai ini ada di Master data > **Pengaturan** (berlaku-tanggal). Nilai awal ditanam oleh `04_data_dasar.sql`; **uang makan lembur pada berkas itu hanya contoh bentuk**, ganti sesuai ketentuan Anda.

## 5. Struktur organisasi dan peran
**Peran pengguna** (Master data > Pengguna):

| Peran | Kemampuan utama |
|---|---|
| ADMIN | kelola semua data, pengguna, akses fitur, reset dan impor |
| OPERATOR | membuat, mengajukan, dan merevisi SPPD dan lembur |
| PPTK | membuat SPPD; memverifikasi SPPD subbagiannya; melihat anggaran |
| BENDAHARA | membuat SPPD; memverifikasi (bukan miliknya sendiri), mencetak, mencairkan; mengelola A2, bon, kas, pagu |
| KABAG | membuat SPPD; melihat anggaran dan rekap |

Admin dapat membatasi atau menambah **fitur per pengguna** (SPJ lembur, A2, Anggaran, Bon, Pemeriksaan, Apel, Kinerja, Dokumen) dan membatasi PPTK agar hanya melihat **anggaran subbagiannya sendiri** (Master data > Pengguna).

**Pejabat** (Master data > Pejabat; masing-masing punya tanggal mulai dan akhir sehingga riwayat pergantian pejabat tersimpan; dokumen lama tetap memuat pejabat saat itu):
- `KPA`: pimpinan unit sebagai Kuasa Pengguna Anggaran.
- `PPTK`: satu per subbagian.
- `BENDAHARA`: bendahara pengeluaran (pembantu).
- `ASISTEN_ADM_UMUM`: atasan penandatangan Surat Tugas bila pimpinan unit sendiri yang berangkat.
- `SEKDA`: pimpinan tertinggi di atasnya.

Nama peran di basis data bersifat tetap; yang tercetak di dokumen adalah isian konfigurasi di atas.

## 6. Mengubah sesudah berjalan
| Yang diubah | Cara |
|---|---|
| kode surat tugas (`KODE_ST_*`) | `alat/ganti_kode_surat.sql` (isi 4 nilai, jalankan di SQL Editor) |
| kalimat "Dasar" penugasan | SQL Editor: `update templat_dokumen set isi = 'kalimat baru' where jenis = 'SURAT_TUGAS_SEKDA' and kunci = 'dasar_penugasan';` (jenis `SURAT_TUGAS_KABAG` untuk satunya) |
| kop surat dan logo | aplikasi: Master data > Identitas instansi |
| nama dan logo aplikasi | aplikasi: Master data > Nama & logo aplikasi |
| sebutan istilah (subbagian, seksi, bidang, dst.) | aplikasi: Master data > Istilah |
| tarif, aturan biaya | aplikasi: Master data > Tarif harian / Pengaturan / Tarif lembur |
| redaksi dokumen lain (`SKPD_NAMA`, tanda tangan, dst.) | ubah `konfigurasi.json`, jalankan `siapkan.py`, unggah ulang `hasil/web` |

# 01. Pemasangan Jalur A: Supabase cloud + GitHub Pages

Waktu yang dibutuhkan: sekitar 1 sampai 2 jam untuk pertama kali. Semua langkah bisa dilakukan dari satu komputer.

## 0. Yang harus siap
- Python 3.8 atau lebih baru (python.org). Windows: ketik `py --version`; macOS/Linux: `python3 --version`.
- Akun **GitHub** dan akun **Supabase** (daftar gratis; paket gratis cukup untuk memulai, tetapi proyek gratis dapat dijeda bila lama tidak dipakai, dan cadangan otomatis hanya ada di paket berbayar. Periksa ketentuan terbaru di supabase.com/pricing).
- Data instansi pada daftar periksa di `BACA_DULU.md` bagian 5.

## 1. Membuat proyek Supabase
1. Masuk ke supabase.com, klik **New project**.
2. Isi nama proyek, **Database Password** (buat sandi kuat, simpan di tempat aman; sandi ini tidak dimasukkan ke aplikasi), dan **Region** terdekat (mis. Singapore).
3. Tunggu sampai proyek selesai dibuat (beberapa menit).

## 2. Mengambil alamat dan kunci
1. Di proyek Anda buka **Project Settings > API** (atau **API Keys**).
2. Salin **Project URL** (berbentuk `https://xxxxxxxx.supabase.co`).
3. Salin kunci **publishable** (`sb_publishable_...`) atau kunci **anon** (bila proyek memakai kunci lama).

> **PERINGATAN:** jangan pernah memakai kunci **service_role** atau **secret**. Kunci itu melewati semua aturan keamanan. `siapkan.py` menolaknya. Kunci publishable/anon memang aman berada di halaman web; yang melindungi data adalah aturan akses di database.

## 3. Mengisi konfigurasi
1. Buka `konfigurasi.json` dengan editor teks biasa (Notepad, VS Code; jangan Word).
2. Ganti semua nilai yang berisi kata **GANTI**. Penjelasan setiap isian ada di `panduan/02_PENYESUAIAN.md`.
3. Tarif: salin `alat/tarif_contoh.csv` menjadi `alat/tarif.csv`, lalu isi tujuan dan uang harian resmi instansi Anda (format di panduan 02). Bila dilewati, aplikasi memakai data CONTOH yang tidak boleh dipakai untuk pembayaran.
4. (Lihat `alat/konfigurasi_contoh.json` untuk contoh berkas yang sudah terisi lengkap.)

## 4. Menjalankan siapkan.py
```
py siapkan.py          (Windows)
python3 siapkan.py     (macOS / Linux)
```
Hasilnya folder `hasil/` berisi `web/` (aplikasi) dan `sql/` (berkas database). Bila ada pesan GAGAL, perbaiki isian yang disebut lalu jalankan lagi; aman diulang.

## 5. Memasang database
Di Supabase buka **SQL Editor > New query**. Untuk setiap berkas di `hasil/sql`, **berurutan**: buka berkas dengan editor teks, salin seluruh isinya, tempel di SQL Editor, klik **Run**, tunggu pesan sukses (**Success. No rows returned**), lalu lanjut ke berkas berikutnya.

| Urutan | Berkas | Isi |
|---|---|---|
| 1 | `01_skema.sql` | tipe, tabel, kendala, indeks (hanya untuk database KOSONG; jangan diulang) |
| 2 | `02_fungsi.sql` | aturan bisnis dan perhitungan |
| 3 | `03_keamanan.sql` | trigger, tampilan, Row Level Security, hak akses |
| 3b | `03b_a2_pptk_periksa.sql` | A2 oleh PPTK dengan pemeriksaan Bendahara (jalankan tepat sesudah 03, sebelum 04) |
| 3c | `03c_klasifikasi_pagu_satu_sumber.sql` | klasifikasi anggaran (Urusan sampai Sub Kegiatan), daftar kode rekening belanja, dan satu sumber pagu (jalankan tepat sesudah 03b, sebelum 04) |
| 3d | `03d_periksa_pptk_subbagian.sql` | menu Pemeriksaan: PPTK hanya memeriksa SPJ subbagiannya sendiri (jalankan tepat sesudah 03c, sebelum 04) |
| 3e | `03e_ganti_nama_organisasi.sql` | Admin mengganti nama SKPD/Bagian sekaligus di seluruh aplikasi dan cetakan (jalankan tepat sesudah 03d, sebelum 04) |
| 3f | `03f_upload_rka.sql` | menu Upload RKA: Admin/Bendahara mengunggah PDF Cetak RKA Rincian Belanja (SIPD-RI) per subbagian; jenjang kegiatan, kode rekening, dan pagu dibaca otomatis (jalankan tepat sesudah 03e, sebelum 04) |
| 4 | `04_data_dasar.sql` | aturan tarif, tarif uang makan lembur, kop awal |
| 5 | `05_templat_surat.sql` | kalimat "Dasar" penugasan |
| 6 | `06_tujuan_tarif.sql` | daftar tujuan dan uang harian dari CSV |

Bila SQL Editor menolak berkas yang besar (02 berisi sekitar 150 KB), tempel dalam dua bagian pada batas antar-fungsi, atau pakai langkah di panduan 05 (psql).

## 6. Membuat akun Admin
1. Di Supabase buka **Authentication > Users > Add user > Create new user**.
2. Isi **email yang sama persis dengan `ADMIN_EMAIL`** di konfigurasi dan sebuah kata sandi. **Centang Auto Confirm User.**
3. Kembali ke SQL Editor, jalankan `07_admin.sql`. Bila muncul pesan "Akun login ... belum ada", akun belum dibuat atau emailnya berbeda.
4. Jalankan `99_periksa.sql`. Semua baris harus berstatus **OK**. Baris berstatus PERIKSA menyebutkan apa yang kurang.

## 7. Mengamankan pendaftaran
Di **Authentication > Sign In / Providers** matikan **Allow new users to sign up**. Akun baru kemudian hanya dibuat oleh Admin (langkah 6, dan menu Master data > Pengguna). Orang yang mendaftar sendiri tidak mendapat akses data karena belum terdaftar sebagai pengguna aplikasi, tetapi pendaftaran terbuka tetap tidak diperlukan.

## 8. Memasang aplikasi di GitHub Pages
1. Di github.com buat repositori baru (mis. `sppd`), boleh **Private** bila paket Anda mendukung Pages untuk repositori privat; bila tidak, pilih Public (kunci publishable memang aman terlihat).
2. Unggah **seluruh isi folder `hasil/web`** (bukan foldernya): `index.html`, `manifest.webmanifest`, `sw.js`, `.nojekyll`, folder `vendor`, dan folder `ikon`. Lewat web: **Add file > Upload files**, seret semua isi, **Commit changes**.
3. **Settings > Pages**: Source = *Deploy from a branch*, Branch = `main`, folder `/ (root)`. Simpan. Setelah 1 sampai 2 menit alamat aplikasi muncul: `https://NAMAANDA.github.io/sppd/`.
4. Di Supabase **Authentication > URL Configuration** isi **Site URL** dengan alamat itu.

Memperbarui aplikasi nanti: jalankan `siapkan.py` lagi dan unggah ulang isi `hasil/web` (menimpa berkas lama). Versi lama di HP pengguna diganti otomatis pada pembukaan berikutnya.

## 9. Masuk sebagai Admin dan mengisi Master data
Buka alamat aplikasi, masuk dengan email dan sandi Admin. Isi **Master data** dengan urutan ini (urutan penting karena data saling bergantung):

1. **Subbagian**: kode singkat (unik, huruf besar tanpa spasi), nama, dan nama sub kegiatan (tercetak di kuitansi).
2. **Kode rekening**: kode rekening belanja perjalanan dinas dalam dan luar daerah (dan lembur) untuk tiap subbagian, per tahun anggaran. Kode yang dipakai untuk menghitung pagu perjalanan dinas dan lembur ditetapkan di **Master data > Kode rekening belanja** (tiga kode otomatis; berisi contoh kode standar, sesuaikan dengan RKA/DPA instansi).
3. **Pegawai**: nama bergelar, NIP, golongan, pangkat, jabatan, eselon. Centang "Kepala Bagian" (sebutan mengikuti isian `LABEL_PIMPINAN`) untuk pimpinan unit. Non-ASN dan PPPK dipilih pada jenis pegawai.
4. **Pejabat**: KPA, PPTK tiap subbagian, bendahara, atasan penandatangan Surat Tugas (peran ASISTEN_ADM_UMUM), dan pimpinan tertinggi (SEKDA), masing-masing dengan tanggal mulai berlaku.
5. **Pejabat kecamatan**: camat tiap kecamatan tujuan (muncul di lembar belakang SPD).
6. **Tujuan** dan **Tarif harian**: sudah terisi dari `tarif.csv`; periksa dan lengkapi.
7. **Kendaraan**: jenis dan nomor polisi.
8. **Identitas instansi**: periksa kop surat, unggah **logo** (PNG/JPG).
9. **Pengguna**: akun login lain dibuat di Supabase (Authentication > Users > Add user, Auto Confirm). Setelah itu muncul di Master data > Pengguna, bagian "Akun login belum didaftarkan": beri nama, peran, dan hubungkan ke pegawai (wajib untuk PPTK, Bendahara, Kabag).
10. **Nama & logo aplikasi** dan menu **Tentang**: sesuaikan tampilan.
11. **Klasifikasi anggaran** (Master data > Klasifikasi anggaran): untuk tiap subbagian dan tahun, salin dari cetakan RKA/DPA (SIPD) jenjang Urusan Pemerintahan, Bidang Urusan, Unit Organisasi, Sub Unit, Program, Kegiatan, Sub Kegiatan, dan Sumber Dana. Tombol **Salin dari tahun** memudahkan tahun berikutnya. Jenjang ini tercetak di kuitansi dan tampil di daftar A2, Pagu rekening, Tabel Kendali, Ekspor, dan Dashboard.
12. **Kode rekening belanja** (Master data > Kode rekening belanja): daftar kode dan namanya (dipakai sebagai usulan saat mengisi pagu dan A2), serta tiga kode otomatis untuk perjalanan dinas dalam daerah, luar daerah, dan lembur.
13. Menu **Pagu rekening**: isi pagu per subbagian dan kode rekening (ketik satu per satu atau tempel banyak baris dari DPA). **Inilah satu-satunya tempat mengisi pagu**: pagu perjalanan dinas dan lembur diambil dari kode rekening yang dipetakan di langkah 12; menu **Anggaran** hanya menampilkan pagu, realisasi, dan sisa.

## 10. Memasang di HP (opsional)
Buka alamat aplikasi di Chrome Android, menu titik tiga > **Pasang aplikasi** (atau **Tambahkan ke layar utama**). Di iPhone: Safari > Bagikan > **Tambah ke Layar Utama**. Paket Android tambahan (PWA dan proyek APK) dijelaskan di `android/BACA_ANDROID.md`.

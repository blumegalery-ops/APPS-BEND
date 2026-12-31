# SPPD – Paket Template Aplikasi Perjalanan Dinas

Aplikasi web untuk mengelola **Surat Perjalanan Dinas (SPPD)** dari input kegiatan sampai pencetakan dokumen
(Surat Tugas, SPD depan dan belakang, Kuitansi, Rincian Biaya, Rekap RPD, Nota Dinas) dan pertanggungjawabannya:
alur persetujuan, perhitungan uang harian otomatis, **SPJ lembur**, **A2 (kuitansi) dan pagu per rekening**, **Buku Bon**,
**Cashflow**, **Dashboard dan Tabel Kendali**, **Pemeriksaan SPJ**, jadwal kendaraan, kehadiran apel, indikator kinerja,
arsip dokumen, hak akses fitur per pengguna, ekspor Excel, serta **Reset & Impor** data. Dapat dipasang di HP sebagai aplikasi (PWA)
atau dibungkus menjadi APK Android.

Paket ini adalah **salinan bersih** yang dapat dipasang di instansi mana pun. Tidak ada data instansi lain di dalamnya;
semua nama, kode, kop surat, dan redaksi dokumen diisi dari satu berkas, `konfigurasi.json`.

---

## 1. Isi folder

```
SPPD-Template/
├── BACA_DULU.md              <- berkas ini
├── konfigurasi.json          <- ISI INI DULU: identitas instansi, kode surat, sambungan Supabase
├── siapkan.py                <- mengisi konfigurasi ke aplikasi dan SQL -> folder hasil/
├── aplikasi/
│   ├── index.html            <- aplikasi web (satu berkas), berisi isian {{...}} yang diisi siapkan.py
│   ├── manifest.webmanifest  <- data PWA (nama, ikon) agar dapat dipasang di HP
│   ├── sw.js                 <- service worker (aplikasi cepat dibuka; data tidak disimpan offline)
│   ├── ikon/                 <- ikon aplikasi (ganti dengan ikon instansi bila perlu)
│   └── vendor/               <- pustaka bawaan (supabase.js, exceljs) agar tetap jalan tanpa internet
├── database/                 <- berkas SQL, urut 01 s.d. 99
│   ├── 01_skema.sql          <- tipe, tabel, kendala, indeks (database KOSONG saja)
│   ├── 02_fungsi.sql         <- aturan bisnis dan perhitungan (108 fungsi)
│   ├── 03_keamanan.sql       <- trigger, tampilan, Row Level Security, hak akses
│   ├── 03b_a2_pptk_periksa.sql <- A2 oleh PPTK dengan pemeriksaan Bendahara
│   ├── 03c_klasifikasi_pagu_satu_sumber.sql <- klasifikasi RKA, daftar kode rekening, pagu satu sumber
│   ├── 03d_periksa_pptk_subbagian.sql <- Pemeriksaan: PPTK hanya memeriksa subbagiannya
│   ├── 03e_ganti_nama_organisasi.sql <- Admin mengganti nama SKPD/Bagian sekaligus di seluruh aplikasi dan cetakan
│   ├── 03f_upload_rka.sql    <- menu Upload RKA: baca berkas Cetak RKA Rincian Belanja (PDF SIPD-RI), simpan jenjang, kode rekening, pagu
│   ├── 04_data_dasar.sql     <- aturan tarif, tarif lembur, kop awal
│   ├── 05_templat_surat.sql  <- kalimat "Dasar" penugasan
│   │                            (06_tujuan_tarif.sql dibuat otomatis dari alat/tarif.csv)
│   ├── 07_admin.sql          <- mendaftarkan akun Admin pertama
│   └── 99_periksa.sql        <- pemeriksaan akhir (semua baris harus OK)
├── alat/
│   ├── tarif_contoh.csv      <- CONTOH tujuan dan tarif uang harian; salin jadi tarif.csv lalu isi data resmi
│   ├── buat_sql_tarif.py     <- mengubah CSV menjadi SQL (dipanggil otomatis oleh siapkan.py)
│   ├── konfigurasi_contoh.json <- contoh konfigurasi yang sudah terisi lengkap (instansi fiktif)
│   ├── ganti_kode_surat.sql  <- resep mengganti kode surat tugas setelah aplikasi berjalan
│   └── buat_panduan.py       <- (opsional) membuat ulang PANDUAN.html dari berkas .md (butuh: pip install markdown)
├── android/                  <- PWA dan APK (Capacitor); baca android/BACA_ANDROID.md
├── lokal/                    <- khusus pilihan SERVER LOKAL (tanpa cloud)
│   ├── jalankan_web.bat / .sh / .py   <- menyajikan aplikasi di jaringan kantor
│   └── pasang_sql.py                  <- memasang berkas SQL ke database lokal
├── panduan/
│   ├── 01_PEMASANGAN_CLOUD.md   <- Supabase cloud + GitHub Pages, langkah demi langkah
│   ├── 02_PENYESUAIAN.md        <- seluruh isian konfigurasi, tarif, aturan biaya, struktur organisasi
│   ├── 03_SERVER_LOKAL.md       <- opsi server lokal: persiapan dan langkah detail
│   ├── 04_PENGGUNAAN_HARIAN.md  <- cara memakai, per peran dan per menu
│   └── 05_MASALAH_UMUM.md       <- pemecahan masalah, cadangan, pemeliharaan
└── PANDUAN.html              <- seluruh panduan dalam satu halaman (dapat dibuka di peramban dan dicetak)
```

Folder `hasil/` **dibuat oleh siapkan.py**; itulah yang Anda unggah (web) dan tempelkan (SQL).

## 2. Gambaran singkat cara kerja

```
Peramban pengguna  ──►  aplikasi (index.html, hosting statis: GitHub Pages / server kantor)
                              │
                              ▼
                     Supabase  (database PostgreSQL + login)
                     bisa di cloud Supabase, atau di server Anda sendiri (Docker)
```

- Aplikasi hanyalah **satu halaman web statis**. Tidak ada server aplikasi yang perlu dirawat.
- Semua data tersimpan di **database Supabase** (PostgreSQL). Hak akses diatur di database (RLS), bukan hanya di tampilan.
- Peran pengguna: **ADMIN, OPERATOR, PPTK, BENDAHARA, KABAG** (dijelaskan di panduan 04).

## 3. Dua jalur pemasangan

| | **Jalur A: Cloud** (disarankan untuk mulai) | **Jalur B: Server lokal** |
|---|---|---|
| Database dan login | Supabase cloud (supabase.com) | Supabase di server/PC Anda (Docker) |
| Hosting aplikasi | GitHub Pages (atau hosting statis lain) | Server web internal (`lokal/jalankan_web`, Nginx, dll.) |
| Yang perlu disiapkan | Akun GitHub, akun Supabase, Python | Docker, server/PC yang menyala terus, Python, pengetahuan jaringan dasar |
| Perawatan | Hampir tidak ada | Anda: cadangan, pembaruan, listrik, jaringan, keamanan |
| Data berada di | Server Supabase (luar negeri; pilih wilayah Singapura) | Kantor Anda sendiri |
| Panduan | `panduan/01_PEMASANGAN_CLOUD.md` | `panduan/03_SERVER_LOKAL.md` |

Pilih **Jalur A** bila ingin cepat dan ringan. Pilih **Jalur B** bila kebijakan instansi mengharuskan data tetap di dalam
jaringan sendiri atau tidak boleh memakai layanan cloud luar negeri.
Pada kedua jalur, langkah 1 sampai 4 di bawah **sama**.

## 4. Ringkasan langkah (versi cepat)

1. **Siapkan data**: nama kabupaten/kota, nama unit, kop surat, kode surat, pejabat, pegawai, tarif (daftar lengkap di bagian 5).
2. **Isi `konfigurasi.json`** (panduan 02 menjelaskan setiap isian).
3. *(Opsional tetapi dianjurkan)* salin `alat/tarif_contoh.csv` menjadi `alat/tarif.csv`, isi tujuan dan tarif resmi instansi Anda.
4. **Jalankan `siapkan.py`** → terbentuk folder `hasil/` (`hasil/web` dan `hasil/sql`).
5. **Pasang database**: jalankan berkas `hasil/sql` berurutan (01 sampai 06; 03b, 03c, 03d, 03e, dan 03f dijalankan berurutan tepat sesudah 03), buat akun Admin di Supabase, jalankan 07, lalu 99 (pemeriksaan; semua baris harus OK).
6. **Pasang aplikasi**: unggah isi `hasil/web` ke GitHub Pages (Jalur A) atau jalankan `lokal/jalankan_web` (Jalur B).
7. **Masuk sebagai Admin** dan lengkapi *Master data* (urutan pengisian ada di panduan 01 bagian 9), isi *Klasifikasi anggaran* dan pagu di menu *Pagu rekening* (menu *Anggaran* hanya menampilkan), lalu daftarkan pengguna lain.
8. *(Opsional)* Pasang di HP: PWA atau APK, lihat `android/BACA_ANDROID.md`.

## 5. Yang perlu disiapkan (daftar periksa)

**Perangkat dan akun**
- [ ] Komputer Windows / macOS / Linux untuk menyiapkan berkas (tidak perlu kuat)
- [ ] **Python 3.8 atau lebih baru** (gratis, python.org) – hanya untuk `siapkan.py`
- [ ] Jalur A: akun **GitHub** dan akun **Supabase** (gratis untuk memulai; lihat catatan paket di panduan 01)
- [ ] Jalur B: **Docker**, server/PC yang menyala terus, alamat IP tetap di jaringan kantor (rincian di panduan 03)
- [ ] Alamat email untuk akun Admin pertama (boleh email dinas; email tidak harus dapat menerima surat)

**Data instansi**
- [ ] Nama kabupaten/kota (persis), nama kecamatan tempat kantor berada, tempat kedudukan (kota untuk "Kota, tanggal")
- [ ] Nama unit pelaksana (mis. "Bagian Umum"), singkatan instansi (mis. "Setda Kab. X")
- [ ] Kode klasifikasi surat tugas dan kode SPD sesuai tata naskah dinas instansi
- [ ] Kop surat: nama, alamat, kode pos, telepon, faksimile, laman/email, dan **berkas logo** (PNG/JPG)
- [ ] Kalimat "Dasar" penugasan pada Surat Tugas
- [ ] Daftar subbagian/bidang pelaksana beserta **nama sub kegiatan** dan **kode rekening** belanja perjalanan dinas (dalam dan luar daerah)
- [ ] Daftar pegawai (nama bergelar, NIP, golongan, pangkat, jabatan, eselon) dan pegawai Non-ASN bila ada
- [ ] Pejabat: KPA, PPTK tiap subbagian, bendahara, atasan penandatangan surat tugas
- [ ] Daftar tujuan perjalanan yang sering dipakai (kabupaten/kota/kecamatan) dan **tarif uang harian per eselon** menurut peraturan kepala daerah yang berlaku
- [ ] Daftar kecamatan di wilayah Anda beserta camatnya (muncul di lembar belakang SPD)
- [ ] Kendaraan dinas (jenis dan nomor polisi)

## 6. Hal penting

- **Kunci rahasia**: di `konfigurasi.json` hanya boleh ada **Publishable / anon key**. Jangan pernah memasukkan `service_role` / *secret key*
  (siapkan.py menolaknya). Kunci publishable memang aman ada di halaman web; yang melindungi data adalah aturan akses di database.
- **Data tarif contoh** hanyalah contoh bentuk. Tarif resmi wajib Anda isi dari peraturan yang berlaku di instansi Anda.
- **Aturan perhitungan biaya** (uang harian × lama hari, tambahan lembur dalam daerah, tarif Non-ASN) adalah aturan umum; periksa
  kesesuaiannya dengan peraturan instansi Anda (panduan 02, bagian 5).
- **Database harus kosong** saat `01_skema.sql` dijalankan; berkas itu menolak berjalan bila tabel sudah ada. Jangan dijalankan ulang pada database berisi data.
- **Cadangan**: unduh Excel dan cadangan database secara berkala (panduan 05). Menu *Reset & Impor* (Admin) menyediakan cadangan Excel lengkap.
- Aplikasi ini adalah alat bantu administrasi. Keabsahan dokumen dan biaya tetap menjadi tanggung jawab pejabat penandatangan.

## 7. Pustaka pihak ketiga (di `aplikasi/vendor/`)

- `supabase.js` – supabase-js 2.45.4 (lisensi MIT, Supabase)
- `591.supabase.js` – bagian dari supabase-js (dimuat otomatis oleh `supabase.js`)
- `exceljs.min.js` – ExcelJS 4.4.0 (lisensi MIT, Guyon Roche dan kontributor)

Bila ingin memperbarui, ganti berkasnya dengan versi baru dari npm; nama berkas jangan diubah.

## 8. Asal paket ini

Skema database (berkas 01 sampai 03) dihasilkan dari struktur aplikasi yang sedang berjalan (tabel, kendala, fungsi, kebijakan akses),
bukan ditulis tangan, lalu dipasang ulang di database kosong dan dibandingkan: tabel, kendala, fungsi, kebijakan, indeks, trigger,
tampilan, dan hak akses identik. Data instansi asal tidak ada di paket ini. Aplikasi web dibuat dari versi produksi dan
diuji dengan konfigurasi contoh di peramban (tanpa kata/identitas instansi asal). Berkas 03b (A2 oleh PPTK dengan pemeriksaan Bendahara) 03c (klasifikasi anggaran dan pagu satu sumber), 03d (Pemeriksaan PPTK per subbagian), 03e (ganti nama organisasi), dan 03f (Upload RKA) ditulis terpisah dan diuji masing-masing dengan 80, 67, 62, 69, dan 42 skenario di PostgreSQL.

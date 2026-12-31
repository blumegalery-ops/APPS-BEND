# 05. Masalah umum dan pemeliharaan

## A. Saat pemasangan
| Gejala | Penyebab dan cara mengatasi |
|---|---|
| `siapkan.py` menolak: "nilai masih GANTI" | ada isian `konfigurasi.json` yang belum diubah; pesan menyebut kuncinya |
| `siapkan.py` menolak kunci | Anda memasukkan kunci service_role/secret. Ganti dengan kunci **publishable/anon** |
| `01_skema.sql`: "database tidak kosong" | skema sudah terpasang. Jangan diulang; lanjut ke berkas berikutnya |
| SQL Editor gagal pada berkas besar | tempel dalam dua bagian pada batas antar-fungsi (`create or replace function`), atau pasang lewat `psql` / `lokal/pasang_sql.py` |
| `07_admin.sql`: "Akun login ... belum ada" | buat akun di Authentication > Users dengan email sama persis dengan `ADMIN_EMAIL` |
| `99_periksa.sql` ada baris PERIKSA | baca kolom keterangan; biasanya berkas sebelumnya belum dijalankan penuh. Berkas 02 sampai 05 aman dijalankan ulang |
| Halaman putih sesudah diunggah | isi `hasil/web` harus berada di akar repositori (bukan di subfolder), dan Pages aktif; buka Konsol peramban (F12) |
| Tulisan "gagal memuat Supabase" | `SUPABASE_URL`/`KEY` salah, atau peramban memblokir akses; jalankan `siapkan.py` ulang setelah memperbaiki dan unggah ulang |

## B. Saat dipakai
| Gejala | Penyebab dan cara mengatasi |
|---|---|
| Login berhasil tetapi menu kosong / "akun belum terdaftar" | email belum ada di Master data > Pengguna (atau 07_admin.sql belum dijalankan untuk Admin) |
| "Peran Anda tidak berwenang" | tindakan itu bukan wewenang perannya (mis. Admin tidak memverifikasi; operator tidak mencairkan) |
| "Bendahara tidak dapat memverifikasi kegiatan yang ia buat sendiri" | minta PPTK subbagian memverifikasi |
| Tarif/uang harian tidak muncul | tujuan atau tarif belum ada, atau tanggal berangkat di luar masa berlaku tarif; periksa Master data > Tujuan dan Tarif harian |
| Kegiatan tidak bisa dicairkan | tanggal SPJ belum diisi, atau Nota Dinas belum FINAL |
| Angka anggaran tidak cocok | periksa tahun anggaran, kode rekening per tahun, dan status pencairan/SPJ lunas |
| Pagu perjalanan dinas atau lembur tampil "belum diinput" | isi pagu di menu **Pagu rekening** pada kode otomatis subbagian itu (Master data > Kode rekening belanja menunjukkan kode mana yang dipakai) |
| "Kode rekening ... tidak dikenali" saat mengisi pagu | tulis kode belanja diawali angka 5, mis. `5.1.02.01.001.00024`, atau kode panjang berawalan urusan (`4.01.01.2.14.0001.5.1.02.01.001.00024`) |
| Pengajuan SPPD, lembur, atau A2 ditolak karena melebihi sisa pagu rekening | pagu satu kode dipakai bersama oleh A2, perjalanan dinas, dan lembur pada subbagian itu; tambah pagu di Pagu rekening (tercatat sebagai baris perubahan) atau pindahkan ke kode lain |
| Kuitansi tidak memuat klasifikasi anggaran | isi Master data > Klasifikasi anggaran untuk subbagian dan tahun itu (butuh `03c_klasifikasi_pagu_satu_sumber.sql`) |
| PPTK melihat Pemeriksaan kosong atau "tidak dapat memeriksa SPJ subbagian lain" | PPTK hanya memeriksa subbagiannya: pastikan akunnya terhubung ke pegawai (Master data > Pengguna) dan pegawai itu tercatat sebagai PPTK subbagian yang berlaku (Master data > Pejabat) |
| Aplikasi lambat dibuka | buka menu avatar > **Cek kecepatan**, lalu tekan **Ukur sekarang**. Bila waktu satu permintaan ke server data di atas 350 ms, wilayah (Region) proyek Supabase kemungkinan jauh dari lokasi pengguna (lihat Supabase > Project Settings > General); proyek di wilayah dekat, mis. Singapore untuk Indonesia, biasanya 100 ms atau kurang. Proyek gratis yang lama tidak dipakai bisa dijeda Supabase: buka dasbor Supabase dan pulihkan (Restore) |
| Halaman Upload RKA berkata belum dipasang di database | jalankan `03f_upload_rka.sql` satu kali (aman diulang); di Supabase cloud lewat SQL Editor |
| Halaman Master data > Nama organisasi meminta skrip database | jalankan `03e_ganti_nama_organisasi.sql` satu kali (aman diulang); di Supabase cloud lewat SQL Editor |
| Setelah mengganti nama organisasi, cetakan lama masih memuat nama lama | pastikan kotak "SPJ yang sudah dibuat" dicentang saat menerapkan, dan nama lama ditulis persis seperti yang tercetak (ejaan sama). Nama program/kegiatan pada klasifikasi anggaran dan judul tab peramban tidak ikut berubah otomatis |
| Pengguna tidak melihat menu tertentu | Admin belum memberi akses fitur itu (Master data > Pengguna) |
| Versi lama masih tampil di HP | tutup aplikasi sepenuhnya lalu buka lagi; versi baru dimuat pada pembukaan berikutnya (tarik untuk menyegarkan di peramban) |
| Lupa kata sandi | Admin: Supabase > Authentication > Users > pilih akun > **Send password recovery** atau atur sandi baru |
| Cetak terpotong | gunakan Chrome/Edge, ukuran kertas A4/F4, skala 100%, margin bawaan |

## C. Cadangan
1. **Cadangan aplikasi**: menu Reset & Impor > **Unduh cadangan (.xlsx)** (Admin), minimal mingguan dan sebelum perubahan besar.
2. **Cadangan database** (lebih lengkap): Supabase Dashboard > Database > Backups (tersedia di paket tertentu), atau `pg_dump` dari server lokal (panduan 03). Simpan di dua lokasi berbeda.
3. Simpan `konfigurasi.json` (tanpa kunci rahasia; yang dipakai hanya kunci publishable) dan folder `alat/tarif.csv` bersama paket ini.

## D. Pemeliharaan berkala
- Awal tahun anggaran: tambahkan Kode rekening, salin Klasifikasi anggaran, dan isi pagu tahun baru di Pagu rekening; perbarui tarif bila peraturan berubah (tambah baris berlaku-tanggal).
- Saat pergantian pejabat: ubah di Master data > Pejabat dan Pengguna.
- Supabase paket gratis dapat dijeda bila tidak aktif lama; buka Dashboard Supabase untuk mengaktifkannya kembali, dan pertimbangkan paket berbayar untuk pemakaian resmi.
- Tinjau pengguna aktif setiap semester; hapus akun orang yang sudah tidak bertugas (Supabase > Authentication > Users).

## E. Keamanan
- Hanya kunci **publishable/anon** yang boleh ada di aplikasi dan `konfigurasi.json`. Kunci **service_role**/secret tidak pernah dimasukkan ke folder ini, repositori, atau dibagikan.
- Matikan pendaftaran mandiri di Supabase (panduan 01 bagian 7).
- Jangan menjalankan ulang `01_skema.sql` pada database yang sudah berisi data.
- Gunakan sandi kuat dan unik untuk akun Admin dan Bendahara; aktifkan verifikasi dua langkah pada akun GitHub dan Supabase Anda.
- Pada server lokal, jangan buka port database ke jaringan luas dan ganti semua rahasia bawaan (panduan 03).

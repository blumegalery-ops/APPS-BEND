# Aplikasi di HP Android: dua jalur

| | **Jalur 1: PWA (disarankan)** | **Jalur 2: APK Capacitor** |
|---|---|---|
| Cara kerja | aplikasi yang sama dibuka dari alamat web dan dipasang ke layar utama | aplikasi web dibungkus menjadi berkas APK |
| Yang dibutuhkan | alamat HTTPS (GitHub Pages sudah HTTPS) | komputer dengan Node.js 24+, Android Studio |
| Pembaruan | otomatis: unggah ulang `hasil/web`, HP memuat versi baru | harus membangun dan membagikan APK baru |
| Cetak dan simpan PDF | **berfungsi** (menu cetak Chrome) | **tidak tersedia** di APK |
| Unduh Excel | langsung ke folder Unduhan | lewat menu Bagikan/Simpan (skrip bantu, lihat Batasan) |
| Toko aplikasi | tidak perlu | tidak perlu bila dibagikan sebagai berkas; Play Store butuh akun pengembang |

**Saran:** pakai Jalur 1 untuk semua pengguna. Pakai Jalur 2 hanya bila instansi butuh berkas APK yang dibagikan langsung atau dikelola perangkat.

---

## Jalur 1: PWA (paket sudah ada di aplikasi)

Berkas PWA (`manifest.webmanifest`, `sw.js`, folder `ikon/`) sudah termasuk di `hasil/web` dan ikut terunggah bersama aplikasi. Tidak ada langkah tambahan selain aplikasi berjalan di alamat **HTTPS** (GitHub Pages atau server berHTTPS).

**Memasang di Android (Chrome):**
1. Buka alamat aplikasi di Chrome.
2. Ketuk menu titik tiga (kanan atas) > **Pasang aplikasi** (di sebagian versi tertulis **Tambahkan ke layar utama**).
3. Ketuk **Pasang**. Ikon muncul di layar utama dan aplikasi terbuka tanpa bilah alamat.

**Di iPhone/iPad (Safari):** ikon Bagikan > **Tambah ke Layar Utama**.
**Di komputer (Chrome/Edge):** ikon pasang di ujung kanan bilah alamat.

**Cara kerja dan batasannya:**
- Halaman utama dan pustaka disimpan di HP sehingga aplikasi terbuka cepat dan tetap tampil saat sinyal buruk. **Data (Supabase) tidak pernah disimpan offline**; tanpa internet data tidak dapat dimuat atau disimpan.
- Pembaruan: setiap `siapkan.py` dijalankan, nomor versi `sw.js` berubah. Setelah Anda mengunggah ulang `hasil/web`, HP memuat versi baru saat aplikasi dibuka berikutnya (bila belum berubah, tutup aplikasi sepenuhnya lalu buka lagi).
- PWA tidak dapat dipasang dari `http://` biasa (kecuali `localhost`).
- Ikon dibuat dari ikon bawaan template. Untuk ikon instansi sendiri: ganti berkas di `aplikasi/ikon/` dengan nama dan ukuran yang sama (`favicon-32.png` 32×32, `icon-192.png`, `icon-512.png`, `icon-maskable-512.png` dengan area aman di tengah, `apple-touch-icon.png` 180×180), lalu `siapkan.py` ulang.

---

## Jalur 2: APK dengan Capacitor

### Yang harus dipasang di komputer (sekali)
1. **Node.js 24 atau lebih baru** (nodejs.org). Cek: `node --version`.
2. **Android Studio** (developer.android.com/studio). Pada pemasangan pertama biarkan wizard memasang *Android SDK* dan JDK-nya sendiri.
3. Python 3.8+ (sudah dipakai untuk `siapkan.py`).

### Membuat proyek
Dari folder paket (yang berisi `siapkan.py`):
```
python3 siapkan.py                       # pastikan hasil/web sudah dibuat
python3 android/buat_proyek.py           # membuat hasil/android
```
Opsi: `--id id.go.kabupaten.sppd` untuk menentukan **ID aplikasi** (huruf kecil, titik sebagai pemisah). **ID ini tidak dapat diganti setelah aplikasi dipublikasikan**, jadi tentukan dengan sengaja. Bila tidak diisi, ID diturunkan dari `NAMA_UNIT` (mis. `id.sppd.bagianumum`). Nama yang tampil di HP diambil dari `APP_NAMA`.

Bila server data Anda memakai `http://` (jaringan lokal tanpa HTTPS), tambahkan `--izinkan-http`. Ini mengizinkan lalu lintas tanpa enkripsi dan sebaiknya hanya dipakai di jaringan kantor tepercaya; pilih HTTPS bila bisa.

### Membangun
Masuk ke folder `hasil/android`, lalu:
```
npm install
npx cap add android
npm run ikon           # membuat ikon peluncur dari folder resources
npx cap sync android
npx cap open android   # membuka Android Studio
```
Di Android Studio: tunggu *Gradle sync* selesai (pertama kali memakan waktu dan mengunduh banyak berkas). Bila Android Studio menawarkan **Upgrade/Update** Gradle atau plugin Android, terima.
- **Mencoba cepat:** sambungkan HP (aktifkan *Opsi pengembang > Debug USB*) atau buat emulator, lalu tekan tombol **Run**.
- **Membuat APK untuk dibagikan:** menu **Build > Generate Signed App Bundle / APK > APK**. Buat *keystore* baru bila belum punya, **simpan berkas keystore dan sandinya di tempat aman dan cadangkan**; tanpa itu Anda tidak dapat merilis pembaruan untuk aplikasi yang sudah terpasang. Jangan simpan keystore di GitHub. Hasilnya `app-release.apk`.
- Pengguna memasang APK dengan mengizinkan "pasang dari sumber ini" di pengaturan HP. Android 8.0 ke atas.

### Memperbarui aplikasi (setelah ada perubahan)
```
python3 siapkan.py
python3 android/buat_proyek.py --id <ID yang sama>
cd hasil/android
npx cap sync android
```
`buat_proyek.py` memperbarui `www/`, konfigurasi, dan ikon sumber, tetapi **mempertahankan** folder `android/` dan `node_modules/` yang sudah ada. Di Android Studio naikkan `versionCode` dan `versionName` di `android/app/build.gradle`, lalu bangun APK baru **dengan keystore yang sama**. Pengguna harus memasang APK baru (PWA tidak butuh langkah ini). Simpan keystore di luar folder `hasil/`.

### Batasan (baca sebelum membagikan APK)
- **Cetak (`window.print`) tidak tersedia di WebView Android.** Skrip bantu `capacitor-shim.js` menampilkan petunjuk. Dokumen (Surat Tugas, SPD, kuitansi) tetap dicetak dari Chrome/PWA atau komputer.
- **Unduh Excel/berkas:** skrip bantu menyimpan berkas ke penyimpanan sementara lalu membuka menu Bagikan/Simpan Android (plugin Filesystem dan Share). Logika ini diuji dengan simulasi di peramban, tetapi **belum diuji pada perangkat Android nyata oleh pembuat paket**; uji di HP Anda sebelum dibagikan luas. Bila bermasalah, gunakan PWA untuk unduhan.
- Service worker dimatikan di APK (aplikasi sudah tersimpan di dalamnya).
- Semua data tetap di Supabase; APK tidak menyimpan data sendiri. Perubahan tampilan atau aturan pada aplikasi web baru sampai ke pengguna APK setelah APK baru dibagikan (berbeda dari PWA).
- Perintah `npm install` dapat melaporkan peringatan keamanan *moderate* pada `@capacitor/assets` (alat pembuat ikon, hanya dipakai di komputer pembangun dan **tidak ikut** di dalam APK). Hal ini wajar; jangan menjalankan `npm audit fix --force`.
- Versi Capacitor (9.x) dan persyaratan Android Studio berubah berkala; bila langkah di atas tidak cocok dengan versi terbaru, ikuti dokumentasi resmi di capacitorjs.com/docs/android.

### Isi paket ini
```
android/
  BACA_ANDROID.md          panduan ini
  buat_proyek.py           pembuat proyek Capacitor dari hasil/web
  proyek/capacitor-shim.js skrip bantu unduh dan cetak khusus APK
  resources/               ikon sumber (icon-only, icon-foreground, icon-background; 1024 px)
```
Hasil `buat_proyek.py` (folder `hasil/android`) berisi `www/` (salinan aplikasi), `capacitor.config.json`, `package.json`, `resources/`, dan `.gitignore`.

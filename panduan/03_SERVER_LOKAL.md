# 03. Pemasangan Jalur B: server lokal (Supabase di server Anda sendiri)

Pilih jalur ini bila kebijakan instansi mengharuskan data tetap di jaringan sendiri. Anda mengelola server: listrik, jaringan, cadangan, pembaruan, dan keamanan. Panduan ini ringkas; **ikuti dokumentasi resmi Supabase self-hosting** (supabase.com/docs/guides/self-hosting/docker) untuk langkah dan versi terbaru.

## 1. Persiapan
- Server atau PC yang menyala terus (Linux disarankan; 4 GB RAM atau lebih, disk SSD), alamat IP tetap di jaringan kantor.
- **Docker** dan **Docker Compose** terpasang.
- Python 3.8+ pada komputer penyiapan (boleh server itu sendiri).

## 2. Memasang Supabase self-hosted
1. Ikuti dokumentasi resmi: ambil berkas Docker Compose Supabase dan salin `.env.example` menjadi `.env`.
2. **Buat rahasia Anda sendiri.** Jangan memakai nilai contoh bawaan (sandi database, `JWT_SECRET`, `ANON_KEY`, `SERVICE_ROLE_KEY`, sandi dashboard). Pakai skrip pembuat kunci dari dokumentasi resmi (mis. `utils/generate-keys.sh`) atau perintah acak, dan simpan `.env` di tempat aman. Nilai contoh bawaan diketahui publik.
3. Jalankan `docker compose up -d`. Periksa `docker compose ps`: semua layanan berstatus *healthy*.
4. Studio (dashboard) dapat dibuka di alamat server pada port yang tertera di dokumentasi; ganti sandi dashboard bawaan.

## 3. Keamanan jaringan (penting)
- **Jangan membuka port database (5432/6543) ke jaringan luas atau internet.** Cukup port gateway (Kong, bawaan 8000) untuk aplikasi, dan itu hanya di jaringan kantor.
- Bila server dapat dijangkau dari luar kantor, letakkan di belakang reverse proxy dengan **HTTPS** (Nginx/Caddy) dan tutup akses langsung ke port lain.
- Aktifkan firewall server; izinkan hanya port yang diperlukan dari jaringan kantor.
- Matikan pendaftaran mandiri (`DISABLE_SIGNUP=true` di `.env`), lalu mulai ulang layanan Auth.

## 4. Mengisi konfigurasi
Di `konfigurasi.json`:
- `SUPABASE_URL`: alamat gateway, mis. `http://192.168.1.10:8000` (atau alamat HTTPS bila memakai reverse proxy).
- `SUPABASE_KEY`: **ANON_KEY** dari `.env`. **Jangan** `SERVICE_ROLE_KEY`.
Isian lain sama seperti jalur cloud (panduan 02). Jalankan `python3 siapkan.py`.

## 5. Memasang database
```
python3 lokal/pasang_sql.py                 # memasang 01 sampai 06 (termasuk 03b, 03c, 03d, 03e, dan 03f) lewat kontainer database
```
Bila nama kontainer database Anda berbeda dari `supabase-db`: `python3 lokal/pasang_sql.py --kontainer NAMA`. Perintah berjalan di dalam kontainer sehingga sandi database tidak diperlukan. Alternatif: buka Studio > SQL Editor dan tempel berkas satu per satu seperti di panduan 01 bagian 5.

Membuat akun Admin: di Studio > Authentication > Users > Add user (email = `ADMIN_EMAIL`, centang Auto Confirm). Lalu:
```
python3 lokal/pasang_sql.py 07_admin.sql
python3 lokal/pasang_sql.py 99_periksa.sql   # semua baris harus OK
```

## 6. Menyajikan aplikasi
Untuk mencoba atau kantor kecil: `lokal/jalankan_web.bat` (Windows) atau `./lokal/jalankan_web.sh` (Linux/macOS). Aplikasi tersedia di `http://ALAMAT-IP:8080` pada jaringan kantor.

Untuk pemakaian tetap, sajikan folder `hasil/web` dengan Nginx atau Caddy sebagai layanan yang menyala otomatis. Contoh Caddy:
```
sppd.kantor.local {
    root * /srv/sppd/web
    file_server
}
```
**Catatan PWA:** pemasangan ke layar utama dan mode offline hanya aktif di alamat **HTTPS** (atau `localhost`). Di `http://` pada jaringan kantor aplikasi tetap berjalan normal di peramban, hanya tanpa fitur pasang. Untuk HTTPS di jaringan internal gunakan sertifikat internal instansi atau Caddy dengan sertifikat lokal.

## 7. Cadangan dan pemeliharaan
- Cadangan database terjadwal (harian): `docker exec supabase-db pg_dump -U postgres -d postgres -F c -f /tmp/cadangan.dump`, lalu salin keluar dengan `docker cp` ke disk lain/NAS. Uji pemulihan sedikitnya sekali.
- Simpan `.env` (di luar server juga). Tanpa rahasia ini data tidak dapat dipulihkan.
- Perbarui image Supabase secara berkala mengikuti catatan rilis resmi, **setelah** membuat cadangan.
- Pantau ruang disk dan `docker compose ps`.
- Cadangan tingkat aplikasi: menu **Reset & Impor > Unduh cadangan (.xlsx)** (Admin) berisi seluruh data dalam Excel.

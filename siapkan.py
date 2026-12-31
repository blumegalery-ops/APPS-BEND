#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
siapkan.py - Mengisi semua isian khas instansi (dari konfigurasi.json) ke aplikasi dan berkas SQL.

  Cara pakai (Windows: ketik "py siapkan.py"; macOS/Linux: "python3 siapkan.py"):
    1. Isi konfigurasi.json (lihat panduan/02_PENYESUAIAN.md).
    2. Jalankan siapkan.py.
    3. Hasilnya ada di folder  hasil/
         hasil/web/  -> unggah ke GitHub Pages (atau jalankan lokal dengan lokal/jalankan_web.bat / .sh)
         hasil/sql/  -> jalankan berurutan di SQL Editor Supabase (01, 02, 03, 04, 05, 06, 07, 99)

  Skrip ini aman dijalankan berulang; isi folder hasil/ selalu dibuat ulang. Berkas asli tidak diubah.
  Hanya memakai pustaka bawaan Python 3.8+ (tidak perlu pip install).
"""
import base64, datetime, json, os, re, shutil, sys

AKAR = os.path.dirname(os.path.abspath(__file__))
HASIL = os.path.join(AKAR, "hasil")
KONF = os.path.join(AKAR, "konfigurasi.json")


def gagal(pesan):
    print("\nGAGAL: " + pesan + "\n")
    sys.exit(1)


def baca_konfigurasi(jalur):
    try:
        with open(jalur, encoding="utf-8-sig") as f:
            mentah = json.load(f)
    except FileNotFoundError:
        gagal("konfigurasi.json tidak ditemukan di " + AKAR)
    except json.JSONDecodeError as e:
        gagal(f"konfigurasi.json tidak valid (baris {e.lineno}, kolom {e.colno}): {e.msg}\n"
              "  Pastikan setiap nilai teks diapit tanda petik dua, ada koma di antara baris, dan tidak ada koma setelah baris terakhir.")
    return {k: v for k, v in mentah.items() if not k.startswith("_")}


def kembangkan(kfg):
    """Mengganti {KUNCI} dan {KUNCI_KAPITAL} di dalam nilai dengan isi kunci terkait."""
    nilai = {k: str(v) for k, v in kfg.items()}
    pola = re.compile(r"\{([A-Z0-9_]+)\}")
    for _ in range(12):
        berubah = False
        for k, v in list(nilai.items()):
            def ganti(m):
                nama = m.group(1)
                if nama in nilai:
                    return nilai[nama]
                if nama.endswith("_KAPITAL") and nama[:-8] in nilai:
                    return nilai[nama[:-8]].upper()
                gagal(f"Nilai '{k}' merujuk {{{nama}}}, tetapi kunci itu tidak ada di konfigurasi.json.")
            baru = pola.sub(ganti, v)
            if baru != v:
                nilai[k] = baru
                berubah = True
        if not berubah:
            break
    else:
        gagal("Rujukan {KUNCI} saling berputar di konfigurasi.json. Periksa nilai yang saling merujuk.")
    return nilai


def periksa(nilai):
    wajib = ["SUPABASE_URL", "SUPABASE_KEY", "ADMIN_EMAIL", "NAMA_KABUPATEN", "SINGKATAN_PEMDA", "TEMPAT_KEDUDUKAN", "KECAMATAN_KANTOR",
             "NAMA_UNIT", "INSTANSI_SINGKAT", "TAHUN_ANGGARAN", "TANGGAL_MULAI", "KODE_ST_UNIT", "KODE_ST_ATASAN", "KODE_SPD",
             "KOP_NAMA_1", "DASAR_PENUGASAN_ATASAN", "DASAR_PENUGASAN_UNIT"]
    hilang = [k for k in wajib if not nilai.get(k, "").strip()]
    if hilang:
        gagal("Kunci wajib kosong/tidak ada di konfigurasi.json: " + ", ".join(hilang))
    belum = [k for k, v in nilai.items() if "GANTI" in v]
    if belum:
        gagal("Nilai berikut di konfigurasi.json masih berisi kata GANTI (belum diisi):\n   - " + "\n   - ".join(belum))
    url = nilai["SUPABASE_URL"].strip()
    if not re.match(r"^https?://[^\s/]+", url):
        gagal("SUPABASE_URL harus berbentuk https://xxxxxxxx.supabase.co (atau http://alamat-server-lokal:8000).")
    nilai["SUPABASE_URL"] = url.rstrip("/")
    kunci = nilai["SUPABASE_KEY"].strip()
    if kunci.startswith("sb_secret_"):
        gagal("SUPABASE_KEY berisi SECRET key. Pakai PUBLISHABLE key (sb_publishable_...) atau anon key. Secret key tidak boleh ada di aplikasi web!")
    if kunci.count(".") == 2:   # JWT lama (anon / service_role)
        try:
            payload = kunci.split(".")[1]
            payload += "=" * (-len(payload) % 4)
            peran = json.loads(base64.urlsafe_b64decode(payload)).get("role")
            if peran == "service_role":
                gagal("SUPABASE_KEY adalah kunci service_role. Itu kunci RAHASIA dan tidak boleh ada di aplikasi web. Pakai anon / publishable key.")
        except (ValueError, KeyError):
            pass
    nilai["SUPABASE_KEY"] = kunci
    if not re.match(r"^\d{4}$", nilai["TAHUN_ANGGARAN"]):
        gagal("TAHUN_ANGGARAN harus 4 angka, mis. 2026.")
    try:
        datetime.date.fromisoformat(nilai["TANGGAL_MULAI"])
    except ValueError:
        gagal("TANGGAL_MULAI harus berbentuk TAHUN-BULAN-TANGGAL, mis. 2026-01-01.")
    if not re.match(r"^[^@\s]+@[^@\s]+\.[^@\s]+$", nilai["ADMIN_EMAIL"]):
        gagal("ADMIN_EMAIL tidak berbentuk alamat email.")
    nilai["KECAMATAN_KANTOR"] = nilai["KECAMATAN_KANTOR"].strip().lower()
    if nilai["KODE_ST_UNIT"] == nilai["KODE_ST_ATASAN"]:
        print("CATATAN: KODE_ST_UNIT dan KODE_ST_ATASAN sama. Aplikasi tetap bekerja, tetapi nomor surat tugas kedua jenis akan berkode sama.")


def js(s):
    return s.replace("\\", "\\\\").replace("'", "\\'").replace("\r", " ").replace("\n", " ").replace("</", "<\\/")


def sqlq(s):
    return s.replace("'", "''")


def isi_token(teks, nilai, escape, nama_berkas, tak_dikenal):
    def ganti(m):
        k = m.group(1)
        if k not in nilai:
            tak_dikenal.add(f"{k} (di {nama_berkas})")
            return m.group(0)
        return escape(nilai[k])
    return re.sub(r"\{\{([A-Z0-9_]+)\}\}", ganti, teks)


def main():
    print("== siapkan.py ==")
    nilai = kembangkan(baca_konfigurasi(KONF))
    periksa(nilai)
    nilai["BUILD"] = datetime.datetime.now().strftime("%Y%m%d%H%M%S")

    if os.path.exists(HASIL):
        shutil.rmtree(HASIL)
    web, sql = os.path.join(HASIL, "web"), os.path.join(HASIL, "sql")
    os.makedirs(web)
    os.makedirs(sql)
    tak_dikenal = set()

    # --- aplikasi web ---
    sumber_app = os.path.join(AKAR, "aplikasi")
    with open(os.path.join(sumber_app, "index.html"), encoding="utf-8") as f:
        html = f.read()
    with open(os.path.join(web, "index.html"), "w", encoding="utf-8", newline="\n") as f:
        f.write(isi_token(html, nilai, js, "aplikasi/index.html", tak_dikenal))
    for dasar, folder, berkas in os.walk(sumber_app):
        rel = os.path.relpath(dasar, sumber_app)
        for b in berkas:
            if rel == "." and b == "index.html":
                continue
            tujuan = os.path.join(web, rel, b) if rel != "." else os.path.join(web, b)
            os.makedirs(os.path.dirname(tujuan), exist_ok=True)
            if b.endswith((".webmanifest", ".json")):          # JSON: isian disisipkan aman untuk JSON
                with open(os.path.join(dasar, b), encoding="utf-8") as f:
                    isi = f.read()
                with open(tujuan, "w", encoding="utf-8", newline="\n") as f:
                    f.write(isi_token(isi, nilai, lambda v: json.dumps(v, ensure_ascii=False)[1:-1], os.path.join("aplikasi", rel, b), tak_dikenal))
            elif b.endswith(".js") and rel == ".":              # sw.js: isian disisipkan aman untuk JavaScript
                with open(os.path.join(dasar, b), encoding="utf-8") as f:
                    isi = f.read()
                with open(tujuan, "w", encoding="utf-8", newline="\n") as f:
                    f.write(isi_token(isi, nilai, js, os.path.join("aplikasi", b), tak_dikenal))
            else:
                shutil.copy(os.path.join(dasar, b), tujuan)
    open(os.path.join(web, ".nojekyll"), "w").close()

    # --- SQL ---
    sumber_sql = os.path.join(AKAR, "database")
    daftar = sorted(n for n in os.listdir(sumber_sql) if n.endswith(".sql"))
    for nama in daftar:
        with open(os.path.join(sumber_sql, nama), encoding="utf-8") as f:
            isi = f.read()
        with open(os.path.join(sql, nama), "w", encoding="utf-8", newline="\n") as f:
            f.write(isi_token(isi, nilai, sqlq, "database/" + nama, tak_dikenal))

    # --- tujuan & tarif dari CSV ---
    sys.path.insert(0, os.path.join(AKAR, "alat"))
    import buat_sql_tarif
    sumber_csv, contoh = buat_sql_tarif.pilih_sumber()
    n = buat_sql_tarif.bangun(sumber_csv, os.path.join(sql, "06_tujuan_tarif.sql"), nilai["NAMA_KABUPATEN"], nilai["TANGGAL_MULAI"])

    # --- pemeriksaan sisa tanda ---
    sisa = []
    for dasar, _, berkas in os.walk(HASIL):
        for b in berkas:
            if b.endswith((".html", ".sql", ".webmanifest", ".js")) and not dasar.endswith("vendor"):
                with open(os.path.join(dasar, b), encoding="utf-8") as f:
                    for no, baris in enumerate(f, 1):
                        if re.search(r"\{\{[A-Z0-9_]+\}\}", baris) and "{{" not in baris[:0]:
                            if b.startswith("99_") or "mengandung" in baris:
                                continue
                            sisa.append(f"{os.path.relpath(os.path.join(dasar, b), AKAR)}:{no}")
    if tak_dikenal:
        gagal("Ada isian {{...}} di berkas sumber yang tidak ada di konfigurasi.json:\n   - " + "\n   - ".join(sorted(tak_dikenal)))
    if sisa:
        # baris komentar penjelasan di 01_skema.sql boleh memuat {{...}} sebagai contoh; abaikan baris berawalan --
        nyata = []
        for s in sisa:
            jalur, no = s.rsplit(":", 1)
            with open(os.path.join(AKAR, jalur), encoding="utf-8") as f:
                baris = f.readlines()[int(no) - 1]
            if not baris.lstrip().startswith("--"):
                nyata.append(s)
        if nyata:
            gagal("Masih ada isian {{...}} yang belum terisi di: " + ", ".join(nyata))

    print(f"\nSelesai. Folder hasil: {HASIL}")
    print(f"  web/  : index.html, manifest, service worker, ikon, vendor/ (unggah ke GitHub Pages atau jalankan lokal)")
    print(f"  sql/  : {len(daftar) + 1} berkas SQL, jalankan berurutan: " + ", ".join(sorted(set(daftar + ['06_tujuan_tarif.sql']))))
    print(f"  tarif : {n} tujuan dari {os.path.basename(sumber_csv)}" + ("  <-- DATA CONTOH! Buat alat/tarif.csv dari data resmi Anda lalu jalankan ulang." if contoh else ""))
    print("\nLangkah berikut: lihat panduan/01_PEMASANGAN_CLOUD.md (atau 03_SERVER_LOKAL.md).")


if __name__ == "__main__":
    main()

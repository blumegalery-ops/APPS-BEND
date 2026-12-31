#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
buat_proyek.py - Membuat proyek Android (Capacitor) dari aplikasi web yang sudah disiapkan.

  Urutan:  1) python3 siapkan.py          (membuat hasil/web)
           2) python3 android/buat_proyek.py
           3) ikuti android/BACA_ANDROID.md bagian "Jalur 2" (npm install, cap add android, Android Studio)

  Pilihan:
    --id com.contoh.sppd     ID aplikasi Android (huruf kecil, titik sebagai pemisah; tidak bisa diganti setelah dipublikasikan).
                             Bila tidak diisi: diturunkan dari NAMA_UNIT, atau dari kunci ANDROID_APP_ID di konfigurasi.json bila ada.
    --izinkan-http           Untuk server lokal tanpa HTTPS (SUPABASE_URL berawalan http://). Kurang aman; pakai HTTPS bila bisa.
    --konfigurasi BERKAS     Bukan konfigurasi.json bawaan (mis. alat/konfigurasi_contoh.json).
  Hasil: folder hasil/android/ (aman dibuat ulang: folder android/ dan node_modules/ di dalamnya dipertahankan; folder hasil/ tidak ikut paket zip).
  Hanya memakai pustaka bawaan Python 3.8+.
"""
import argparse, json, os, re, shutil, sys

AKAR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, AKAR)
import siapkan                                        # memakai pembaca dan pengembang konfigurasi yang sama

ID_POLA = re.compile(r"^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$")


def turunkan_id(nilai):
    dasar = re.sub(r"[^a-z0-9]", "", nilai.get("NAMA_UNIT", "").lower()) or "aplikasi"
    if dasar[0].isdigit():
        dasar = "u" + dasar
    return "id.sppd." + dasar


def main():
    ap = argparse.ArgumentParser(description="Membuat proyek Android (Capacitor).")
    ap.add_argument("--id", dest="app_id")
    ap.add_argument("--izinkan-http", action="store_true")
    ap.add_argument("--konfigurasi", default=siapkan.KONF)
    a = ap.parse_args()

    nilai = siapkan.kembangkan(siapkan.baca_konfigurasi(a.konfigurasi))
    web = os.path.join(AKAR, "hasil", "web")
    if not os.path.isfile(os.path.join(web, "index.html")):
        siapkan.gagal("hasil/web belum ada. Jalankan lebih dulu:  python3 siapkan.py")
    nama = nilai.get("APP_NAMA", "").strip()
    if not nama or "GANTI" in nama:
        siapkan.gagal("APP_NAMA di konfigurasi belum diisi.")
    app_id = (a.app_id or nilai.get("ANDROID_APP_ID", "") or turunkan_id(nilai)).strip()
    if not ID_POLA.match(app_id):
        siapkan.gagal(f"ID aplikasi '{app_id}' tidak valid. Contoh benar: id.go.kabupaten.sppd (huruf kecil/angka/garis bawah, minimal dua bagian dipisah titik).")
    url = nilai.get("SUPABASE_URL", "")
    if url.startswith("http://") and not a.izinkan_http:
        siapkan.gagal("SUPABASE_URL berawalan http:// (tanpa HTTPS). APK menolak koneksi tanpa HTTPS.\n"
                      "  Pakai alamat HTTPS, atau tambahkan --izinkan-http bila Anda memahami risikonya (hanya untuk jaringan kantor tepercaya).")

    keluar = os.path.join(AKAR, "hasil", "android")
    simpan = {"android", "node_modules", "package-lock.json"}      # proyek Android yang sudah dibuat tidak dihapus
    if os.path.isdir(keluar):
        for nm in os.listdir(keluar):
            if nm not in simpan:
                jl = os.path.join(keluar, nm)
                shutil.rmtree(jl) if os.path.isdir(jl) else os.remove(jl)
    os.makedirs(keluar, exist_ok=True)
    shutil.copytree(web, os.path.join(keluar, "www"))
    shutil.copy(os.path.join(AKAR, "android", "proyek", "capacitor-shim.js"), os.path.join(keluar, "www", "capacitor-shim.js"))

    # menyisipkan skrip bantu sebelum skrip aplikasi lain
    idx = os.path.join(keluar, "www", "index.html")
    with open(idx, encoding="utf-8") as f:
        h = f.read()
    tag = '<script src="capacitor-shim.js"></script>'
    if tag not in h:
        if "<head>" not in h:
            siapkan.gagal("index.html tidak punya <head>; tidak dapat menyisipkan skrip bantu.")
        h = h.replace("<head>", "<head>\n" + tag, 1)
    with open(idx, "w", encoding="utf-8", newline="\n") as f:
        f.write(h)

    cfg = {"appId": app_id, "appName": nama, "webDir": "www",
           "server": {"androidScheme": "https"}, "android": {"allowMixedContent": False}}
    if a.izinkan_http:
        cfg["server"] = {"androidScheme": "http", "cleartext": True}
    with open(os.path.join(keluar, "capacitor.config.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(cfg, f, indent=2, ensure_ascii=False)
        f.write("\n")

    paket = {
        "name": "sppd-android", "version": "1.0.0", "private": True,
        "description": "Pembungkus Android (Capacitor) untuk aplikasi SPPD",
        "engines": {"node": ">=24"},
        "scripts": {"sinkron": "cap sync android", "ikon": "capacitor-assets generate --android",
                    "buka": "cap open android"},
        "dependencies": {"@capacitor/android": "^9.2.0", "@capacitor/core": "^9.2.0",
                         "@capacitor/filesystem": "^9.0.0", "@capacitor/share": "^9.0.2"},
        "devDependencies": {"@capacitor/assets": "^4.0.0", "@capacitor/cli": "^9.2.0"},
    }
    with open(os.path.join(keluar, "package.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(paket, f, indent=2)
        f.write("\n")
    shutil.copytree(os.path.join(AKAR, "android", "resources"), os.path.join(keluar, "resources"))
    with open(os.path.join(keluar, ".gitignore"), "w", newline="\n") as f:
        f.write("node_modules/\nandroid/app/build/\nandroid/build/\nandroid/.gradle/\nandroid/local.properties\n*.jks\n*.keystore\n")

    print("Proyek Android dibuat di: " + keluar)
    print(f"  Nama aplikasi : {nama}\n  ID aplikasi   : {app_id}\n  Alamat data   : {url}")
    print("\nLangkah berikut (di folder itu), lengkapnya di android/BACA_ANDROID.md:\n"
          "  npm install\n  npx cap add android\n  npm run ikon\n  npx cap sync android\n  npx cap open android")


if __name__ == "__main__":
    main()

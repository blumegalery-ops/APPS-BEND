#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
pasang_sql.py - Memasang berkas hasil/sql ke database Supabase LOKAL (Docker) tanpa membuka SQL Editor.

  python3 lokal/pasang_sql.py                   -> memasang 01 sampai 06 (struktur, fungsi, keamanan, data dasar, tujuan/tarif)
  python3 lokal/pasang_sql.py 07_admin.sql      -> memasang berkas tertentu (mis. setelah akun Admin dibuat)
  python3 lokal/pasang_sql.py 99_periksa.sql    -> pemeriksaan pemasangan

Opsi:  --kontainer NAMA   nama kontainer database (bawaan: supabase-db)
       --pengguna NAMA    pengguna database (bawaan: postgres)
Sandi database TIDAK diminta: perintah dijalankan di dalam kontainer lewat soket lokal.
Hanya pustaka bawaan Python 3.8+ dan perintah `docker`.
"""
import argparse, glob, os, subprocess, sys

AKAR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SQL = os.path.join(AKAR, "hasil", "sql")

ap = argparse.ArgumentParser()
ap.add_argument("berkas", nargs="*", help="nama berkas di hasil/sql (kosong = 01 sampai 06)")
ap.add_argument("--kontainer", default="supabase-db")
ap.add_argument("--pengguna", default="postgres")
a = ap.parse_args()

if not os.path.isdir(SQL):
    sys.exit("Folder hasil/sql belum ada. Jalankan dulu:  python3 siapkan.py")
daftar = a.berkas or sorted(n for n in os.listdir(SQL) if n[:2] in ("01", "02", "03", "04", "05", "06"))
for nama in daftar:
    jalur = os.path.join(SQL, nama)
    if not os.path.exists(jalur):
        sys.exit(f"Berkas tidak ditemukan: {jalur}")
    print(f"== {nama}")
    with open(jalur, "rb") as f:
        r = subprocess.run(["docker", "exec", "-i", a.kontainer, "psql", "-U", a.pengguna, "-d", "postgres", "-v", "ON_ERROR_STOP=1", "-q"],
                           stdin=f, capture_output=True)
    sys.stdout.write(r.stdout.decode("utf-8", "replace"))
    if r.returncode != 0:
        sys.stderr.write(r.stderr.decode("utf-8", "replace"))
        sys.exit(f"\nGAGAL pada {nama}. Perbaiki penyebabnya (lihat pesan di atas), lalu jalankan lagi. 01_skema.sql hanya boleh dijalankan pada database kosong.")
print("\nSelesai.")

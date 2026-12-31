#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""buat_panduan.py - Menggabungkan semua panduan (*.md) menjadi satu halaman PANDUAN.html. Butuh:  pip install markdown"""
import html, os, re, sys
try:
    import markdown
except ImportError:
    sys.exit("Pustaka 'markdown' belum terpasang. Jalankan:  pip install markdown")
AKAR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BERKAS = [("BACA_DULU.md", "Baca dulu"), ("panduan/01_PEMASANGAN_CLOUD.md", "01 Pemasangan cloud"), ("panduan/02_PENYESUAIAN.md", "02 Penyesuaian"),
          ("panduan/03_SERVER_LOKAL.md", "03 Server lokal"), ("panduan/04_PENGGUNAAN_HARIAN.md", "04 Penggunaan harian"),
          ("panduan/05_MASALAH_UMUM.md", "05 Masalah umum"), ("android/BACA_ANDROID.md", "Android (PWA dan APK)")]
bagian, daftar = [], []
for i, (jalur, judul) in enumerate(BERKAS):
    with open(os.path.join(AKAR, jalur), encoding="utf-8") as f:
        teks = f.read()
    isi = markdown.markdown(teks, extensions=["tables", "fenced_code", "sane_lists"])
    bagian.append(f'<section id="b{i}">{isi}</section>')
    daftar.append(f'<a href="#b{i}">{html.escape(judul)}</a>')
CSS = """body{font:16px/1.6 system-ui,Segoe UI,Arial,sans-serif;margin:0;color:#1c2330;background:#f6f7f9}
nav{position:sticky;top:0;background:#1d3f8f;display:flex;flex-wrap:wrap;gap:4px 14px;padding:10px 20px;z-index:5}nav a{color:#fff;text-decoration:none;font-size:14px}nav a:hover{text-decoration:underline}
main{max-width:920px;margin:0 auto;padding:10px 20px 60px}section{background:#fff;border:1px solid #e1e5ec;border-radius:10px;padding:8px 26px 20px;margin:20px 0}
h1{font-size:26px;border-bottom:2px solid #1d5fd1;padding-bottom:6px}h2{font-size:20px;margin-top:28px}h3{font-size:17px}
table{border-collapse:collapse;margin:12px 0;font-size:14px;display:block;overflow-x:auto}th,td{border:1px solid #d5dbe5;padding:6px 10px;text-align:left;vertical-align:top}th{background:#eef2f9}
code{background:#eef1f6;padding:1px 5px;border-radius:4px;font-size:90%}pre{background:#0f1c33;color:#e6edf7;padding:12px 14px;border-radius:8px;overflow-x:auto}pre code{background:none;color:inherit;padding:0}
blockquote{border-left:4px solid #e0a800;background:#fff8e1;margin:12px 0;padding:6px 14px}
@media print{nav{display:none}section{border:0;page-break-after:always}body{background:#fff}}"""
with open(os.path.join(AKAR, "PANDUAN.html"), "w", encoding="utf-8", newline="\n") as f:
    f.write(f'<!DOCTYPE html><html lang="id"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Panduan SPPD</title><style>{CSS}</style></head><body><nav>{"".join(daftar)}</nav><main>{"".join(bagian)}</main></body></html>')
print("PANDUAN.html dibuat.")

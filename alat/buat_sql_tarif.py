#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
buat_sql_tarif.py - Mengubah daftar tujuan dan tarif uang harian (CSV) menjadi 06_tujuan_tarif.sql.

Dipanggil otomatis oleh siapkan.py. Sumber data:
  alat/tarif.csv         <- milik Anda (dipakai bila ada)
  alat/tarif_contoh.csv  <- CONTOH bentuk saja (dipakai bila tarif.csv tidak ada)

Kolom CSV (baris pertama = judul; pemisah koma atau titik koma; sandi UTF-8):
  nama      nama tujuan, unik            mis. "Kecamatan Contoh Satu", "Kota Semarang"
  tingkat   KECAMATAN atau KAB_KOTA
  kab_induk khusus KECAMATAN: kabupaten induknya. Kosong = kabupaten Anda sendiri (NAMA_KABUPATEN) -> kode D (dalam daerah)
  provinsi  khusus KAB_KOTA (boleh kosong)
  II, III, IV, V   uang harian per hari (Rupiah, angka saja) untuk eselon II sampai V; kosong = tidak ada tarif eselon itu
Tujuan KAB_KOTA dan kecamatan di kabupaten lain otomatis berkode L (luar daerah).
"""
import csv, datetime, os, re, sys

AKAR = os.path.dirname(os.path.abspath(__file__))
ESELON = ["II", "III", "IV", "V"]


def pilih_sumber():
    milik = os.path.join(AKAR, "tarif.csv")
    if os.path.exists(milik):
        return milik, False
    return os.path.join(AKAR, "tarif_contoh.csv"), True


def _q(s):
    return "'" + str(s).replace("'", "''") + "'"


def _baca(jalur):
    with open(jalur, encoding="utf-8-sig", newline="") as f:
        isi = f.read()
    pemisah = ";" if isi.split("\n", 1)[0].count(";") > isi.split("\n", 1)[0].count(",") else ","
    baris = list(csv.DictReader(isi.splitlines(), delimiter=pemisah))
    if not baris:
        raise SystemExit(f"GAGAL: {jalur} tidak berisi data.")
    judul = {(k or "").strip().lower(): k for k in baris[0].keys()}
    for wajib in ["nama", "tingkat"] + [e.lower() for e in ESELON]:
        if wajib not in judul:
            raise SystemExit(f"GAGAL: {os.path.basename(jalur)} tidak punya kolom '{wajib}'. Kolom yang ada: {', '.join(baris[0].keys())}")
    return baris, judul


def bangun(sumber, keluar, nama_kabupaten, mulai=None):
    """Menulis berkas SQL; mengembalikan jumlah tujuan."""
    mulai = mulai or "2026-01-01"
    datetime.date.fromisoformat(mulai)
    baris, j = _baca(sumber)
    tujuan, tarif, dipakai = [], [], set()
    for no, b in enumerate(baris, 2):
        g = lambda k: (b.get(j.get(k, ""), "") or "").strip()
        nama = g("nama")
        if not nama:
            continue
        tingkat = g("tingkat").upper()
        if tingkat not in ("KECAMATAN", "KAB_KOTA"):
            raise SystemExit(f"GAGAL: {os.path.basename(sumber)} baris {no}: tingkat '{g('tingkat')}' harus KECAMATAN atau KAB_KOTA.")
        if nama.lower() in dipakai:
            raise SystemExit(f"GAGAL: {os.path.basename(sumber)} baris {no}: nama tujuan '{nama}' muncul dua kali.")
        dipakai.add(nama.lower())
        induk = (g("kab_induk") or nama_kabupaten) if tingkat == "KECAMATAN" else ""
        tujuan.append((nama, tingkat, induk, g("provinsi")))
        for e in ESELON:
            v = re.sub(r"[\s.]", "", g(e.lower()))
            if v == "":
                continue
            if not v.isdigit():
                raise SystemExit(f"GAGAL: {os.path.basename(sumber)} baris {no}: tarif eselon {e} '{g(e.lower())}' bukan angka.")
            tarif.append((nama, e, int(v)))
    if not tujuan:
        raise SystemExit(f"GAGAL: {os.path.basename(sumber)} tidak berisi tujuan.")
    s = ["-- =====================================================================",
         "-- 06_tujuan_tarif.sql  -  Daftar tujuan dan tarif uang harian (dibuat otomatis oleh siapkan.py dari " + os.path.basename(sumber) + ").",
         "-- Aman dijalankan berulang: tujuan dan tarif yang sudah ada tidak ditimpa. Perubahan tarif sesudahnya dilakukan di aplikasi",
         "-- (Master data > Tarif harian) dengan menambah baris berlaku-tanggal.",
         "-- =====================================================================",
         "set client_min_messages = warning;", "",
         "insert into tujuan (nama, tingkat, kab_induk, provinsi) values"]
    s.append(",\n".join(f"  ({_q(n)}, {_q(t)}, {_q(i) if i else 'null'}, {_q(p) if p else 'null'})" for n, t, i, p in tujuan))
    s.append("on conflict (nama) do nothing;\n")
    if tarif:
        s.append("insert into tarif_harian (tujuan_id, eselon, nominal, berlaku_dari)")
        s.append(f"select t.id, v.eselon::eselon_t, v.nominal, date '{mulai}'")
        s.append("from (values")
        s.append(",\n".join(f"  ({_q(n)}, {_q(e)}, {v})" for n, e, v in tarif))
        s.append(") as v(nama, eselon, nominal)")
        s.append("join tujuan t on t.nama = v.nama")
        s.append("where not exists (select 1 from tarif_harian h where h.tujuan_id = t.id and h.eselon = v.eselon::eselon_t);")
    with open(keluar, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(s) + "\n")
    return len(tujuan)


if __name__ == "__main__":
    if len(sys.argv) < 4:
        print("Pemakaian: python3 buat_sql_tarif.py <csv> <keluaran.sql> <NAMA_KABUPATEN> [tanggal_mulai]")
        sys.exit(1)
    print(bangun(sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4] if len(sys.argv) > 4 else None), "tujuan")

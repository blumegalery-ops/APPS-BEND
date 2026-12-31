#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
jalankan_web.py - Menyajikan aplikasi (folder hasil/web) di jaringan kantor untuk pilihan SERVER LOKAL.

  Windows : jalankan_web.bat      macOS/Linux : ./jalankan_web.sh      (atau: python3 jalankan_web.py [port])
  Buka di peramban komputer lain:  http://ALAMAT-IP-SERVER:8080
Hanya pustaka bawaan Python. Untuk pemakaian harian, sebaiknya aplikasi disajikan oleh Nginx/Caddy (lihat panduan/03_SERVER_LOKAL.md);
skrip ini cukup untuk mencoba atau untuk kantor kecil.
"""
import http.server, os, socket, socketserver, sys

AKAR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WEB = os.path.join(AKAR, "hasil", "web")
PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8080


class Penangan(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *a, **k):
        super().__init__(*a, directory=WEB, **k)

    def end_headers(self):
        self.send_header("Cache-Control", "no-cache")
        super().end_headers()

    def log_message(self, fmt, *args):
        pass


def alamat_ip():
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("10.255.255.255", 1))
        ip = s.getsockname()[0]
        s.close()
        return ip
    except OSError:
        return "127.0.0.1"


if not os.path.exists(os.path.join(WEB, "index.html")):
    sys.exit("Folder hasil/web belum ada. Jalankan dulu:  python3 siapkan.py")
socketserver.TCPServer.allow_reuse_address = True
with socketserver.ThreadingTCPServer(("0.0.0.0", PORT), Penangan) as httpd:
    print(f"Aplikasi disajikan dari {WEB}")
    print(f"  Di komputer ini : http://localhost:{PORT}")
    print(f"  Di jaringan kantor: http://{alamat_ip()}:{PORT}")
    print("Tekan Ctrl+C untuk berhenti.")
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        print("\nBerhenti.")

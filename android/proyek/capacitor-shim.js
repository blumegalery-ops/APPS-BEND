/* Penyesuaian khusus APK (Capacitor). Hanya aktif di dalam aplikasi Android; di peramban biasa tidak melakukan apa pun.
   1. Unduhan berkas (Excel, dll.): WebView Android tidak menyimpan unduhan "blob" sendiri, jadi berkas
      ditulis ke penyimpanan sementara lalu dibuka lewat menu Bagikan/Simpan Android.
   2. Cetak (window.print): tidak tersedia di WebView Android; pengguna diberi petunjuk memakai Chrome/PWA atau komputer.
   3. Service worker dinonaktifkan: aplikasi sudah tersimpan di dalam APK.
   Belum diuji pada perangkat nyata oleh pembuat paket; lihat android/BACA_ANDROID.md bagian "Batasan". */
(function () {
  'use strict';
  var C = window.Capacitor;
  if (!C || typeof C.isNativePlatform !== 'function' || !C.isNativePlatform()) return;

  function toast(teks) {
    try {
      var d = document.createElement('div');
      d.textContent = teks;
      d.setAttribute('role', 'status');
      d.style.cssText = 'position:fixed;left:50%;bottom:24px;transform:translateX(-50%);max-width:88vw;background:#222;color:#fff;' +
        'padding:10px 16px;border-radius:8px;font:14px/1.4 sans-serif;z-index:2147483647;box-shadow:0 2px 10px rgba(0,0,0,.3)';
      document.body.appendChild(d);
      setTimeout(function () { if (d.parentNode) d.parentNode.removeChild(d); }, 6000);
    } catch (_) { }
  }
  window.__toastApk = toast;

  // 3. Tanpa service worker
  try {
    if (navigator.serviceWorker) {
      navigator.serviceWorker.register = function () { return Promise.resolve(); };
      navigator.serviceWorker.getRegistrations().then(function (rs) { rs.forEach(function (r) { r.unregister(); }); }).catch(function () { });
    }
  } catch (_) { }

  // 2. Cetak
  window.print = function () {
    toast('Cetak langsung tidak tersedia di aplikasi Android. Buka alamat aplikasi di Chrome lalu pilih Cetak/Simpan sebagai PDF, atau gunakan komputer.');
  };

  // 1. Unduhan berkas
  function aman(nama) { return String(nama || 'berkas').replace(/[^\w.\- ()]+/g, '_').slice(0, 120) || 'berkas'; }
  function keBase64(blob) {
    return new Promise(function (ok, gagal) {
      var fr = new FileReader();
      fr.onload = function () { var s = String(fr.result); ok(s.slice(s.indexOf(',') + 1)); };
      fr.onerror = function () { gagal(fr.error || new Error('Gagal membaca berkas')); };
      fr.readAsDataURL(blob);
    });
  }
  function simpanDanBagikan(href, nama) {
    var P = C.Plugins || {};
    if (!P.Filesystem || !P.Share) { toast('Plugin penyimpanan/bagikan belum terpasang di APK ini. Jalankan "npx cap sync android" lalu bangun ulang.'); return Promise.resolve(); }
    return fetch(href).then(function (r) { return r.blob(); }).then(keBase64).then(function (b64) {
      return P.Filesystem.writeFile({ path: aman(nama), data: b64, directory: 'CACHE' });
    }).then(function (h) {
      return P.Share.share({ title: aman(nama), url: h.uri, dialogTitle: 'Simpan atau kirim berkas' });
    }).catch(function (e) {
      var pesan = String((e && e.message) || e || '');
      if (/cancel/i.test(pesan)) return;           // pengguna menutup menu Bagikan
      toast('Gagal menyimpan berkas: ' + pesan);
    });
  }
  var asli = HTMLAnchorElement.prototype.click;
  HTMLAnchorElement.prototype.click = function () {
    var a = this, href = a.href || '';
    if (a.hasAttribute('download') && /^(blob:|data:)/.test(href)) { simpanDanBagikan(href, a.getAttribute('download')); return; }
    return asli.apply(a, arguments);
  };
})();

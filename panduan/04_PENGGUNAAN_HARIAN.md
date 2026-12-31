# 04. Penggunaan harian

## 1. Peran dan menu
Menu yang tampil mengikuti peran dan akses fitur yang ditetapkan Admin. Menu lengkap: Dashboard, Kegiatan, Lembur, A2 (Kuitansi), Rekap, Anggaran, Pagu rekening, Upload RKA, Tabel Kendali, Buku Bon, Cashflow, Pemeriksaan, Jadwal Jaldin, Kehadiran apel, Indikator kinerja, Dokumen, Master data, Ekspor, Reset & Impor, dan Tentang.

| Peran | Tugas harian |
|---|---|
| **Operator** | membuat kegiatan SPPD, mengisi peserta dan biaya, mengajukan, merevisi bila dikembalikan; membuat SPJ lembur; mengisi tanggal SPJ |
| **PPTK** | memeriksa dan memverifikasi kegiatan subbagiannya, atau mengembalikan dengan catatan; bila diberi akses oleh Admin, membuat A2 untuk subbagiannya (diperiksa Bendahara, lihat bagian 4) |
| **Bendahara** | memverifikasi, mencetak dokumen, mencairkan; mengelola A2 (termasuk memeriksa A2 buatan PPTK), Buku Bon, Cashflow, pagu, dan Pemeriksaan |
| **Kabag / pimpinan** | memantau Dashboard, rekap, dan anggaran |
| **Admin** | mengatur master data, pengguna, akses fitur, kop, nama aplikasi; Reset & Impor. Admin tidak memverifikasi kegiatan |

## 2. Alur kegiatan SPPD
```
DRAFT  >  DIAJUKAN  >  TERVERIFIKASI  >  DICETAK  >  DICAIRKAN
   ^____ dikembalikan dengan catatan ____|
```
1. **Operator** membuka menu **Kegiatan > Buat**, memilih subbagian, tujuan, tanggal berangkat/kembali, dan menambah peserta (pegawai, urutan 1 adalah yang tertera pertama pada Surat Tugas). Aplikasi menghitung uang harian dan lembur otomatis dari tarif; biaya lain (transport, penginapan, kontribusi, representasi) diisi manual per peserta.
2. **Ajukan**: status menjadi DIAJUKAN dan terkunci dari penyuntingan.
3. **PPTK atau Bendahara** memeriksa lalu **Verifikasi** (atau **Kembalikan** dengan catatan; operator merevisi dan mengajukan ulang). Bendahara tidak dapat memverifikasi kegiatan yang ia buat sendiri; PPTK subbagian yang melakukannya.
4. **Cetak**: Surat Tugas, SPD (halaman depan dan belakang), kuitansi, rincian biaya, dan rekap RPD. **Nomor SPD dan nomor Surat Tugas terbit saat pertama dicetak** dan tidak berubah lagi.
5. Isi **tanggal SPJ** (tanggal pertanggungjawaban diterima) pada kegiatan.
6. **Bendahara mencairkan**. Bila `LAPORAN_WAJIB_SEBELUM_DICAIRKAN` aktif, Nota Dinas peserta harus FINAL lebih dulu. Setelah DICAIRKAN data kegiatan tidak dapat diubah.

Menu **Rekap** menampilkan kegiatan per bulan/subbagian/pegawai dan mengekspor Excel.

Menu **Ekspor** (khusus Admin) menghasilkan berkas Excel untuk **seluruh modul**, bukan hanya SPPD:

| Kartu | Lembar yang dihasilkan | Saringan waktu |
|---|---|---|
| Perjalanan dinas (SPPD) | Ringkasan, Per Bulan, Per Subbagian, Per Tujuan, Per Pegawai, Per Kategori, Data Kegiatan, Data Peserta | tanggal berangkat; status dan jenis kegiatan dapat dipilih |
| Lembur (uang makan) | Lembur Ringkasan, Per Pegawai, Data | tanggal lembur |
| A2 (tanda bukti pengeluaran) | A2 Data, Per Rekening, Per Bulan | tanggal A2; status SPJ dapat dipilih |
| Anggaran: pagu dan realisasi | Pagu dan Realisasi, Pagu SPPD dan Lembur, Tabel Kendali, Kendali per Subbagian | tahun anggaran |
| Buku Bon dan Cashflow | Bon per Pegawai, Bon Data, Cashflow Bulanan, Cashflow Mutasi | tahun; catatan menurut tanggal |
| Apel, kinerja, dokumen, pemeriksaan | Apel Data, Apel per Pegawai, Indikator Kinerja, Dokumen, Catatan Pemeriksaan | tanggal; kinerja dan pemeriksaan per tahun |

Centang satu atau beberapa kartu lalu klik **Unduh berkas terpilih**. Bila lebih dari satu kartu dipilih, semuanya masuk ke **satu berkas** dengan lembar pertama **Ringkasan** terpadu (angka utama tiap modul dan realisasi belanja per bulan); nama lembar SPPD diberi awalan "SPPD ". Tombol **Unduh bagian ini saja** pada tiap kartu mengunduh modul itu sendiri. Modul yang belum aktif di basis data (skrip SQL belum dipasang) dilewati dan dicatat pada hasil. Untuk cadangan seluruh data yang bisa dipulihkan, gunakan menu **Reset & Impor**.

## 3. SPJ lembur
Menu **Lembur**: buat Surat Perintah Lembur (hari, jam, pegawai), isi uang makan dan PPh 21 (otomatis dari Tarif lembur), lalu cetak surat perintah, kuitansi, dan rekap. Lembur dibebankan ke **pagu kode rekening lembur** subbagian (menu Pagu rekening). Bila fitur ini tidak tampil di menu seorang pengguna, Admin belum memberi aksesnya (Master data > Pengguna > Akses fitur).

## 4. Anggaran dan keuangan
- **Pagu rekening** (satu-satunya tempat mengisi pagu): pagu belanja per subbagian dan kode rekening per tahun anggaran, diketik atau ditempel dari tabel DPA/RKA. Kode panjang berawalan urusan (mis. `4.01.01.2.14.0001.5.1.02.01.001.00024`) dikenali dan disimpan sebagai `5.1.02.01.001.00024`. Tampilan dikelompokkan per **Sub Kegiatan** lalu menurut jenjang rekening (Belanja Daerah > Belanja Operasi > Belanja Barang dan Jasa > Belanja Barang/Jasa > kelompok > rekening). Hanya kode yang pagunya sudah diinput yang tampil.
- **Upload RKA** (butuh `03f_upload_rka.sql`; hanya Admin dan Bendahara yang dapat mengunggah, peran lain melihat): pilih tahun, lalu pada baris subbagian tekan **Unggah RKA** dan pilih berkas PDF **Cetak RKA Rincian Belanja** dari SIPD-RI (satu berkas = satu sub kegiatan). Berkas dibaca di peramban Anda: aplikasi membaca jenjang kegiatan (Urusan sampai Sub Kegiatan, sumber dana), setiap kode rekening beserta namanya, dan rincian belanjanya sampai koefisien, satuan, harga, PPN, dan jumlah, lalu memeriksa kecocokan semua jumlah (rincian = rekening = induk = total = Jumlah penutup = Alokasi tahun). Anda melihat **pratinjau** (rekening baru, berubah, atau sama dengan pagu berlaku) dan menyimpannya hanya bila Anda setujui. Kode rekening baru masuk daftar kode rekening, pagu baru dicatat sebagai riwayat di Pagu rekening, rekening Rp 0 dilewati, dan pagu tidak akan diturunkan di bawah realisasi yang sudah terpakai. Berkas yang sama persis tidak dapat diunggah dua kali. Tanggal berlaku pagu tidak boleh lebih lama daripada catatan pagu terakhir subbagian itu. Pustaka pembaca PDF (pdf.js) dimuat dari internet saat pertama kali dipakai; hanya hasil bacaan yang dikirim ke database, bukan berkas PDF-nya.
- **Anggaran**: hanya menampilkan pagu, realisasi, dan sisa perjalanan dinas (dalam dan luar daerah) serta lembur per subbagian, beserta grafik. Pagunya berasal dari Pagu rekening pada tiga kode otomatis (Master data > Kode rekening belanja). PPTK dapat dibatasi hanya melihat subbagiannya.
- **Satu sumber pagu**: A2, perjalanan dinas, dan lembur yang memakai kode rekening yang sama memakai pagu kode itu bersama-sama. Saat PPTK memilih kode rekening pada A2, anggaran yang dipakai adalah pagu kode tersebut pada subbagiannya. Kode yang belum diberi pagu pada subbagian itu tidak dibatasi (form A2 memberi catatan).
- **Klasifikasi anggaran** (Master data > Klasifikasi anggaran): Urusan, Bidang, Unit, Sub Unit, Program, Kegiatan, Sub Kegiatan, dan Sumber Dana tiap subbagian per tahun. Tampil pada kuitansi A2, SPPD, dan lembur (blok kecil di bawah kotak kuitansi), daftar A2 (saringan Sub Kegiatan dan Jenis belanja, kolom di Excel), Pagu rekening, Tabel Kendali, Ekspor (lembar Klasifikasi Anggaran), dan Dashboard. Bila tahun anggaran belum punya klasifikasi, dipakai klasifikasi tahun terdekat.
- **A2 (Kuitansi)**: rekap kuitansi A2 untuk seluruh jenis belanja, dengan menu membuat kuitansi baru. Status SPJ A2 (belum, diajukan, lunas) mempengaruhi cashflow.
  - **Secara bawaan hanya Bendahara dan Admin yang membuat, mengubah, dan menghapus A2.** PPTK hanya melihat dan mencetak.
  - **PPTK dapat diberi akses membuat A2.** Admin membukanya di Master data > Pengguna > pilih akun PPTK > blok **Akses A2**: *Hanya melihat (bawaan)* atau *Melihat, menambah, mengubah, dan menghapus*. Akun PPTK harus terhubung ke pegawai yang tercatat sebagai PPTK pada subbagian di Master data > Pejabat. PPTK hanya dapat membuat dan mengubah A2 **subbagiannya sendiri**.
  - **Setiap A2 buatan PPTK menunggu pemeriksaan Bendahara.** Selama berstatus *Menunggu* atau *Dikembalikan*, A2 itu belum punya sumber pembayaran, tidak dapat ditandai SPJ lunas, tidak masuk Cashflow, dan tidak dihitung sebagai "SPJ siap GU". Nilainya tetap dihitung pada realisasi dan pagu per kode rekening supaya pagu tidak terlampaui. Sumber pembayaran dan status SPJ diisi Bendahara, bukan PPTK.
  - **Bendahara (atau Admin) memeriksa** lewat tombol **Setujui** atau **Kembalikan** di daftar A2, atau lewat form Ubah (*Simpan dan setujui*, *Simpan (tetap menunggu)*, *Kembalikan ke PPTK*). Saat mengembalikan, catatan wajib diisi; PPTK melihat catatan itu, memperbaiki A2, lalu menyimpannya sehingga kembali berstatus *Menunggu*. Setelah **Disetujui**, PPTK tidak dapat lagi mengubah atau menghapus A2 itu. A2 buatan Bendahara atau Admin langsung berstatus Disetujui. Mengembalikan A2 yang sudah disetujui mengosongkan sumber pembayarannya (tidak dapat bila SPJ-nya sudah lunas).
  - Kartu **Menunggu pemeriksaan** di halaman A2, kartu di Dashboard, dan menu Pemeriksaan menunjukkan A2 yang belum diperiksa.
- **Buku Bon**: uang muka/kasbon pegawai (semua pegawai), catatan pengembalian dan pelunasan.
- **Cashflow**: kas masuk (UP, GU, TU), kas keluar, serta saldo kas dan bank. Kas keluar dihitung hanya dari **A2 yang SPJ-nya sudah lunas**.
- **Tabel Kendali**: pagu, realisasi, dan sisa per rekening dalam satu tabel.
- **Dashboard**: ringkasan angka dan grafik; tersedia untuk semua peran.

## 5. Pemeriksaan
Bendahara memantau semua proses SPJ (SPPD, lembur, A2, bon) dalam satu halaman: mana yang sedang maju dan mana yang bermasalah (data kurang, selisih, perlu revisi). Catatan pemeriksaan dapat ditulis dan ditutup setelah diperbaiki.

**PPTK hanya memeriksa subbagiannya sendiri**: daftar SPJ, ringkasan, dan catatan revisi yang tampil serta yang dapat ditulis, ditutup, dibuka kembali, atau dihapus hanya milik subbagian tempat akunnya tercatat sebagai PPTK (Master data > Pejabat, masih berlaku; akun harus terhubung ke pegawai PPTK itu). Akun PPTK yang belum tercatat pada subbagian mana pun tidak dapat memeriksa apa pun. Admin, Bendahara, dan Kabag tetap melihat semua subbagian. Pembuat SPJ tetap dapat menandai catatan pada SPJ miliknya sebagai *diperbaiki*. Butuh `03d_periksa_pptk_subbagian.sql`.

## 6. Menu pendukung
- **Jadwal Jaldin**: jadwal pemakaian kendaraan dinas.
- **Kehadiran apel**: catatan kehadiran apel pegawai per hari.
- **Indikator kinerja**: target dan capaian indikator unit.
- **Dokumen**: arsip tautan dokumen (pakai tautan Drive/penyimpanan kantor, bukan unggah berkas).
- **Tentang**: informasi aplikasi; Admin dapat menyuntingnya.

## 7. Tugas Admin
| Tugas | Lokasi |
|---|---|
| menambah pengguna | buat akun di Supabase (Authentication > Users, centang Auto Confirm); lalu Master data > **Pengguna** beri nama, peran, dan hubungkan ke pegawai |
| membatasi menu per pengguna | Master data > Pengguna > **Akses fitur per pengguna** |
| PPTK hanya melihat anggaran sendiri | Master data > Pengguna > **Lingkup anggaran** (butuh skrip SQL pemasangan versi terbaru) |
| PPTK boleh membuat A2 untuk subbagiannya | Master data > Pengguna > pilih akun PPTK > **Akses A2** (butuh `03b_a2_pptk_periksa.sql`; akun harus terhubung ke pegawai yang tercatat sebagai PPTK di Master data > Pejabat) |
| mengganti pejabat | Master data > **Pejabat**: akhiri tanggal yang lama dan tambah pejabat baru dengan tanggal mulai; dokumen lama tidak berubah |
| menambah tarif atau tujuan | Master data > Tarif harian, Tujuan |
| tahun anggaran baru | tambahkan Kode rekening untuk tahun baru, salin Klasifikasi anggaran (Master data > Klasifikasi anggaran > Salin dari tahun), dan isi pagu pada menu Pagu rekening |
| nama, logo, kop | Master data > Nama & logo aplikasi dan Identitas instansi |
| mengganti nama SKPD atau Bagian (mis. unit berganti nama) | Master data > **Nama organisasi** (butuh `03e_ganti_nama_organisasi.sql`): tulis nama baru, lihat **pratinjau**, lalu terapkan. Teks cetakan (Surat Tugas, SPD, kuitansi, rekap, nota dinas, dokumen lembur), kop surat, nama aplikasi, jabatan pada Master data, dan jabatan yang tersimpan pada SPJ lama ikut berganti. Buat cadangan Excel lebih dulu (Reset & Impor). Bila keliru, ganti kembali dengan cara yang sama |

## 8. Reset & Impor (Admin)
Halaman ini punya tiga bagian. **Hanya dipakai pada awal pemakaian atau saat memulai ulang; semua tindakannya tercatat di catatan audit.**
1. **Cadangan (Excel)**: mengunduh satu berkas .xlsx berisi seluruh data (SPPD dalam format yang sama dengan impor, lembur, A2, pagu, Buku Bon, Cashflow, apel, indikator kinerja, dokumen). **Unduh ini lebih dulu sebelum reset apa pun.**
2. **Impor SPPD dari Excel**: unduh *format Excel*, isi riwayat SPPD (status Draft, Terverifikasi, Dicetak, atau Dicairkan), unggah, periksa pratinjau, lalu impor. Pegawai, tujuan, dan subbagian harus sudah ada di Master data. Kegiatan yang sudah ada dilewati sehingga aman diulang.
3. **Reset data**: tersedia beberapa tingkat (dari mengosongkan satu jenis data sampai **Reset pabrik**). Setiap kartu menjelaskan apa yang dihapus dan apa yang tetap ada, serta jumlah data saat ini. Untuk mengaktifkan tombolnya, ketik kata konfirmasi yang diminta persis. **Reset tidak dapat dibatalkan.** Reset pabrik mengosongkan semuanya; centang tambahan di kartu itu juga menghapus tujuan dan tarif harian (isi ulang dengan `06_tujuan_tarif.sql`).

## 9. Latar halaman masuk
Halaman masuk memiliki latar bergerak bergaya batik (daun, bunga, sulur, dan isen-isen titik, digambar langsung oleh aplikasi tanpa gambar atau berkas luar). Polanya tumbuh sekitar lima detik lalu bergeser pelan. Tombol kecil **Jeda animasi** di pojok kanan bawah menghentikannya (pilihan diingat di peramban). Animasi otomatis diam bila perangkat memakai pengaturan "kurangi gerak" atau "hemat data", dan setelah tumbuh tidak ada kode yang berjalan terus-menerus sehingga hemat baterai. Warna mengikuti mode terang atau gelap perangkat.

## 10. Grafik dinamis
Semua grafik di aplikasi (kartu angka, bar serapan, donat, kolom bulanan, rekap apel, kalender, dan grafik biaya per bulan) bergerak halus:
- **Tumbuh saat tampil.** Bar, donat, dan kolom tumbuh dari nol begitu terlihat di layar. Grafik yang masih di bawah layar menunggu sampai digulir ke sana, jadi gerakannya tidak terbuang.
- **Angka menghitung naik.** Angka pada kartu ringkasan dan persentase di donat naik dari nol sampai nilai sebenarnya (sekitar satu detik).
- **Keterangan cepat.** Arahkan kursor ke bar, kolom, atau donat untuk melihat rinciannya langsung tanpa jeda. Di layar sentuh, ketuk grafiknya; keterangan hilang sendiri setelah beberapa detik. Bagian grafik yang berfungsi sebagai tautan tetap membuka halaman tujuannya.
- **Sorotan.** Bar atau kolom yang disorot menjadi lebih terang, sedangkan yang lain meredup.
- **Tidak berkedip.** Bila halaman dimuat ulang dengan data yang sama, grafik langsung tampil utuh tanpa mengulang animasi. Animasi hanya diputar ulang bila datanya berubah atau halaman dibuka lagi.
- **Hemat gerak.** Bila perangkat memakai pengaturan "kurangi gerak", animasi dimatikan dan angka langsung tampil utuh; keterangan cepat tetap tersedia. Saat mencetak, semua grafik otomatis tampil utuh.
Tidak ada pengaturan tambahan dan tidak ada skrip SQL baru untuk fitur ini.

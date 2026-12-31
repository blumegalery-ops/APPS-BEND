-- =====================================================================
-- 05_templat_surat.sql  -  Kalimat "Dasar" penugasan pada Surat Tugas (dapat diubah Admin di Master data > Templat teks).
-- Aman dijalankan berulang.
-- =====================================================================
set client_min_messages = warning;

insert into templat_dokumen (jenis, kunci, isi, berlaku_dari)
select v.jenis, 'dasar_penugasan', v.isi, date '{{TANGGAL_MULAI}}'
from (values
  ('SURAT_TUGAS_SEKDA', '{{DASAR_PENUGASAN_ATASAN}}'),
  ('SURAT_TUGAS_KABAG', '{{DASAR_PENUGASAN_UNIT}}')
) as v(jenis, isi)
where not exists (select 1 from templat_dokumen t where t.jenis = v.jenis and t.kunci = 'dasar_penugasan');

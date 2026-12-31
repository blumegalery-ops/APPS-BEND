-- =====================================================================
-- 07_admin.sql  -  Mendaftarkan akun Admin pertama.
-- SYARAT: akun login untuk {{ADMIN_EMAIL}} sudah dibuat lebih dulu di Supabase:
--   Authentication > Users > Add user > Create new user (isi email dan kata sandi, centang "Auto Confirm User").
-- Aman dijalankan berulang.
-- =====================================================================
set client_min_messages = warning;

do $$
declare v_id uuid;
begin
  select id into v_id from auth.users where lower(email) = lower('{{ADMIN_EMAIL}}') limit 1;
  if v_id is null then
    raise exception 'Akun login {{ADMIN_EMAIL}} belum ada. Buat dulu di Supabase: Authentication > Users > Add user (centang Auto Confirm User), lalu jalankan berkas ini lagi.';
  end if;
  insert into pengguna (id, nama, peran, aktif) values (v_id, 'Admin', 'ADMIN', true)
  on conflict (id) do update set peran = 'ADMIN', aktif = true;
end $$;

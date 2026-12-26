-- รูปถ่ายถุง RM/FG (ไม่บังคับ ทุกคนในรายชื่อเพิ่มรูปได้)
-- รันครั้งเดียวใน Supabase โปรเจกต์ rm-fg-warehouse: SQL Editor > New query > วางทั้งไฟล์ > Run
-- รันซ้ำได้ ไม่ลบรูปที่มีอยู่
--
-- * ไฟล์รูปเก็บใน Storage bucket "wh-photos" แบบส่วนตัว (ไม่ใช่ลิงก์สาธารณะ)
--   หน้าเว็บขอลิงก์ชั่วคราว 1 ชั่วโมงทุกครั้งที่เปิดดู เฉพาะคนที่อยู่ในรายชื่อผู้ใช้และเลือกบทบาทแล้ว
-- * ตาราง wh_photos บอกว่ารูปไหนเป็นของถุงไหน ใครถ่าย เมื่อไร
-- * ลบรูปได้: คนที่ถ่ายเอง (อีเมลเดียวกัน) หรือผู้ดูแลระบบ
-- * ต้องรัน email-login.sql มาก่อน (ใช้ wh_email, wh_ok, wh_is_admin)

-- 1) ตารางรูป
create table if not exists public.wh_photos (
  id uuid primary key default gen_random_uuid(),
  item_id text not null,
  path text not null,
  by text default '',
  acct text default public.wh_email(),
  created_at timestamptz not null default now()
);
create index if not exists wh_photos_item on public.wh_photos (item_id);
create index if not exists wh_photos_path on public.wh_photos (path);
alter table public.wh_photos enable row level security;
grant select, insert, delete on public.wh_photos to anon, authenticated;

drop policy if exists wh_photo_see on public.wh_photos;
create policy wh_photo_see on public.wh_photos for select to anon, authenticated using (public.wh_ok());
drop policy if exists wh_photo_add on public.wh_photos;
create policy wh_photo_add on public.wh_photos for insert to anon, authenticated
  with check (public.wh_ok() and acct = public.wh_email());
drop policy if exists wh_photo_del on public.wh_photos;
create policy wh_photo_del on public.wh_photos for delete to anon, authenticated
  using (public.wh_is_admin() or (public.wh_ok() and acct = public.wh_email()));

-- 2) ที่เก็บไฟล์รูป: ส่วนตัว, ไฟล์ละไม่เกิน 3 MB, รับเฉพาะรูป
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('wh-photos', 'wh-photos', false, 3145728, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists wh_photo_file_see on storage.objects;
create policy wh_photo_file_see on storage.objects for select to anon, authenticated
  using (bucket_id = 'wh-photos' and public.wh_ok());
drop policy if exists wh_photo_file_add on storage.objects;
create policy wh_photo_file_add on storage.objects for insert to anon, authenticated
  with check (bucket_id = 'wh-photos' and public.wh_ok());
drop policy if exists wh_photo_file_del on storage.objects;
create policy wh_photo_file_del on storage.objects for delete to anon, authenticated
  using (bucket_id = 'wh-photos' and (public.wh_is_admin() or (public.wh_ok() and exists (
    select 1 from public.wh_photos p where p.path = storage.objects.name and p.acct = public.wh_email()))));

-- ตรวจผล: ควรได้ 1 แถว wh-photos และ public = false
select id, public, file_size_limit from storage.buckets where id = 'wh-photos';

-- ให้รายชื่อผู้ใช้มีคนที่ "ยังไม่ได้เลือกบทบาท" ได้ (role ว่าง)
-- คนที่ยังไม่มีบทบาทเข้าเว็บคลังไม่ได้ จนกว่าผู้ดูแลระบบจะเลือกบทบาทให้ในแท็บ ผู้ใช้งาน
-- วิธีใช้: Supabase ของระบบคลัง → SQL Editor → New query → วางทั้งไฟล์ → Run · รันซ้ำได้

alter table public.wh_users alter column role drop not null;

create or replace function public.wh_ok() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.wh_users where email = public.wh_email() and active and role is not null)
$$;

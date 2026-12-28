-- SDS (Safety Data Sheet) ของ RM
-- รันครั้งเดียวใน Supabase โปรเจกต์ rm-fg-warehouse: SQL Editor > New query > วางทั้งไฟล์ > Run
-- รันซ้ำได้ ไม่ลบข้อมูลหรือไฟล์ที่มีอยู่ · ต้องรัน email-login.sql มาก่อน (ใช้ wh_email, wh_ok)
--
-- * ตาราง wh_sds: 1 แถวต่อชนิด RM (key = ชื่อ RM ตัวพิมพ์ใหญ่) ใช้กับทุกถุงของ RM ตัวนั้น
--   need = ต้องมี SDS, hz = ประเภทอันตราย (GHS), issued = วันที่ออก SDS, path = ไฟล์ใน bucket wh-sds
-- * ไฟล์ SDS เก็บใน Storage bucket "wh-sds" แบบส่วนตัว เปิดดูผ่านลิงก์ชั่วคราว 1 ชั่วโมง
-- * ดูได้: ทุกคนในรายชื่อที่เลือกบทบาทแล้ว · เพิ่ม/แก้/ลบ: เจ้าของ RM/FG และผู้ดูแลระบบ

create or replace function public.wh_sds_edit() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.wh_users where email = public.wh_email() and active and role in ('owner', 'admin'))
$$;
grant execute on function public.wh_sds_edit() to anon, authenticated;

-- 1) ตาราง SDS
create table if not exists public.wh_sds (
  key text primary key,
  name text not null,
  need boolean not null default false,
  hz text[] not null default '{}',
  issued date,
  sup text default '',
  path text,
  fname text,
  by text default '',
  acct text default public.wh_email(),
  updated_at timestamptz not null default now()
);
alter table public.wh_sds enable row level security;
grant select, insert, update, delete on public.wh_sds to anon, authenticated;

create or replace function public.wh_sds_touch() returns trigger
language plpgsql set search_path = public as $$
begin
  new.updated_at := now();
  new.acct := public.wh_email();
  new.key := upper(btrim(new.key));
  return new;
end $$;
drop trigger if exists wh_sds_touch on public.wh_sds;
create trigger wh_sds_touch before insert or update on public.wh_sds for each row execute function public.wh_sds_touch();

drop policy if exists wh_sds_see on public.wh_sds;
create policy wh_sds_see on public.wh_sds for select to anon, authenticated using (public.wh_ok());
drop policy if exists wh_sds_add on public.wh_sds;
create policy wh_sds_add on public.wh_sds for insert to anon, authenticated with check (public.wh_sds_edit());
drop policy if exists wh_sds_edit on public.wh_sds;
create policy wh_sds_edit on public.wh_sds for update to anon, authenticated using (public.wh_sds_edit()) with check (public.wh_sds_edit());
drop policy if exists wh_sds_del on public.wh_sds;
create policy wh_sds_del on public.wh_sds for delete to anon, authenticated using (public.wh_sds_edit());

-- 2) ที่เก็บไฟล์ SDS: ส่วนตัว, ไฟล์ละไม่เกิน 10 MB, PDF หรือรูป
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('wh-sds', 'wh-sds', false, 10485760, array['application/pdf', 'image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists wh_sds_file_see on storage.objects;
create policy wh_sds_file_see on storage.objects for select to anon, authenticated
  using (bucket_id = 'wh-sds' and public.wh_ok());
drop policy if exists wh_sds_file_add on storage.objects;
create policy wh_sds_file_add on storage.objects for insert to anon, authenticated
  with check (bucket_id = 'wh-sds' and public.wh_sds_edit());
drop policy if exists wh_sds_file_del on storage.objects;
create policy wh_sds_file_del on storage.objects for delete to anon, authenticated
  using (bucket_id = 'wh-sds' and public.wh_sds_edit());

-- 3) ข้อมูลที่ระบบอ่านจากไฟล์ (รหัส H) และสรุปจาก AI
alter table public.wh_sds add column if not exists hcodes text[] not null default '{}';
alter table public.wh_sds add column if not exists ai jsonb;

-- 4) บันทึกการใช้ AI (ใช้จำกัดจำนวนครั้งต่อวัน) อ่าน/เขียนได้เฉพาะฟังก์ชัน sds-ai บน server
create table if not exists public.wh_ai_log (
  id bigserial primary key,
  email text not null,
  kind text not null,
  sds_key text,
  at timestamptz not null default now()
);
create index if not exists wh_ai_log_email_at on public.wh_ai_log (email, at);
alter table public.wh_ai_log enable row level security;
revoke all on public.wh_ai_log from anon, authenticated;

-- ตรวจผล: ควรได้ 1 แถว wh-sds และ public = false
select id, public, file_size_limit from storage.buckets where id = 'wh-sds';

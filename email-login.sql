-- =====================================================================
-- คลัง RM/FG — เข้าระบบด้วยอีเมล @scg.com ที่อยู่ในรายชื่อ (ไม่มีรหัสผ่าน) แบบเดียวกับเว็บซ่อมบำรุง
-- วิธีใช้: SQL Editor → New query → วางทั้งไฟล์ → แก้อีเมลบรรทัดล่างสุด (ผู้ดูแลคนแรก) → Run · รันซ้ำได้
-- * หน้าเว็บส่งอีเมลที่กรอกมาใน header x-wh-user ฐานข้อมูลตรวจว่าอยู่ในรายชื่อ wh_users และเปิดใช้งาน
-- * ข้อเสีย: ใครรู้อีเมลในรายชื่อก็เข้าในนามคนนั้นได้ ห้ามเก็บข้อมูลลับในระบบนี้
-- * เพิ่ม/ลบรายชื่อได้ในเว็บ แท็บ "ผู้ใช้งาน" (เห็นเฉพาะผู้ดูแลระบบ)
-- =====================================================================

create table if not exists public.wh_users (
  email      text primary key check (email = lower(email) and email like '%@scg.com'),
  name       text not null default '',
  role       text default 'staff' check (role in ('owner','staff','assistant','admin')),  -- ว่าง = ยังไม่ได้เลือกบทบาท เข้าเว็บไม่ได้
  active     boolean not null default true,
  created_at timestamptz not null default now()
);

-- อีเมลของผู้ที่เรียก: จาก Login Supabase (ถ้ามี) ไม่งั้นจาก header x-wh-user ที่หน้าเว็บส่งมา
create or replace function public.wh_email() returns text
language sql stable as $$
  select lower(coalesce(
    nullif(auth.jwt() ->> 'email', ''),
    nullif(current_setting('request.headers', true), '')::json ->> 'x-wh-user',
    ''))
$$;

create or replace function public.wh_ok() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.wh_users where email = public.wh_email() and active and role is not null)
$$;

create or replace function public.wh_is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.wh_users where email = public.wh_email() and active and role = 'admin')
$$;

-- หน้าเว็บใช้ตรวจตอนเข้าระบบ: คืน อีเมล ชื่อ บทบาท หรือ null ถ้าไม่อยู่ในรายชื่อ
create or replace function public.wh_me() returns json
language sql stable security definer set search_path = public as $$
  select json_build_object('email', email, 'name', name, 'role', role)
  from public.wh_users where email = public.wh_email() and active
$$;
grant execute on function public.wh_email(), public.wh_ok(), public.wh_is_admin(), public.wh_me() to anon, authenticated;

alter table public.wh_users alter column role drop not null;

-- กันลบหรือลดสิทธิ์ผู้ดูแลคนสุดท้าย
create or replace function public.wh_keep_admin() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from public.wh_users where role = 'admin' and active) then
    raise exception 'ต้องมีผู้ดูแลระบบอย่างน้อย 1 คน';
  end if;
  return null;
end $$;
drop trigger if exists wh_users_keep_admin on public.wh_users;
create constraint trigger wh_users_keep_admin after update or delete on public.wh_users
  deferrable initially deferred for each row execute function public.wh_keep_admin();

-- รายชื่อ: ผู้ใช้ในรายชื่อดูได้ · ผู้ดูแลเพิ่ม/แก้/ลบได้
alter table public.wh_users enable row level security;
grant select, insert, update, delete on public.wh_users to anon, authenticated;
drop policy if exists wh_users_read on public.wh_users;
drop policy if exists wh_users_admin on public.wh_users;
create policy wh_users_read on public.wh_users for select to anon, authenticated using (public.wh_ok());
create policy wh_users_admin on public.wh_users for all to anon, authenticated
  using (public.wh_is_admin()) with check (public.wh_is_admin());

-- ข้อมูลคลัง: เฉพาะอีเมลที่อยู่ในรายชื่อและเปิดใช้งาน
do $$
declare t text;
begin
  foreach t in array array['wh_items','wh_jobs','wh_logs','wh_clears','wh_config'] loop
    execute format('grant select, insert, update, delete on public.%I to anon, authenticated', t);
    execute format('drop policy if exists wh_authenticated_all on public.%I', t);
    execute format('drop policy if exists wh_listed_users on public.%I', t);
    -- ถ้ารัน safety.sql แล้ว ให้ใช้สิทธิ์ตามหน้าที่ของไฟล์นั้นต่อไป
    if to_regprocedure('public.wh_commit(jsonb)') is null then
      execute format('create policy wh_listed_users on public.%I for all to anon, authenticated using (public.wh_ok()) with check (public.wh_ok())', t);
    end if;
  end loop;
end $$;
grant usage on schema public to anon;
notify pgrst, 'reload schema';

-- ===== ผู้ดูแลระบบคนแรก: แก้อีเมลในเครื่องหมาย ' ' เป็นอีเมล @scg.com ของคุณ แล้วกด Run =====
do $$
declare e text := lower(trim('ใส่อีเมลของคุณ@scg.com'));
begin
  if e like '%ใส่อีเมล%' then
    raise notice 'ยังไม่ได้ใส่อีเมลผู้ดูแลคนแรก: แก้บรรทัดนี้แล้วรันใหม่ (ส่วนอื่นติดตั้งแล้ว)';
    return;
  end if;
  insert into public.wh_users (email, name, role) values (e, split_part(e, '@', 1), 'admin')
  on conflict (email) do update set role = 'admin', active = true;
end $$;

select email as "อีเมล", name as "ชื่อ", role as "บทบาท", active as "ใช้งาน" from public.wh_users order by role, email;

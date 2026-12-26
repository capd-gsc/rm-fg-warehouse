-- =====================================================================
-- คลัง RM/FG — กันบันทึกทับกัน + สิทธิ์ตามหน้าที่ + ประวัติแก้ไม่ได้
-- วิธีใช้: SQL Editor → New query → วางทั้งไฟล์ → Run · รันซ้ำได้ ไม่ลบข้อมูลเดิม
-- ต้องรัน supabase-setup.sql และ email-login.sql มาก่อนแล้ว
-- เว็บรุ่นเดิมยังใช้งานต่อได้หลังรันไฟล์นี้ แต่เว็บรุ่นใหม่ต้องรันไฟล์นี้ก่อนจึงจะบันทึกได้
-- =====================================================================

-- หน้าที่ของผู้ที่เรียก (null = ไม่อยู่ในรายชื่อหรือถูกปิดใช้งาน)
create or replace function public.wh_role() returns text
language sql stable security definer set search_path = public as $$
  select role from public.wh_users where email = public.wh_email() and active
$$;
grant execute on function public.wh_role() to anon, authenticated;

-- ---------- สิทธิ์ตามหน้าที่ ----------
--              ดู   เพิ่ม                 แก้                        ลบ
-- ถุง          ทุกคน เจ้าของ ผู้ช่วย ผู้ดูแล  เจ้าของ ผู้ช่วย ผู้ดูแล          เจ้าของ ผู้ดูแล (ระบบลงประวัติให้เอง)
-- ใบเบิก       ทุกคน ทุกคน                ทุกคน (พนักงานแก้/ยกเลิกได้เฉพาะใบที่รอเบิก)  ผู้ดูแล
-- ใบงานเคลียร์  ทุกคน เจ้าของ ผู้ช่วย ผู้ดูแล  เจ้าของ ผู้ช่วย ผู้ดูแล          ผู้ดูแล
-- ประวัติ       ทุกคน ทุกคน                ไม่มีใครแก้ได้                ไม่มีใครลบได้
-- กติกา        ทุกคน ผู้ดูแล               ผู้ดูแล                     ผู้ดูแล
do $$
declare t text;
begin
  foreach t in array array['wh_items','wh_jobs','wh_logs','wh_clears','wh_config'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('grant select, insert, update, delete on public.%I to anon, authenticated', t);
    execute format('drop policy if exists wh_authenticated_all on public.%I', t);
    execute format('drop policy if exists wh_listed_users on public.%I', t);
    execute format('drop policy if exists wh_read on public.%I', t);
    execute format('drop policy if exists wh_add on public.%I', t);
    execute format('drop policy if exists wh_edit on public.%I', t);
    execute format('drop policy if exists wh_remove on public.%I', t);
    execute format('create policy wh_read on public.%I for select to anon, authenticated using ((select public.wh_ok()))', t);
  end loop;
end $$;

create policy wh_add on public.wh_items for insert to anon, authenticated
  with check ((select public.wh_role()) in ('owner','assistant','admin'));
create policy wh_edit on public.wh_items for update to anon, authenticated
  using ((select public.wh_role()) in ('owner','assistant','admin'))
  with check ((select public.wh_role()) in ('owner','assistant','admin'));
create policy wh_remove on public.wh_items for delete to anon, authenticated
  using ((select public.wh_role()) in ('owner','admin'));

create policy wh_add on public.wh_jobs for insert to anon, authenticated
  with check ((select public.wh_ok()));
create policy wh_edit on public.wh_jobs for update to anon, authenticated
  using ((select public.wh_role()) in ('owner','assistant','admin')
         or ((select public.wh_role()) = 'staff' and data->>'state' = 'รอเบิก'))
  with check ((select public.wh_role()) in ('owner','assistant','admin')
         or ((select public.wh_role()) = 'staff' and data->>'state' in ('รอเบิก','ยกเลิก')));
create policy wh_remove on public.wh_jobs for delete to anon, authenticated
  using ((select public.wh_role()) = 'admin');

create policy wh_add on public.wh_clears for insert to anon, authenticated
  with check ((select public.wh_role()) in ('owner','assistant','admin'));
create policy wh_edit on public.wh_clears for update to anon, authenticated
  using ((select public.wh_role()) in ('owner','assistant','admin'))
  with check ((select public.wh_role()) in ('owner','assistant','admin'));
create policy wh_remove on public.wh_clears for delete to anon, authenticated
  using ((select public.wh_role()) = 'admin');

-- ประวัติ: เพิ่มได้อย่างเดียว ไม่มี policy แก้หรือลบ
create policy wh_add on public.wh_logs for insert to anon, authenticated
  with check ((select public.wh_ok()));

create policy wh_add on public.wh_config for insert to anon, authenticated
  with check ((select public.wh_role()) = 'admin');
create policy wh_edit on public.wh_config for update to anon, authenticated
  using ((select public.wh_role()) = 'admin') with check ((select public.wh_role()) = 'admin');
create policy wh_remove on public.wh_config for delete to anon, authenticated
  using ((select public.wh_role()) = 'admin');

-- ---------- ประวัติ: ฐานข้อมูลใส่อีเมลจริงของผู้ทำให้เอง หน้าเว็บปลอมไม่ได้ ----------
create or replace function public.wh_log_stamp() returns trigger
language plpgsql as $$
begin
  if public.wh_email() <> '' then
    new.data := new.data || jsonb_build_object('acct', public.wh_email());
  end if;
  return new;
end $$;
drop trigger if exists wh_logs_stamp on public.wh_logs;
create trigger wh_logs_stamp before insert on public.wh_logs
  for each row execute function public.wh_log_stamp();

-- ---------- ลบถุงทุกครั้งต้องมีประวัติ (ลบเกิน 5 ถุงในครั้งเดียว ลงเป็นบรรทัดสรุป) ----------
create or replace function public.wh_log_delete(d jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  insert into public.wh_logs (id, data) values ('del-' || gen_random_uuid(),
    jsonb_build_object('t', floor(extract(epoch from clock_timestamp()) * 1000), 'act', 'ลบ',
      'by', coalesce((select nullif(name,'') from public.wh_users where email = public.wh_email()), nullif(public.wh_email(),''), 'SQL Editor'),
      'acct', public.wh_email(), 'kgMove', 0, 'kgAfter', 0) || d);
end $$;
revoke all on function public.wh_log_delete(jsonb) from public, anon, authenticated;

create or replace function public.wh_items_deleted() returns trigger
language plpgsql security definer set search_path = public as $$
declare n int; r record;
begin
  if coalesce(current_setting('wh.bulk', true), '') = '1' then return null; end if;
  select count(*) into n from gone;
  if n > 5 then
    perform public.wh_log_delete(jsonb_build_object('name', n || ' ถุง', 'lot', '', 'loc', '', 'kgBefore', 0, 'note', 'ลบหลายถุงพร้อมกัน'));
  else
    for r in select data from gone loop
      perform public.wh_log_delete(jsonb_build_object('name', coalesce(r.data->>'name',''), 'lot', coalesce(r.data->>'lot',''),
        'loc', coalesce(nullif(r.data->>'loc',''), r.data->>'lastLoc', ''), 'kgBefore', coalesce(r.data->'kg', to_jsonb(0)),
        'note', 'ลบถุงออกจากระบบ (สถานะเดิม ' || coalesce(r.data->>'status','-') || ')'));
    end loop;
  end if;
  return null;
end $$;
drop trigger if exists wh_items_deleted on public.wh_items;
create trigger wh_items_deleted after delete on public.wh_items
  referencing old table as gone for each statement execute function public.wh_items_deleted();

-- ---------- ถุงเดียวเบิกซ้อนไม่ได้ (กันมือถือที่ยังเปิดเว็บรุ่นเก่าค้างไว้ด้วย) ----------
create or replace function public.wh_no_double_issue() returns trigger
language plpgsql as $$
begin
  if old.data->>'status' = 'เบิกออก' and new.data->>'status' = 'เบิกออก'
     and old.data->>'outT' is distinct from new.data->>'outT' then
    raise exception 'ถุงนี้ถูกเบิกไปแล้วโดย %', coalesce(old.data->>'outBy','คนอื่น') using errcode = 'WH409';
  end if;
  return new;
end $$;
drop trigger if exists wh_items_no_double on public.wh_items;
create trigger wh_items_no_double before update on public.wh_items
  for each row execute function public.wh_no_double_issue();

-- ---------- บันทึกทั้งชุดในครั้งเดียว: สำเร็จทั้งหมด หรือไม่บันทึกอะไรเลย ----------
-- ops = [{"col":"items","id":"..","data":{..},"base":"<updated_at ที่หน้าเว็บเห็นล่าสุด>"} , {"col":"items","id":"..","base":"..","del":true}]
-- ถ้าแถวถูกแก้จากอีกเครื่องหลังจากที่หน้าเว็บเห็น จะไม่บันทึก และตอบรหัส WH409
create or replace function public.wh_commit(ops jsonb) returns jsonb
language plpgsql security invoker set search_path = public as $$
declare o jsonb; t text; b timestamptz; u timestamptz; out jsonb := '[]'; ndel int; cur timestamptz;
begin
  if jsonb_typeof(ops) <> 'array' or jsonb_array_length(ops) > 2000 then raise exception 'ข้อมูลไม่ถูกต้อง'; end if;
  select count(*) into ndel from jsonb_array_elements(ops) e where (e->>'del')::boolean;
  if ndel > 5 then perform set_config('wh.bulk', '1', true); end if;
  for o in select * from jsonb_array_elements(ops) loop
    if o->>'col' not in ('items','jobs','logs','clears','config') then raise exception 'ไม่รู้จักตาราง'; end if;
    t := 'wh_' || (o->>'col'); b := (o->>'base')::timestamptz; u := null;
    if (o->>'del')::boolean then
      execute format('delete from public.%I where id = $1 and ($2 is null or updated_at = $2) returning updated_at', t) into u using o->>'id', b;
    elsif b is null then
      execute format('insert into public.%I (id, data) values ($1, $2) on conflict (id) do nothing returning updated_at', t) into u using o->>'id', o->'data';
    else
      execute format('update public.%I set data = $2 where id = $1 and updated_at = $3 returning updated_at', t) into u using o->>'id', o->'data', b;
    end if;
    if u is null then
      execute format('select updated_at from public.%I where id = $1', t) into cur using o->>'id';
      if cur is not null and b is not null and cur = b then
        raise exception 'หน้าที่ของคุณทำรายการนี้ไม่ได้' using errcode = '42501';
      end if;
      raise exception 'ข้อมูลถูกแก้จากอีกเครื่อง' using errcode = 'WH409';
    end if;
    out := out || jsonb_build_object('col', o->>'col', 'id', o->>'id', 'updated_at', u);
  end loop;
  if ndel > 5 then
    perform public.wh_bulk_deleted(ndel);
  end if;
  return out;
end $$;

-- บรรทัดสรุปของการลบหลายถุง (เรียกได้เฉพาะระหว่าง wh_commit ที่ตั้งค่า wh.bulk ไว้)
create or replace function public.wh_bulk_deleted(n int) returns void
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(current_setting('wh.bulk', true), '') <> '1' then return; end if;
  perform public.wh_log_delete(jsonb_build_object('name', n || ' ถุง', 'lot', '', 'loc', '', 'kgBefore', 0, 'note', 'ลบหลายถุงพร้อมกัน'));
end $$;
revoke all on function public.wh_commit(jsonb), public.wh_bulk_deleted(int) from public;
grant execute on function public.wh_commit(jsonb), public.wh_bulk_deleted(int) to anon, authenticated;

-- เวลาแก้ล่าสุดต้องไม่ซ้ำกันแม้แก้ติดกัน (ใช้เทียบว่าหน้าเว็บเห็นข้อมูลล่าสุดหรือยัง)
create or replace function public.wh_touch() returns trigger
language plpgsql as $$ begin new.updated_at = greatest(clock_timestamp(), old.updated_at + interval '1 microsecond'); return new; end $$;

-- ---------- มุมมองสำหรับ Excel / Power BI: เพิ่มวันหมดอายุ ----------
create or replace view public.wh_items_view with (security_invoker = true) as
select id,
  data->>'cat' as cat, data->>'name' as name, data->>'lot' as lot, data->>'ishida' as ishida,
  data->>'color' as color, data->>'doc' as doc_no, data->>'loc' as location,
  nullif(data->>'kg','')::numeric as kg, data->>'type' as type, data->>'owner' as owner,
  data->>'list' as fg_list, data->>'date' as date_in, data->>'status' as status,
  data->>'remark' as remark, created_at, updated_at, nullif(data->>'exp','') as expiry
from public.wh_items;
revoke all on public.wh_items_view from anon;
grant select on public.wh_items_view to authenticated;

notify pgrst, 'reload schema';

-- ผลลัพธ์ที่ถูกต้อง: ทุกช่องเป็น ✓
select
  case when to_regprocedure('public.wh_commit(jsonb)') is not null then '✓' else '✗' end as "กันบันทึกทับกัน",
  case when (select count(*) from pg_policies where schemaname='public' and tablename='wh_logs' and cmd in ('UPDATE','DELETE','ALL')) = 0 then '✓' else '✗' end as "ประวัติแก้ลบไม่ได้",
  case when (select count(*) from pg_policies where schemaname='public' and tablename='wh_items') = 4 then '✓' else '✗' end as "สิทธิ์ตามหน้าที่";

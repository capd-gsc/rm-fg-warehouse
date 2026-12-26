-- ระบบคลัง RM/FG เบิก-คืน : ตั้งค่าตารางใน Supabase
-- วิธีใช้: Supabase Dashboard → SQL Editor → New query → วางทั้งไฟล์ → Run (รันซ้ำได้ ไม่ลบข้อมูลเดิม)
-- ทุกตารางขึ้นต้นด้วย wh_ เพื่อไม่ชนกับตารางอื่นในโปรเจกต์ (เช่น ระบบซ่อมบำรุง)

grant usage on schema public to authenticated;

do $$
declare t text;
begin
  foreach t in array array['wh_items','wh_jobs','wh_logs','wh_clears','wh_config'] loop
    execute format('create table if not exists public.%I (
      id text primary key,
      data jsonb not null default ''{}''::jsonb,
      created_at timestamptz not null default now(),
      updated_at timestamptz not null default now())', t);
    execute format('create index if not exists %I on public.%I (created_at desc)', t||'_created_idx', t);
    -- ให้สิทธิ์เฉพาะผู้ที่ล็อกอิน (จำเป็นเมื่อไม่ได้ติ๊ก "Grant API access to new tables automatically") ไม่ให้ anon
    -- (ถ้ารัน safety.sql แล้ว จะไม่แตะสิทธิ์ที่ตั้งไว้)
    if to_regprocedure('public.wh_commit(jsonb)') is null then execute format('revoke all on public.%I from anon', t); end if;
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    -- เปิด Row Level Security: เฉพาะผู้ที่ล็อกอินแล้วเท่านั้นที่อ่าน/เขียนได้
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists wh_authenticated_all on public.%I', t);
    if to_regprocedure('public.wh_commit(jsonb)') is null then
      execute format('create policy wh_authenticated_all on public.%I for all to authenticated using (true) with check (true)', t);
    end if;
    -- เปิด Realtime ให้ทุกเครื่องเห็นการเปลี่ยนแปลงทันที
    begin
      execute format('alter publication supabase_realtime add table public.%I', t);
    exception when duplicate_object then null;
    end;
  end loop;
end $$;

create or replace function public.wh_touch() returns trigger
language plpgsql as $$ begin new.updated_at = greatest(clock_timestamp(), old.updated_at + interval '1 microsecond'); return new; end $$;

do $$
declare t text;
begin
  foreach t in array array['wh_items','wh_jobs','wh_logs','wh_clears','wh_config'] loop
    execute format('drop trigger if exists %I on public.%I', t||'_touch', t);
    execute format('create trigger %I before update on public.%I for each row execute function public.wh_touch()', t||'_touch', t);
  end loop;
end $$;

-- ค้นหาเร็วขึ้นเมื่อข้อมูลเยอะ
create index if not exists wh_items_status_idx on public.wh_items ((data->>'status'));
create index if not exists wh_items_lot_idx on public.wh_items ((data->>'lot'));

-- (ไม่บังคับ) ดูข้อมูลแบบตารางใน Supabase / ต่อ Power BI ได้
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

-- ใช้กันโปรเจกต์ฟรีถูกพักเมื่อไม่มีคนใช้ 7 วัน: GitHub Actions เรียกฟังก์ชันนี้ทุก 3 วัน
-- คืนค่าแค่เวลาปัจจุบัน ไม่อ่านหรือแก้ข้อมูลคลัง
create or replace function public.wh_ping() returns timestamptz
language sql stable as $$ select now() $$;
grant execute on function public.wh_ping() to anon, authenticated;
notify pgrst, 'reload schema';

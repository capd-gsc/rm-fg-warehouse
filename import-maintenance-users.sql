-- คัดลอกรายชื่ออีเมลจากเว็บซ่อมบำรุง (capd-maintenance) มาใส่ระบบคลัง RM/FG
-- ทั้งสองระบบอยู่คนละ Supabase project จึงต้องทำ 2 ขั้น

-- ===== ขั้นที่ 1: รันใน Supabase ของ "เว็บซ่อมบำรุง" =====
-- SQL Editor → New query → วางคำสั่งนี้ → Run → คัดลอกข้อความในช่องผลลัพธ์ (คอลัมน์ sql) ทั้งหมด
-- ทุกคนเข้ามาแบบ "ยังไม่ได้เลือกบทบาท" แล้วผู้ดูแลเลือกบทบาทเองในแท็บ ผู้ใช้งาน ของเว็บคลัง
-- ต้องรัน pending-role.sql ในระบบคลังก่อน 1 ครั้ง

-- (เขียนแยกคำ 'ins' || 'ert in' ... เพราะ SQL Editor ของ Supabase อ่านคำว่า insert into ในข้อความแล้วฟ้องว่าไม่มีตาราง)
select 'ins' || 'ert in' || 'to public.' || 'wh' || '_users (email, name, role) values '
       || string_agg(format('(%L, %L, null)', lower(email), coalesce(nullif(btrim(full_name), ''), btrim(short_name), '')), ', ' order by email)
       || ' on conflict (email) do nothing;' as sql
from public.app_users
where active and lower(email) like '%@scg.com';


-- ===== ขั้นที่ 2: รันใน Supabase ของ "ระบบคลัง RM/FG" (rm-fg-warehouse) =====
-- SQL Editor → New query → วางข้อความที่คัดลอกมาจากขั้นที่ 1 → Run
-- อีเมลที่มีในระบบคลังอยู่แล้วจะไม่ถูกแก้ (บทบาทเดิม เช่น ผู้ดูแลระบบ ยังอยู่)

-- ตรวจผลในระบบคลัง:
-- select role, count(*) from public.wh_users group by role;

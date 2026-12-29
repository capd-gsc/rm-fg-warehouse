-- ลบข้อมูลระบบคลัง RM/FG เพื่อนำเข้าใหม่
-- วิธีใช้: Supabase → SQL Editor → New query → คัดลอก "เฉพาะแบบที่ต้องการ" มาวาง → Run
-- ข้อมูลที่ลบแล้วกู้คืนไม่ได้ ควรกด "ดาวน์โหลด CSV" ในแท็บคลังเก็บไว้ก่อน

-- ===== ดูก่อนว่ามีอะไรบ้าง (ไม่ลบอะไร) =====
select
  (select count(*) from wh_items where data ? 'src')        as ถุงที่มาจากการนำเข้า,
  (select count(*) from wh_items where not (data ? 'src'))  as ถุงที่รับเข้าในเว็บ,
  (select count(*) from wh_jobs)   as ใบเบิก,
  (select count(*) from wh_clears) as ใบงานเคลียร์,
  (select count(*) from wh_logs)   as ประวัติ;


-- ===== แบบ 1: ลบเฉพาะถุงที่มาจากการนำเข้า CSV =====
-- ถุงที่รับเข้าผ่านเว็บ ใบเบิก ใบงานเคลียร์ และประวัติ ยังอยู่
-- delete from wh_items where data ? 'src';


-- ===== แบบ 2: ล้างข้อมูลทั้งหมด เริ่มใหม่ตั้งแต่ศูนย์ =====
-- ลบถุงทั้งหมด ใบเบิก ใบงานเคลียร์ และประวัติ (กติกาที่ตั้งไว้ในแท็บเคลียร์คลังและรูปแบบ QR ยังอยู่)
-- truncate wh_items, wh_jobs, wh_clears, wh_logs;


-- ===== แบบ 3: ล้างเฉพาะงานที่ทดลอง (ใบเบิก คิวรอเบิก SAP ใบงานเคลียร์) =====
-- ถุงในคลังและประวัติยังอยู่ · ถุงที่ทดลองเบิกออก / ทิ้งไปแล้ว จะไม่กลับมาเอง (ดูข้อ "ถุงที่ทดลองเบิกออก" ด้านล่าง)
-- delete from wh_jobs;
-- delete from wh_clears;

-- ===== แบบ 3.1: ล้างเฉพาะคิวรอเบิก SAP =====
-- delete from wh_jobs where data->>'sap' = '1';

-- ===== ถุงที่ทดลองเบิกออก (ยังไม่ได้เก็บคืน) =====
-- ดูรายการก่อน (ไม่ลบอะไร):
-- select data->>'name' as ชื่อ, data->>'lot' as lot, data->>'lastLoc' as rack_เดิม, data->>'outKg' as kg, data->>'outBy' as เบิกโดย from wh_items where data->>'status' = 'เบิกออก';
-- ทางที่แนะนำ: ให้ผู้ช่วยกด "เก็บคืน" ในเว็บ (หน้า งาน → รอเก็บคืน) ประวัติจะถูกต้อง


-- ===== แบบ 4: ลบประวัติช่วงทดลอง (ตามวันที่ เวลาไทย) =====
-- 4.1 ดูจำนวนประวัติแต่ละวันก่อน (ไม่ลบอะไร)
-- select (to_timestamp((data->>'t')::bigint / 1000) at time zone 'Asia/Bangkok')::date as วัน, count(*) as จำนวน
--   from wh_logs group by 1 order by 1;
-- 4.2 ลบ: แก้วันที่เริ่ม / วันที่สิ้นสุด (รวมทั้งวัน) แล้วลบ -- หน้า delete
-- delete from wh_logs
--  where (to_timestamp((data->>'t')::bigint / 1000) at time zone 'Asia/Bangkok')::date between date '2026-12-01' and date '2026-12-29';


-- วิธีใช้: ลบเครื่องหมาย -- หน้าบรรทัด delete หรือ truncate ของแบบที่ต้องการ แล้วกด Run
-- จากนั้นกด Ctrl+F5 ที่หน้าเว็บ แล้วนำเข้า CSV ใหม่

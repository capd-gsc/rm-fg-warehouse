-- สิทธิ์ใบเบิก / คิวรอเบิก SAP / ใบงานเคลียร์ (รันใน Supabase SQL Editor รันซ้ำได้ ไม่ลบข้อมูล)
--   เจ้าของ RM/FG (owner) และผู้ดูแลระบบ : ทำได้ทุกอย่าง
--   พนักงาน (staff)  : ออกใบเบิก / แก้-ยกเลิกใบเบิกที่ยังรอเบิก / ส่งเข้าคิวและเบิก SAP
--   ผู้ช่วย (assistant) : เบิกของตามใบเบิกเท่านั้น ห้ามออกหรือแก้ใบเบิก ห้ามแตะคิว SAP
--                     กด รับทราบ / หาไม่พบ ที่ใบเบิกได้ · พนักงานเปลี่ยน Lot หรือส่งกลับให้หาใหม่จากใบที่หาไม่พบได้
--                     (ยังสร้างใบเบิกส่วนที่เหลือได้ เมื่อหยิบได้ไม่ครบตามใบเบิก)
--   ใบงานเคลียร์ : ออกใบงานได้ เจ้าของ + พนักงาน · ผู้ช่วยทำตามใบงาน (สแกนถุงที่ทิ้ง) ได้ แต่ออกใบงานเองไม่ได้
-- ถ้ารัน safety.sql ซ้ำภายหลัง ต้องรันไฟล์นี้ตามอีกครั้ง

drop policy if exists wh_add on public.wh_jobs;
create policy wh_add on public.wh_jobs for insert to anon, authenticated
  with check ((select public.wh_ok()) and (
    (select public.wh_role()) in ('owner','staff','admin')
    or ((select public.wh_role()) = 'assistant' and coalesce(data->>'sap','') <> '1' and data->>'state' = 'รอเบิก')));

drop policy if exists wh_edit on public.wh_jobs;
create policy wh_edit on public.wh_jobs for update to anon, authenticated
  using ((select public.wh_role()) in ('owner','admin')
         or ((select public.wh_role()) = 'staff' and data->>'state' in ('รอเบิก','รอเบิก SAP','ส่ง SAP แล้ว','หาไม่พบ'))
         or ((select public.wh_role()) = 'assistant' and coalesce(data->>'sap','') <> '1' and data->>'state' = 'รอเบิก'))
  with check ((select public.wh_role()) in ('owner','admin')
         or ((select public.wh_role()) = 'staff' and (
              data->>'state' in ('รอเบิก','ยกเลิก','หาไม่พบ')
              or (data->>'sap' = '1' and data->>'state' in ('รอเบิก SAP','ส่ง SAP แล้ว','เบิก SAP แล้ว','ยกเลิก'))))
         or ((select public.wh_role()) = 'assistant' and coalesce(data->>'sap','') <> '1' and data->>'state' in ('รอเบิก','เบิกแล้ว','หาไม่พบ')));

drop policy if exists wh_add on public.wh_clears;
create policy wh_add on public.wh_clears for insert to anon, authenticated
  with check ((select public.wh_role()) in ('owner','staff','admin'));
drop policy if exists wh_edit on public.wh_clears;
create policy wh_edit on public.wh_clears for update to anon, authenticated
  using ((select public.wh_role()) in ('owner','staff','assistant','admin'))
  with check ((select public.wh_role()) in ('owner','staff','assistant','admin'));

select 'สิทธิ์ใบเบิก (รับทราบ / หาไม่พบ) / คิวรอเบิก SAP / ใบงานเคลียร์ ✓' as "ผล";

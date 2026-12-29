-- คิวรอเบิก SAP: ให้ผู้ใช้สิทธิ์ "ผู้ขอเบิก" (staff) เปลี่ยนสถานะรายการในคิวได้
-- (เจ้าของ / ผู้ช่วย / ผู้ดูแลระบบ ทำได้อยู่แล้ว ไม่ต้องรันไฟล์นี้ถ้า staff ไม่ได้เป็นคนเบิก SAP)
-- รันซ้ำได้ ไม่ลบข้อมูล
drop policy if exists wh_edit on public.wh_jobs;
create policy wh_edit on public.wh_jobs for update to anon, authenticated
  using ((select public.wh_role()) in ('owner','assistant','admin')
         or ((select public.wh_role()) = 'staff' and data->>'state' in ('รอเบิก','รอเบิก SAP','ส่ง SAP แล้ว')))
  with check ((select public.wh_role()) in ('owner','assistant','admin')
         or ((select public.wh_role()) = 'staff' and (
              data->>'state' in ('รอเบิก','ยกเลิก')
              or (data->>'sap' = '1' and data->>'state' in ('รอเบิก SAP','ส่ง SAP แล้ว','เบิก SAP แล้ว','ยกเลิก')))));
select 'คิวรอเบิก SAP ✓' as "ผล";

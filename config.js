/* ตั้งค่าการเชื่อมต่อ Supabase ของระบบคลัง RM/FG
   คัดลอกจาก Supabase → Project Settings → API
   - supabaseUrl : Project URL เช่น https://abcdxyz.supabase.co
   - supabaseKey : anon / publishable key เท่านั้น
   ห้ามใส่ service_role key เด็ดขาด (ไฟล์นี้ทุกคนเปิดดูได้)
   ถ้าเว้นว่าง หน้าเว็บจะถามเองตอนเปิดครั้งแรกในแต่ละเครื่อง */
window.WH_CONFIG = {
  supabaseUrl: 'sb_publishable_ADmo9PgoRl7a-G81IKg4uQ_F7-V_VeG',
  supabaseKey: 'https://bogzannfzfhlcseeyeby.supabase.co/rest/v1/'
};

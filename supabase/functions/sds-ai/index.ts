// Supabase Edge Function: sds-ai
// อ่านไฟล์ SDS ใน bucket wh-sds แล้วให้ Claude
//   action "summary": สรุปเป็นภาษาไทย + ประเภทอันตราย (เฉพาะเจ้าของ RM/FG และผู้ดูแลระบบ) แล้วบันทึกลง wh_sds.ai
//   action "ask":     ตอบคำถามจากเนื้อหา SDS (ทุกคนในรายชื่อ)
// คีย์ Claude API เก็บใน Supabase Secrets ชื่อ ANTHROPIC_API_KEY เท่านั้น ห้ามใส่ในหน้าเว็บ
// วิธีติดตั้ง: ดู คู่มือการใช้งาน.md หัวข้อ "AI สรุปและตอบคำถาม SDS"
import Anthropic from "npm:@anthropic-ai/sdk@^1.25.0";
import { betaZodOutputFormat } from "npm:@anthropic-ai/sdk@^1.25.0/helpers/beta/zod";
import * as z from "npm:zod@^4.0.0";
import { createClient } from "npm:@supabase/supabase-js@2";
import { encodeBase64 } from "jsr:@std/encoding@1/base64";

const MODEL = "claude-opus-5-6";
const DAILY_LIMIT = Number(Deno.env.get("AI_DAILY_LIMIT") ?? "200"); // ต่ออีเมลต่อ 24 ชม.

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-wh-user",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });

const HZ = ["flam", "oxid", "gas", "expl", "corr", "tox", "irr", "health", "env"] as const;
const Summary = z.object({
  is_sds: z.boolean().describe("true ถ้าเอกสารนี้เป็น SDS/MSDS จริง"),
  product: z.string().describe("ชื่อผลิตภัณฑ์ตามเอกสาร"),
  supplier: z.string().describe("ผู้ผลิตหรือผู้จำหน่าย"),
  revision_date: z.string().describe("วันที่ออก/แก้ไขล่าสุดของ SDS รูปแบบ YYYY-MM-DD หรือ '' ถ้าไม่พบ"),
  signal_word: z.string().describe("คำสัญญาณ: 'อันตราย' (Danger), 'คำเตือน' (Warning) หรือ '' ถ้าไม่มี"),
  hazard_codes: z.array(z.string()).describe("รหัส H ทั้งหมดในหัวข้อ 2 เช่น H225"),
  hazards: z.array(z.enum(HZ)).describe(
    "ประเภทอันตราย GHS: flam=ไวไฟ oxid=ออกซิไดซ์ gas=ก๊าซอัดความดัน expl=ระเบิดได้ corr=กัดกร่อน tox=เป็นพิษเฉียบพลัน irr=ระคายเคือง/อันตราย health=อันตรายต่อสุขภาพระยะยาว env=อันตรายต่อสิ่งแวดล้อม",
  ),
  hazard_summary: z.string().describe("สรุปอันตรายหลัก 1-3 ประโยค"),
  ppe: z.string().describe("อุปกรณ์ป้องกันส่วนบุคคลที่ต้องใช้"),
  first_aid: z.string().describe("การปฐมพยาบาล แยกตามทางที่สัมผัส"),
  fire: z.string().describe("การดับเพลิง สารดับเพลิงที่ใช้ได้/ห้ามใช้"),
  spill: z.string().describe("การจัดการเมื่อหกรั่วไหล"),
  storage: z.string().describe("การจัดเก็บและการขนย้าย"),
  incompatible: z.string().describe("สารหรือสภาวะที่ห้ามเก็บรวมหรือหลีกเลี่ยง"),
  disposal: z.string().describe("การกำจัด"),
});

const SYS =
  "คุณช่วยพนักงานคลังวัตถุดิบของโรงงานผลิตเม็ดพลาสติกอ่านเอกสาร SDS (Safety Data Sheet) " +
  "ตอบเป็นภาษาไทยที่อ่านง่าย สั้น ตรงประเด็น สำหรับคนหน้างาน ใช้เฉพาะข้อมูลที่อยู่ในเอกสารที่แนบมา " +
  "ถ้าเอกสารไม่มีข้อมูลที่ถาม ให้บอกตรง ๆ ว่าไม่พบใน SDS ห้ามเดา ระบุหัวข้อของ SDS ที่ใช้ตอบ (เช่น หัวข้อ 4) " +
  "เรื่องฉุกเฉินให้เตือนให้ทำตามขั้นตอนฉุกเฉินของโรงงานและแจ้งหัวหน้า/เจ้าหน้าที่ความปลอดภัยด้วย";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  const key = Deno.env.get("ANTHROPIC_API_KEY");
  if (!key) return json({ error: "ยังไม่ได้ตั้งค่า ANTHROPIC_API_KEY ใน Supabase Secrets" }, 500);

  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false },
  });

  // ผู้เรียกต้องอยู่ในรายชื่อ wh_users ที่เปิดใช้และเลือกบทบาทแล้ว (อีเมลจาก header เดียวกับที่ฐานข้อมูลใช้)
  const email = (req.headers.get("x-wh-user") ?? "").trim().toLowerCase();
  const { data: user } = await db.from("wh_users").select("email,role,active").eq("email", email).maybeSingle();
  if (!user?.active || !user.role) return json({ error: "ไม่มีสิทธิ์ใช้งาน" }, 403);

  let body: { action?: string; key?: string; q?: string; hist?: { q: string; a: string }[] };
  try {
    body = await req.json();
  } catch {
    return json({ error: "ข้อมูลไม่ถูกต้อง" }, 400);
  }
  const action = body.action;
  if (action !== "summary" && action !== "ask") return json({ error: "action ไม่ถูกต้อง" }, 400);
  if (action === "summary" && !["owner", "admin"].includes(user.role)) {
    return json({ error: "สรุป SDS ได้เฉพาะเจ้าของ RM/FG และผู้ดูแลระบบ" }, 403);
  }
  const q = String(body.q ?? "").trim().slice(0, 1000);
  if (action === "ask" && !q) return json({ error: "ใส่คำถาม" }, 400);

  // จำกัดจำนวนครั้งต่อวัน กันค่าใช้จ่ายบานปลาย
  const since = new Date(Date.now() - 864e5).toISOString();
  const { count } = await db.from("wh_ai_log").select("id", { count: "exact", head: true }).eq("email", email).gte("at", since);
  if ((count ?? 0) >= DAILY_LIMIT) return json({ error: `ใช้ AI ครบ ${DAILY_LIMIT} ครั้งใน 24 ชม. แล้ว ลองใหม่พรุ่งนี้` }, 429);

  const { data: sds } = await db.from("wh_sds").select("key,name,path").eq("key", String(body.key ?? "")).maybeSingle();
  if (!sds?.path) return json({ error: "RM นี้ยังไม่มีไฟล์ SDS" }, 404);
  const { data: file, error: dlErr } = await db.storage.from("wh-sds").download(sds.path);
  if (dlErr || !file) return json({ error: "อ่านไฟล์ SDS ไม่ได้" }, 500);
  const b64 = encodeBase64(new Uint8Array(await file.arrayBuffer()));
  const ext = sds.path.split(".").pop()?.toLowerCase();
  const doc: Anthropic.Beta.BetaContentBlockParam =
    ext === "pdf"
      ? { type: "document", source: { type: "base64", media_type: "application/pdf", data: b64 }, cache_control: { type: "ephemeral" } }
      : {
        type: "image",
        source: { type: "base64", media_type: ext === "png" ? "image/png" : ext === "webp" ? "image/webp" : "image/jpeg", data: b64 },
        cache_control: { type: "ephemeral" },
      };

  const client = new Anthropic({ apiKey: key });
  await db.from("wh_ai_log").insert({ email, kind: action, sds_key: sds.key });

  try {
    if (action === "summary") {
      const r = await client.beta.messages.parse({
        model: MODEL,
        max_tokens: 16000,
        betas: ["server-side-fallback-2026-07-01"],
        fallbacks: "default",
        output_config: { effort: "medium", format: betaZodOutputFormat(Summary) },
        system: SYS,
        messages: [{
          role: "user",
          content: [doc, { type: "text", text: `สรุป SDS ของ ${sds.name} ตามโครงสร้างที่กำหนด แต่ละหัวข้อ 1-4 บรรทัด เน้นสิ่งที่คนหน้างานต้องทำ` }],
        }],
      });
      if (r.stop_reason !== "end_turn" || !r.parsed_output) {
        return json({ error: r.stop_reason === "refusal" ? "AI ไม่สามารถสรุปเอกสารนี้ได้" : "AI สรุปไม่สำเร็จ ลองใหม่อีกครั้ง" }, 502);
      }
      const ai = { ...r.parsed_output, model: r.model, at: new Date().toISOString() };
      await db.from("wh_sds").update({ ai }).eq("key", sds.key);
      return json({ ai });
    }
    const hist = (Array.isArray(body.hist) ? body.hist : []).slice(-4);
    const messages: Anthropic.Beta.BetaMessageParam[] = [];
    hist.forEach((h, i) => {
      messages.push({ role: "user", content: i === 0 ? [doc, { type: "text", text: String(h.q).slice(0, 1000) }] : String(h.q).slice(0, 1000) });
      messages.push({ role: "assistant", content: String(h.a).slice(0, 4000) });
    });
    messages.push({ role: "user", content: hist.length ? q : [doc, { type: "text", text: q }] });
    const r = await client.beta.messages.create({
      model: MODEL,
      max_tokens: 16000,
      betas: ["server-side-fallback-2026-07-01"],
      fallbacks: "default",
      output_config: { effort: "medium" },
      system: SYS + ` เอกสารนี้คือ SDS ของ RM ชื่อ ${sds.name}`,
      messages,
    });
    if (r.stop_reason === "refusal") return json({ error: "AI ไม่สามารถตอบคำถามนี้ได้" }, 502);
    const a = r.content.flatMap((b) => (b.type === "text" ? [b.text] : [])).join("\n").trim();
    return json({ a: a || "ไม่มีคำตอบ" });
  } catch (e) {
    console.error(e);
    if (e instanceof Anthropic.RateLimitError) return json({ error: "AI ถูกใช้งานถี่เกินไป รอสักครู่แล้วลองใหม่" }, 429);
    if (e instanceof Anthropic.AuthenticationError) return json({ error: "คีย์ Claude API ไม่ถูกต้อง ตรวจ ANTHROPIC_API_KEY" }, 500);
    if (e instanceof Anthropic.BadRequestError) return json({ error: "AI อ่านไฟล์นี้ไม่ได้ (ไฟล์ใหญ่หรือเสีย)" }, 400);
    if (e instanceof Anthropic.APIError) return json({ error: `AI ผิดพลาด (${e.status})` }, 502);
    return json({ error: "AI ผิดพลาด ลองใหม่อีกครั้ง" }, 500);
  }
});

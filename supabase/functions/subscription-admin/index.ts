// Auth checks are performed against Supabase Auth before using the server key.
const env = (name: string) => Deno.env.get(name) ?? "";
const url = env("SUPABASE_URL");
const cors = {
  "Access-Control-Allow-Origin": env("ADMIN_ORIGIN"),
  "Access-Control-Allow-Headers": "authorization, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Cache-Control": "no-store",
};
function reply(status: number, data: unknown) {
  return Response.json(data, { status, headers: cors });
}
async function db(path: string, body?: unknown) {
  const key = env("SUPABASE_SERVICE_ROLE_KEY");
  const response = await fetch(url + "/rest/v1/" + path, {
    method: body === undefined ? "GET" : "POST",
    headers: { apikey: key, Authorization: "Bearer " + key, "Content-Type": "application/json" },
    body: JSON.stringify(body),
  });
  if (!response.ok) throw new Error("database");
  const text = await response.text();
  return text ? JSON.parse(text) : null;
}
Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: cors });
  if (req.method !== "POST") return reply(405, {});
  const token = req.headers.get("Authorization");
  if (!token?.startsWith("Bearer ")) return reply(401, {});
  try {
    const user = await fetch(url + "/auth/v1/user", {
      headers: { apikey: env("SUPABASE_ANON_KEY"), Authorization: token },
    });
    if (!user.ok) return reply(401, {});
    const { id } = await user.json();
    if (!id || id !== env("ADMIN_USER_ID")) return reply(403, {});
    const input = await req.json();
    const email = String(input.email ?? "").trim().toLowerCase();
    if (input.action === "list") {
      const filter = email ? "&email=eq." + encodeURIComponent(email) : "";
      const [subscriptions, payments, codes] = await Promise.all([
        db("subscriptions?select=email,name,plan,expires_at&order=updated_at.desc&limit=100" + filter),
        db("payments?select=email,kind,amount_egp,method,paid_at&order=paid_at.desc&limit=100" + filter),
        db("activation_codes?select=email,plan,issued_at,valid_until,used_at,cancelled_at&order=issued_at.desc&limit=100" + filter),
      ]);
      return reply(200, { subscriptions, payments, codes });
    }
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return reply(400, {});
    if (input.action === "revoke") {
      await db("rpc/revoke_subscription", { p_email: email });
      return reply(200, {});
    }
    if (input.action !== "issue" || !["monthly","half","year","free"].includes(input.plan)) return reply(400, {});
    const days = input.plan === "free" ? Number(input.days) : 1;
    if (!Number.isInteger(days) || days < 1 || days > 3650) return reply(400, {});
    if (!env("RESEND_API_KEY") || !env("MAIL_FROM")) return reply(503, {});
    const code = await db("rpc/issue_activation", {
      p_email: email, p_plan: input.plan, p_days: days,
      p_method: input.plan === "free" ? "free" : input.method,
      p_note: input.note || null, p_name: input.name || null, p_actor: id,
    });
    const sent = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: { Authorization: "Bearer " + env("RESEND_API_KEY"), "Content-Type": "application/json" },
      body: JSON.stringify({ from: env("MAIL_FROM"), to: [email], subject: "كود تفعيل اشتراك سينب",
        text: "افتح شاشة الاشتراك بنفس الإيميل وأدخل الكود خلال ٤٨ ساعة\n" + code }),
    });
    return sent.ok ? reply(200, {}) : reply(502, { message: "تعذر إرسال البريد. أعد إصدار الكود." });
  } catch {
    return reply(500, { message: "تعذر تأكيد العملية. حدّث السجل قبل إعادة المحاولة." });
  }
});

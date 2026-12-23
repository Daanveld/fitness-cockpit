// Edge Function "maandverslag": mailt op de 1e van de maand een verhaal over de vorige maand.
// Aangeroepen door pg_cron (zie supabase/maandverslag_cron.sql) met de header x-cron-key.
// Secrets (zelf instellen in Supabase, nooit in deze code):
//   RESEND_API_KEY  sleutel van resend.com
//   CRON_KEY        willekeurige tekst, gelijk aan de waarde in de Vault (mr_cron_key)
//   REPORT_TO       (optioneel) ontvanger; anders het e-mailadres van je Supabase-account
//   MAIL_FROM       afzender, bv. de testafzender van Resend (zie de stappen)
//   APP_URL         (optioneel) link naar de app onderaan de mail
// SUPABASE_URL en SUPABASE_SERVICE_ROLE_KEY zet Supabase zelf klaar.
import { createClient } from 'npm:@supabase/supabase-js@2';
import { buildReport, reportHTML, reportText, local } from './report.js';

const env = (k: string) => Deno.env.get(k) ?? '';
const json = (o: unknown, status = 200) => new Response(JSON.stringify(o), { status, headers: { 'content-type': 'application/json' } });

// Fout gelogde sets die de app ook negeert (zelfde regel als in de app).
const SKIP_EX = 'Bicep Curl (Cable)', SKIP_BEFORE = new Date(2026, 11, 16);

Deno.serve(async (req) => {
  if (!env('CRON_KEY') || req.headers.get('x-cron-key') !== env('CRON_KEY')) return json({ error: 'geen toegang' }, 401);
  const body = await req.json().catch(() => ({})) as { month?: string; force?: boolean; dry?: boolean };
  const sb = createClient(env('SUPABASE_URL'), env('SUPABASE_SERVICE_ROLE_KEY'), { auth: { persistSession: false } });
  const must = <T>(r: { data: T; error: unknown }) => { if (r.error) throw r.error; return r.data; };

  // maand: standaard de vorige maand (Nederlandse tijd)
  const n = local(new Date());
  let y = n.m === 0 ? n.y - 1 : n.y, m = n.m === 0 ? 11 : n.m - 1;
  if (body.month && /^\d{4}-\d{2}$/.test(body.month)) { y = +body.month.slice(0, 4); m = +body.month.slice(5) - 1; }
  const mk = `${y}-${String(m + 1).padStart(2, '0')}`;

  const ws = must(await sb.from('workouts_current').select('user_id,started_at,title,exercises,app_data').order('started_at')) as any[];
  if (!ws.length) return json({ ok: true, note: 'geen trainingen' });
  const uid = ws[ws.length - 1].user_id;

  if (!body.force && !body.dry) {
    const sent = must(await sb.from('kv_current').select('value').eq('user_id', uid).eq('key', 'mr_sent').limit(1)) as any[];
    if (sent[0]?.value?.month === mk) return json({ ok: true, note: 'al verstuurd', month: mk });
  }

  const workouts = ws.filter(r => r.user_id === uid).map(r => {
    const a = r.app_data;
    const sets = a && Array.isArray(a.sets)
      ? a.sets.map((s: any) => ({ ex: s.ex, w: +s.w || 0, r: +s.r || 0, km: s.km }))
      : (r.exercises || []).flatMap((e: any) => (e.sets || []).filter((s: any) => s.set_type !== 'warmup')
        .map((s: any) => ({ ex: e.exercise_title, w: +s.weight_kg || 0, r: +s.reps || 0, km: s.distance_km })));
    const date = new Date(a?.date || r.started_at);
    return { date, title: a?.title || r.title, sets: sets.filter((s: any) => !(s.ex === SKIP_EX && date < SKIP_BEFORE)) };
  });
  const wr = must(await sb.from('weights_current').select('measured_at,weight_kg').eq('user_id', uid)) as any[];
  const weights = wr.map(r => ({ date: new Date(r.measured_at), w: +r.weight_kg }));
  const mr = must(await sb.from('meals_current').select('eaten_at').eq('user_id', uid).gte('eaten_at', new Date(Date.UTC(y, m, 1) - 2 * 864e5).toISOString())) as any[];
  const mealDays = new Set(mr.map(r => { const l = local(new Date(r.eaten_at)); return `${l.y}-${String(l.m + 1).padStart(2, '0')}-${String(l.d).padStart(2, '0')}` }));
  const kv = must(await sb.from('kv_current').select('key,value').eq('user_id', uid).in('key', ['prof', 'ret'])) as any[];
  const P = kv.find(k => k.key === 'prof')?.value || {}, ret = kv.find(k => k.key === 'ret')?.value || [];

  const rep = buildReport({ workouts, weights, mealDays, P, ret }, y, m);
  if (body.dry) return json({ ok: true, month: mk, report: rep });

  let to = env('REPORT_TO');
  if (!to) { const u = await sb.auth.admin.getUserById(uid); to = u.data.user?.email ?? ''; }
  if (!to || !env('MAIL_FROM')) return json({ error: 'REPORT_TO/MAIL_FROM ontbreekt' }, 500);

  const res = await fetch('https://api.resend.com/emails', {
    method: 'POST',
    headers: { authorization: `Bearer ${env('RESEND_API_KEY')}`, 'content-type': 'application/json' },
    body: JSON.stringify({ from: env('MAIL_FROM'), to: [to], subject: `Maandverslag ${rep.title}`,
      html: reportHTML(rep, env('APP_URL')), text: reportText(rep) }),
  });
  if (!res.ok) return json({ error: 'mail mislukt', status: res.status, detail: await res.text() }, 502);
  must(await sb.from('kv').insert({ user_id: uid, key: 'mr_sent', value: { month: mk, at: new Date().toISOString() }, device: 'maandverslag' }));
  return json({ ok: true, month: mk, sent: true });
});

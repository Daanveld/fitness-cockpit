/* Fitness Cockpit — pure hulpfuncties (geen netwerk, geen DOM).
   Gebruikt door loader.js en shim.js, en los te testen. */
(function (g) {
  'use strict';
  const TZ = 'Europe/Amsterdam';
  const MN = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  const p2 = n => String(n).padStart(2, '0');

  const fmtParts = new Intl.DateTimeFormat('en-GB', {
    timeZone: TZ, year: 'numeric', month: 'numeric', day: 'numeric',
    hour: 'numeric', minute: 'numeric', second: 'numeric', hourCycle: 'h23'
  });
  function local(iso) {
    const o = {};
    for (const p of fmtParts.formatToParts(new Date(iso))) o[p.type] = p.value;
    return { y: +o.year, m: +o.month, d: +o.day, h: +o.hour, mi: +o.minute, s: +o.second };
  }
  const hevyDate = iso => { const t = local(iso); return `${t.d} ${MN[t.m - 1]} ${t.y}, ${p2(t.h)}:${p2(t.mi)}`; };

  const q = s => '"' + String(s == null ? '' : s).replace(/"/g, '""') + '"';
  const num = v => (v == null || v === '' ? '' : String(v));

  /* Workouts (rijen uit workouts_current) -> Hevy-CSV zoals de oorspronkelijke export */
  function rowsToHevyCSV(rows) {
    let o = '"title","start_time","end_time","description","exercise_title","superset_id","exercise_notes","set_index","set_type","weight_kg","reps","distance_km","duration_seconds","rpe"\n';
    const sorted = rows.slice().sort((a, b) => new Date(b.started_at) - new Date(a.started_at));
    for (const w of sorted) {
      const st = hevyDate(w.started_at), en = w.ended_at ? hevyDate(w.ended_at) : '';
      for (const ex of (w.exercises || [])) {
        for (const s of (ex.sets || [])) {
          o += [q(w.title), q(st), q(en), q(w.notes), q(ex.exercise_title), num(ex.superset_id), q(ex.notes),
                num(s.set_index), q(s.set_type), num(s.weight_kg), num(s.reps), num(s.distance_km),
                num(s.duration_seconds), num(s.rpe)].join(',') + '\n';
        }
      }
    }
    return o;
  }

  /* Wegingen -> Renpho-CSV (alleen de kolommen die de app gebruikt) */
  function rowsToRenphoCSV(rows) {
    const sorted = rows.slice().sort((a, b) => new Date(b.measured_at) - new Date(a.measured_at));
    return 'No.,Date,Time,Weight(kg)\n' + sorted.map((r, i) => {
      const t = local(r.measured_at);
      return `${i + 1},${t.y}.${p2(t.m)}.${p2(t.d)},${p2(t.h)}:${p2(t.mi)}:${p2(t.s)},${Number(r.weight_kg).toFixed(2)}`;
    }).join('\n') + '\n';
  }

  /* Persoonlijke teksten terugzetten in de template */
  function assemble(tpl, pack, bootHtml, headHtml) {
    const tokens = (pack && pack.tokens) || {};
    let missing = 0;
    let html = tpl.replace(/@@FC\d+@@/g, t => (t in tokens ? tokens[t] : (missing++, '')));
    html = html.replace('<!--FC:BOOT-->', () => bootHtml || '');
    if (headHtml) html = html.replace('</head>', () => headHtml + '</head>');
    return { html, missing };
  }

  /* Vingerafdruk van het persoonlijke pakket (moet gelijk zijn aan <!--FC:PACK:...--> in de template) */
  async function packHash(pack) {
    const t = (pack && pack.tokens) || {};
    const keys = Object.keys(t).sort((a, b) => parseInt(a.replace(/\D/g, ''), 10) - parseInt(b.replace(/\D/g, ''), 10));
    const s = keys.map(k => k + '\u0000' + t[k] + '\u0001').join('');
    const buf = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(s));
    return [...new Uint8Array(buf)].map(x => x.toString(16).padStart(2, '0')).join('');
  }
  const templateHash = tpl => { const m = /<!--FC:PACK:([0-9a-f]{64})-->/.exec(tpl); return m ? m[1] : null; };

  /* Vaste UUID uit een tekst (zelfde invoer = zelfde id op elk apparaat) */
  async function stableUuid(text) {
    const buf = await crypto.subtle.digest('SHA-256', new TextEncoder().encode('fitness-cockpit:' + text));
    const b = new Uint8Array(buf).slice(0, 16);
    b[6] = (b[6] & 0x0f) | 0x50; b[8] = (b[8] & 0x3f) | 0x80;
    const h = [...b].map(x => x.toString(16).padStart(2, '0')).join('');
    return `${h.slice(0, 8)}-${h.slice(8, 12)}-${h.slice(12, 16)}-${h.slice(16, 20)}-${h.slice(20)}`;
  }

  /* ---- app-invoer <-> databaserij ---- */
  const toIso = v => { const d = new Date(v); return isNaN(d) ? null : d.toISOString(); };

  function workoutToRow(o) {
    const exercises = [], byEx = new Map();
    (o.sets || []).forEach(s => {
      const k = s.ex || 'Onbekend';
      if (!byEx.has(k)) { const e = { exercise_title: k, superset_id: null, notes: '', sets: [] }; byEx.set(k, e); exercises.push(e); }
      const e = byEx.get(k);
      e.sets.push({ set_index: e.sets.length, set_type: s.type || 'normal',
                    weight_kg: s.w == null || s.w === '' ? null : +s.w, reps: s.r == null || s.r === '' ? null : +s.r,
                    distance_km: s.km == null ? null : +s.km, duration_seconds: s.sec == null ? null : +s.sec,
                    rpe: s.rpe == null ? null : +s.rpe });
    });
    const started = toIso(o.date) || new Date().toISOString();
    let ended = o.end ? toIso(o.end) : null;
    if (ended && ended < started) ended = null;
    return { title: o.title || 'Training', started_at: started, ended_at: ended,
             notes: (Array.isArray(o.notes) ? o.notes.join('\n') : o.notes) || null, exercises };
  }
  function weightToRow(o) { return { measured_at: toIso(o.d) || new Date().toISOString(), weight_kg: +o.w }; }
  function mealToRow(o) {
    const t = Math.floor(+o.t) || Date.now();
    return { eaten_at: new Date(t).toISOString(), name: o.n || 'Maaltijd',
             kcal: o.k == null ? null : Math.round(+o.k), protein_g: o.p == null ? null : Math.round(+o.p * 10) / 10,
             is_estimate: true, items: Array.isArray(o.items) ? o.items : [] };
  }
  /* Terug naar app-vorm voor rijen zonder app_data (bv. later uit Apple Health) */
  function rowToWorkout(r) {
    return { date: r.started_at, end: r.ended_at, title: r.title, notes: r.notes ? String(r.notes).split('\n') : [],
             sets: (r.exercises || []).flatMap(e => (e.sets || []).filter(s => s.set_type !== 'warmup')
               .map(s => ({ ex: e.exercise_title, w: +s.weight_kg || 0, r: +s.reps || 0 }))) };
  }
  const rowToWeight = r => ({ d: r.measured_at, w: +r.weight_kg });
  const rowToMeal = r => { const d = local(r.eaten_at);
    return { d: `${d.y}-${p2(d.m)}-${p2(d.d)}`, n: r.name, k: r.kcal || 0, p: +r.protein_g || 0, t: +new Date(r.eaten_at) }; };

  g.FC = { TZ, hevyDate, rowsToHevyCSV, rowsToRenphoCSV, assemble, stableUuid, packHash, templateHash,
           workoutToRow, weightToRow, mealToRow, rowToWorkout, rowToWeight, rowToMeal };
})(typeof window !== 'undefined' ? window : globalThis);

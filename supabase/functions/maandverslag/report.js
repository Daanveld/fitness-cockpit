// Maandverslag: zet trainingen, gewicht en eten van één maand om in een kort verhaal.
// Pure functie zonder netwerk, zodat hij ook in de browser te testen is.
const TZ = 'Europe/Amsterdam';
const DAY = 864e5;
const MN = ['januari', 'februari', 'maart', 'april', 'mei', 'juni', 'juli', 'augustus', 'september', 'oktober', 'november', 'december'];
const RUN = 'Hardlopen';

const fmtParts = new Intl.DateTimeFormat('en-CA', { timeZone: TZ, year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', hour12: false });
export function local(d) {
  const o = {}; for (const p of fmtParts.formatToParts(d)) o[p.type] = p.value;
  return { y: +o.year, m: +o.month - 1, d: +o.day, h: +o.hour % 24, mi: +o.minute };
}
const wkName = d => d.toLocaleDateString('nl-NL', { timeZone: TZ, weekday: 'long' });
const wkIdx = d => { const l = local(d); return new Date(Date.UTC(l.y, l.m, l.d)).getUTCDay(); };
const k1 = v => (+v).toFixed(1).replace('.', ',');
const sgn = v => (v >= 0 ? '+' : '−') + k1(Math.abs(v));
const en = l => l.length < 2 ? l.join('') : l.slice(0, -1).join(', ') + ' en ' + l[l.length - 1];
const short = n => n.replace(/ \((.*)\)/, ' · $1');
const e1 = s => (+s.w || 0) * (1 + Math.min(+s.r || 0, 30) / 30);
const inMonth = (d, y, m) => { const l = local(d); return l.y === y && l.m === m; };
const before = (d, y, m) => { const l = local(d); return l.y < y || (l.y === y && l.m < m); };

export function buildReport({ workouts, weights, mealDays, P = {}, ret = [] }, y, m, now = new Date()) {
  const W = [...workouts].sort((a, b) => a.date - b.date), B = [...weights].sort((a, b) => a.date - b.date);
  const nm = MN[m], title = `${nm[0].toUpperCase() + nm.slice(1)} ${y}`, out = [];
  const pm = m === 0 ? [y - 1, 11] : [y, m - 1];
  const strength = w => w.title !== RUN && w.sets.length;
  const K = W.filter(w => strength(w) && inMonth(w.date, y, m)), R = W.filter(w => w.title === RUN && inMonth(w.date, y, m));
  const PK = W.filter(w => strength(w) && inMonth(w.date, pm[0], pm[1]));
  const BW = B.filter(b => inMonth(b.date, y, m));
  const pre = `${y}-${String(m + 1).padStart(2, '0')}-`, ml = [...mealDays].filter(d => d.startsWith(pre)).length;
  const stats = { trainingen: K.length, runs: R.length, wegingen: BW.length };
  if (!K.length && !R.length && !BW.length) return { title, paras: ['In deze maand is niets gelogd.'], stats };

  const dim = new Date(Date.UTC(y, m + 1, 0)).getUTCDate(), nl = local(now);
  const dn = nl.y === y && nl.m === m ? nl.d : dim, pw = +P.pw || 4, perW = K.length / (dn / 7);
  let s = `In ${nm} trainde je ${K.length} keer kracht, gemiddeld ${k1(perW)} keer per week`;
  if (PK.length) s += K.length > PK.length ? `, ${K.length - PK.length} keer vaker dan de maand ervoor` : K.length === PK.length ? ', net zo vaak als de maand ervoor' : `, de maand ervoor waren het er ${PK.length}`;
  s += perW >= pw - .25 ? `. Daarmee zat je op je plan van ${pw} per week.` : `. Je plan is ${pw} per week.`;
  if (R.length) {
    const km = R.reduce((q, w) => q + w.sets.reduce((z, x) => z + (+x.km || 0), 0), 0);
    s += ` Daarnaast liep je ${R.length} keer hard${km ? `, samen ${k1(km)} km` : ''}.`; stats.km = km;
  }
  out.push(s);

  if (K.length) {
    // verbeteringen: per training per oefening telt een nieuwe beste geschatte 1RM één keer
    const best = {}; let ups = 0;
    W.filter(w => strength(w) && before(w.date, y, m)).forEach(w => w.sets.forEach(x => { best[x.ex] = Math.max(best[x.ex] || 0, e1(x)) }));
    const prev = { ...best }, bm = {}, ses = {};
    K.forEach(w => {
      const top = {};
      w.sets.forEach(x => { if (!x.w && !x.r) return; top[x.ex] = Math.max(top[x.ex] || 0, e1(x)) });
      for (const [ex, v] of Object.entries(top)) {
        ses[ex] = (ses[ex] || 0) + 1; bm[ex] = Math.max(bm[ex] || 0, v);
        if (best[ex] > 0 && v > best[ex] + 1e-9) ups++;
        best[ex] = Math.max(best[ex] || 0, v);
      }
    });
    stats.records = ups;
    const ch = Object.keys(bm).filter(n => prev[n] > 0 && !ret.includes(n)).map(n => ({ n, p: (bm[n] / prev[n] - 1) * 100 }));
    const up = ch.filter(c => c.p > .5).sort((a, b) => b.p - a.p).slice(0, 3);
    const st = ch.filter(c => c.p <= 0 && ses[c.n] >= 2).sort((a, b) => ses[b.n] - ses[a.n]).slice(0, 2);
    let r = ups ? `Je verbeterde je geschatte 1RM ${ups} keer.` : '';
    if (up.length) r += ` De grootste stappen zaten in ${en(up.map(c => `${short(c.n)} (+${k1(c.p)}%)`))}.`;
    if (st.length) r += ` Bij ${en(st.map(c => short(c.n)))} kwam je nog niet boven je eerdere beste uit. Daar ligt je volgende winst.`;
    if (r) out.push(r.trim());

    const dc = [0, 0, 0, 0, 0, 0, 0], names = [], hb = [0, 0, 0];
    K.forEach(w => { const i = wkIdx(w.date); dc[i]++; names[i] = wkName(w.date); const l = local(w.date); if (l.h || l.mi) hb[l.h < 12 ? 0 : l.h < 18 ? 1 : 2]++ });
    const top = dc.map((c, i) => [c, i]).filter(x => x[0] >= 2).sort((a, b) => b[0] - a[0]).slice(0, 2).map(x => names[x[1]]);
    const all = W.filter(w => strength(w) && (before(w.date, y, m) || inMonth(w.date, y, m)));
    const gaps = []; for (let i = 1; i < all.length; i++) if (inMonth(all[i].date, y, m)) gaps.push([Math.round((all[i].date - all[i - 1].date) / DAY), all[i].date]);
    const gp = gaps.sort((a, b) => b[0] - a[0])[0], mx = Math.max(...hb);
    const tod = mx >= 3 ? ['in de ochtend', 'in de middag', 'in de avond'][hb.indexOf(mx)] : '';
    let pt = top.length ? `Je vaste trainingsdag${top.length > 1 ? 'en waren' : ' was'} ${en(top)}${tod ? ', meestal ' + tod : ''}.` : tod ? `Je trainde meestal ${tod}.` : '';
    if (gp && gp[0] >= 5) pt += ` De langste pauze was ${gp[0]} dagen, tot ${gp[1].toLocaleDateString('nl-NL', { timeZone: TZ, day: 'numeric', month: 'long' })}.`;
    if (ml) pt += ` Je logde je eten op ${ml} van de ${dn} dagen.`;
    if (pt) out.push(pt.trim());
  }

  const g = P.goal || 'bulk', gr = P.gr != null && P.gr !== '' ? +P.gr : .2; let wsl = null;
  if (BW.length >= 2) {
    const av = L => L.reduce((q, x) => q + x.w, 0) / L.length, w0 = av(BW.slice(0, 3)), w1 = av(BW.slice(-3));
    const wk = Math.max(1, (BW[BW.length - 1].date - BW[0].date) / DAY / 7); wsl = (w1 - w0) / wk;
    let w = `Je woog je ${BW.length} keer. Je gewicht ging van ${k1(w0)} naar ${k1(w1)} kg (${sgn(w1 - w0)} kg), ongeveer ${sgn(wsl)} kg per week.`;
    if (g === 'bulk') w += wsl >= gr * .5 && wsl <= gr * 1.75 ? ' Dat past bij aankomen.' : wsl < gr * .5 ? ` Voor aankomen mag het iets sneller, richting +${k1(gr)} kg per week.` : ' Dat is vlot; iets rustiger aan houdt het meer spier dan vet.';
    out.push(w); stats.gewicht = w1; stats.verschil = w1 - w0;
  } else if (BW.length === 1) out.push(`Je woog je één keer: ${k1(BW[0].w)} kg.`);
  else out.push('Deze maand heb je je niet gewogen.');

  const nx = MN[(m + 1) % 12];
  let f;
  if (K.length && perW < pw - .5) f = `Focus voor ${nx}: plan elke week ${pw} trainingen in je agenda.`;
  else if (g === 'bulk' && wsl != null && wsl < gr * .5) f = `Focus voor ${nx}: elke dag een paar honderd kcal extra en elke ochtend wegen.`;
  else if (BW.length < 4) f = `Focus voor ${nx}: weeg je een paar keer per week, dan zie je je trend beter.`;
  else f = `Focus voor ${nx}: zo doorgaan, het werkt.`;
  out.push(f);
  return { title, paras: out, stats };
}

const esc = s => String(s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]);
export function reportHTML(r, appUrl) {
  const st = r.stats, tiles = [['Trainingen', st.trainingen], st.records != null ? ['Verbeteringen', st.records] : null, st.gewicht != null ? ['Gewicht', k1(st.gewicht) + ' kg'] : null].filter(Boolean);
  return `<!doctype html><html><body style="margin:0;background:#E3DCCF;font-family:-apple-system,Segoe UI,Roboto,Helvetica,Arial,sans-serif;color:#141618">
<div style="max-width:560px;margin:0 auto;padding:28px 18px">
<div style="font-size:13px;letter-spacing:.08em;text-transform:uppercase;color:#B58E34;font-weight:700">Maandverslag</div>
<h1 style="margin:4px 0 18px;font-size:28px">${esc(r.title)}</h1>
<table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="margin-bottom:16px"><tr>${tiles.map(t => `<td style="background:#fff;border-radius:14px;padding:12px 14px;width:${Math.floor(100 / tiles.length)}%"><div style="font-size:12px;color:#6b6b6b">${t[0]}</div><div style="font-size:22px;font-weight:700">${esc(t[1])}</div></td>`).join('<td style="width:8px"></td>')}</tr></table>
<div style="background:#fff;border-radius:18px;padding:20px 20px 6px">${r.paras.map((p, i) => `<p style="margin:0 0 14px;font-size:16px;line-height:1.55${i === r.paras.length - 1 ? ';font-weight:600' : ''}">${esc(p)}</p>`).join('')}</div>
${appUrl ? `<p style="text-align:center;margin:22px 0 0"><a href="${esc(appUrl)}" style="display:inline-block;background:#B58E34;color:#141618;text-decoration:none;font-weight:700;padding:12px 22px;border-radius:12px">Open Fitness Cockpit</a></p>` : ''}
</div></body></html>`;
}
export const reportText = r => `Maandverslag ${r.title}\n\n` + r.paras.join('\n\n');

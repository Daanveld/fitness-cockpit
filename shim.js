/* Fitness Cockpit — de "stekker": dezelfde window.claude-aansluiting die de
   app verwacht, maar nu op Supabase. Wordt vóór het app-script geladen. */
(function () {
  'use strict';
  const cfg = window.__FC_CFG;
  const sb = window.supabase.createClient(cfg.url, cfg.key, {
    auth: { persistSession: true, autoRefreshToken: true, storageKey: 'fc-auth' }
  });
  window.__fcSb = sb;
  const DEVICE = /iPhone|iPad|Android/i.test(navigator.userAgent) ? 'telefoon' : 'laptop';
  const LOG = {
    newW: { table: 'workouts', imp: 'hevy-import', toRow: FC.workoutToRow, fromRow: FC.rowToWorkout },
    newB: { table: 'weights', imp: 'renpho-import', toRow: FC.weightToRow, fromRow: FC.rowToWeight },
    meals: { table: 'meals', imp: null, toRow: FC.mealToRow, fromRow: FC.rowToMeal }
  };
  const uidP = sb.auth.getSession().then(r => (r.data.session && r.data.session.user.id) || null);
  const must = ({ data, error }) => { if (error) throw new Error(error.message || String(error)); return data; };

  /* ---- instellingen (kv) met wachtrij voor offline ---- */
  const QK = 'fc-kv-queue', lastKv = {};
  const queue = () => { try { return JSON.parse(localStorage.getItem(QK)) || {}; } catch (e) { return {}; } };
  const setQueue = q => localStorage.setItem(QK, JSON.stringify(q));
  async function kvInsert(key, value, del) {
    const sig = del ? '\u0000del' : JSON.stringify(value);
    if (lastKv[key] === sig) return;
    try {
      must(await sb.from('kv').insert({ key, value: del ? null : value, is_deleted: !!del, device: DEVICE }));
      lastKv[key] = sig;
      const q = queue(); if (key in q) { delete q[key]; setQueue(q); }
    } catch (e) {
      const q = queue(); q[key] = { value, del: !!del }; setQueue(q);
      throw e;
    }
  }
  async function flushKv() {
    const q = queue();
    for (const k of Object.keys(q)) { try { await kvInsert(k, q[k].value, q[k].del); } catch (e) { return; } }
  }

  function kvCollection() {
    return {
      doc(key) {
        return {
          async get() {
            const rows = must(await sb.from('kv_current').select('value').eq('key', key).limit(1));
            const pend = queue()[key];
            if (pend) return pend.del ? { exists: false, data: () => null }
                                      : { exists: true, data: () => ({ v: JSON.stringify(pend.value) }) };
            if (!rows.length) return { exists: false, data: () => null };
            lastKv[key] = JSON.stringify(rows[0].value);
            return { exists: true, data: () => ({ v: JSON.stringify(rows[0].value) }) };
          },
          async set(o) { await kvInsert(key, JSON.parse(o.v)); },
          async delete() { await kvInsert(key, null, true); }
        };
      }
    };
  }

  /* ---- logboek (workouts / weights / meals) ---- */
  function logCollection(name) {
    const L = LOG[name];
    const eid = id => FC.stableUuid(name + ':' + id);
    async function fetchAll() {
      const rows = [];
      for (let from = 0; ; from += 1000) {
        let qy = sb.from(L.table + '_current').select('*').order('id').range(from, from + 999);
        if (L.imp) qy = qy.neq('source', L.imp);
        const part = must(await qy);
        rows.push(...part);
        if (part.length < 1000) break;
      }
      return { docs: rows.map(r => ({ id: r.entry_id, data: () => ({ v: JSON.stringify(r.app_data || L.fromRow(r)) }) })) };
    }
    return {
      doc(id) {
        return {
          async set(o) {
            const obj = JSON.parse(o.v);
            must(await sb.from(L.table).insert({ id: crypto.randomUUID(), entry_id: await eid(id), ...L.toRow(obj),
                                                  app_data: obj, source: 'app', device: DEVICE }));
          },
          async delete() {
            const entry = await eid(id);
            const rows = must(await sb.from(L.table).select('*').eq('entry_id', entry).order('created_at', { ascending: false }).limit(1));
            if (!rows.length) return;
            const r = { ...rows[0] }; delete r.id; delete r.created_at; delete r.user_id;
            must(await sb.from(L.table).insert({ ...r, id: crypto.randomUUID(), is_deleted: true, device: DEVICE }));
          },
          async get() { return { exists: false, data: () => null }; }
        };
      },
      get: fetchAll,
      onSnapshot(cb, err) {
        let t = null;
        const fire = () => fetchAll().then(cb, e => err && err(e));
        const ch = sb.channel('fc-' + name)
          .on('postgres_changes', { event: 'INSERT', schema: 'public', table: L.table }, () => { clearTimeout(t); t = setTimeout(fire, 400); })
          .subscribe();
        fire();
        return () => sb.removeChannel(ch);
      }
    };
  }

  const db = {
    collection(path) {
      const m = /\/log\/(\w+)$/.exec(path);
      if (m && LOG[m[1]]) return logCollection(m[1]);
      if (m) return { doc: k => kvCollection().doc('log/' + m[1] + '/' + k) };
      return kvCollection();
    }
  };

  const downloads = {
    async save({ filename, data }) {
      const blob = data instanceof Blob ? data : new Blob([data], { type: /\.json$/i.test(filename) ? 'application/json' : 'text/csv' });
      const a = document.createElement('a');
      a.href = URL.createObjectURL(blob); a.download = filename;
      document.body.appendChild(a); a.click(); a.remove();
      setTimeout(() => URL.revokeObjectURL(a.href), 10000);
    }
  };

  window.claude = {
    async use(what) {
      if (what === 'db') { await flushKv(); return (await uidP) ? db : null; }
      if (what === 'user') { const id = await uidP; return id ? { id: async () => id } : null; }
      if (what === 'downloads') return downloads;
      return null; // 'sample' (AI) is zonder betaalde API-sleutel niet beschikbaar
    }
  };

  /* Weer online: openstaande invoer alsnog versturen */
  addEventListener('online', () => {
    flushKv();
    for (const k of Object.keys(LOG)) { try { if (typeof window.syncItems === 'function') window.syncItems(k); } catch (e) {} }
  });

  /* Uitloggen via de console of later een knop: window.__fcLogout() */
  window.__fcLogout = async () => { await sb.auth.signOut(); localStorage.removeItem('fc-pack'); localStorage.removeItem('fc-def'); location.reload(); };
})();
